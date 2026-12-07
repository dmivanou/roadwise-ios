CREATE TABLE notebooks (
 user_id TEXT NOT NULL REFERENCES users(id),
 country TEXT NOT NULL CHECK(country IN ('DE','BY','KZ','PL','GB','RU','UZ')),
 revision INTEGER NOT NULL CHECK(revision>0),
 payload TEXT NOT NULL,
 PRIMARY KEY(user_id,country)
);
