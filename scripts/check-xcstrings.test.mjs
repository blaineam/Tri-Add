// Self-test for check-xcstrings.mjs: proves the gate actually fails on the
// regressions it exists to catch. Run: node --test scripts/check-xcstrings.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { checkCatalog, formatArgs } from './check-xcstrings.mjs';

const LANGS = ['de', 'es', 'fr', 'it', 'ja', 'ko', 'pt-BR', 'zh-Hans'];
const full = (value) => Object.fromEntries(
  LANGS.map((l) => [l, { stringUnit: { state: 'translated', value: value(l) } }]));
const catalog = (strings) => ({ sourceLanguage: 'en', strings });

test('formatArgs maps positions and normalizes integer widths', () => {
  assert.deepEqual(formatArgs('Beat my %lld! 🎨'), { 1: 'ld' });
  assert.deepEqual(formatArgs('%2$@ has %1$lld'), { 1: 'ld', 2: '@' });
  assert.deepEqual(formatArgs('100%% sure'), {});
});

test('a complete catalog passes', () => {
  const { checked, problems } = checkCatalog(catalog({
    'Score to beat: %lld': { localizations: full((l) => `${l}: %lld`) },
    'Tri-Add': { shouldTranslate: false },
  }), 't');
  assert.equal(checked, 1);
  assert.deepEqual(problems, []);
});

test('a missing language fails', () => {
  const locs = full(() => 'x');
  delete locs['ko'];
  const { problems } = checkCatalog(catalog({ Hello: { localizations: locs } }), 't');
  assert.equal(problems.length, 1);
  assert.match(problems[0], /\[ko\] missing/);
});

test('an untranslated (new / needs_review) state fails', () => {
  const locs = full(() => 'x');
  locs.fr.stringUnit.state = 'needs_review';
  const { problems } = checkCatalog(catalog({ Hello: { localizations: locs } }), 't');
  assert.match(problems.join('\n'), /\[fr\].*needs_review/);
});

test('a dropped or retyped specifier fails', () => {
  const locs = full(() => 'Punkte: %lld');
  locs.de.stringUnit.value = 'Punkte';
  locs.ja.stringUnit.value = 'スコア %@';
  const { problems } = checkCatalog(catalog({ 'Score: %lld': { localizations: locs } }), 't');
  assert.equal(problems.length, 2);
});

test('reordered positional specifiers pass, reordered bare ones fail', () => {
  const src = '%@ scored %lld';
  const locs = full(() => '%2$lld — %1$@');
  locs.it.stringUnit.value = '%lld — %@';   // crashes at runtime
  const { problems } = checkCatalog(catalog({ [src]: { localizations: locs } }), 't');
  assert.equal(problems.length, 1);
  assert.match(problems[0], /\[it\]/);
});

test('a literal percent in plain (non-format) copy is not a specifier', () => {
  assert.deepEqual(formatArgs('Reach 90% difficulty.'), {});
  const { problems } = checkCatalog(catalog({
    'Reach 90% difficulty.': { localizations: full(() => '90 % Schwierigkeit') },
  }), 't');
  assert.deepEqual(problems, []);
});
