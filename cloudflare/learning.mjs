import { ApiError, readBody } from './auth.mjs';
import { validEvent, MAX_EVENTS } from '../shared/learning-progress.ts';
export async function learningRequest(request, db, auth) {
  const session = await auth.sessionFor(request);
  await auth.limit(`progress:${session.user_id}`, 120);
  if (request.method === 'POST') {
    const body = await readBody(request);
    if (
      !Array.isArray(body.events) ||
      !body.events.length ||
      body.events.length > 10 ||
      body.events.some((e) => {
        try {
          return !validEvent(e);
        } catch {
          return true;
        }
      })
    )
      throw new ApiError(400, 'invalid_progress', 'Не удалось прочитать результаты урока.');
    if (new Set(body.events.map((e) => e.id)).size !== body.events.length)
      throw new ApiError(400, 'invalid_progress', 'Повторяющийся результат урока.');
    // Guard and inserts are in the same transaction. Immutable IDs deduplicate
    // network retries and prevent overwriting a previously accepted attempt.
    const statements = body.events.map((event) =>
      db
        .prepare(
          `INSERT INTO learning_events SELECT ?,?,? WHERE
      (SELECT count(*) FROM learning_events WHERE user_id=?)<?
      ON CONFLICT(user_id,event_id) DO NOTHING`,
        )
        .bind(session.user_id, event.id, JSON.stringify(event), session.user_id, MAX_EVENTS),
    );
    await db.batch(statements);
    const saved = await db
      .prepare('SELECT event_id FROM learning_events WHERE user_id=?')
      .bind(session.user_id)
      .all();
    const ids = new Set(saved.results.map((row) => row.event_id));
    if (body.events.some((e) => !ids.has(e.id)))
      throw new ApiError(
        409,
        'progress_limit',
        'Лимит сохранённых попыток достигнут. Результат остался на устройстве.',
      );
  } else if (request.method !== 'GET')
    throw new ApiError(405, 'method_not_allowed', 'Метод не поддерживается.');
  const rows = await db
    .prepare('SELECT payload FROM learning_events WHERE user_id=? ORDER BY event_id')
    .bind(session.user_id)
    .all();
  return { data: { events: rows.results.map((row) => JSON.parse(row.payload)) } };
}
