// 상태창 트래킹 — 대화하면서 바뀐 값을 적고(또는 상태창 글을 붙여 넣고), 변화를 표와 그래프로 본다.
import { api } from '../api.js';
import { $, $$, attempt, confirmDialog, html, openModal, render as put, toast } from '../ui.js';

const FIRST_RUN = '첫 번째 대화';

/** el 안에 트래킹 화면을 그린다. onValues({항목 이름: 값})로 미리보기에 지금 값을 알린다 */
export async function mountTracking(el, view, onValues) {
  const url = `/api/chatbot/status-views/${view.id}/logs`;
  const items = view.items.filter((i) => i.name.trim());
  if (!items.length) {
    put(el, html`<div class="card empty-state"><b>먼저 항목을 만들어 주세요</b>"만들기" 탭에서 호감도·장소 같은 항목을 더하면 여기서 기록할 수 있어요.</div>`);
    return;
  }
  let logs = await attempt(() => api.get(url));
  let run = logs.at(-1)?.run_name || FIRST_RUN;
  let editing = null; // 고치는 중인 기록
  let form = null;

  const runs = () => [...new Set([...logs.map((l) => l.run_name), run])];
  const inRun = () => logs.filter((l) => l.run_name === run);
  const blank = () => ({ label: '', note: '', values: { ...(inRun().at(-1)?.values || {}) } }); // 새 기록은 직전 값에서 시작
  const announce = () => onValues(Object.fromEntries(items.map((i) => [i.name, form.values[i.id] || ''])));

  const draw = () => {
    form ??= blank();
    const list = inRun();
    put(
      el,
      html`<div class="sv-run"><label>대화 <select data-run>${runs().map((r) => html`<option ${r === run ? 'selected' : ''}>${r}</option>`)}</select></label>
        <button type="button" class="btn" data-new-run>+ 새 대화</button><span class="sub" style="margin:0">대화마다 따로 기록돼요</span></div>
      <form class="card form" data-form autocomplete="off">
        <div class="nf-head"><b>${editing ? '기록 고치기' : '지금 값 기록하기'}</b><small>${editing ? '' : '직전 값이 채워져 있어요. 바뀐 것만 고치세요'}</small></div>
        <div class="nf"><textarea data-paste rows="2" placeholder="대화에 나온 상태창 글을 붙여 넣으면 값을 찾아 채워요. 예) 호감도: ♥♥♥♡♡" aria-label="상태창 글 붙여넣기"></textarea></div>
        <label class="f">장면 <input type="text" name="label" maxlength="100" value="${form.label}" placeholder="${`${list.length + 1}번째 · 축제 날 밤`}"></label>
        <div class="sv-values">${items.map(
          (i) => html`<div class="f"><label for="sv-${i.id}">${i.name}</label><span class="sv-value">
            ${i.value_kind === 'number' ? html`<button type="button" class="x-btn" data-step="-1" data-id="${i.id}" aria-label="${i.name} 1 줄이기">−</button>` : ''}
            <input type="text" id="sv-${i.id}" data-value="${i.id}" value="${form.values[i.id] || ''}" placeholder="${i.sample_value || ''}">
            ${i.value_kind === 'number' ? html`<button type="button" class="x-btn" data-step="1" data-id="${i.id}" aria-label="${i.name} 1 늘리기">+</button>` : ''}</span></div>`,
        )}</div>
        <label class="f">메모 <input type="text" name="note" maxlength="1000" value="${form.note}" placeholder="왜 바뀌었는지"></label>
        <div class="sv-acts">${editing ? html`<button type="button" class="btn" data-cancel>취소</button>` : ''}<button class="btn pri">${editing ? '고친 값 저장' : '기록하기'}</button></div>
      </form>
      <div data-charts></div>
      ${list.length ? table(list) : html`<div class="card empty-state"><b>'${run}' 기록이 아직 없어요</b>값을 적고 기록하기를 누르면 변화가 쌓여요.</div>`}`,
    );
    drawCharts($('[data-charts]', el), list);
    bind();
    announce();
  };

  /** 최근 것이 위. 바로 전 기록과 달라진 칸은 굵게, 숫자면 차이도 */
  const table = (list) => html`<div class="card sv-table"><table><thead><tr><th>장면</th>${items.map((i) => html`<th>${i.name}</th>`)}<th></th></tr></thead><tbody>${list
    .map((l, at) => {
      const before = list[at - 1];
      return html`<tr><td><b>${l.label || `${at + 1}번째`}</b>${l.note ? html`<small>${l.note}</small>` : ''}</td>${items.map((i) => {
        const v = l.values[i.id] || '';
        const changed = before && v !== (before.values[i.id] || '');
        const a = before?.numbers[i.id];
        const b = l.numbers[i.id];
        const diff = changed && a !== undefined && b !== undefined ? Math.round((b - a) * 100) / 100 : 0;
        return html`<td class="${changed ? 'changed' : ''}">${v || '—'}${diff ? html` <small>${diff > 0 ? `▲${diff}` : `▼${-diff}`}</small>` : ''}</td>`;
      })}<td class="ops"><button type="button" class="x-btn" data-edit="${l.id}" aria-label="고치기">✎</button><button type="button" class="x-btn" data-remove="${l.id}" aria-label="지우기">✕</button></td></tr>`;
    })
    .reverse()}</tbody></table></div>`;

  const bind = () => {
    const f = $('[data-form]', el);
    $('[data-run]', el).onchange = (e) => {
      run = e.target.value;
      editing = form = null;
      draw();
    };
    $('[data-new-run]', el).onclick = async () => {
      const name = await openModal(
        html`<h2>새 대화</h2><form data-f><input type="text" name="run" maxlength="60" value="${`${runs().length + 1}번째 대화`}" required aria-label="대화 이름">
          <div class="acts"><button type="button" class="btn" data-no>취소</button><button class="btn pri">시작</button></div></form>`,
        (m, close) => {
          $('[data-no]', m).onclick = () => close(undefined);
          $('[data-f]', m).onsubmit = (e) => {
            e.preventDefault();
            close($('input', m).value.trim());
          };
        },
      );
      if (!name) return;
      run = name;
      editing = form = null;
      draw();
    };
    f.elements.label.oninput = (e) => (form.label = e.target.value);
    f.elements.note.oninput = (e) => (form.note = e.target.value);
    $$('[data-value]', f).forEach(
      (x) =>
        (x.oninput = () => {
          form.values[x.dataset.value] = x.value;
          announce();
        }),
    );
    $$('[data-step]', f).forEach(
      (b) =>
        (b.onclick = () => {
          const x = $(`[data-value="${b.dataset.id}"]`, f);
          // "72/100"처럼 다른 글이 붙어 있어도 첫 숫자만 바꾼다. "1,250"의 쉼표는 그대로 살린다
          const first = /-?\d+(,\d{3})*/;
          const add = (n) => {
            const sum = Number(n.replaceAll(',', '')) + Number(b.dataset.step);
            return n.includes(',') ? sum.toLocaleString('en-US') : sum;
          };
          x.value = first.test(x.value) ? x.value.replace(first, add) : b.dataset.step;
          x.oninput();
        }),
    );
    const paste = $('[data-paste]', f);
    let pasteTimer = null;
    paste.oninput = () => {
      clearTimeout(pasteTimer);
      pasteTimer = setTimeout(async () => {
        if (!paste.value.trim()) return;
        const r = await attempt(() => api.post(`${url}/parse`, { text: paste.value }));
        const found = Object.entries(r.values);
        if (!found.length) return toast('항목 이름을 찾지 못했어요. "호감도: ♥♥♡"처럼 이름이 들어 있어야 해요', 'error');
        for (const [k, v] of found) {
          form.values[k] = v;
          const x = $(`[data-value="${k}"]`, f);
          if (x) x.value = v;
        }
        announce();
        toast(`${found.length}개 값을 채웠어요`);
      }, 400);
    };
    f.onsubmit = async (e) => {
      e.preventDefault();
      const b = { run_name: run, ...form };
      const saved = editing
        ? await attempt(() => api.put(`/api/chatbot/status-view-logs/${editing}`, b), '고쳤어요')
        : await attempt(() => api.post(url, b), '기록했어요');
      logs = editing ? logs.map((l) => (l.id === saved.id ? saved : l)) : [...logs, saved];
      view.log_count = logs.length;
      editing = form = null;
      draw();
    };
    const cancel = $('[data-cancel]', f);
    if (cancel) {
      cancel.onclick = () => {
        editing = form = null;
        draw();
      };
    }
    $$('[data-edit]', el).forEach(
      (b) =>
        (b.onclick = () => {
          const l = logs.find((x) => x.id === Number(b.dataset.edit));
          editing = l.id;
          form = { label: l.label, note: l.note, values: { ...l.values } };
          draw();
          $('[data-form]', el).scrollIntoView({ block: 'nearest' });
        }),
    );
    $$('[data-remove]', el).forEach(
      (b) =>
        (b.onclick = async () => {
          if (!(await confirmDialog('이 기록을 지울까요?\n지운 기록은 되살릴 수 없어요.', { okText: '지우기', danger: true }))) return;
          const gone = Number(b.dataset.remove);
          await attempt(() => api.del(`/api/chatbot/status-view-logs/${gone}`), '지웠어요');
          logs = logs.filter((l) => l.id !== gone);
          view.log_count = logs.length;
          editing = form = null;
          draw();
        }),
    );
  };

  // ───── 그래프 ─────
  // 항목마다 작은 꺾은선 하나 (단위가 서로 달라서 한 그래프에 겹치지 않는다). 값은 아래 표에도 다 있다

  function drawCharts(box, list) {
    const series = items
      .map((i) => ({ item: i, points: list.map((l, at) => ({ at, l, n: l.numbers[i.id] })).filter((p) => p.n !== undefined) }))
      .filter((s) => s.points.length >= 2);
    if (!series.length) return;
    put(box, html`<div class="sv-charts">${series.map((s) => chart(s, list.length))}</div>`);
    $$('.sv-chart', box).forEach((c, k) => {
      const svg = $('svg', c);
      const { points } = series[k];
      const tip = $('.sv-tip', c);
      const cursor = $('.cursor', svg);
      let at = points.length - 1;
      const show = () => {
        const p = points[at];
        const dot = $$('circle', svg)[at];
        cursor.setAttribute('x1', dot.getAttribute('cx'));
        cursor.setAttribute('x2', dot.getAttribute('cx'));
        cursor.removeAttribute('hidden');
        tip.hidden = false;
        $('b', tip).textContent = p.l.values[series[k].item.id];
        $('span', tip).textContent = p.l.label || `${p.at + 1}번째`;
        const x = (Number(dot.getAttribute('cx')) / 260) * 100;
        tip.style.left = `${Math.min(80, Math.max(20, x))}%`;
      };
      const hide = () => {
        cursor.setAttribute('hidden', '');
        tip.hidden = true;
      };
      svg.onpointermove = (e) => {
        const r = svg.getBoundingClientRect();
        const x = ((e.clientX - r.left) / r.width) * 260;
        const xs = $$('circle', svg).map((d) => Math.abs(Number(d.getAttribute('cx')) - x));
        at = xs.indexOf(Math.min(...xs));
        show();
      };
      svg.onpointerleave = svg.onblur = hide;
      svg.onfocus = show;
      svg.onkeydown = (e) => {
        const step = { ArrowLeft: -1, ArrowRight: 1 }[e.key];
        if (!step) return;
        e.preventDefault();
        at = Math.min(points.length - 1, Math.max(0, at + step));
        show();
      };
    });
  }

  function chart({ item, points }, count) {
    const ns = points.map((p) => p.n);
    const low = Math.min(...ns);
    const high = Math.max(...ns);
    const x = (at) => 10 + (count > 1 ? at / (count - 1) : 0.5) * 240;
    const y = (n) => (high === low ? 45 : 78 - ((n - low) / (high - low)) * 66);
    const last = points.at(-1);
    return html`<div class="card sv-chart"><div class="sv-chart-h"><span>${item.name}</span><b>${last.l.values[item.id]}</b></div>
      <div class="sv-plot"><svg viewBox="0 0 260 90" tabindex="0" role="img" aria-label="${`${item.name} 변화: ${ns[0]}에서 ${last.n}까지, 가장 낮을 때 ${low}, 가장 높을 때 ${high}`}">
        <line class="grid" x1="0" x2="260" y1="84" y2="84"></line><line class="cursor" y1="4" y2="84" hidden></line>
        <polyline points="${points.map((p) => `${x(p.at)},${y(p.n)}`).join(' ')}"></polyline>
        ${points.map((p, i) => html`<circle cx="${x(p.at)}" cy="${y(p.n)}" r="${i === points.length - 1 ? 4.5 : 3}"></circle>`)}</svg>
        <div class="sv-tip" hidden><b></b><span></span></div></div>
      <div class="sub" style="margin:0">${low === high ? `계속 ${low}` : `낮을 때 ${low} · 높을 때 ${high}`}</div></div>`;
  }

  draw();
}
