CREATE TABLE learning_events (
  user_id TEXT NOT NULL REFERENCES users(id),
  event_id TEXT NOT NULL,
  payload TEXT NOT NULL,
  PRIMARY KEY(user_id,event_id)
);
