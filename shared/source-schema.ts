export type RuleSource = {
  country: 'DE' | 'KZ' | 'PL' | 'GB';
  title: string;
  sourceName: string;
  sourceUrl: string;
  machineUrl: string;
  originalLanguage: string;
  coverage: string;
  retrievedAt: string;
  sourceUpdatedAt: string | null;
  revision: string;
  fingerprint: string;
  sections: {
    id: string;
    title: string;
    text: string;
    fingerprint?: string;
    url?: string;
  }[];
  attribution: string;
  contentReady?: boolean;
  reviewNote?: string;
  stale?: boolean;
  fetchError?: string | null;
};
export const sourceOrder: RuleSource['country'][] = ['DE', 'KZ', 'PL', 'GB'];
function https(value: unknown) {
  if (typeof value !== 'string') return false;
  try {
    const u = new URL(value);
    return u.protocol === 'https:' && !u.username && !u.password;
  } catch {
    return false;
  }
}
export function isRuleSource(
  value: unknown,
  country?: RuleSource['country'],
): value is RuleSource {
  if (!value || typeof value !== 'object') return false;
  const s = value as RuleSource;
  return (
    sourceOrder.includes(s.country) &&
    (!country || s.country === country) &&
    [
      'title',
      'sourceName',
      'originalLanguage',
      'coverage',
      'revision',
      'fingerprint',
      'attribution',
    ].every((k) => typeof s[k as keyof RuleSource] === 'string') &&
    https(s.sourceUrl) &&
    https(s.machineUrl) &&
    typeof s.retrievedAt === 'string' &&
    Number.isFinite(Date.parse(s.retrievedAt)) &&
    (s.sourceUpdatedAt === null ||
      (typeof s.sourceUpdatedAt === 'string' &&
        Number.isFinite(Date.parse(s.sourceUpdatedAt)))) &&
    (s.stale === undefined || typeof s.stale === 'boolean') &&
    (s.contentReady === undefined || typeof s.contentReady === 'boolean') &&
    (s.reviewNote === undefined || typeof s.reviewNote === 'string') &&
    (s.fetchError == null || typeof s.fetchError === 'string') &&
    Array.isArray(s.sections) &&
    s.sections.length <= 1000 &&
    new Set(s.sections.map((p) => p?.id)).size === s.sections.length &&
    s.sections.every(
      (p) =>
        p &&
        typeof p.id === 'string' &&
        typeof p.title === 'string' &&
        typeof p.text === 'string' &&
        (p.fingerprint === undefined || typeof p.fingerprint === 'string') &&
        (p.url === undefined || https(p.url)),
    )
  );
}
