// 회원가입·사람끼리 분리 테스트.
import 'dart:convert';
import 'dart:io';

import 'package:server/app.dart';
import 'package:server/core/context.dart';
import 'package:server/core/db.dart';
import 'package:server/core/migrations.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

const host = 'loreshelf.example.com';

/// 쿠키를 기억하는 브라우저 하나.
class Browser {
  final Handler handler;
  final String ip;
  final cookies = <String, String>{};
  Browser(this.handler, {this.ip = '1.1.1.1'});

  Future<Response> send(String method, String path, [Object? data, String at = host]) async {
    final res = await handler(Request(method, Uri.parse('https://$at$path'), body: data == null ? null : jsonEncode(data), headers: {
      'host': at,
      'x-forwarded-for': '9.9.9.9, $ip', // 앞쪽은 접속한 사람이 꾸며 낸 값
      'x-forwarded-proto': 'https',
      if (cookies.isNotEmpty) 'cookie': cookies.entries.map((e) => '${e.key}=${e.value}').join('; '),
    }));
    for (final c in res.headersAll['set-cookie'] ?? const <String>[]) {
      final kv = c.split(';').first, i = kv.indexOf('=');
      c.contains('Max-Age=0') ? cookies.remove(kv.substring(0, i)) : cookies[kv.substring(0, i)] = kv.substring(i + 1);
      expect(c, contains('Secure'));
    }
    return res;
  }

  Future<(int, dynamic)> call(String method, String path, [Object? data]) async {
    final res = await send(method, path, data);
    return (res.statusCode, jsonDecode(await res.readAsString()));
  }

  Future<dynamic> ok(String method, String path, [Object? data]) async {
    final (status, b) = await call(method, path, data);
    expect(status, inInclusiveRange(200, 299), reason: '$method $path → $status $b');
    return b;
  }

  Future<Map<String, dynamic>> me() async => Map<String, dynamic>.from(await ok('GET', '/api/auth/me') as Map);
}

