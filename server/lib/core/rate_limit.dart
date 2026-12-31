// 같은 곳에서 너무 많이 시도하는지 세기 (로그인 실패, 회원가입).
import 'package:shelf/shelf.dart';

class RateLimit {
  final int max;
  final Duration window;
  final _hits = <String, List<DateTime>>{};
  RateLimit(this.max, this.window);

  bool blocked(String key) {
    final since = DateTime.now().subtract(window);
    _hits.removeWhere((_, times) => times.last.isBefore(since));
    return (_hits[key] ?? const []).where((t) => t.isAfter(since)).length >= max;
  }

  void hit(String key) => (_hits[key] ??= []).add(DateTime.now());
}

/// 접속한 사람의 IP. NAS의 https 주소로 오면 모두 NAS 프록시 IP로 보이므로 프록시가 붙여 준 마지막 값을 쓴다
/// (앞쪽 값은 접속한 사람이 마음대로 적을 수 있다).
String clientIp(Request req) {
  final forwarded = req.headers['x-forwarded-for']?.split(',').last.trim();
  if (forwarded != null && forwarded.isNotEmpty) return forwarded;
  return (req.context['shelf.io.connection_info'] as dynamic)?.remoteAddress?.address?.toString() ?? '?';
}

/// https로 접속했는지 (프록시가 알려 줌). 그러면 쿠키도 https에서만 보내게 한다.
bool isHttps(Request req) => req.headers['x-forwarded-proto']?.split(',').first.trim() == 'https' || req.requestedUri.scheme == 'https';
