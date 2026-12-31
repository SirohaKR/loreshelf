-- 상태창 트래킹: 대화하면서 바뀐 항목 값을 한 번에 한 줄씩 적는다
CREATE TABLE chatbot_status_view_logs (
  id                      INTEGER PRIMARY KEY,
  chatbot_status_view_id  INTEGER NOT NULL REFERENCES chatbot_status_views(id) ON DELETE CASCADE,
  run_name                TEXT    NOT NULL,               -- 대화 묶음 이름 ('첫 번째 대화'). 묶음끼리는 이어지지 않는다
  label                   TEXT    NOT NULL DEFAULT '',    -- 어느 장면인지 ('12턴', '축제 날')
  note                    TEXT    NOT NULL DEFAULT '',
  values_json             TEXT    NOT NULL DEFAULT '{}' CHECK (json_valid(values_json)),  -- {항목 번호: 값} (항목 이름을 바꿔도 이어지게)
  created_at              TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%SZ', 'now')),
  updated_at              TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
);
CREATE INDEX idx_chatbot_status_view_logs_chatbot_status_view_id ON chatbot_status_view_logs (chatbot_status_view_id);