void main() {
  late Directory tmp;
  late Db db;
  late Handler handler;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('loreshelf_auth');
    db = Db.memory();
    handler = buildApp(AppContext(
      db: db,
      config: Config(dbPath: ':memory:', assetsDir: '${tmp.path}/assets', migrationsDir: 'migrations', webDir: 'web', port: 0, backupDir: '${tmp.path}/backups'),
    ));
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<Browser> member(String name, {String ip = '1.1.1.1'}) async {
    final b = Browser(handler, ip: ip);
    await b.ok('POST', '/api/auth/signup', {'login_name': name, 'password': 'password1'});
    return b;
  }

  group('회원가입', () {
    test('첫 계정이 주인, 그 뒤로는 일반 회원. 겹치는 아이디는 거부', () async {
      final a = await member('owner'), b = await member('mina');
      expect((await a.me())['user']['is_owner'], 1);
      expect((await b.me())['user']['is_owner'], 0);
      final (status, _) = await Browser(handler).call('POST', '/api/auth/signup', {'login_name': 'OWNER', 'password': 'password1'});
      expect(status, 409);
    });

    test('주인만 가입을 막을 수 있고, 막아도 가입한 사람은 로그인된다', () async {
      final a = await member('owner'), b = await member('mina');
      expect((await b.call('PUT', '/api/account/signup-open', {'is_signup_open': false})).$1, 403);
      await a.ok('PUT', '/api/account/signup-open', {'is_signup_open': false});
      final c = Browser(handler);
      expect((await c.me())['is_signup_open'], isFalse);
      expect((await c.call('POST', '/api/auth/signup', {'login_name': 'zoe', 'password': 'password1'})).$1, 403);
      await b.ok('POST', '/api/auth/logout');
      await b.ok('POST', '/api/auth/login', {'login_name': 'mina', 'password': 'password1'});
    });

    test('한 사람이 로그인을 여러 번 틀려도 다른 사람은 막히지 않는다', () async {
      await member('owner');
      final bad = Browser(handler, ip: '6.6.6.6');
      for (var i = 0; i < 10; i++) {
        expect((await bad.call('POST', '/api/auth/login', {'login_name': 'nobody', 'password': 'x'})).$1, 401);
      }
      expect((await bad.call('POST', '/api/auth/login', {'login_name': 'owner', 'password': 'password1'})).$1, 429);
      await Browser(handler, ip: '7.7.7.7').ok('POST', '/api/auth/login', {'login_name': 'owner', 'password': 'password1'});
    });

    test('같은 곳에서 가입은 한 시간에 5번까지', () async {
      for (var i = 0; i < 5; i++) {
        await member('user$i');
      }
      expect((await Browser(handler).call('POST', '/api/auth/signup', {'login_name': 'user9', 'password': 'password1'})).$1, 429);
    });
  });

  test('서로의 자료는 보이지도 고쳐지지도 않고, 백업은 주인만', () async {
    final a = await member('owner'), b = await member('mina');
    final p = await a.ok('POST', '/api/projects', {'name': '비밀 프로젝트', 'kind': 'game'});
    final w = await a.ok('POST', '/api/worlds', {'name': '비밀 세계'});
    final c = await a.ok('POST', '/api/characters', {'name': '비밀 캐릭터', 'project_id': p['id'], 'tags': ['비밀태그']});
    final s = await a.ok('POST', '/api/chatbot/stories', {'title': '비밀 작품', 'main_character_id': c['id']});
    final node = s['nodes'][0]['id'];
    final preset = await a.ok('POST', '/api/characters/${c['id']}/gen-presets', {'name': '기본'});
    final record = await a.ok('POST', '/api/characters/${c['id']}/gen-records', {'title': '기록'});
    for (final path in ['/api/characters', '/api/projects', '/api/worlds', '/api/tags', '/api/chatbot/stories', '/api/home', '/api/trash', '/api/search?q=${Uri.encodeQueryComponent('비밀')}']) {
      expect(jsonEncode(await b.ok('GET', path)), isNot(contains('비밀')), reason: path);
    }
    for (final (method, path) in [
      ('GET', '/api/characters/${c['id']}'), ('PUT', '/api/characters/${c['id']}'), ('DELETE', '/api/characters/${c['id']}'),
      ('POST', '/api/characters/${c['id']}/fork'), ('POST', '/api/characters/${c['id']}/move'),
      ('GET', '/api/projects/${p['id']}'), ('DELETE', '/api/projects/${p['id']}'), ('GET', '/api/worlds/${w['id']}'),
      ('GET', '/api/chatbot/stories/${s['id']}'), ('GET', '/api/chatbot/nodes/$node'), ('PUT', '/api/chatbot/nodes/$node'), ('DELETE', '/api/chatbot/nodes/$node'),
      ('GET', '/api/characters/${c['id']}/gen-presets'), ('PUT', '/api/gen/presets/${preset['id']}'), ('DELETE', '/api/gen/presets/${preset['id']}'),
      ('GET', '/api/gen/records/${record['id']}'), ('DELETE', '/api/gen/records/${record['id']}'),
    ]) {
      expect((await b.call(method, path, method == 'GET' ? null : {'name': 'x'})).$1, 404, reason: '$method $path');
    }
    expect((await b.call('POST', '/api/characters', {'name': '훔치기', 'project_id': p['id']})).$1, 404);
    for (final (method, path) in [('GET', '/api/backups'), ('POST', '/api/backups'), ('GET', '/api/backup-archive'), ('GET', '/api/backups/loreshelf-20260101T000000Z-daily.db/file')]) {
      expect((await b.call(method, path)).$1, 403, reason: path);
    }
    await a.ok('GET', '/api/backups');
  });

  test('쓰던 DB를 올리면 원래 계정이 주인이 되고 그대로 로그인된다', () {
    final old = Db.memory();
    final all = loadMigrations('migrations');
    runMigrations(old, all.take(5).toList());
    old.insert("INSERT INTO users (login_name, password_hash, display_name) VALUES ('owner', 'hash', '주인장')");
    runMigrations(old, all);
    final u = old.one('SELECT * FROM users')!;
    expect([u['is_owner'], u['password_hash']], [1, 'hash']);
  });
}
