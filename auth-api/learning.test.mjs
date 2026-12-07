import test from 'node:test';
import assert from 'node:assert/strict';
import data from '../src/content/germany-module.json' with { type: 'json' };
import refs from '../src/content/germany-reviewed-sources.json' with { type: 'json' };
import {
  validEvent,
  mergeEvents,
  progressSummary,
  localDay,
} from '../shared/learning-progress.ts';
import { referencesMatch } from '../shared/learning-references.ts';
const at = Date.now();
const day = localDay(new Date(at));
function event(id = 'attempt-one-00001', kind = 'lesson', correct = false) {
  return {
    id,
    kind,
    lessonId: kind === 'lesson' ? data.lessons[0].id : null,
    version: data.version,
    completedAt: at,
    day,
    answers: (kind === 'quiz' ? data.quizIds : data.lessons[0].exercises.map((q) => q.id)).map(
      (id) => ({ id, correct }),
    ),
  };
}
test('retry and cross-device unions keep immutable attempts, XP once per day, mistakes clear after correction', () => {
  const initial = event(),
    correct = { ...event('attempt-two-00002', 'lesson', true), completedAt: at + 100 };
  const merged = mergeEvents([initial], [initial, correct]);
  assert.equal(merged.length, 2);
  const result = progressSummary(merged, day);
  assert.equal(result.xp, 20);
  assert.equal(result.completedCount, 1);
  assert.deepEqual(result.mistakes, []);
  assert.equal(progressSummary([initial], day).mistakes.length, 2);
  const conflict = { ...initial, answers: correct.answers };
  assert.deepEqual(mergeEvents([initial], [conflict]), [initial]);
});
test('streak respects missed days and yesterday; quizzes track best score independently of latest mistakes', () => {
  const prior = {
    ...event('attempt-yesterday1'),
    completedAt: at - 86400000,
    day: localDay(new Date(at - 86400000)),
  };
  assert.equal(progressSummary([prior], day).streak, 1);
  assert.equal(progressSummary([prior, event()], day).streak, 2);
  const old = {
    ...prior,
    completedAt: at - 3 * 86400000,
    day: localDay(new Date(at - 3 * 86400000)),
  };
  assert.equal(progressSummary([old], day).streak, 0);
  const perfect = event('quiz-perfect-0001', 'quiz', true),
    wrong = { ...event('quiz-wrong-000002', 'quiz', false), completedAt: at + 100 };
  assert.equal(progressSummary([perfect, wrong], day).bestQuizScore, 10);
  assert.equal(progressSummary([perfect, wrong], day).xp, 20);
});
test('canonical event validation rejects forged lesson IDs, partial quiz, duplicate answers, invalid time/version/day', () => {
  assert.equal(validEvent(event()), true);
  for (const patch of [
    { lessonId: 'missing' },
    { version: 'unknown' },
    { completedAt: at + 600000 },
    { day: '2026-02-30' },
    { day: '2026-99-01' },
    { id: 'short' },
    { answers: [{ id: 'unknown', correct: true }] },
    { answers: [...event().answers, event().answers[0]] },
  ])
    assert.equal(validEvent({ ...event(), ...patch }), false);
  assert.equal(
    validEvent({ ...event('quiz-partial-0001', 'quiz'), answers: event().answers }),
    false,
  );
});
test('curriculum cites reviewed clauses; source changes disable only linked exercises', () => {
  const source = { sections: refs };
  assert.equal(referencesMatch(source, ['stvo-8-1']), true);
  const changed = {
    sections: refs.map((r) => (r.id === 'stvo-8-1' ? { ...r, fingerprint: 'changed' } : r)),
  };
  assert.equal(referencesMatch(changed, ['stvo-8-1']), false);
  assert.equal(referencesMatch(changed, ['stvo-sign-206']), true);
  assert.equal(referencesMatch({ sections: [null] }, ['stvo-8-1']), false);
  for (const l of data.lessons) {
    assert.equal(referencesMatch(source, l.sourceIds), true);
    for (const q of l.exercises) {
      assert.equal(referencesMatch(source, q.sourceIds), true);
      assert.ok(q.correct.every((id) => q.options.some((o) => o.id === id)));
    }
  }
  assert.equal(data.examBank, false);
  assert.equal(data.quizIds.length, 10);
});
test('study-country day is independent of phone timezone and cannot duplicate a daily XP award', () => {
  assert.equal(localDay(new Date('2026-06-19T23:15:00Z')), '2026-06-20');
  const instant = Date.parse('2026-06-19T23:15:00Z');
  const a = { ...event('timezone-attempt-one'), completedAt: instant, day: '2026-06-19' };
  const b = { ...event('timezone-attempt-two'), completedAt: instant + 100, day: '2026-06-20' };
  const p = progressSummary([a, b], '2026-06-20');
  assert.equal(p.xp, 20);
  assert.equal(p.dailyXp, 20);
  assert.equal(p.streak, 1);
});
