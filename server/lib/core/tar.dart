// tar 묶음 만들기 — 파일 여러 개를 디스크에 따로 쓰지 않고 바로 내려보낸다 (압축은 안 함: 이미지는 이미 압축돼 있다).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class TarEntry {
  final String name; // 묶음 안의 경로 (영어, 100자까지)
  final int size;
  final Stream<List<int>> Function() open;
  TarEntry(this.name, this.size, this.open);

  factory TarEntry.bytes(String name, Uint8List bytes) => TarEntry(name, bytes.length, () => Stream.value(bytes));

  factory TarEntry.file(String name, File f) {
    final size = f.lengthSync();
    return TarEntry(name, size, () => f.openRead(0, size));
  }
}

int _padding(int size) => (512 - size % 512) % 512;

/// 묶음 전체 크기 (내려받기 진행률에 필요).
int tarLength(List<TarEntry> entries) => entries.fold(1024, (sum, e) => sum + 512 + e.size + _padding(e.size));

Uint8List _header(TarEntry e, DateTime at) {
  final h = Uint8List(512);
  void put(int offset, String s) => h.setAll(offset, ascii.encode(s));
  String octal(int v, int width) => v.toRadixString(8).padLeft(width, '0');
  if (e.name.length > 100) throw ArgumentError.value(e.name, 'name', '100자를 넘어요');
  put(0, e.name);
  put(100, '0000644');
  put(108, '0000000');
  put(116, '0000000');
  put(124, octal(e.size, 11));
  put(136, octal(at.millisecondsSinceEpoch ~/ 1000, 11));
  put(148, '        '); // 검사합을 셀 때는 빈칸으로
  put(156, '0');
  put(257, 'ustar');
  put(263, '00');
  put(148, '${octal(h.fold(0, (a, b) => a + b), 6)}\u0000 ');
  return h;
}

Stream<List<int>> tarStream(List<TarEntry> entries, DateTime at) async* {
  for (final e in entries) {
    yield _header(e, at);
    yield* e.open();
    yield Uint8List(_padding(e.size));
  }
  yield Uint8List(1024);
}
