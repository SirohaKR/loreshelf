// 로그인 / 회원가입 / 처음 계정(서버 주인) 만들기 화면.
import { api } from '../api.js';
import { $, $$, formData, html, render } from '../ui.js';

const passwordField = (label, name, { hint = '', auto, min = 1 }) => html`<label class="f">${label}${hint ? html` <small>${hint}</small>` : ''}
  <span class="pw-wrap"><input type="password" name="${name}" autocomplete="${auto}" required minlength="${min}"><button type="button" data-show>보기</button></span></label>`;

/** status: /api/auth/me 응답 */
export function renderAuth(root, status, onDone, { signup = false } = {}) {
  const first = status.needs_setup;
  const canSignup = first || status.is_signup_open;
  const joining = first || (signup && canSignup);
  render(
    root,
    html`<div class="auth-page"><div class="card auth-card">
      <div class="brand"><div class="brand-mark">L</div><div><b>LoreShelf</b><small>내 캐릭터 서재</small></div></div>
      ${first
        ? html`<h2 style="text-align:center;margin:8px 0 4px">처음 오셨네요</h2><p class="sub" style="text-align:center;margin:0 0 18px">첫 계정은 이 서버의 주인이 돼요. 백업과 회원가입 설정을 맡아요.</p>`
        : canSignup
          ? html`<div class="auth-tabs"><button type="button" class="${joining ? '' : 'on'}" data-tab="login" aria-pressed="${!joining}">로그인</button><button type="button" class="${joining ? 'on' : ''}" data-tab="signup" aria-pressed="${joining}">회원가입</button></div>`
          : html`<h2 style="text-align:center;margin:8px 0 18px">로그인</h2>`}
      <form class="form" data-auth>
        <label class="f">아이디${joining ? html` <small>영어·숫자 2~30자, 로그인할 때 써요</small>` : ''}<input type="text" name="login_name" autocomplete="username" autocapitalize="none" spellcheck="false" required minlength="2" maxlength="30"></label>
        ${joining ? html`<label class="f">이름 <small>화면에 보여요. 비우면 아이디를 써요</small><input type="text" name="display_name" autocomplete="nickname" maxlength="30"></label>` : ''}
        ${passwordField('비밀번호', 'password', joining ? { hint: '8자 이상', auto: 'new-password', min: 8 } : { auto: 'current-password' })}
        ${joining ? passwordField('비밀번호 한 번 더', 'password2', { auto: 'new-password', min: 8 }) : ''}
        <div class="err" data-err role="alert" hidden></div>
        <button class="btn pri wide" data-submit>${joining ? '가입하고 시작하기' : '로그인'}</button>
      </form>
    </div></div>`,
  );
  const form = $('[data-auth]', root);
  $$('[data-tab]', root).forEach((b) => (b.onclick = () => renderAuth(root, status, onDone, { signup: b.dataset.tab === 'signup' })));
  $$('[data-show]', root).forEach(
    (b) =>
      (b.onclick = () => {
        const input = b.previousElementSibling;
        const show = input.type === 'password';
        input.type = show ? 'text' : 'password';
        b.textContent = show ? '숨기기' : '보기';
      }),
  );

  form.onsubmit = async (e) => {
    e.preventDefault();
    const btn = $('[data-submit]', form);
    const err = $('[data-err]', root);
    const fail = (message) => {
      err.textContent = message;
      err.hidden = false;
      btn.disabled = false;
    };
    const { password2, ...data } = formData(form);
    err.hidden = true;
    if (joining && data.password !== password2) return fail('비밀번호 두 개가 서로 달라요');
    btn.disabled = true;
    try {
      await api.post(first ? '/api/auth/setup' : joining ? '/api/auth/signup' : '/api/auth/login', data);
      onDone();
    } catch (ex) {
      fail(ex.message);
    }
  };
}
