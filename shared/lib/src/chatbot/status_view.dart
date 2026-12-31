// 상태창 — 항목 검사, HTML 검사, 기본 디자인 만들기, 미리보기, 로판 트래커·로플챗 상태창 변환.
// 원본은 로판 트래커 모양 하나(항목 + {{항목}} 이 든 HTML, 인라인 style, 스크립트 없음)이고 로플챗 것은 여기서 만들어 낸다.
// 기획: docs/planning/챗봇-설정-기획서.md 1-3 · 4-2 · 5-3
import 'dart:convert';

import 'notation.dart';
import 'platform_limits.dart';

const statusValueKinds = ['text', 'number', 'boolean'];

class StatusItem {
  final String name, instruction, valueKind, sampleValue;
  const StatusItem(this.name, {this.instruction = '', this.valueKind = 'text', this.sampleValue = ''});

  /// 로플 변수 이름 (띄어쓰기를 못 써서 _ 로)
  String get variableName => name.trim().replaceAll(RegExp(r'\s+'), '_');

  Map<String, Object?> toJson() => {'name': name, 'instruction': instruction, 'value_kind': valueKind, 'sample_value': sampleValue};
}

// ───── 시작 묶음 · 디자인 모양 ─────

/// 새 상태창을 만들 때 고르는 시작 항목 묶음.
const statusStarters = <String, ({String label, String name, List<StatusItem> items})>{
  'romance': (label: '로맨스', name: '마음 상태창', items: [
    StatusItem('날짜', instruction: '이야기 속 날짜와 시각 (MM-DD · HH:MM)', sampleValue: '10-16 · 21:40'),
    StatusItem('장소', instruction: '지금 있는 장소 이름, 10자 이내', sampleValue: '골목 카페'),
    StatusItem('호감도', instruction: '{{char}}가 {{user}}에게 느끼는 호감 0~5를 하트로 (♥ 채움 ♡ 빈칸, 예: ♥♥♥♡♡). 한 번에 1칸까지만 바뀜', sampleValue: '♥♥♥♡♡'),
    StatusItem('기분', instruction: '{{char}}의 기분을 이모지 1개 + 두세 글자', sampleValue: '😌 편안함'),
    StatusItem('속마음', instruction: '{{char}}가 말하지 않은 속마음 한 문장, 30자 이내', sampleValue: '조금만 더 있다 가면 좋겠는데.'),
  ]),
  'adventure': (label: '모험·게임', name: '모험 상태창', items: [
    StatusItem('체력', instruction: '{{user}}의 체력 0~100 숫자만. 다치면 줄고 쉬면 늘어남', valueKind: 'number', sampleValue: '72'),
    StatusItem('기력', instruction: '{{user}}의 기력 0~100 숫자만. 기술을 쓰면 줄어듦', valueKind: 'number', sampleValue: '45'),
    StatusItem('소지금', instruction: '{{user}}가 가진 돈, 숫자만', valueKind: 'number', sampleValue: '320'),
    StatusItem('장소', instruction: '지금 있는 장소 이름, 10자 이내', sampleValue: '안개 숲 입구'),
    StatusItem('목표', instruction: '지금 해야 할 일 한 줄, 25자 이내', sampleValue: '사라진 등대지기 찾기'),
  ]),
  'daily': (label: '일상', name: '하루 상태창', items: [
    StatusItem('날짜', instruction: '이야기 속 날짜와 시각 (MM-DD · HH:MM)', sampleValue: '03-04 · 08:20'),
    StatusItem('장소', instruction: '지금 있는 장소 이름, 10자 이내', sampleValue: '교실'),
    StatusItem('옷차림', instruction: '{{char}}의 지금 옷차림, 20자 이내', sampleValue: '교복에 회색 가디건'),
    StatusItem('하는 일', instruction: '{{char}}가 지금 하고 있는 일, 20자 이내', sampleValue: '창밖 보며 딴생각'),
  ]),
  'blank': (label: '빈 상태창', name: '새 상태창', items: []),
};

const statusLayouts = {'list': '목록', 'tiles': '타일', 'gauge': '게이지', 'line': '한 줄'};

