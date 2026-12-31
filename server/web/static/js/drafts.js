// 임시 저장 — 저장 버튼을 누르기 전의 글을 이 브라우저(localStorage)에 둔다. 서버에는 보내지 않는다.
// 모양: { data: 화면 값, base_at: 고치기 시작할 때 서버에 있던 글의 updated_at, saved_at: 임시 저장한 시각 }
const key = (uid, name) => `ls-draft:${uid}:${name}`;

export function loadDraft(uid, name) {
  try {
    const d = JSON.parse(localStorage.getItem(key(uid, name)));
    return d?.data ? d : null;
  } catch {
    return null;
  }
}

/** 저장했으면 true (공간이 없거나 막혀 있으면 false) */
export function saveDraft(uid, name, data, baseAt) {
  try {
    localStorage.setItem(key(uid, name), JSON.stringify({ data, base_at: baseAt ?? null, saved_at: new Date().toISOString() }));
    return true;
  } catch {
    return false;
  }
}

export function clearDraft(uid, name) {
  try {
    localStorage.removeItem(key(uid, name));
  } catch {
    /* 못 지워도 다음에 다시 물어볼 뿐 */
  }
}
