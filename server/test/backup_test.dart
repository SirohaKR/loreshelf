// 백업 테스트 — 진짜 파일 DB로 백업·정리·마이그레이션 직전 백업·내려받기를 확인한다.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:server/app.dart';
import 'package:server/core/backups.dart';
import 'package:server/core/context.dart';
import 'package:server/core/db.dart';
import 'package:server/core/migrations.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late Db db;
  late AppContext app;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('loreshelf_backup');
    final dbPath = p.join(tmp.path, 'loreshelf.db');
    db = Db.open(dbPath);
    app = AppContext(db: db, config: Config(dbPath: dbPath, assetsDir: p.join(tmp.path, 'assets'), migrationsDir: 'migrations', webDir: 'web', port: 0));
  });

  tearDown(() {
    db.close();
    tmp.deleteSync(recursive: true);
  });

  void addUser(String name) => db.insert('INSERT INTO users (login_name, password_hash, display_name) VALUES (?, ?, ?)', [name, 'x', name]);

  test('백업 파일로 되돌릴 수 있다 (내용과 DB 버전 그대로)', () {
    buildApp(app);
    addUser('owner');
    final b = app.backups.create('manual');
    addUser('later'); // 백업 뒤에 생긴 것은 안 들어감
    final copy = Db.open(p.join(app.config.backupDir, b.name));
    addTearDown(copy.close);
    expect(copy.rows('SELECT login_name FROM users').map((r) => r['login_name']), ['owner']);
    expect(copy.scalar('PRAGMA user_version'), db.scalar('PRAGMA user_version'));
    expect(copy.scalar('PRAGMA integrity_check'), 'ok');
  });

  test('자동 백업은 24시간에 한 번, 14개까지만 남고 다른 파일은 안 지운다', () {
    var now = DateTime.utc(2026, 1, 1, 9);
    final dir = p.join(tmp.path, 'b');
    final s = BackupService(db, dir, now: () => now);
    s.create('manual');
    File(p.join(dir, '내메모.txt')).writeAsStringSync('x');
    s.runDailyIfDue();
    now = now.add(const Duration(hours: 23));
    s.runDailyIfDue();
    expect(s.list().where((b) => b.kind == 'daily').length, 1);
    for (var i = 0; i < 20; i++) {
      now = now.add(const Duration(hours: 24));
      s.runDailyIfDue();
    }
    final daily = s.list().where((b) => b.kind == 'daily').toList();
    expect(daily.length, 14);
    expect(daily.first.createdAt, now);
    expect(s.list().where((b) => b.kind == 'manual').length, 1);
    expect(File(p.join(dir, '내메모.txt')).existsSync(), isTrue);
    expect(s.lastError, isNull);
  });

  test('자동 백업이 실패하면 멈추지 않고 이유를 남긴다', () {
    final blocked = p.join(tmp.path, 'blocked');
    File(blocked).writeAsStringSync('폴더가 아님');
    final s = BackupService(db, blocked)..runDailyIfDue();
    expect(s.lastError, isNotNull);
  });

  test('쓰던 DB는 구조를 바꾸기 직전에 백업, 새 DB와 최신 DB는 안 만든다', () {
    final all = loadMigrations('migrations');
    runMigrations(db, all.take(all.length - 1).toList());
    addUser('owner');
    buildApp(app);
    final made = app.backups.list();
    expect(made.map((b) => b.kind), ['migration']);
    final old = Db.open(p.join(app.config.backupDir, made.single.name));
    addTearDown(old.close);
    expect(old.scalar('PRAGMA user_version'), all.length - 1, reason: '바꾸기 전 모습');
    expect(old.scalar('SELECT COUNT(*) FROM users'), 1);
    buildApp(app);
    expect(app.backups.list().length, 1);

    final fresh = AppContext(db: Db.memory(), config: Config(dbPath: ':memory:', assetsDir: 'x', migrationsDir: 'migrations', webDir: 'web', port: 0, backupDir: p.join(tmp.path, 'fresh')));
    buildApp(fresh);
    expect(fresh.backups.list(), isEmpty);
  });

  test('API: 로그인해야 하고, 목록·지금 백업·파일·전체(tar) 내려받기', () async {
    final handler = buildApp(app);
    String? cookie;
    Future<Response> call(String method, String path, [Object? data]) async => await handler(Request(method, Uri.parse('http://localhost$path'),
        body: data == null ? null : jsonEncode(data), headers: {'cookie': ?cookie}));
    for (final path in ['/api/backups', '/api/backup-archive']) {
      expect((await call('GET', path)).statusCode, 401);
    }
    final setup = await call('POST', '/api/auth/setup', {'login_name': 'owner', 'password': 'password1'});
    cookie = setup.headers['set-cookie']!.split(';').first;

    final res = await call('POST', '/api/backups');
    expect(res.statusCode, 201);
    final name = jsonDecode(await res.readAsString())['backups'][0]['name'] as String;
    final file = await call('GET', '/api/backups/$name/file');
    expect(file.headers['content-disposition'], contains(name));
    expect(ascii.decode((await file.read().expand((b) => b).toList()).take(15).toList()), 'SQLite format 3');
    expect((await call('GET', '/api/backups/..%2Floreshelf.db/file')).statusCode, 404);
    expect((await call('GET', '/api/backups/loreshelf.db/file')).statusCode, 404);

    final image = Uint8List.fromList(List.generate(700, (i) => i % 256));
    File(p.join(tmp.path, 'assets', 'u1', 'ab', 'ab12.png'))
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(image);
    final tar = await call('GET', '/api/backup-archive');
    final bytes = Uint8List.fromList(await tar.read().expand((b) => b).toList());
    expect('${bytes.length}', tar.headers['content-length']);
    // 진짜 tar 프로그램으로 풀어 본다
    File(p.join(tmp.path, 'all.tar')).writeAsBytesSync(bytes);
    final out = Directory(p.join(tmp.path, 'out'))..createSync();
    final r = Process.runSync('tar', ['-xf', '../all.tar'], workingDirectory: out.path);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(File(p.join(out.path, 'assets', 'u1', 'ab', 'ab12.png')).readAsBytesSync(), image);
    final restored = Db.open(p.join(out.path, 'loreshelf.db'));
    addTearDown(restored.close);
    expect(restored.scalar('SELECT login_name FROM users'), 'owner');
    expect(Directory(app.config.backupDir).listSync().length, 1, reason: '임시 복사본이 안 남음');
  });
}