String _esc(String s) => const HtmlEscape().convert(s);

/// 항목으로 기본 디자인 HTML을 만든다 (인라인 style만, 그라데이션 없음).
/// gauge는 지시사항에 100이 적힌 숫자 항목(0~100)만 막대로 그린다. 소지금처럼 끝이 없는 숫자는 글자로.
String buildStatusDesign(List<StatusItem> items, {String title = '', String layout = 'list', String theme = 'dark', String accent = '#DBA3D2'}) {
  final dark = theme == 'dark';
  final bg = dark ? '#1f1b1e' : '#ffffff', text = dark ? '#eee8ec' : '#261f25', muted = dark ? '#a3979f' : '#756a73';
  final soft = dark ? '#2c262a' : '#f3eef2', line = dark ? '#3a3338' : '#e7dfe5';
  final named = [for (final i in items) if (i.name.trim().isNotEmpty) i];
  String label(StatusItem i) => _esc(i.name.trim());
  String value(StatusItem i) => '{{${i.name.trim()}}}';
  String row(StatusItem i) => '  <div style="display:flex;justify-content:space-between;gap:12px">\n'
      '    <span style="color:$muted;white-space:nowrap">${label(i)}</span><span style="text-align:right">${value(i)}</span>\n  </div>';

  final head = title.trim().isEmpty ? '' : '  <div style="font-weight:700;color:$accent">${_esc(title.trim())}</div>\n';
  final String inner;
  switch (layout) {
    case 'tiles':
      inner = '  <div style="display:flex;flex-wrap:wrap;gap:8px">\n${named.map((i) => '    <div style="flex:1 1 120px;background:$soft;border-radius:9px;padding:8px 10px">\n'
          '      <div style="color:$muted;font-size:11px">${label(i)}</div>\n      <div>${value(i)}</div>\n    </div>').join('\n')}\n  </div>';
    case 'gauge':
      inner = named.map((i) => i.valueKind != 'number' || !RegExp(r'(?<!\d)100(?!\d)').hasMatch(i.instruction)
          ? row(i)
          : '${row(i)}\n  <div style="height:6px;border-radius:3px;background:$soft;overflow:hidden">\n'
              '    <div style="height:6px;max-width:100%;border-radius:3px;background:$accent;width:${value(i)}%"></div>\n  </div>').join('\n');
    case 'line':
      inner = '  <div style="display:flex;flex-wrap:wrap;gap:4px 14px">\n${named.map((i) => '    <span><span style="color:$muted">${label(i)}</span> ${value(i)}</span>').join('\n')}\n  </div>';
    default:
      inner = named.map(row).join('\n');
  }
  return '<div style="display:flex;flex-direction:column;gap:9px;padding:14px 16px;border:1px solid $line;border-radius:12px;'
      'background:$bg;color:$text;font-size:13px;line-height:1.5">\n$head$inner\n</div>';
}

// ───── 검사 ─────

class StatusIssue {
  final bool isError; // 오류 = 플랫폼에서 깨짐, 아니면 알림
  final String message;
  const StatusIssue(this.isError, this.message);
  Map<String, Object?> toJson() => {'is_error': isError, 'message': message};
}

const _allowedTags = {
  'div', 'span', 'p', 'b', 'i', 'strong', 'em', 'small', 'br', 'hr', 'ul', 'ol', 'li', 'table', 'thead', 'tbody', 'tr', 'td', 'th',
  'img', 'progress', 'meter', 'section', 'header', 'footer',
};
const _voidTags = {'br', 'hr', 'img'};
final _tagPattern = RegExp(r'''<(/?)([a-zA-Z][\w:-]*)((?:"[^"]*"|'[^']*'|[^'">])*)>''');
final _attributePattern = RegExp(r'''([^\s"'=<>/]+)(?:\s*=\s*("[^"]*"|'[^']*'|[^\s"'>]+))?''');
final _placeholder = RegExp(r'\{\{([^{}]+)\}\}');

