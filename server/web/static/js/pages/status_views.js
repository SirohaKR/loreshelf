// 상태창 — 목록, 만들기 창, 편집(항목·디자인·미리보기), 플랫폼에 붙일 것. 트래킹 탭은 status_track.js.
// 검사·미리보기·변환 규칙은 서버(/check → shared status_view.dart)에만 있고, 여기선 결과를 그린다.
import { api } from '../api.js';
import { $, $$, ago, attempt, confirmDialog, html, openMenu, openModal, render as put, toast } from '../ui.js';
import { checkLimit, loadMeta, PLATFORM_NAME } from './chatbot_kit.js';
import { mountTracking } from './status_track.js';

const BASE = '/api/chatbot/status-views';
const SAVE_DELAY = 1000;
const CHECK_DELAY = 250;
const KINDS = [['text', '글'], ['number', '숫자'], ['boolean', '참/거짓']];

// ───── 목록 ─────

export async function renderList(el, _params, _query, app) {
  const list = await api.get(BASE);
  put(
    el,
    html`<div class="page-head"><div><h1>상태창</h1><div class="sub">대화 아래에 붙는 상태창을 만들고, 대화하면서 바뀐 값을 기록해요. 여러 챗봇 작품에서 같이 쓸 수 있어요.</div></div>
      <div class="sp"></div><button class="btn pri" data-new-view>+ 새 상태창</button></div>
    ${list.length
      ? html`<div class="grid sv-list">${list.map(
          (v) => html`<div class="card sv-card"><a class="grow" href="#/status-views/${v.id}"><b>${v.name}</b>
            <div class="sub">${v.item_names || '항목 없음'}</div>
            <div class="chips"><span class="chip">작품 ${v.story_count}개</span><span class="chip">기록 ${v.log_count}개</span><span class="chip">${ago(v.updated_at)} 수정</span></div></a>
            <span class="menu-wrap"><button class="x-btn" data-menu="${v.id}" aria-label="더보기">⋯</button></span></div>`,
        )}</div>`
      : html`<div class="card empty-state"><b>아직 상태창이 없어요</b>호감도·장소·기분처럼 보여 줄 항목을 정하면 디자인까지 만들어 드려요.</div>`}`,
  );
  $('[data-new-view]', el).onclick = async () => {
    const v = await createStatusView();
    if (v) app.navigate(`/status-views/${v.id}`);
  };
  $$('[data-menu]', el).forEach(
    (b) =>
      (b.onclick = (e) => {
        e.stopPropagation();
        const v = list.find((x) => x.id === Number(b.dataset.menu));
        openMenu(b, viewMenu(v, app, () => renderList(el, _params, _query, app)));
      }),
  );
}

const viewMenu = (v, app, afterDelete) => [
  {
    label: '⧉ 복사해서 새로 만들기',
    onClick: async () => {
      const copy = await attempt(() => api.post(BASE, { copy_of: v.id }), '복사했어요');
      app.navigate(`/status-views/${copy.id}`);
    },
  },
  'sep',
  {
    label: '🗑 휴지통으로',
    danger: true,
    onClick: async () => {
      if (!(await confirmDialog(`'${v.name}' 상태창을 휴지통으로 옮길까요?\n기록도 같이 옮겨지고, 되살리면 돌아와요.`, { okText: '휴지통으로', danger: true }))) return;
      await attempt(() => api.del(`${BASE}/${v.id}`), '휴지통으로 옮겼어요');
      afterDelete();
    },
  },
];

/** 만들기 창 → 만든 상태창 (취소하면 undefined) */
export async function createStatusView() {
  const meta = await attempt(() => api.get(`${BASE}/meta`));
  const picked = await openModal(
    html`<h2>새 상태창</h2>
    <form class="form" data-f>
      <div class="sv-starters">${meta.starters.map(
        (s, i) => html`<label><input type="radio" name="starter" value="${s.key}" ${i ? '' : 'checked'}><span><b>${s.label}</b><small>${s.item_names.join(' · ') || '항목을 직접 정해요'}</small></span></label>`,
      )}</div>
      <label class="f">이름 <small>로판은 10자까지 · 비우면 알아서 지어요</small><input type="text" name="name" maxlength="100"></label>
      <div class="acts"><button type="button" class="btn" data-no>취소</button><button class="btn pri">만들기</button></div>
    </form>`,
    (m, close) => {
      $('[data-no]', m).onclick = () => close(undefined);
      $('[data-f]', m).onsubmit = (e) => {
        e.preventDefault();
        const f = new FormData(e.currentTarget);
        close({ starter: f.get('starter'), name: f.get('name').trim() });
      };
    },
  );
  return picked && attempt(() => api.post(BASE, picked), '상태창을 만들었어요');
}

