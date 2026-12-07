export type BankQuestion = {
  id: string;
  sourceId: string;
  sourceRow: number;
  fingerprint: string;
  original: { prompt: string; options: { id: string; label: string }[] };
  correct: string[];
  media: string | null;
  points: number;
  section: string;
};
export type BankTranslation = {
  sourceFingerprint: string;
  prompt: string;
  options: { id: string; label: string }[];
};
export function translationMatches(
  q: BankQuestion,
  t?: BankTranslation,
): t is BankTranslation {
  return (
    !!t &&
    t.sourceFingerprint === q.fingerprint &&
    !!t.prompt.trim() &&
    t.options.length === q.original.options.length &&
    t.options.every(
      (o, i) => o.id === q.original.options[i].id && !!o.label.trim(),
    )
  );
}
export function availableQuestions(
  questions: BankQuestion[],
  holds: Record<string, string>,
) {
  return questions.filter(
    (q) =>
      !q.media &&
      !holds[q.id] &&
      q.original.prompt.trim() &&
      q.correct.length === 1 &&
      q.original.options.some((o) => o.id === q.correct[0]),
  );
}
export function bankAnswerCorrect(q: BankQuestion, selected: string | null) {
  return (
    selected !== null && q.correct.length === 1 && q.correct[0] === selected
  );
}
export function chooseQuestions(
  questions: BankQuestion[],
  count: number,
  random = Math.random,
) {
  const copy = [...questions];
  for (let i = copy.length - 1; i > 0; i--) {
    const j = Math.floor(random() * (i + 1));
    [copy[i], copy[j]] = [copy[j], copy[i]];
  }
  return copy.slice(0, Math.max(0, Math.min(copy.length, count)));
}
