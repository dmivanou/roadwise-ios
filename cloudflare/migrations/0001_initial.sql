CREATE TABLE users (id TEXT PRIMARY KEY, email TEXT UNIQUE NOT NULL, name TEXT NOT NULL, salt TEXT NOT NULL, password_hash TEXT NOT NULL, created_at INTEGER NOT NULL);
CREATE TABLE sessions (id TEXT PRIMARY KEY, user_id TEXT NOT NULL REFERENCES users(id), access_hash TEXT UNIQUE NOT NULL, refresh_hash TEXT UNIQUE NOT NULL, access_expires INTEGER NOT NULL, expires INTEGER NOT NULL);
CREATE TABLE used_refresh (hash TEXT PRIMARY KEY, session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE);
CREATE INDEX sessions_expiry ON sessions(expires);
CREATE TABLE auth_limits (key TEXT PRIMARY KEY, count INTEGER NOT NULL, until INTEGER NOT NULL);
CREATE INDEX auth_limits_expiry ON auth_limits(until);
CREATE TABLE source_cache (country TEXT PRIMARY KEY, payload TEXT NOT NULL, checked_at INTEGER NOT NULL, error TEXT);
