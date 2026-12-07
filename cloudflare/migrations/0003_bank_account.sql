CREATE TABLE bank_attempts (user_id TEXT NOT NULL REFERENCES users(id), event_id TEXT NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(user_id,event_id));
CREATE TABLE account_status (user_id TEXT PRIMARY KEY REFERENCES users(id), verified_at INTEGER);
CREATE TABLE account_tokens (hash TEXT PRIMARY KEY, user_id TEXT NOT NULL REFERENCES users(id), kind TEXT NOT NULL CHECK(kind IN ('verify','reset')), expires INTEGER NOT NULL);
CREATE INDEX account_tokens_user ON account_tokens(user_id,kind);
