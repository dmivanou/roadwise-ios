import data from '../src/content/germany-module.json' with { type: 'json' };
export type Outcome = { id: string; correct: boolean };
export type LearningEvent = {
  id: string;
  kind: 'lesson' | 'quiz' | 'review';
  lessonId: string | null;
  version: string;
  completedAt: number;
  day: string;
  answers: Outcome[];
};
export const MAX_EVENTS = 1000;
export const DAILY_GOAL = 40;
const allExercises = data.lessons.flatMap((lesson) => lesson.exercises);
const byId = new Map(allExercises.map((exercise) => [exercise.id, exercise]));
export const LEARNING_TIME_ZONE = 'Europe/Berlin';
export function localDay(date = new Date()): string {
  const parts = new Intl.DateTimeFormat('en', {
    timeZone: LEARNING_TIME_ZONE,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).formatToParts(date);
  const value = (name: string) => parts.find((p) => p.type === name)!.value;
  return `${value('year')}-${value('month')}-${value('day')}`;
}
export function validEvent(value: unknown, now = Date.now()): value is LearningEvent {
  if (!value || typeof value !== 'object') return false;
  const e = value as LearningEvent;
  if (
    typeof e.id !== 'string' ||
    !/^[A-Za-z0-9_-]{16,80}$/.test(e.id) ||
    e.version !== data.version ||
    !['lesson', 'quiz', 'review'].includes(e.kind) ||
    !Number.isSafeInteger(e.completedAt) ||
    e.completedAt < 1780000000000 ||
    e.completedAt > now + 300000
  )
    return false;
  if (
    typeof e.day !== 'string' ||
    !/^\d{4}-\d{2}-\d{2}$/.test(e.day) ||
    !Number.isFinite(Date.parse(e.day + 'T00:00:00Z')) ||
    new Date(e.day + 'T00:00:00Z').toISOString().slice(0, 10) !== e.day
  )
    return false;
  const dayNumber = Date.parse(e.day + 'T00:00:00Z') / 86400000;
  if (Math.abs(dayNumber - Math.floor(e.completedAt / 86400000)) > 1) return false;
  if (
    !Array.isArray(e.answers) ||
    !e.answers.length ||
    e.answers.length > allExercises.length ||
    new Set(e.answers.map((a) => a?.id)).size !== e.answers.length ||
    e.answers.some((a) => !a || typeof a.correct !== 'boolean' || !byId.has(a.id))
  )
    return false;
  const expected =
    e.kind === 'lesson'
      ? data.lessons.find((l) => l.id === e.lessonId)?.exercises.map((q) => q.id)
      : e.kind === 'quiz'
        ? data.quizIds
        : null;
  if (e.kind !== 'lesson' && e.lessonId !== null) return false;
  return expected
    ? expected.length === e.answers.length &&
        expected.every((id) => e.answers.some((a) => a.id === id))
    : e.kind === 'review';
}
export function cleanEvents(value: unknown): LearningEvent[] {
  return Array.isArray(value)
    ? value
        .filter((event) => {
          try {
            return validEvent(event);
          } catch {
            return false;
          }
        })
        .slice(0, MAX_EVENTS)
    : [];
}
export function mergeEvents(...groups: LearningEvent[][]): LearningEvent[] {
  const map = new Map<string, LearningEvent>();
  for (const event of groups.flat()) if (!map.has(event.id)) map.set(event.id, event);
  return [...map.values()].sort(
    (a, b) => a.completedAt - b.completedAt || a.id.localeCompare(b.id),
  );
}
export function progressSummary(events: LearningEvent[], today = localDay()) {
  const completed: Record<string, LearningEvent> = {};
  const latest = new Map<string, boolean>();
  const daily: Record<string, number> = {};
  let bestQuizScore: number | null = null;
  const awarded = new Set<string>();
  for (const event of mergeEvents(events)) {
    for (const outcome of event.answers) latest.set(outcome.id, outcome.correct);
    if (event.kind === 'lesson' && event.lessonId && !completed[event.lessonId])
      completed[event.lessonId] = event;
    if (event.kind === 'quiz')
      bestQuizScore = Math.max(bestQuizScore ?? 0, event.answers.filter((a) => a.correct).length);
    // Score the study-country calendar from the instant, not the submitting phone's zone.
    const eventDay = localDay(new Date(event.completedAt));
    const awardKey = `${eventDay}:${event.kind}:${event.lessonId ?? ''}`;
    if (!awarded.has(awardKey)) {
      awarded.add(awardKey);
      daily[eventDay] = (daily[eventDay] ?? 0) + (event.kind === 'review' ? 10 : 20);
    }
  }
  const mistakes = [...latest].filter(([, correct]) => !correct).map(([id]) => id);
  const days = new Set(Object.keys(daily));
  let cursor = Date.parse(today + 'T00:00:00Z');
  let streak = 0;
  if (!days.has(today)) cursor -= 86400000;
  while (days.has(new Date(cursor).toISOString().slice(0, 10))) {
    streak++;
    cursor -= 86400000;
  }
  const ids = data.lessons.map((l) => l.id);
  const nextLessonId = ids.find((id) => !completed[id]) ?? ids[ids.length - 1];
  return {
    completed,
    completedCount: Object.keys(completed).length,
    nextLessonId,
    lessonDone: !!completed[ids[0]],
    bestQuizScore,
    mistakes,
    xp: Object.values(daily).reduce((a, b) => a + b, 0),
    dailyXp: daily[today] ?? 0,
    streak,
  };
}
