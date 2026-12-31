// 상태창 API — 만들기·고치기, 검사·미리보기·플랫폼 변환(저장 안 함), 트래킹 기록.
// 규칙은 전부 shared/lib/src/chatbot/status_view.dart. 화면은 입력할 때마다 /check 를 불러서 규칙을 따로 갖지 않는다.
import 'package:loreshelf_shared/loreshelf_shared.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../../core/context.dart';
import '../../core/db.dart';
import '../../core/http.dart';
import 'status_view_repository.dart';

const _themes = ['dark', 'light'];
const _maxItems = 50, _maxHtml = 200000, _maxText = 4000;

class StatusViewRoutes {
  final Db db;
  final StatusViewRepository views;

  StatusViewRoutes(AppContext app)
      : db = app.db,
        views = StatusViewRepository(app.db);

  void register(Router r) {
    const base = '/api/chatbot/status-views';
    r.get('$base/meta', (Request req) => json(_meta()));
    r.post('$base/check', _check);
    r.post('$base/design', _design);
    r.get(base, (Request req) => json(views.list(req.ctx.user)));
    r.post(base, _create);
    r.get('$base/<id>', (Request req, String id) => json(views.detail(req.ctx.user, pathInt(id))));
    r.put('$base/<id>', _update);
    r.delete('$base/<id>', (Request req, String id) {
      views.softDelete(req.ctx.user, pathInt(id));
      return ok();
    });

    r.get('$base/<id>/logs', (Request req, String id) {
      views.view(req.ctx.user, pathInt(id));
      return json([for (final l in views.logs(pathInt(id))) _withNumbers(l)]);
    });
    r.post('$base/<id>/logs', _createLog);
    r.post('$base/<id>/logs/parse', _parseLog);
    r.put('/api/chatbot/status-view-logs/<id>', _updateLog);
    r.delete('/api/chatbot/status-view-logs/<id>', (Request req, String id) {
      views.deleteLog(req.ctx.user, pathInt(id));
      return ok();
    });
  }

  static Map<String, Object?> _meta() => {
        'starters': [
          for (final e in statusStarters.entries)
            {'key': e.key, 'label': e.value.label, 'name': e.value.name, 'item_names': [for (final i in e.value.items) i.name]},
        ],
        'layouts': statusLayouts,
      };

  // ───── 요청 값 읽기 ─────

  /// 너무 긴 글은 말없이 자르지 않고 알려 준다. 앞뒤 공백은 그대로 둔다(HTML·입력 중인 글).
  String _text(Object? v, String label, [int max = _maxText]) {
    final s = (v ?? '').toString();
    if (s.length > max) throw ApiError('$label이(가) 너무 길어요');
    return s;
  }

  List<Map<String, Object?>> _items(Object? raw) {
    final list = listOfMaps(raw);
    if (list.length > _maxItems) throw ApiError('항목은 $_maxItems개까지 만들 수 있어요');
    return [
      for (final i in list)
        {
          'id': toIntOrNull(i['id']),
          'name': _text(i['name'], '항목 이름', 100).trim(),
          'instruction': _text(i['instruction'], '지시사항'),
          'value_kind': oneOf(i['value_kind'], statusValueKinds, 'text'),
          'sample_value': _text(i['sample_value'], '예시 값'),
        },
    ];
  }

  List<StatusItem> _toShared(List<Map<String, Object?>> items) => [
        for (final i in items)
          StatusItem(i['name'] as String,
              instruction: i['instruction'] as String, valueKind: i['value_kind'] as String, sampleValue: (i['sample_value'] as String?) ?? ''),
      ];

  // ───── 상태창 ─────

  /// {starter} 시작 묶음으로, 또는 {copy_of} 있는 상태창을 복사해서 만든다 (기록은 복사하지 않음)
  Future<Response> _create(Request req) async {
    final uid = req.ctx.user;
    final b = await body(req);
    final copyOf = toIntOrNull(b['copy_of']);
    final int id;
    if (copyOf != null) {
      final from = views.view(uid, copyOf);
      id = db.tx(() {
        final id = views.create(uid, '${from['name']} 복사', from['theme'] as String, from['design_html'] as String);
        views.saveItems(id, [for (final i in views.items(copyOf)) {...i, 'id': null}]);
        return id;
      });
    } else {
      final starter = statusStarters[strOrNull(b['starter']) ?? 'blank'] ?? (throw ApiError('없는 시작 묶음이에요'));
      final name = strOrNull(b['name']) == null ? starter.name : requireStr(b['name'], '상태창 이름', max: 100);
      final theme = oneOf(b['theme'], _themes, 'dark');
      final hasGauge = starter.items.any((i) => i.valueKind == 'number');
      final html = starter.items.isEmpty ? '' : buildStatusDesign(starter.items, title: name, layout: hasGauge ? 'gauge' : 'list', theme: theme);
      id = db.tx(() {
        final id = views.create(uid, name, theme, html);
        views.saveItems(id, [for (final i in starter.items) i.toJson()]);
        return id;
      });
    }
    return json(views.detail(uid, id), status: 201);
  }

