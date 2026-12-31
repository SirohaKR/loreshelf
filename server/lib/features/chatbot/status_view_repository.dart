// 상태창 DB (chatbot_status_views + 항목 _items + 트래킹 기록 _logs).
// 내 것인지는 상태창에서 확인하고, 항목·기록은 상태창을 거쳐서 안다.
import 'dart:convert';

import '../../core/db.dart';
import '../../core/http.dart';

class StatusViewRepository {
  final Db db;
  StatusViewRepository(this.db);

  List<Row> list(int userId) => db.rows('''
      SELECT v.id, v.name, v.theme, v.updated_at,
        (SELECT group_concat(name, ' · ') FROM (SELECT name FROM chatbot_status_view_items i WHERE i.chatbot_status_view_id = v.id ORDER BY sort_order, id)) AS item_names,
        (SELECT COUNT(DISTINCT n.chatbot_story_id) FROM chatbot_nodes n JOIN chatbot_stories s ON s.id = n.chatbot_story_id
          WHERE n.chatbot_status_view_id = v.id AND s.deleted_at IS NULL) AS story_count,
        (SELECT COUNT(*) FROM chatbot_status_view_logs l WHERE l.chatbot_status_view_id = v.id) AS log_count
      FROM chatbot_status_views v WHERE v.user_id = ? AND v.deleted_at IS NULL ORDER BY v.updated_at DESC, v.id DESC''', [userId]);

  Row view(int userId, int id) =>
      db.one('SELECT * FROM chatbot_status_views WHERE id = ? AND user_id = ? AND deleted_at IS NULL', [id, userId]) ??
      (throw ApiError('상태창을 찾을 수 없어요', 404));

  List<Row> items(int id) => db.rows('SELECT * FROM chatbot_status_view_items WHERE chatbot_status_view_id = ? ORDER BY sort_order, id', [id]);

  /// 상태창 + 항목 + 쓰고 있는 작품 (미리보기의 {{char}} 이름은 여기서 고른다)
  Row detail(int userId, int id) => {
        ...view(userId, id),
        'items': items(id),
        'stories': db.rows('''
            SELECT DISTINCT s.id, s.title, c.name AS main_character_name FROM chatbot_nodes n
            JOIN chatbot_stories s ON s.id = n.chatbot_story_id LEFT JOIN characters c ON c.id = s.main_character_id AND c.deleted_at IS NULL
            WHERE n.chatbot_status_view_id = ? AND s.deleted_at IS NULL ORDER BY s.id''', [id]),
        'log_count': db.scalar('SELECT COUNT(*) FROM chatbot_status_view_logs WHERE chatbot_status_view_id = ?', [id]),
      };

  int create(int userId, String name, String theme, String html) =>
      db.insert('INSERT INTO chatbot_status_views (user_id, name, theme, design_html) VALUES (?, ?, ?, ?)', [userId, name, theme, html]);

  void update(int id, String name, String theme, String html) => db.exec(
      'UPDATE chatbot_status_views SET name = ?, theme = ?, design_html = ?, updated_at = ? WHERE id = ?', [name, theme, html, nowAt(), id]);

  void softDelete(int userId, int id) {
    view(userId, id);
    db.exec('UPDATE chatbot_status_views SET deleted_at = ? WHERE id = ?', [nowAt(), id]);
  }

  /// 보낸 목록대로 맞춘다. id가 있는 줄은 고치고(기록이 이어지게), 없는 줄은 만들고, 빠진 줄은 지운다.
  void saveItems(int viewId, List<Map<String, Object?>> list) {
    final old = {for (final i in items(viewId)) i['id'] as int};
    final kept = <int>{};
    for (final (at, i) in list.indexed) {
      final values = [i['name'], i['instruction'], i['value_kind'], i['sample_value'], at];
      final id = i['id'] as int?;
      if (id != null && old.contains(id) && kept.add(id)) {
        db.exec('UPDATE chatbot_status_view_items SET name = ?, instruction = ?, value_kind = ?, sample_value = ?, sort_order = ? WHERE id = ?', [...values, id]);
      } else {
        kept.add(db.insert(
            'INSERT INTO chatbot_status_view_items (chatbot_status_view_id, name, instruction, value_kind, sample_value, sort_order) VALUES (?, ?, ?, ?, ?, ?)',
            [viewId, ...values]));
      }
    }
    for (final id in old.difference(kept)) {
      db.exec('DELETE FROM chatbot_status_view_items WHERE id = ?', [id]);
    }
  }

  // ───── 트래킹 기록 ─────

  List<Row> logs(int viewId) =>
      [for (final r in db.rows('SELECT * FROM chatbot_status_view_logs WHERE chatbot_status_view_id = ? ORDER BY id', [viewId])) _decode(r)];

  Row log(int userId, int id) => _decode(db.one('''
          SELECT l.* FROM chatbot_status_view_logs l JOIN chatbot_status_views v ON v.id = l.chatbot_status_view_id
          WHERE l.id = ? AND v.user_id = ? AND v.deleted_at IS NULL''', [id, userId]) ??
      (throw ApiError('기록을 찾을 수 없어요', 404)));

  int createLog(int viewId, Map<String, Object?> v) => db.insert(
      'INSERT INTO chatbot_status_view_logs (chatbot_status_view_id, run_name, label, note, values_json) VALUES (?, ?, ?, ?, ?)',
      [viewId, v['run_name'], v['label'], v['note'], jsonEncode(v['values'])]);

  void updateLog(int id, Map<String, Object?> v) => db.exec(
      'UPDATE chatbot_status_view_logs SET run_name = ?, label = ?, note = ?, values_json = ?, updated_at = ? WHERE id = ?',
      [v['run_name'], v['label'], v['note'], jsonEncode(v['values']), nowAt(), id]);

  void deleteLog(int userId, int id) {
    log(userId, id);
    db.exec('DELETE FROM chatbot_status_view_logs WHERE id = ?', [id]);
  }

  static Row _decode(Row r) => {...r, 'values': jsonDecode(r['values_json'] as String)};
}
