// 상태창·트래킹 API 테스트 — 만들기, 검사, 항목 번호 유지, 기록, 휴지통, 사람끼리 분리.
import 'dart:convert';
import 'dart:io';

import 'package:server/app.dart';
import 'package:server/core/context.dart';
import 'package:server/core/db.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

const base = '/api/chatbot/status-views';

void main() {
  late Directory tmp;
  late Handler handler;
  final cookies = <String, String>{};

  Future<(int, dynamic)> call(String who, String method, String path, [Object? data]) async {
    final res = await handler(Request(method, Uri.parse('http://localhost$path'),
        body: data == null ? null : jsonEncode(data), headers: {'cookie': ?cookies[who]}));
    final set = res.headers['set-cookie'];
    if (set != null) cookies[who] = set.split(';').first;
    return (res.statusCode, jsonDecode(await res.readAsString()));
  }

  Future<dynamic> ok(String who, String method, String path, [Object? data]) async {
    final (status, b) = await call(who, method, path, data);
    expect(status, inInclusiveRange(200, 299), reason: '$method $path → $status $b');
    return b;
  }

  setUp(() async {
    cookies.clear();
    tmp = await Directory.systemTemp.createTemp('loreshelf_status');
    handler = buildApp(AppContext(
      db: Db.memory(),
      config: Config(dbPath: ':memory:', assetsDir: '${tmp.path}/assets', migrationsDir: 'migrations', webDir: 'web', port: 0),
    ));
    await ok('a', 'POST', '/api/auth/setup', {'login_name': 'owner', 'password': 'password1'});
  });
  tearDown(() => tmp.delete(recursive: true));

  test('시작 묶음으로 만들고, 고쳐도 항목 번호가 이어진다', () async {
    final meta = await ok('a', 'GET', '$base/meta');
    expect([for (final s in meta['starters'] as List) s['key']], ['romance', 'adventure', 'daily', 'blank']);
    final v = await ok('a', 'POST', base, {'starter': 'adventure', 'name': '숲'});
    expect([v['name'], (v['items'] as List).length], ['숲', 5]);
    expect(v['design_html'], contains('width:{{체력}}%'));

    final items = [for (final i in v['items'] as List) Map<String, dynamic>.from(i as Map)];
    final hp = items.removeAt(0)..['name'] = '생명';
    final saved = await ok('a', 'PUT', '$base/${v['id']}', {'items': [...items.take(1), hp, {'name': '새 항목'}]});
    expect([for (final i in saved['items'] as List) i['name']], ['기력', '생명', '새 항목']);
    expect(saved['items'][1]['id'], hp['id']);
    expect(saved['name'], '숲'); // 안 보낸 칸은 그대로
    expect((await ok('a', 'PUT', '$base/${v['id']}', {'theme': 'light'}))['items'], hasLength(3));

    final copy = await ok('a', 'POST', base, {'copy_of': v['id']});
    expect([copy['name'], (copy['items'] as List).length], ['숲 복사', 3]);
    expect(copy['items'][0]['id'], isNot(saved['items'][0]['id']));
    expect((await call('a', 'POST', base, {'starter': 'nope'})).$1, 400);
  });

  test('검사는 저장하지 않고 문제·미리보기·플랫폼 결과를 준다', () async {
    final r = await ok('a', 'POST', '$base/check', {
      'name': '상태', 'design_html': '<b onclick="x">{{기분}}</b>', 'items': [{'name': '기분', 'instruction': '이모지', 'sample_value': '<졸림>'}], 'char_name': '세린',
    });
    expect([for (final i in r['issues'] as List) if (i['is_error'] == true) i['message']], ['onclick 속성은 쓸 수 없어요']);
    expect(r['preview_html'], contains('&lt;졸림&gt;'));
    expect(r['rplay']['rules'], ['{{var_기분}}: 이모지']);
    expect(await ok('a', 'GET', base), isEmpty);
    expect((await ok('a', 'POST', '$base/design', {'items': [{'name': '기분'}], 'layout': 'tiles'}))['design_html'], contains('{{기분}}'));
    expect((await call('a', 'POST', '$base/design', {'layout': 'x'})).$1, 400);
  });

  test('트래킹: 붙여 넣기 → 저장 → 고치기 → 지우기', () async {
    final v = await ok('a', 'POST', base, {'starter': 'romance'});
    final id = {for (final i in v['items'] as List) i['name'] as String: '${i['id']}'};
    final parsed = await ok('a', 'POST', '$base/${v['id']}/logs/parse', {'text': '호감도: ♥♥♡♡♡\n기분: 졸림'});
    expect(parsed['values'], {id['호감도']: '♥♥♡♡♡', id['기분']: '졸림'});

    final log = await ok('a', 'POST', '$base/${v['id']}/logs', {'label': '1턴', 'values': {...parsed['values'] as Map, '9999': '남의 것'}});
    expect([log['run_name'], log['values'], log['numbers']], ['첫 번째 대화', parsed['values'], {id['호감도']: 2}]);
    expect((await call('a', 'POST', '$base/${v['id']}/logs', {'values': {}})).$1, 400);
    final edited = await ok('a', 'PUT', '/api/chatbot/status-view-logs/${log['id']}', {'note': '첫 만남'});
    expect([edited['note'], edited['label'], edited['values']], ['첫 만남', '1턴', parsed['values']]);
    expect(await ok('a', 'GET', '$base/${v['id']}/logs'), hasLength(1));
    await ok('a', 'DELETE', '/api/chatbot/status-view-logs/${log['id']}');
    expect(await ok('a', 'GET', '$base/${v['id']}/logs'), isEmpty);
  });

  test('카드에 잇기, 휴지통에 가도 카드는 고칠 수 있고 되살리면 다시 이어진다', () async {
    final v = await ok('a', 'POST', base, {'starter': 'daily'});
    final s = await ok('a', 'POST', '/api/chatbot/stories', {'title': '이야기'});
    final n = await ok('a', 'POST', '/api/chatbot/stories/${s['id']}/nodes', {'kind': 'status_view', 'chatbot_status_view_id': v['id']});
    expect(n['status_view_name'], '하루 상태창');
    expect([for (final x in (await ok('a', 'GET', '$base/${v['id']}'))['stories'] as List) x['title']], ['이야기']);
    expect((await ok('a', 'GET', base))[0]['story_count'], 1);

    await ok('a', 'DELETE', '$base/${v['id']}');
    expect((await call('a', 'GET', '$base/${v['id']}')).$1, 404);
    final off = await ok('a', 'PUT', '/api/chatbot/nodes/${n['id']}', {'is_enabled': false});
    expect([off['chatbot_status_view_id'], off['status_view_name']], [v['id'], null]);
    expect((await ok('a', 'GET', '/api/trash'))['chatbot_status_views'][0]['name'], '하루 상태창');
    await ok('a', 'POST', '/api/trash/chatbot_status_views/${v['id']}/restore');
    expect((await ok('a', 'GET', '/api/chatbot/nodes/${n['id']}'))['status_view_name'], '하루 상태창');
  });

  test('다른 사람의 상태창·기록은 못 본다', () async {
    final v = await ok('a', 'POST', base, {'starter': 'romance'});
    final log = await ok('a', 'POST', '$base/${v['id']}/logs', {'values': {'${v['items'][0]['id']}': 'x'}});
    await ok('b', 'POST', '/api/auth/signup', {'login_name': 'other', 'password': 'password1'});
    expect(await ok('b', 'GET', base), isEmpty);
    for (final (method, path, data) in [
      ('GET', '$base/${v['id']}', null), ('PUT', '$base/${v['id']}', {'name': 'x'}), ('DELETE', '$base/${v['id']}', null),
      ('POST', base, {'copy_of': v['id']}), ('GET', '$base/${v['id']}/logs', null), ('POST', '$base/${v['id']}/logs', {'values': {}}),
      ('POST', '$base/${v['id']}/logs/parse', {'text': 'x'}), ('PUT', '/api/chatbot/status-view-logs/${log['id']}', {'note': 'x'}),
      ('DELETE', '/api/chatbot/status-view-logs/${log['id']}', null),
    ]) {
      expect((await call('b', method, path, data)).$1, 404, reason: '$method $path');
    }
    // 항목 번호를 훔쳐 써도 남의 줄은 안 바뀐다
    final mine = await ok('b', 'POST', base, {'starter': 'blank'});
    await ok('b', 'PUT', '$base/${mine['id']}', {'items': [{'id': v['items'][0]['id'], 'name': '훔침'}]});
    expect((await ok('a', 'GET', '$base/${v['id']}'))['items'][0]['name'], '날짜');
  });
}
