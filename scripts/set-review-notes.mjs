#!/usr/bin/env node
/**
 * Sets App Store review notes (appStoreReviewDetail.notes) on the editable
 * version of an app. Rocket's metadata sync doesn't cover review details, so
 * this fills the gap via the ASC API directly.
 *
 * Usage:
 *   ASC_API_KEY_ID=... ASC_API_ISSUER_ID=... node scripts/set-review-notes.mjs \
 *     --bundle-id com.cenode.Tri-Add [--notes-file scripts/review-notes.txt] [--dry-run]
 *
 * If no appStoreReviewDetail exists yet, contact fields are required to create
 * one — pass --first/--last/--phone/--email (or it errors telling you to).
 */
import { readFile } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import { createPrivateKey, sign } from 'node:crypto';
import { join } from 'node:path';
import { homedir } from 'node:os';

const API = 'https://api.appstoreconnect.apple.com';
const die = (m) => { console.error(`✗ ${m}`); process.exit(1); };
const b64url = (b) => Buffer.from(b).toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

function args(argv) {
  const a = { dryRun: false };
  for (let i = 2; i < argv.length; i++) {
    const t = argv[i];
    if (t === '--bundle-id') a.bundleId = argv[++i];
    else if (t === '--notes-file') a.notesFile = argv[++i];
    else if (t === '--notes') a.notes = argv[++i];
    else if (t === '--first') a.first = argv[++i];
    else if (t === '--last') a.last = argv[++i];
    else if (t === '--phone') a.phone = argv[++i];
    else if (t === '--email') a.email = argv[++i];
    else if (t === '--dry-run') a.dryRun = true;
  }
  return a;
}

function token(keyId, issuer, p8) {
  const header = { alg: 'ES256', kid: keyId, typ: 'JWT' };
  const now = Math.floor(Date.now() / 1000);
  const payload = { iss: issuer, iat: now, exp: now + 19 * 60, aud: 'appstoreconnect-v1' };
  const input = `${b64url(JSON.stringify(header))}.${b64url(JSON.stringify(payload))}`;
  const sig = sign('sha256', Buffer.from(input), { key: createPrivateKey(p8), dsaEncoding: 'ieee-p1363' });
  return `${input}.${b64url(sig)}`;
}

async function api(tok, method, path, body) {
  const res = await fetch(path.startsWith('http') ? path : `${API}${path}`, {
    method,
    headers: { authorization: `Bearer ${tok}`, 'content-type': 'application/json' },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (res.status === 204) return null;
  const text = await res.text();
  let json = null; try { json = text ? JSON.parse(text) : null; } catch {}
  if (!res.ok) die(`${method} ${path} → ${res.status}: ${json?.errors?.map(e => `${e.title}: ${e.detail}`).join('; ') || text}`);
  return json;
}

const EDITABLE = new Set(['PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'REJECTED', 'METADATA_REJECTED', 'INVALID_BINARY', 'WAITING_FOR_REVIEW']);

async function main() {
  const a = args(process.argv);
  if (!a.bundleId) die('--bundle-id required');
  const keyId = process.env.ASC_API_KEY_ID, issuer = process.env.ASC_API_ISSUER_ID;
  if (!keyId || !issuer) die('Set ASC_API_KEY_ID and ASC_API_ISSUER_ID');
  const p8Path = join(homedir(), '.appstoreconnect/private_keys', `AuthKey_${keyId}.p8`);
  if (!existsSync(p8Path)) die(`Missing key: ${p8Path}`);
  const tok = token(keyId, issuer, await readFile(p8Path, 'utf8'));

  let notes = a.notes;
  if (!notes && a.notesFile) notes = (await readFile(a.notesFile, 'utf8')).trim();
  if (!notes) {
    const def = join(process.cwd(), 'scripts/review-notes.txt');
    if (existsSync(def)) notes = (await readFile(def, 'utf8')).trim();
  }
  if (!notes) die('No notes (use --notes-file or scripts/review-notes.txt)');

  const app = (await api(tok, 'GET', `/v1/apps?filter[bundleId]=${encodeURIComponent(a.bundleId)}&limit=1`)).data?.[0];
  if (!app) die(`No app for ${a.bundleId}`);
  console.log(`• app ${app.attributes.name} (${app.id})`);

  const versions = (await api(tok, 'GET', `/v1/apps/${app.id}/appStoreVersions?limit=10`)).data || [];
  const ver = versions.find(v => EDITABLE.has(v.attributes.appStoreState));
  if (!ver) die('No editable version');
  console.log(`• editable version ${ver.attributes.versionString} (${ver.attributes.appStoreState})`);

  const existing = (await api(tok, 'GET', `/v1/appStoreVersions/${ver.id}/appStoreReviewDetail`))?.data;

  if (a.dryRun) {
    console.log(`[dry-run] would ${existing ? 'PATCH' : 'POST'} review notes (${notes.length} chars):\n---\n${notes}\n---`);
    return;
  }

  if (existing) {
    await api(tok, 'PATCH', `/v1/appStoreReviewDetails/${existing.id}`, {
      data: { type: 'appStoreReviewDetails', id: existing.id, attributes: { notes } },
    });
    console.log('✓ review notes updated');
  } else {
    if (!a.email || !a.first || !a.last || !a.phone)
      die('No existing review detail — pass --first --last --phone --email to create one');
    await api(tok, 'POST', '/v1/appStoreReviewDetails', {
      data: {
        type: 'appStoreReviewDetails',
        attributes: { notes, contactFirstName: a.first, contactLastName: a.last,
                      contactPhone: a.phone, contactEmail: a.email, demoAccountRequired: false },
        relationships: { appStoreVersion: { data: { type: 'appStoreVersions', id: ver.id } } },
      },
    });
    console.log('✓ review detail created with notes');
  }
}
main().catch(e => die(e.message));
