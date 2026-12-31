// 설정 — 이름, 대화용 별명, 화면 테마·색, 비밀번호, 로그아웃. 서버 주인은 회원가입 받기·백업도.
import { api } from '../api.js';
import { DEFAULT_PALETTE, PALETTES } from '../palettes.js';
import { $, $$, ago, attempt, html, render as put } from '../ui.js';

const BACKUP_KIND = { daily: '자동', migration: '업데이트 전', manual: '직접' };
const fileSize = (n) => (n < 1024 * 1024 ? `${Math.ceil(n / 1024)}KB` : `${(n / 1024 / 1024).toFixed(1)}MB`);

function drawBackups(box, d) {
  const last = d.backups[0];
  put(
    box,
    html`<h3>백업 <small>${last ? `마지막 백업 ${ago(last.created_at)}` : '아직 없어요'}</small></h3>
    <p class="card-hint">글은 하루에 한 번 자동으로 백업되고 최근 ${d.keep.daily}개가 남아요. 서버 디스크가 고장 나는 경우도 있으니 가끔 전체를 내려받아 다른 곳에도 두세요.</p>
    ${d.last_error ? html`<p class="err">자동 백업에 실패했어요: ${d.last_error}</p>` : ''}
    <div style="display:flex;gap:8px;flex-wrap:wrap">
      <a class="btn pri" href="/api/backup-archive" download>전체 내려받기 (글 + 이미지)</a>
      <button class="btn" data-backup-now>지금 백업</button></div>
    ${last
      ? html`<details style="margin-top:12px"><summary class="sub" style="cursor:pointer">백업 목록 ${d.backups.length}개 (글만)</summary>${d.backups.map(
          (b) => html`<div class="list-row"><div class="grow"><b>${new Date(b.created_at).toLocaleString('ko-KR', { dateStyle: 'medium', timeStyle: 'short' })}</b><span class="sub">${BACKUP_KIND[b.kind]} · ${fileSize(b.byte_size)}</span></div>
            <a class="btn sm" href="/api/backups/${b.name}/file" download>내려받기</a></div>`,
        )}</details>`
      : ''}`,
  );
  $('[data-backup-now]', box).onclick = async (e) => {
    const btn = e.currentTarget;
    btn.disabled = true;
    try {
      drawBackups(box, await attempt(() => api.post('/api/backups'), '백업했어요'));
    } catch {
      btn.disabled = false;
    }
  };
}

