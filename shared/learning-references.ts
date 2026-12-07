import reviewed from '../src/content/germany-reviewed-sources.json' with { type: 'json' };
export function referencesMatch(source: { sections?: unknown }, ids: string[]) {
  return (
    Array.isArray(source.sections) &&
    ids.length > 0 &&
    ids.every((id) => {
      const expected = reviewed.find((ref) => ref.id === id);
      return (
        !!expected &&
        (source.sections as unknown[]).some(
          (section) =>
            !!section &&
            typeof section === 'object' &&
            'id' in section &&
            section.id === id &&
            'fingerprint' in section &&
            section.fingerprint === expected.fingerprint,
        )
      );
    })
  );
}
