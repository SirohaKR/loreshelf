// 로그인 API — 내 정보, 회원가입, 로그인, 로그아웃, 비밀번호·이름 바꾸기.
// 첫 계정(setup)은 서버 주인이 되고, 그 뒤로는 주인이 "회원가입 받기"를 켜 둔 동안 누구나 가입할 수 있다.
import 'dart:isolate';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../../core/context.dart';
import '../../core/http.dart';
import '../../core/passwords.dart';
import '../../core/rate_limit.dart';
import '../settings/settings_repository.dart';
import 'auth_middleware.dart';
import 'auth_repository.dart';

class AuthRoutes {
  final AuthRepository users;
  final SettingsRepository settings;
  final _loginFails = RateLimit(10, const Duration(minutes: 10));
  final _signups = RateLimit(5, const Duration(hours: 1));

  AuthRoutes(AppContext app)
      : users = AuthRepository(app.db),
        settings = SettingsRepository(app.db);

  void register(Router r) {
    r.get('/api/auth/me', _me);
    r.post('/api/auth/setup', (Request req) => _signup(req, first: true));
    r.post('/api/auth/signup', (Request req) => _signup(req, first: false));
    r.post('/api/auth/login', _login);
    r.post('/api/auth/logout', _logout);
    r.put('/api/account/password', _password);
    r.put('/api/account/profile', _profile);
    r.put('/api/account/signup-open', _setSignupOpen);
  }

  // 비밀번호 계산은 0.5초쯤 걸려서 다른 요청이 멈추지 않게 따로 돌린다
  Future<String> _hash(String pw) => Isolate.run(() => hashPassword(pw));
  Future<bool> _check(String stored, String pw) => Isolate.run(() => checkPassword(stored, pw));

  String _cookie(Request req, String name, String value, int maxAge) =>
      '$name=$value; Path=/; HttpOnly; SameSite=Lax; Max-Age=$maxAge${isHttps(req) ? '; Secure' : ''}';

  String _sessionCookieFor(Request req, int userId) => _cookie(req, sessionCookie, users.createSession(userId), sessionDays * 86400);

  Response _withSession(Request req, int userId) =>
      json({'user': users.me(userId)}).change(headers: {'set-cookie': _sessionCookieFor(req, userId)});

  bool get _signupOpen {
    final owner = users.ownerId();
    return owner == null || settings.one(owner, 'signup_open') != '0';
  }

  Response _me(Request req) {
    final uid = req.ctx.uid;
    return json({
      'user': uid == null ? null : users.me(uid),
      'needs_setup': uid == null && users.countUsers() == 0,
      'is_signup_open': _signupOpen,
    });
  }

  void _checkNewPassword(String pw) {
    if (pw.length < 8) throw ApiError('비밀번호는 8자 이상으로 해 주세요');
    if (pw.length > 200) throw ApiError('비밀번호는 200자까지예요');
  }

  /// 가입할 수 있는 상태인지 .
  void _checkSignupAllowed(Request req) {
    if (!_signupOpen) throw ApiError('지금은 새로 가입할 수 없어요', 403);
    if (_signups.blocked(clientIp(req))) throw ApiError('가입이 너무 많아요. 한 시간 뒤에 다시 해 주세요', 429);
  }

  Future<Response> _signup(Request req, {required bool first}) async {
    if (first && users.countUsers() > 0) throw ApiError('이미 계정이 있어요. 로그인해 주세요', 403);
    _checkSignupAllowed(req);
    final b = await body(req);
    final login = requireStr(b['login_name'], '아이디', max: 30);
    if (!RegExp(r'^[a-zA-Z0-9_.-]{2,30}$').hasMatch(login)) throw ApiError('아이디는 영어·숫자·_.- 로 2~30자예요');
    final pw = (b['password'] ?? '').toString();
    _checkNewPassword(pw);
    final display = strOrNull(b['display_name']) == null ? login : requireStr(b['display_name'], '이름', max: 30);
    if (users.loginNameTaken(login)) throw ApiError('이미 있는 아이디예요. 다른 아이디로 해 주세요', 409);
    final hash = await _hash(pw);
    // 비밀번호를 계산하는 사이에 다른 사람이 먼저 만들었을 수 있어서 한 번 더 본다
    if (first && users.countUsers() > 0) throw ApiError('이미 계정이 있어요. 로그인해 주세요', 403);
    if (users.loginNameTaken(login)) throw ApiError('이미 있는 아이디예요. 다른 아이디로 해 주세요', 409);
    final id = users.createUser(login, hash, display);
    _signups.hit(clientIp(req));
    return _withSession(req, id);
  }

  Future<Response> _login(Request req) async {
    final ip = clientIp(req);
    if (_loginFails.blocked(ip)) throw ApiError('로그인 실패가 너무 많아요. 10분 뒤에 다시 해 주세요', 429);
    final b = await body(req);
    final u = users.findByLogin((b['login_name'] ?? '').toString().trim());
    if (u == null || !await _check(u['password_hash'] as String, (b['password'] ?? '').toString())) {
      _loginFails.hit(ip);
      throw ApiError('아이디나 비밀번호가 맞지 않아요', 401);
    }
    return _withSession(req, u['id'] as int);
  }

  /// 회원가입 받기 켜고 끄기 (서버 주인만).
  Future<Response> _setSignupOpen(Request req) async {
    final uid = req.ctx.user;
    if (!users.isOwner(uid)) throw ApiError('서버 주인만 할 수 있어요', 403);
    final open = toFlag((await body(req))['is_signup_open']);
    settings.put(uid, 'signup_open', '$open');
    return json({'is_signup_open': open == 1});
  }

  Response _logout(Request req) {
    final token = cookieValue(req, sessionCookie);
    if (token != null) users.deleteSession(token);
    return ok().change(headers: {'set-cookie': _cookie(req, sessionCookie, '', 0)});
  }

  Future<Response> _password(Request req) async {
    final uid = req.ctx.user, b = await body(req);
    final u = users.findUser(uid)!;
    if (!await _check(u['password_hash'] as String, (b['old'] ?? '').toString())) throw ApiError('지금 비밀번호가 맞지 않아요');
    final nw = (b['new'] ?? '').toString();
    _checkNewPassword(nw);
    users.setPassword(uid, await _hash(nw));
    users.deleteOtherSessions(uid, cookieValue(req, sessionCookie) ?? ''); // 다른 기기는 로그아웃
    return ok();
  }

  Future<Response> _profile(Request req) async {
    final uid = req.ctx.user, b = await body(req);
    users.setDisplayName(uid, requireStr(b['display_name'], '이름', max: 30));
    return json({'user': users.me(uid)});
  }
}