export async function render(el, _params, _query, app) {
  const theme = app.settings.theme || 'system';
  const palette = app.settings.palette || DEFAULT_PALETTE;
  const me = app.user;
  put(
    el,
    html`<h1 style="margin-bottom:18px">설정</h1>
    <div class="grid" style="max-width:640px">
      <form class="card form" data-profile><h3>내 정보</h3>
        <label class="f">이름 <small>화면과 블로그에 보여요</small><input type="text" name="display_name" value="${app.user.display_name}" maxlength="30"></label>
        <div class="sub">아이디: ${app.user.login_name}</div>
        <div><button class="btn pri">저장</button></div></form>

      <form class="card form" data-chat><h3>챗봇 대화</h3>
        <label class="f">대화용 별명 <small>챗봇 미리보기에서 {{user}} 자리에 들어가요. 비우면 이름(${app.user.display_name})을 써요</small>
          <input type="text" name="chat_nickname" value="${app.settings.chat_nickname || ''}" maxlength="30" placeholder="${app.user.display_name}"></label>
        <div><button class="btn pri">저장</button></div></form>

      <div class="card"><h3>화면 테마</h3><div class="filters" style="margin:0">
        ${[['system', '기기 설정 따라가기'], ['light', '밝게'], ['dark', '어둡게']].map(
          ([v, label]) => html`<button class="chip ${theme === v ? 'a' : ''}" data-theme="${v}">${label}</button>`,
        )}</div>
        <h3 style="margin:18px 0 10px">색</h3><div class="swatches">${PALETTES.map(
          ([v, label, color]) => html`<button class="swatch ${palette === v ? 'on' : ''}" data-palette-pick="${v}" aria-pressed="${palette === v}"><i style="background:${color}"></i>${label}</button>`,
        )}</div></div>

      ${me.is_owner
        ? html`<div class="card"><h3>회원가입 <small>서버 주인만 보여요</small></h3>
        <label class="check"><input type="checkbox" data-signup-open ${app.auth.is_signup_open ? 'checked' : ''}>다른 사람이 새로 가입할 수 있게 하기</label>
        <div class="sub">꺼도 이미 가입한 사람은 계속 쓸 수 있어요. 서로의 캐릭터와 프로젝트는 보이지 않아요.</div></div>
      <div class="card" data-backups><h3>백업</h3><div class="sub">불러오는 중…</div></div>`
        : ''}

      <form class="card form" data-password><h3>비밀번호 바꾸기 <small>바꾸면 다른 기기는 로그아웃돼요</small></h3>
        <label class="f">지금 비밀번호<input type="password" name="old" autocomplete="current-password" required></label>
        <label class="f">새 비밀번호 <small>8자 이상</small><input type="password" name="new" autocomplete="new-password" minlength="8" required></label>
        <div><button class="btn pri">바꾸기</button></div></form>

      <div class="card" style="display:flex;justify-content:space-between;align-items:center;gap:10px">
        <div><b>로그아웃</b><div class="sub">이 기기에서 로그아웃해요</div></div><button class="btn danger" data-logout>로그아웃</button></div>
    </div>`,
  );
  const backupBox = $('[data-backups]', el);
  if (backupBox) api.get('/api/backups').then(
    (d) => drawBackups(backupBox, d),
    (e) => put(backupBox, html`<h3>백업</h3><p class="err">백업 목록을 불러오지 못했어요: ${e.message}</p>`),
  );
  $('[data-profile]', el).onsubmit = async (e) => {
    e.preventDefault();
    const r = await attempt(() => api.put('/api/account/profile', { display_name: e.currentTarget.display_name.value }), '저장했어요');
    app.user = r.user;
    $('.avatar-me').textContent = [...r.user.display_name][0];
  };
  $('[data-chat]', el).onsubmit = async (e) => {
    e.preventDefault();
    app.settings = await attempt(() => api.put('/api/settings', { chat_nickname: e.currentTarget.chat_nickname.value.trim() }), '저장했어요');
  };
  $$('[data-theme]', el).forEach(
    (b) =>
      (b.onclick = async () => {
        await attempt(() => api.put('/api/settings', { theme: b.dataset.theme }));
        app.setTheme(b.dataset.theme);
        $$('[data-theme]', el).forEach((x) => x.classList.toggle('a', x === b));
      }),
  );
  $('[data-password]', el).onsubmit = async (e) => {
    e.preventDefault();
    const f = e.currentTarget;
    await attempt(() => api.put('/api/account/password', { old: f.elements.old.value, new: f.elements.new.value }), '비밀번호를 바꿨어요');
    f.reset();
  };
  $$('[data-palette-pick]', el).forEach(
    (b) =>
      (b.onclick = async () => {
        await attempt(() => api.put('/api/settings', { palette: b.dataset.palettePick }));
        app.setPalette(b.dataset.palettePick);
        $$('[data-palette-pick]', el).forEach((x) => {
          x.classList.toggle('on', x === b);
          x.setAttribute('aria-pressed', x === b);
        });
      }),
  );
  const signupOpen = $('[data-signup-open]', el);
  if (signupOpen)
    signupOpen.onchange = async () => {
      const want = signupOpen.checked;
      try {
        const r = await attempt(() => api.put('/api/account/signup-open', { is_signup_open: want }), want ? '이제 새로 가입할 수 있어요' : '새 가입을 막았어요');
        app.auth.is_signup_open = r.is_signup_open;
      } catch {
        signupOpen.checked = !want;
      }
    };
  $('[data-logout]', el).onclick = () => app.logout();
}