/** 로드맵의 "+ 상태창": 있는 것을 고르거나 새로 만든다 → 상태창 (취소하면 undefined) */
export async function chooseStatusView() {
  const list = await attempt(() => api.get(BASE));
  if (!list.length) return createStatusView();
  const id = await openModal(
    html`<h2>어떤 상태창을 붙일까요?</h2><div class="sv-pick">${list.map((v) => html`<button type="button" class="btn" data-id="${v.id}"><b>${v.name}</b><small>${v.item_names || '항목 없음'}</small></button>`)}</div>
      <div class="acts"><button type="button" class="btn" data-no>취소</button><button type="button" class="btn pri" data-id="new">+ 새로 만들기</button></div>`,
    (m, close) => {
      $('[data-no]', m).onclick = () => close(undefined);
      $$('[data-id]', m).forEach((b) => (b.onclick = () => close(b.dataset.id)));
    },
  );
  if (!id) return undefined;
  return id === 'new' ? createStatusView() : list.find((v) => v.id === Number(id));
}

// ───── 미리보기 틀 ─────
// 스크립트도 같은 출처 권한도 없는 iframe. 로플 변환본만 스크립트를 켠다(그래도 이 사이트에는 접근 못 함).

const frameDoc = (body, scripts) => `<!doctype html><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src https: data:; font-src https: data:; style-src 'unsafe-inline'${scripts ? "; script-src 'unsafe-inline'" : ''}">
<style>body{margin:0;font-family:Pretendard,'Malgun Gothic',sans-serif;font-size:13px;word-break:break-word}*{box-sizing:border-box}</style>${body}`;

