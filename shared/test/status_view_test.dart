import 'package:loreshelf_shared/loreshelf_shared.dart';
import 'package:test/test.dart';

const _items = [
  StatusItem('장소', instruction: '{{char}}가 있는 곳', sampleValue: '편의점'),
  StatusItem('하는 일', instruction: '{{장소}}에서 하는 일'),
  StatusItem('체력', instruction: '0~100', valueKind: 'number'),
];
List<String> _errors(String html, {List<StatusItem> items = const [], String name = '상태'}) =>
    [for (final i in checkStatusView(name: name, html: html, items: items)) if (i.isError) i.message];

void main() {
  test('기본 디자인은 모든 모양·시작 묶음에서 오류가 없다', () {
    for (final s in statusStarters.values) {
      for (final l in statusLayouts.keys) {
        for (final t in ['dark', 'light']) {
          final html = buildStatusDesign(s.items, title: s.name, layout: l, theme: t);
          expect(_errors(html, items: s.items, name: s.name), isEmpty, reason: '${s.label} $l');
          expect(html.contains('gradient'), isFalse);
          final messages = checkStatusView(name: s.name, html: html, items: s.items).map((i) => i.message);
          expect(messages.where((m) => m.contains('안 나와요') || m.contains('짝이')), isEmpty);
        }
      }
    }
  });

  test('게이지는 0~100 숫자만', () {
    final html = buildStatusDesign(statusStarters['adventure']!.items, layout: 'gauge');
    expect(['체력', '기력', '소지금', '장소'].map((n) => html.contains('width:{{$n}}%')), [true, true, false, false]);
  });

  test('나쁜 HTML 모음', () {
    for (final bad in [
      '<script>alert(1)</script>', '<style>a{}</style>', '<iframe src="https://a.b"></iframe>', '<svg/onload=alert(1)>',
      '<div onclick="x()">a</div>', "<img src=x OnError='x()'>", '<img src="java script:x">', '<div style="background:url(http://a.b/c.png)">a</div>',
      '<div title=">" onclick="x()">a</div>', '<a href="https://a.b">a</a>', '<b>{{없는 항목}}</b>', '<b>{{Char}}</b>',
    ]) {
      expect(_errors(bad), isNotEmpty, reason: bad);
    }
    expect(_errors('<div style="color:red">{{char}} {{user}} {{var_장소}}</div>', items: _items), isEmpty);
  });

  test('항목 검사: 길이·겹침·예약 이름·합계', () {
    expect(_errors('', name: '가' * 11), hasLength(1));
    expect(_errors('', items: [StatusItem('가' * 16)]), hasLength(1));
    expect(_errors('', items: const [StatusItem('하는 일'), StatusItem('하는_일')]), hasLength(1));
    expect(_errors('', items: const [StatusItem('user'), StatusItem('{a}'), StatusItem('')]), hasLength(3));
    expect(_errors('', items: [StatusItem('a', instruction: '가' * 1000)]), hasLength(1));
  });

  test('미리보기: 값은 글자로만, 빈 값은 —', () {
    expect(
      renderStatusHtml('<b>{{장소}}</b>{{체력}}{{char}}{{모름}}', items: _items, charName: '<세린>', userName: '시로', values: {'장소': '<i>{{user}} 집</i>'}),
      '<b>&lt;i&gt;시로 집&lt;&#47;i&gt;</b>—&lt;세린&gt;{{모름}}',
    );
  });

  test('로판 트래커: {{var_x}} → {{x}}', () {
    final r = exportRofanTracker(name: '상태', html: '{{var_장소}}', items: _items);
    expect(r['html'], '{{장소}}');
    expect((r['items'] as List).first, {'name': '장소', 'instruction': '{{char}}가 있는 곳'});
  });

  test('로플 변환: 변수 이름·규칙 묶기·스크립트', () {
    final r = exportRplayStatus(html: '<b>{{하는 일}}</b>{{장소}}{{user}}{{char}}', items: _items, charName: '세린');
    expect((r['variables'] as List).map((v) => v['name']), ['장소', '하는_일', '체력']);
    expect(r['rules'], ['{{var_장소}}: 세린가 있는 곳\n{{var_하는_일}}: {{var_장소}}에서 하는 일\n{{var_체력}}: 0~100']);
    expect(r['html'], contains('<b>[[ls:0]]</b>[[ls:1]]{{user}}세린'));
    expect(r['html'], contains('const lsNames = ["하는_일","장소"]'));
    expect(r['warnings'], hasLength(1));
    final long = exportRplayStatus(html: '', items: [for (var i = 0; i < 9; i++) StatusItem('a$i', instruction: '가' * 400)], charName: '세린');
    expect(long['rules'], hasLength(9));
    expect((long['warnings'] as List).first, contains('9개'));
  });

  test('숫자 읽기', () {
    expect(['72', '체력 72/100', '1,320골드', '-3.5', '♥♥♥♡♡', '♡♡♡', '졸림', ''].map(statusNumber), [72, 72, 1320, -3.5, 3, 0, null, null]);
  });

  test('복사한 상태창 글 읽기', () {
    const names = ['날짜', '장소', '호감도', '기분', '하는 일'];
    expect(parseStatusText('📍 장소: 하늘점 | 날짜: 10-16 · 03:12\n**호감도** : ♥♥♡\n[기분] 😪 졸림\n하는 일\n라면 끓이기\n그날 장소를 옮겼다', names),
        {'장소': '하늘점', '날짜': '10-16 · 03:12', '호감도': '♥♥♡', '기분': '😪 졸림', '하는 일': '라면 끓이기'});
    expect(parseStatusText('호감도 -3', names), {'호감도': '-3'});
    expect(parseStatusText('아무 말', names), isEmpty);
  });
}
