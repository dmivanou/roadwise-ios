import test from 'node:test';
import assert from 'node:assert/strict';
import snapshots from '../src/content/source-snapshots.json' with { type: 'json' };
import { isRuleSource } from '../shared/source-schema.ts';
import { readBoundedBody } from './read-bounded-body.mjs';
test('all bundled countries validate; malformed payloads fail before rendering', () => {
  for (const source of snapshots)
    assert.ok(isRuleSource(source, source.country), source.country);
  const base = snapshots[0];
  for (const patch of [
    { sections: null },
    { sections: [null] },
    { sections: [{ id: '1' }] },
    { sourceUrl: 'javascript:alert(1)' },
    { retrievedAt: 'invalid' },
    { country: 'XX' },
  ])
    assert.equal(isRuleSource({ ...base, ...patch }), false);
});
test('stream is canceled once the response exceeds its memory budget', async () => {
  let canceled = false;
  const response = new Response(
    new ReadableStream({
      pull(c) {
        c.enqueue(new Uint8Array(8));
      },
      cancel() {
        canceled = true;
      },
    }),
  );
  await assert.rejects(readBoundedBody(response, 10));
  assert.equal(canceled, true);
  assert.deepEqual(
    await readBoundedBody(new Response(new Uint8Array([1, 2, 3])), 3),
    new Uint8Array([1, 2, 3]),
  );
});
