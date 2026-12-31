-- 여러 사람이 가입해서 쓰기
-- is_owner: 서버 주인(백업 내려받기, 회원가입 받기 켜고 끄기). 가장 먼저 만든 계정이 주인
ALTER TABLE users ADD COLUMN is_owner INTEGER NOT NULL DEFAULT 0 CHECK (is_owner IN (0, 1));
UPDATE users SET is_owner = 1 WHERE id = (SELECT MIN(id) FROM users);
