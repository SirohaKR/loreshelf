// 백업 API (서버 주인만: 모든 사람의 글이 들어 있다) — 목록, 지금 백업, 백업 파일 하나 내려받기, 전체(글 + 이미지) 내려받기.
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../../core/backups.dart';
import '../../core/context.dart';
import '../../core/http.dart';
import '../../core/tar.dart';
import '../auth/auth_repository.dart';

class BackupRoutes {
  final BackupService backups;
  final AuthRepository users;
  final String assetsDir;

  BackupRoutes(AppContext app)
      : backups = app.backups,
        users = AuthRepository(app.db),
        assetsDir = app.config.assetsDir;

  void register(Router r) {
    r.get('/api/backups', (Request req) {
      _ownerOnly(req);
      return json(_list());
    });
    r.post('/api/backups', (Request req) {
      _ownerOnly(req);
      backups.create('manual');
      return json(_list(), status: 201);
    });
    r.get('/api/backups/<name>/file', _file);
    r.get('/api/backup-archive', _archive);
  }

  void _ownerOnly(Request req) {
    if (!users.isOwner(req.ctx.user)) throw ApiError('서버 주인만 할 수 있어요', 403);
  }

  Map<String, Object?> _list() => {
        'backups': [
          for (final b in backups.list())
            {'name': b.name, 'kind': b.kind, 'created_at': b.createdAt.toIso8601String(), 'byte_size': b.byteSize},
        ],
        'keep': backupKeep,
        'last_error': backups.lastError,
      };

  Map<String, String> _download(String name, String type, int size) => {
        'content-type': type,
        'content-length': '$size',
        'content-disposition': 'attachment; filename="$name"',
        'cache-control': 'no-store',
      };

  Response _file(Request req, String name) {
    _ownerOnly(req);
    final f = backups.file(name) ?? (throw ApiError('백업 파일을 찾을 수 없어요', 404));
    return Response.ok(f.openRead(), headers: _download(name, 'application/octet-stream', f.lengthSync()));
  }

  /// 지금 DB + 올린 이미지 전부. 풀면 data/ 폴더에 그대로 넣을 수 있는 모양이다.
  Response _archive(Request req) {
    _ownerOnly(req);
    final now = DateTime.now();
    final assets = Directory(assetsDir);
    final entries = [
      TarEntry.bytes('loreshelf.db', backups.snapshot()),
      if (assets.existsSync())
        for (final f in assets.listSync(recursive: true).whereType<File>())
          TarEntry.file('assets/${p.split(p.relative(f.path, from: assetsDir)).join('/')}', f),
    ];
    final day = now.toUtc().toIso8601String().substring(0, 10);
    return Response.ok(tarStream(entries, now), headers: _download('loreshelf-$day.tar', 'application/x-tar', tarLength(entries)));
  }
}