/** 로플챗이 하는 일을 흉내 낸다: 값을 담아 onUpdateData를 한 번 부른다 */
const rplayDoc = (r, values, userName) => {
  const byVariable = Object.fromEntries(r.variables.map((v) => [v.name, values[v.item_name] || undefined]));
  const data = JSON.stringify(byVariable).replace(/</g, '\\u003c');
  const page = r.html.replaceAll('{{user}}', () => userName.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`));
  return frameDoc(`${page}<script>const v=${data};onUpdateData({getValue:(k)=>v[k]});</script>`, true);
};

// ───── 편집 ─────

export async function renderEdit(el, { id }, query, app) {
  const [kit, meta, first] = await Promise.all([loadMeta(), api.get(`${BASE}/meta`), api.get(`${BASE}/${id}`)]);
  let view = first;
  const draft = { name: view.name, theme: view.theme, design_html: view.design_html, items: view.items.map((i) => ({ ...i, sample_value: i.sample_value || '' })) };
  let tab = query.tab === 'track' ? 'track' : 'edit';
  let mode = 'rofan'; // 미리보기: rofan | rplay
  let layout = draft.items.some((i) => i.value_kind === 'number') ? 'gauge' : 'list';
  let accent = '#dba3d2';
  const undo = []; // 디자인을 새로 만들기 전 것들 (이 화면에서만)
  let charName = view.stories[0]?.main_character_name || '캐릭터';
  const userName = app.settings.chat_nickname || app.user.display_name;
  let trackValues = null; // 트래킹 탭에서 적고 있는 값 {항목 이름: 값}
  let result = null;
  let dirty = false;
  let timer = null;
  let saving = null;
  let lastError = '';
  let closed = false;

  // ───── 저장 ─────

  const showStatus = () => {
    const s = $('[data-status]', el);
    if (!s) return;
    s.className = `cb-status ${lastError ? 'bad' : dirty ? 'wait' : 'ok'}`;
    s.textContent = lastError ? `저장 안 됨 · ${lastError}` : saving ? '저장 중…' : dirty ? '고치는 중' : '✓ 저장됨';
  };
  const markDirty = () => {
    dirty = true;
    lastError = '';
    clearTimeout(timer);
    timer = setTimeout(save, SAVE_DELAY);
    showStatus();
    check();
  };
  async function save() {
    clearTimeout(timer);
    if (saving) return saving.then(() => (dirty && !lastError ? save() : undefined));
    if (!dirty) return undefined;
    dirty = false;
    const sent = [...draft.items]; // 새 줄은 저장하면 번호가 생긴다. 그사이 줄이 바뀌어도 맞게 붙도록 보낸 줄을 기억
    saving = api
      .put(`${BASE}/${id}`, draft)
      .then((v) => {
        view = v;
        v.items.forEach((i, at) => (sent[at].id = i.id));
      })
      .catch((e) => {
        dirty = true;
        lastError = e.message;
        toast(e.message, 'error');
      })
      .finally(() => {
        saving = null;
        showStatus();
      });
    showStatus();
    return saving;
  }

  // ───── 검사·미리보기 ─────

  let checkTimer = null;
  let seq = 0;
  const check = (now = false) => {
    clearTimeout(checkTimer);
    checkTimer = setTimeout(runCheck, now ? 0 : CHECK_DELAY);
  };
  const values = () => (tab === 'track' && trackValues) || Object.fromEntries(draft.items.map((i) => [i.name.trim(), i.sample_value]));
  async function runCheck() {
    const mine = ++seq;
    try {
      const r = await api.post(`${BASE}/check`, { ...draft, char_name: charName, user_name: userName, values: values() });
      if (mine !== seq || closed) return;
      result = r;
      drawSide();
    } catch (e) {
      if (mine === seq && !closed) put($('[data-issues]', el), html`<div class="cb-alert over">${e.message}</div>`);
    }
  }

  function drawSide() {
    const frame = $('[data-frame]', el);
    if (!frame || !result) return;
    const scripts = mode === 'rplay';
    // sandbox는 바꾼 뒤 다시 읽어야 적용된다
    frame.setAttribute('sandbox', scripts ? 'allow-scripts' : '');
    frame.srcdoc = scripts ? rplayDoc(result.rplay, values(), userName) : frameDoc(result.preview_html, false);
    const errors = result.issues.filter((i) => i.is_error);
    const notes = result.issues.filter((i) => !i.is_error);
    put(
      $('[data-issues]', el),
      result.issues.length
        ? html`${errors.map((i) => html`<div class="cb-alert over">✕ ${i.message}</div>`)}${notes.map((i) => html`<div class="cb-alert">! ${i.message}</div>`)}`
        : html`<div class="sub" style="margin:0">✓ 로판·로플 규칙에 맞아요</div>`,
    );
    const total = $('[data-total]', el);
    if (total) put(total, html`<span class="lv-${result.items_total.level}">로판 ${result.items_total.display}</span>`);
    if (tab === 'export') drawExport();
  }

  // ───── 그리기 ─────

  const draw = () => {
    put(
      el,
      html`<div class="crumb"><a href="#/status-views">상태창</a>${view.stories.map((s) => html` · <a href="#/chatbot/${s.id}">${s.title}</a>`)}</div>
      <div class="page-head cb-head">
        <span class="kind-ic lg" style="--tone:var(--accent);--tone-soft:var(--accent-soft)">▤</span>
        <div><h1 data-h1>${draft.name}</h1><div class="sub">${view.stories.length ? `작품 ${view.stories.length}개에서 쓰는 중` : '아직 붙인 작품이 없어요 · 챗봇 로드맵에서 붙여요'}</div></div>
        <div class="sp"></div><span class="cb-status" data-status></span>
        <span class="menu-wrap"><button class="btn" data-more aria-label="더보기">⋯</button></span>
      </div>
      <div class="tabs" style="margin-top:0">${[['edit', '만들기'], ['track', '트래킹'], ['export', '플랫폼에 붙이기']].map(([k, l]) => html`<a class="${tab === k ? 'on' : ''}" data-tab="${k}">${l}</a>`)}</div>
      <div class="cb-wrap">
        <div class="cb-main" data-main></div>
        <aside class="cb-side"><div class="card">
          <div class="card-h"><h3 style="margin:0">미리보기</h3><div class="seg">${[['rofan', '로판'], ['rplay', '로플 변환본']].map(([k, l]) => html`<a class="${mode === k ? 'on' : ''}" data-mode="${k}">${l}</a>`)}</div></div>
          <iframe class="sv-frame" data-frame title="상태창 미리보기"></iframe>
          <label class="sv-name"><code class="n-char">{{char}}</code> = <input type="text" data-char value="${charName}" maxlength="50" aria-label="미리보기 캐릭터 이름"></label>
        </div>
        <div class="card"><h3>검사</h3><div class="cb-alerts" data-issues><div class="sub">확인하는 중…</div></div></div></aside>
      </div>`,
    );
    $$('[data-tab]', el).forEach((a) => (a.onclick = () => ((tab = a.dataset.tab), draw())));
    $$('[data-mode]', el).forEach(
      (a) =>
        (a.onclick = () => {
          mode = a.dataset.mode;
          $$('[data-mode]', el).forEach((x) => x.classList.toggle('on', x === a));
          drawSide();
        }),
    );
    $('[data-char]', el).oninput = (e) => {
      charName = e.target.value.trim() || '캐릭터';
      check();
    };
    $('[data-more]', el).onclick = (e) => {
      e.stopPropagation();
      openMenu(e.currentTarget, viewMenu({ id, name: draft.name }, app, () => {
        dirty = false;
        clearTimeout(timer);
        app.navigate('/status-views');
      }));
    };
    showStatus();
    if (tab === 'edit') drawEdit();
    else if (tab === 'track') drawTrack();
    else put($('[data-main]', el), html`<div class="loading">불러오는 중…</div>`);
    check(true);
  };

  async function drawTrack() {
    const main = $('[data-main]', el);
    put(main, html`<div class="loading">불러오는 중…</div>`);
    await save(); // 방금 더한 항목도 번호가 있어야 기록할 수 있다
    if (closed || tab !== 'track') return;
    await mountTracking(main, view, (v) => {
      trackValues = v;
      check();
    });
  }

  const itemRow = (i, at) => html`<div class="sv-item" data-item="${at}">
    <input type="text" data-k="name" value="${i.name}" maxlength="100" placeholder="항목 이름" aria-label="항목 이름">
    <select data-k="value_kind" aria-label="종류">${KINDS.map(([k, l]) => html`<option value="${k}" ${k === i.value_kind ? 'selected' : ''}>${l}</option>`)}</select>
    <input type="text" data-k="sample_value" value="${i.sample_value}" placeholder="예시 값" aria-label="예시 값">
    <div class="ops"><button class="x-btn" data-up="${at}" ${at ? '' : 'disabled'} aria-label="위로">↑</button><button class="x-btn" data-down="${at}" ${at < draft.items.length - 1 ? '' : 'disabled'} aria-label="아래로">↓</button><button class="x-btn" data-del="${at}" aria-label="항목 빼기">✕</button></div>
    <textarea data-k="instruction" rows="2" placeholder="지시사항 — AI가 매 턴 이대로 값을 채워요. 예) 0~5를 하트로 (♥♥♥♡♡)" aria-label="지시사항">${i.instruction}</textarea>
  </div>`;

  function drawEdit() {
    const main = $('[data-main]', el);
    put(
      main,
      html`<div class="card form">
        <div class="nf"><div class="nf-head"><b>이름</b><span class="nf-count" data-name-count></span></div><input type="text" data-name value="${draft.name}" maxlength="100"></div>
        <div class="nf"><div class="nf-head"><b>항목</b><small>이름 · 종류 · 예시 값, 아래는 AI에게 줄 지시사항</small><span class="nf-count" data-total></span></div>
          <div class="sv-items">${draft.items.map(itemRow)}</div>
          <div><button type="button" class="btn sm" data-add-item>+ 항목</button></div></div>
      </div>
      <div class="card form">
        <div class="nf-head"><b>디자인</b><small>모양을 고르고 누르면 지금 항목으로 새로 그려요</small></div>
        <div class="sv-design">
          <div class="seg" data-layouts>${Object.entries(meta.layouts).map(([k, l]) => html`<a class="${k === layout ? 'on' : ''}" data-layout="${k}">${l}</a>`)}</div>
          <div class="seg" data-themes>${[['dark', '어둡게'], ['light', '밝게']].map(([k, l]) => html`<a class="${k === draft.theme ? 'on' : ''}" data-theme="${k}">${l}</a>`)}</div>
          <input type="color" data-accent value="${accent}" aria-label="강조색" title="강조색">
          <button type="button" class="btn pri" data-build>이 모양으로 만들기</button>
          <button type="button" class="btn" data-undo ${undo.length ? '' : 'hidden'}>↶ 전 디자인으로</button>
        </div>
        <div class="sub" style="margin:0">게이지는 종류가 <b>숫자</b>이고 지시사항에 <b>0~100</b>이라고 적은 항목을 막대로 그려요.</div>
        <details class="sv-html" ${draft.items.length && !draft.design_html ? 'open' : ''}><summary>HTML 직접 고치기</summary>
          <div class="nf-tools" data-chips></div>
          <textarea data-html rows="14" spellcheck="false" aria-label="디자인 HTML">${draft.design_html}</textarea>
        </details>
      </div>`,
    );
    const nameCount = () => {
      const c = checkLimit(kit, 'rofan.tracker.name', draft.name.trim());
      put($('[data-name-count]', main), html`<span class="lv-${c.level}">${PLATFORM_NAME.rofan} ${c.display}</span>`);
    };
    const chips = () =>
      put($('[data-chips]', main), html`${['char', 'user'].map((k) => html`<button type="button" class="ins n-${k}" data-ins="${`{{${k}}}`}">+ {{${k}}}</button>`)}${draft.items.filter((i) => i.name.trim()).map((i) => html`<button type="button" class="ins n-variable" data-ins="${`{{${i.name.trim()}}}`}">+ {{${i.name.trim()}}}</button>`)}`);
    nameCount();
    chips();
    const area = $('[data-html]', main);

    $('[data-name]', main).oninput = (e) => {
      draft.name = e.target.value;
      $('[data-h1]', el).textContent = draft.name || '이름 없음';
      nameCount();
      markDirty();
    };
    const onItem = (e) => {
      const row = e.target.closest('[data-item]');
      if (!row || !e.target.dataset.k) return;
      draft.items[Number(row.dataset.item)][e.target.dataset.k] = e.target.value;
      if (e.target.dataset.k === 'name') chips();
      markDirty();
    };
    $('.sv-items', main).oninput = onItem;
    area.oninput = () => {
      draft.design_html = area.value;
      markDirty();
    };
    const move = (at, to) => {
      [draft.items[at], draft.items[to]] = [draft.items[to], draft.items[at]];
      markDirty();
      drawEdit();
    };
    main.onclick = async (e) => {
      const b = e.target.closest('button, .seg a');
      if (!b || !main.contains(b)) return;
      const d = b.dataset;
      if (d.up !== undefined) move(Number(d.up), Number(d.up) - 1);
      else if (d.down !== undefined) move(Number(d.down), Number(d.down) + 1);
      else if (d.del !== undefined) {
        const item = draft.items[Number(d.del)];
        if (item.id && view.log_count && !(await confirmDialog(`'${item.name}' 항목을 뺄까요?\n트래킹에 적어 둔 이 항목의 값도 안 보이게 돼요.`, { okText: '빼기', danger: true }))) return;
        draft.items = draft.items.filter((x) => x !== item);
        markDirty();
        drawEdit();
      } else if (d.addItem !== undefined) {
        draft.items.push({ name: '', instruction: '', value_kind: 'text', sample_value: '' });
        markDirty();
        drawEdit();
        $(`[data-item="${draft.items.length - 1}"] input`, main).focus();
      } else if (d.layout) {
        layout = d.layout;
        $$('[data-layout]', main).forEach((x) => x.classList.toggle('on', x === b));
      } else if (d.theme) {
        draft.theme = d.theme;
        $$('[data-theme]', main).forEach((x) => x.classList.toggle('on', x === b));
        markDirty();
      } else if (d.ins) {
        area.setRangeText(d.ins, area.selectionStart, area.selectionEnd, 'end');
        area.focus();
        area.oninput();
      } else if (d.build !== undefined) {
        const r = await attempt(() => api.post(`${BASE}/design`, { items: draft.items, title: draft.name, layout, theme: draft.theme, accent }));
        if (r.design_html === draft.design_html) return;
        if (draft.design_html.trim()) undo.push(draft.design_html);
        setDesign(r.design_html);
      } else if (d.undo !== undefined) setDesign(undo.pop());
    };
    $('[data-accent]', main).oninput = (e) => (accent = e.target.value);
    const setDesign = (text) => {
      draft.design_html = text;
      area.value = text;
      $('[data-undo]', main).hidden = !undo.length;
      markDirty();
    };
  }

  // ───── 플랫폼에 붙이기 ─────

  function drawExport() {
    const main = $('[data-main]', el);
    const { rofan, rplay, issues } = result;
    const texts = [];
    const block = (label, text, hint = '') => {
      texts.push(text);
      return html`<div class="sv-copy"><div class="nf-head"><b>${label}</b>${hint ? html`<small>${hint}</small>` : ''}<button type="button" class="btn sm" data-copy="${texts.length - 1}">⧉ 복사</button></div><pre>${text || '(비어 있음)'}</pre></div>`;
    };
    const kinds = Object.fromEntries(KINDS);
    put(
      main,
      html`${issues.some((i) => i.is_error) ? html`<div class="cb-alert over">고칠 곳이 있어요. 오른쪽 검사를 먼저 확인해 주세요.</div>` : ''}
      <div class="card form"><h3 style="margin:0">로판AI 트래커</h3>
        <div class="sub" style="margin:0">트래커를 새로 만들고 이름 → 항목 → 디자인 <b>직접 편집</b> 순서로 붙여요.</div>
        ${block('이름', rofan.name)}
        ${rofan.items.map((i) => html`${block(`항목 이름 · ${i.name}`, i.name)}${block(`지시사항 · ${i.name}`, i.instruction)}`)}
        ${block('디자인 HTML', rofan.html)}
      </div>
      <div class="card form"><h3 style="margin:0">로플챗 상태창 (고급 모드)</h3>
        <div class="sub" style="margin:0">변수 노드 → 업데이트 규칙 노드 → 상태창 노드(고급) 순서로 만들고 스토리에 이어요. <code class="n-char">{{char}}</code>는 위 미리보기의 이름 '${charName}'(으)로 바꿔 넣었어요.</div>
        ${rplay.warnings.map((w) => html`<div class="cb-alert">! ${w}</div>`)}
        ${rplay.variables.map((v) => block(`변수 · ${kinds[v.value_kind]}`, v.name))}
        ${rplay.rules.map((r, i) => block(`업데이트 규칙 ${i + 1}`, r))}
        ${block('상태창 HTML', rplay.html, '스크립트 포함')}
      </div>`,
    );
    main.onclick = async (e) => {
      const b = e.target.closest('[data-copy]');
      if (!b) return;
      try {
        await navigator.clipboard.writeText(texts[Number(b.dataset.copy)]);
        b.textContent = '✓ 복사함';
      } catch {
        toast('복사하지 못했어요 (브라우저가 막음)', 'error');
      }
    };
  }

  const onKey = (e) => {
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 's') {
      e.preventDefault();
      save();
    }
  };
  const onLeave = (e) => {
    if (!dirty && !saving) return;
    save();
    e.preventDefault();
    e.returnValue = '';
  };
  document.addEventListener('keydown', onKey);
  window.addEventListener('beforeunload', onLeave);
  draw();
  return () => {
    closed = true;
    clearTimeout(checkTimer);
    document.removeEventListener('keydown', onKey);
    window.removeEventListener('beforeunload', onLeave);
    if (dirty) save();
  };
}