  /// 보낸 칸만 바꾼다. 검사에 걸려도 저장은 된다 (쓰는 중일 수 있어서, 화면이 알려 준다)
  Future<Response> _update(Request req, String id) async {
    final uid = req.ctx.user, vid = pathInt(id);
    final old = views.view(uid, vid);
    final sent = await body(req);
    final b = {...old, ...sent};
    final name = requireStr(b['name'], '상태창 이름', max: 100);
    final theme = oneOf(b['theme'], _themes, 'dark');
    final html = _text(b['design_html'], '디자인', _maxHtml);
    final items = sent['items'] is List ? _items(sent['items']) : null;
    db.tx(() {
      views.update(vid, name, theme, html);
      if (items != null) views.saveItems(vid, items);
    });
    return json(views.detail(uid, vid));
  }

  /// 저장하지 않고 검사 + 미리보기 HTML + 플랫폼별 결과
  Future<Response> _check(Request req) async {
    final b = await body(req);
    final items = _toShared(_items(b['items']));
    final name = _text(b['name'], '상태창 이름', 100), html = _text(b['design_html'], '디자인', _maxHtml);
    final charName = strOrNull(b['char_name']) ?? '캐릭터', userName = strOrNull(b['user_name']) ?? '이용자';
    final values = b['values'] is Map
        ? {for (final e in (b['values'] as Map).entries) e.key.toString(): _text(e.value, '값')}
        : {for (final i in items) i.name: i.sampleValue};
    final total = statusItemsTotal(items);
    return json({
      'issues': [for (final i in checkStatusView(name: name, html: html, items: items)) i.toJson()],
      'items_total': {'display': total.display, 'level': total.level.name},
      'preview_html': renderStatusHtml(html, items: items, charName: charName, userName: userName, values: values),
      'rofan': exportRofanTracker(name: name, html: html, items: items),
      'rplay': exportRplayStatus(html: html, items: items, charName: charName),
    });
  }

  Future<Response> _design(Request req) async {
    final b = await body(req);
    return json({
      'design_html': buildStatusDesign(
        _toShared(_items(b['items'])),
        title: _text(b['title'], '제목', 100),
        layout: oneOf(b['layout'], statusLayouts.keys.toList(), 'list'),
        theme: oneOf(b['theme'], _themes, 'dark'),
        accent: colorOrNull(b['accent']) ?? '#DBA3D2',
      ),
    });
  }

  // ───── 트래킹 기록 ─────

  Map<String, Object?> _withNumbers(Row l) => {
        ...l,
        'numbers': {for (final e in (l['values'] as Map).entries) e.key: ?statusNumber(e.value as String)},
      };

  Map<String, Object?> _logValues(int viewId, Map<String, Object?> b) {
    final ids = {for (final i in views.items(viewId)) '${i['id']}'};
    final raw = b['values'];
    return {
      'run_name': strOrNull(b['run_name']) == null ? '첫 번째 대화' : requireStr(b['run_name'], '대화 이름', max: 60),
      'label': _text(b['label'], '장면', 100).trim(),
      'note': _text(b['note'], '메모').trim(),
      'values': {
        if (raw is Map)
          for (final e in raw.entries)
            if (ids.contains(e.key.toString()) && strOrNull(e.value) != null) e.key.toString(): _text(e.value, '값').trim(),
      },
    };
  }

  Future<Response> _createLog(Request req, String id) async {
    final uid = req.ctx.user, vid = pathInt(id);
    views.view(uid, vid);
    final v = _logValues(vid, await body(req));
    if ((v['values'] as Map).isEmpty) throw ApiError('값을 하나 이상 적어 주세요');
    return json(_withNumbers(views.log(uid, views.createLog(vid, v))), status: 201);
  }

  Future<Response> _updateLog(Request req, String id) async {
    final uid = req.ctx.user, lid = pathInt(id);
    final old = views.log(uid, lid);
    views.updateLog(lid, _logValues(old['chatbot_status_view_id'] as int, {...old, ...await body(req)}));
    return json(_withNumbers(views.log(uid, lid)));
  }

  /// 대화에서 복사한 상태창 글 → {항목 번호: 값} (저장 안 함)
  Future<Response> _parseLog(Request req, String id) async {
    final uid = req.ctx.user, vid = pathInt(id);
    views.view(uid, vid);
    final items = views.items(vid);
    final found = parseStatusText(_text((await body(req))['text'], '붙여 넣은 글', 20000), [for (final i in items) i['name'] as String]);
    return json({'values': {for (final i in items) '${i['id']}': ?found[i['name']]}});
  }
}
