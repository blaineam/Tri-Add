#!/usr/bin/env node
// check-xcstrings.mjs — localization gate for Tri-Add's four String Catalogs.
//
// For every translatable key (shouldTranslate != false) in each catalog:
//   * every shipped language has an entry whose stringUnit (or every
//     plural/device variation) is in state "translated" and non-empty;
//   * every translation uses the SAME format arguments as the English source,
//     compared per argument position (so "%lld %@" vs "%2$@ %1$lld" is fine,
//     but a reordered non-positional "%@ %lld" — a runtime crash — is caught).
// This catches the 2.4.2 regression class (100+ strings that never reached the
// catalogs' translations) and positional-specifier crashes.
//
// Usage: node scripts/check-xcstrings.mjs   (exit 1 on any problem)
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const CATALOGS = [
  'TriAdd/Resources/Localizable.xcstrings',
  'TriAddMessages/Resources/Localizable.xcstrings',
  'TriAddWatch/Resources/Localizable.xcstrings',
  'TriAddCore/Sources/TriAddCore/Resources/Localizable.xcstrings',
];
const LANGS = ['de', 'es', 'fr', 'it', 'ja', 'ko', 'pt-BR', 'zh-Hans'];

// No space flag: catalogs Swift generates never use "% d", while plain-text
// keys such as "Reach 90% difficulty." do contain "% d" literally.
const SPEC = /%(?:(\d+)\$)?[-+#0']*(?:\d+|\*)?(?:\.\d+)?(hh|h|ll|l|q|z|t|j|L)?([@dDiuUxXoOfFeEgGcCsSpaA%])/g;

/** Map argument position → normalized type, e.g. {1:'lld', 2:'@'}. */
export function formatArgs(str) {
  const out = {};
  let next = 1;
  for (const m of str.matchAll(SPEC)) {
    if (m[3] === '%') continue;
    const pos = m[1] ? Number(m[1]) : next++;
    let conv = m[3];
    if ('DiuU'.includes(conv)) conv = 'd';
    if ('xXoO'.includes(conv)) conv = 'd';
    if ('FeEgGaA'.includes(conv)) conv = 'f';
    const len = m[2] === 'q' || m[2] === 'll' || m[2] === 'l' || m[2] === 'z' || m[2] === 'j' ? 'l' : '';
    out[pos] = conv === 'd' ? `${len}d` : conv;
  }
  return out;
}

const same = (a, b) => JSON.stringify(Object.entries(a).sort()) === JSON.stringify(Object.entries(b).sort());

/** Collect every stringUnit in a localization entry (plain or variations). */
function units(entry, path = []) {
  if (!entry || typeof entry !== 'object') return [];
  const out = [];
  if (entry.stringUnit) out.push({ path: path.join('/'), unit: entry.stringUnit });
  if (entry.variations) {
    for (const [kind, cases] of Object.entries(entry.variations)) {
      for (const [k, v] of Object.entries(cases)) out.push(...units(v, [...path, kind, k]));
    }
  }
  if (entry.substitutions) {
    for (const [name, sub] of Object.entries(entry.substitutions)) {
      out.push(...units(sub, [...path, 'sub', name]));
    }
  }
  return out;
}

export function checkCatalog(json, label) {
  const problems = [];
  const source = json.sourceLanguage || 'en';
  let checked = 0;
  for (const [key, value] of Object.entries(json.strings || {})) {
    if (value.shouldTranslate === false || key.trim() === '') continue;
    checked++;
    const locs = value.localizations || {};
    const srcUnits = units(locs[source]);
    const srcText = srcUnits[0]?.unit?.value ?? key;
    const srcArgs = formatArgs(srcText);
    for (const lang of LANGS) {
      const entry = locs[lang];
      const list = units(entry);
      if (!entry || list.length === 0) {
        problems.push(`${label}: [${lang}] missing translation for "${key}"`);
        continue;
      }
      for (const { path, unit } of list) {
        const where = path ? ` (${path})` : '';
        if (unit.state !== 'translated') {
          problems.push(`${label}: [${lang}] "${key}"${where} state=${unit.state}`);
        }
        if (!unit.value || !unit.value.trim()) {
          problems.push(`${label}: [${lang}] "${key}"${where} is empty`);
          continue;
        }
        // Plural variations may legitimately drop the count (e.g. "one" form),
        // so only compare specifiers on non-variation units.
        if (!path && !same(formatArgs(unit.value), srcArgs)) {
          problems.push(`${label}: [${lang}] "${key}" format args ${JSON.stringify(formatArgs(unit.value))}` +
            ` != source ${JSON.stringify(srcArgs)}`);
        }
      }
    }
  }
  return { checked, problems };
}

function main() {
  let failed = false;
  for (const rel of CATALOGS) {
    let json;
    try {
      json = JSON.parse(readFileSync(join(ROOT, rel), 'utf8'));
    } catch (e) {
      console.error(`FAIL ${rel}: cannot read/parse (${e.message})`);
      failed = true;
      continue;
    }
    const { checked, problems } = checkCatalog(json, rel);
    if (checked === 0) {
      console.error(`FAIL ${rel}: no translatable keys found`);
      failed = true;
    }
    if (problems.length) {
      failed = true;
      console.error(`FAIL ${rel}: ${problems.length} problem(s)`);
      for (const p of problems.slice(0, 50)) console.error('  ' + p);
    } else {
      console.log(`ok   ${rel}: ${checked} keys × ${LANGS.length} languages`);
    }
  }
  if (failed) process.exit(1);
  console.log('localization check passed');
}

if (process.argv[1] === fileURLToPath(import.meta.url)) main();
