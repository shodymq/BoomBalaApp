import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const read = (p) => readFileSync(new URL(`../${p}`, import.meta.url), 'utf8');

test('document language matches the Russian UI (WCAG 3.1.1)', () => {
  assert.match(read('index.html'), /<html[^>]*\slang="ru"/);
});

test('router sets a per-screen document title (WCAG 2.4.2)', () => {
  const src = read('src/app/router/index.ts');
  assert.match(src, /router\.afterEach\(/);
  assert.match(src, /document\.title\s*=/);
});

test('every push-campaign form control has an accessible name (WCAG 4.1.2)', () => {
  const src = read('src/pages/push-campaigns/PushCampaignsPage.vue');
  const controls = src.match(/<(input|select|textarea)\b[^>]*>/g) ?? [];
  assert.ok(controls.length > 0);
  for (const tag of controls) {
    assert.match(tag, /aria-label=|aria-labelledby=/, `unlabeled control: ${tag.slice(0, 80)}`);
  }
});