List<StatusIssue> checkStatusView({required String name, required String html, required List<StatusItem> items}) {
  final out = <StatusIssue>[];
  void error(String m) => out.add(StatusIssue(true, m));
  void warn(String m) => out.add(StatusIssue(false, m));

  // 이름·항목
  final nameCheck = checkLimit('rofan.tracker.name', name.trim());
  if (nameCheck.level == LimitLevel.over) error('상태창 이름이 로판 한도를 넘었어요 (${nameCheck.display})');
  final seen = <String>{};
  if (items.any((i) => i.name.trim().isEmpty)) error('이름이 빈 항목이 있어요');
  for (final i in items) {
    final n = i.name.trim();
    if (n.isEmpty) continue;
    if (n.contains(RegExp(r'[{}]'))) error("항목 '$n': 이름에 { } 는 쓸 수 없어요");
    if (const {'char', 'user'}.contains(n.toLowerCase())) error("항목 '$n': 캐릭터·이용자 표기와 겹쳐요. 다른 이름을 써 주세요");
    if (!seen.add(i.variableName)) error("항목 '$n': 같은 이름이 두 번 있어요");
    final c = checkLimit('rofan.tracker.item_name', n);
    if (c.level == LimitLevel.over) error("항목 '$n': 이름이 로판 한도를 넘었어요 (${c.display})");
    if (i.instruction.trim().isEmpty) warn("항목 '$n': 지시사항이 비어 있으면 AI가 무엇을 적을지 몰라요");
  }
  final total = statusItemsTotal(items);
  if (total.level == LimitLevel.over) error('항목 전체가 로판 한도를 넘었어요 (${total.display})');

  // HTML
  if (html.trim().isEmpty) {
    warn('디자인이 비어 있어요. 모양을 골라 만들어 주세요');
    return out;
  }
  final found = <String>{}; // 같은 말은 한 번만
  void once(bool isError, String m) {
    if (found.add(m)) out.add(StatusIssue(isError, m));
  }

  final stack = <String>[];
  var balanced = true;
  for (final m in _tagPattern.allMatches(html)) {
    final closing = m.group(1) == '/', tag = m.group(2)!.toLowerCase(), attributes = m.group(3)!;
    if (!_allowedTags.contains(tag)) once(true, '<$tag> 태그는 쓸 수 없어요');
    if (!_voidTags.contains(tag)) {
      if (!closing) {
        stack.add(tag);
      } else if (stack.isNotEmpty && stack.last == tag) {
        stack.removeLast();
      } else {
        balanced = false;
      }
    }
    for (final a in _attributePattern.allMatches(attributes)) {
      final key = a.group(1)!.toLowerCase(), value = (a.group(2) ?? '').toLowerCase().replaceAll(RegExp(r'\s'), '');
      if (key.startsWith('on') || key == 'srcdoc' || key == 'formaction') once(true, '$key 속성은 쓸 수 없어요');
      if (value.contains('javascript:')) once(true, 'javascript: 주소는 쓸 수 없어요');
      if (value.contains('http:')) once(true, 'http: 주소는 막혀요. https: 를 써 주세요');
      if (_placeholder.allMatches(a.group(2) ?? '').isNotEmpty) once(false, '태그 속성 안에 {{항목}}을 썼어요. 로판에서도 바뀌는지 한 번 확인해 주세요');
    }
  }
  if (!balanced || stack.isNotEmpty) once(false, '열고 닫는 태그의 짝이 안 맞는 곳이 있어요');

  final names = {for (final i in items) i.name.trim()};
  final design = _trackerNotation(html);
  for (final n in findNotations(html)) {
    if (n.kind == NotationKind.invalid) once(true, '${n.text} → ${n.suggestion} 로 고쳐 주세요');
  }
  final invalid = {for (final n in findNotations(html)) if (n.kind == NotationKind.invalid) n.text};
  final used = <String>{};
  for (final m in _placeholder.allMatches(design)) {
    final n = m.group(1)!;
    used.add(n);
    if (n != 'char' && n != 'user' && !names.contains(n) && !invalid.contains(m.group(0))) once(true, '${m.group(0)} 는 항목에 없는 이름이에요');
  }
  for (final n in names) {
    if (n.isNotEmpty && !used.contains(n)) warn("항목 '$n'이(가) 디자인에 안 나와요");
  }
  return out;
}

