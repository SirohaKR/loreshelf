// DB 백업 — 하루 한 번(daily), DB 구조를 바꾸기 직전(migration), 직접 누를 때(manual) 파일 하나로 복사해 둔다.
// 파일 이름: loreshelf-20261231T093000Z-daily.db (시각은 UTC). 종류마다 최근 몇 개만 남긴다.
// 이미지는 파일 내용이 바뀌지 않고 서버가 지우지도 않아서 매일 복사하지 않는다. "전체 내려받기"에는 들어간다.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'db.dart';

/// 종류 → 남길 개수
const backupKeep = {'daily': 14, 'migration': 5, 'manual': 5};

final _fileName = RegExp(r'^loreshelf-(\d{8}T\d{6}Z)-(daily|migration|manual)\.db$');

class BackupFile {
  final String name;
  final String kind;
  final DateTime createdAt;
  final int byteSize;
  BackupFile(this.name, this.kind, this.createdAt, this.byteSize);
}

class BackupService {
  final Db db;
  final String dir;
  final DateTime Function() _now;

  /// 마지막 자동 백업이 실패했으면 그 이유 (설정 화면에 보여 준다).
  String? lastError;

  BackupService(this.db, this.dir, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  /// 새 백업 만들고 오래된 것 정리.
  BackupFile create(String kind) {
    if (!backupKeep.containsKey(kind)) throw ArgumentError.value(kind, 'kind');
    Directory(dir).createSync(recursive: true);
    final iso = _now().toUtc().toIso8601String().substring(0, 19).replaceAll(RegExp('[-:]'), '');
    final name = 'loreshelf-${iso}Z-$kind.db';
    // 다 쓴 다음에 이름을 바꿔서, 만들다 끊긴 파일이 백업처럼 보이지 않게 한다
    final tmp = File(p.join(dir, '$name.tmp'));
    try {
      if (tmp.existsSync()) tmp.deleteSync();
      db.copyTo(tmp.path);
      tmp.renameSync(p.join(dir, name));
    } catch (_) {
      if (tmp.existsSync()) tmp.deleteSync();
      rethrow;
    }
    final made = list().firstWhere((b) => b.name == name);
    for (final old in list().where((b) => b.kind == kind).skip(backupKeep[kind]!)) {
      File(p.join(dir, old.name)).deleteSync();
    }
    return made;
  }

  /// 지금 DB를 메모리로 복사 (전체 내려받기용). 도커 이미지엔 /tmp 가 없어서 백업 폴더를 잠깐 쓴다.
  Uint8List snapshot() {
    Directory(dir).createSync(recursive: true);
    final tmp = Directory(dir).createTempSync('copy-');
    try {
      final path = p.join(tmp.path, 'copy.db');
      db.copyTo(path);
      return File(path).readAsBytesSync();
    } finally {
      tmp.deleteSync(recursive: true);
    }
  }

  /// 백업 목록 (최근 것부터). 이름 형식이 다른 파일은 건드리지도 보여 주지도 않는다.
  List<BackupFile> list() {
    final d = Directory(dir);
    if (!d.existsSync()) return [];
    final out = <BackupFile>[];
    for (final f in d.listSync().whereType<File>()) {
      final name = p.basename(f.path), m = _fileName.firstMatch(name);
      if (m != null) out.add(BackupFile(name, m.group(2)!, DateTime.parse(m.group(1)!), f.lengthSync()));
    }
    return out..sort((a, b) => b.name.compareTo(a.name));
  }

  /// 목록에 있는 백업 파일 (없으면 null — 다른 경로는 열 수 없다).
  File? file(String name) => _fileName.hasMatch(name) && File(p.join(dir, name)).existsSync() ? File(p.join(dir, name)) : null;

  /// 마지막 자동 백업이 24시간 넘었으면 새로 만든다. 실패해도 서버는 계속 돈다.
  void runDailyIfDue() {
    try {
      final last = list().where((b) => b.kind == 'daily').firstOrNull;
      if (last != null && _now().difference(last.createdAt) < const Duration(hours: 24)) return;
      print('[backup] ${create('daily').name}');
      lastError = null;
    } catch (e) {
      lastError = '$e';
      print('[backup] 자동 백업 실패: $e');
    }
  }

  /// 켜질 때 한 번, 그 뒤로 한 시간마다 확인 (서버가 꺼져 있던 날도 켜지면 바로 만든다).
  Timer startSchedule() {
    runDailyIfDue();
    return Timer.periodic(const Duration(hours: 1), (_) => runDailyIfDue());
  }
}