/// 항목 이름 + 지시사항 글자 수 합계 (로판 1,000자)
LimitCheck statusItemsTotal(List<StatusItem> items) =>
    checkLimit('rofan.tracker.items_total', items.map((i) => i.name.trim() + i.instruction.trim()).join());

/// {{var_호감도}} 로 적었어도 상태창 안에선 {{호감도}}
String _trackerNotation(String text) => convertNotation(text, ChatbotPlatform.rofan, charName: '', inTracker: true);

// ───── 미리보기 ─────

/// 값을 채운 HTML. 값은 글자로만 들어간다(태그로 안 바뀜). 값이 없는 항목은 —
String renderStatusHtml(String html, {required List<StatusItem> items, required String charName, required String userName, Map<String, String> values = const {}}) {
  final names = {for (final i in items) i.name.trim()};
  String notation(String s) => s.replaceAll('{{char}}', charName).replaceAll('{{user}}', userName);
  return _trackerNotation(html).replaceAllMapped(_placeholder, (m) {
    final n = m.group(1)!;
    if (n == 'char') return _esc(charName);
    if (n == 'user') return _esc(userName);
    if (!names.contains(n)) return m.group(0)!;
    final v = values[n] ?? '';
    return _esc(v.isEmpty ? '—' : notation(v));
  });
}

// ───── 내보내기 ─────

/// 로판 트래커에 붙일 것: 항목(이름·지시사항)과 디자인 HTML.
Map<String, Object?> exportRofanTracker({required String name, required String html, required List<StatusItem> items}) => {
      'name': name.trim(),
      'items': [for (final i in items) if (i.name.trim().isNotEmpty) {'name': i.name.trim(), 'instruction': _trackerNotation(i.instruction.trim())}],
      'html': _trackerNotation(html),
    };

/// 로플챗에 붙일 것: 변수, 업데이트 규칙(400토큰씩 묶음), 고급 모드 HTML.
/// 디자인은 template에 담고 onUpdateData가 값을 넣는다. 로플이 {{…}}를 먼저 건드리지 않게 자리는 [[ls:번호]]로 바꾼다.
Map<String, Object?> exportRplayStatus({required String html, required List<StatusItem> items, required String charName}) {
  final named = [for (final i in items) if (i.name.trim().isNotEmpty) i];
  final byName = {for (final i in named) i.name.trim(): i};

  // 규칙: 한 노드 400토큰을 넘지 않게 차례로 담는다
  final rules = <String>[];
  for (final i in named) {
    final body = convertNotation(i.instruction.trim(), ChatbotPlatform.rplay, charName: charName).replaceAllMapped(_placeholder, (m) {
      final other = byName[m.group(1)!];
      return other == null ? m.group(0)! : '{{var_${other.variableName}}}';
    });
    final line = '{{var_${i.variableName}}}: ${body.isEmpty ? '상황에 맞게 갱신' : body}';
    final joined = rules.isEmpty ? line : '${rules.last}\n$line';
    if (rules.isNotEmpty && checkLimit('rplay.update_rule.body', joined).level != LimitLevel.over) {
      rules.last = joined;
    } else {
      rules.add(line);
    }
  }

  final used = <String>[];
  final template = _trackerNotation(html).replaceAllMapped(_placeholder, (m) {
    final n = m.group(1)!;
    if (n == 'char') return _esc(charName);
    final item = byName[n];
    if (item == null) return m.group(0)!; // {{user}}는 로플이 바꿔 준다
    var at = used.indexOf(item.variableName);
    if (at < 0) {
      used.add(item.variableName);
      at = used.length - 1;
    }
    return '[[ls:$at]]';
  });
  // </script> 로 끊기지 않게 < 를 바꿔 적는다
  final names = jsonEncode(used).replaceAll('<', r'\u003c');
  final page = '<div id="ls-status"></div>\n<template id="ls-design">\n$template\n</template>\n<script>\n'
      'const lsNames = $names;\n'
      'function lsEscape(value) {\n'
      "  return String(value).replace(/[&<>\"']/g, (c) => '&#' + c.charCodeAt(0) + ';');\n"
      '}\n'
      'function onUpdateData(statusData) {\n'
      "  const design = document.getElementById('ls-design').innerHTML;\n"
      "  document.getElementById('ls-status').innerHTML = design.replace(/\\[\\[ls:(\\d+)\\]\\]/g, (_, i) => {\n"
      '    const value = statusData.getValue(lsNames[i]);\n'
      "    return value === undefined || value === null || value === '' ? '—' : lsEscape(value);\n"
      '  });\n'
      '}\n</script>';
  return {
    'variables': [
      for (final i in named)
        {'name': i.variableName, 'value_kind': i.valueKind, 'item_name': i.name.trim()},
    ],
    'rules': rules,
    'html': page,
    'warnings': [
      if (rules.length > platformCountLimits['rplay.update_rule']!.max) '업데이트 규칙이 ${rules.length}개예요. 로플은 스토리당 ${platformCountLimits['rplay.update_rule']!.max}개까지예요',
      if (named.length > platformCountLimits['rplay.variable']!.max) '변수가 ${named.length}개예요. 로플은 ${platformCountLimits['rplay.variable']!.max}개까지예요',
      for (final r in rules)
        if (checkLimit('rplay.update_rule.body', r).level == LimitLevel.over) "'${r.split(':').first}' 규칙이 400토큰을 넘어요. 지시사항을 줄여 주세요",
      for (final i in named)
        if (i.variableName != i.name.trim()) "변수 이름엔 띄어쓰기를 못 써서 '${i.name.trim()}' → '${i.variableName}'(으)로 바꿨어요",
    ],
  };
}

// ───── 트래킹 ─────

/// 그래프로 그릴 숫자. 숫자가 있으면 첫 숫자("체력 72/100" → 72), 없으면 채운 하트·별·칸의 수("♥♥♥♡♡" → 3).
num? statusNumber(String value) {
  final m = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(value.replaceAll(RegExp(r'(?<=\d),(?=\d{3})'), ''));
  if (m != null) return num.parse(m.group(0)!);
  final filled = RegExp('[♥❤★●■]').allMatches(value).length;
  if (filled > 0) return filled;
  return RegExp('[♡☆○□]').hasMatch(value) ? 0 : null;
}

/// 대화에서 복사한 상태창 글에서 항목 값을 찾는다. "호감도: ♥♥♡" 한 줄, 또는 이름 다음 줄이 값인 모양.
Map<String, String> parseStatusText(String text, List<String> names) {
  final sorted = [for (final n in names) if (n.trim().isNotEmpty) n.trim()]..sort((a, b) => b.length - a.length);
  final lines = [for (final l in const LineSplitter().convert(text)) if (l.trim().isNotEmpty) l.trim()];
  if (sorted.isEmpty) return {};
  final any = sorted.map(RegExp.escape).join('|');
  // 이름 앞의 기호·이모지·괄호는 넘기고, 이름 뒤에는 구분 글자나 띄어쓰기가 와야 한다
  final start = RegExp('(?:^|[|/·,\\[(]|\\s{2,})[^\\p{L}\\p{N}\\n|]*($any)(?=\\s|[:：=\\-\\])*]|\$)', unicode: true);
  final out = <String, String>{};
  for (var l = 0; l < lines.length; l++) {
    final hits = start.allMatches(lines[l]).toList();
    for (var h = 0; h < hits.length; h++) {
      final end = h + 1 < hits.length ? hits[h + 1].start : lines[l].length;
      var v = lines[l].substring(hits[h].end, end);
      v = v.replaceFirst(RegExp(r'^[\s:：=\])*]+'), '').replaceFirst(RegExp(r'^-\s+'), '').replaceFirst(RegExp(r'[\s|*]+$'), '');
      if (v.isEmpty && hits.length == 1 && l + 1 < lines.length && !start.hasMatch(lines[l + 1])) v = lines[l + 1];
      if (v.isNotEmpty) out.putIfAbsent(hits[h].group(1)!, () => v);
    }
  }
  return out;
}
