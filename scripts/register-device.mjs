#!/usr/bin/env node
/**
 * Register an iOS device UDID with the developer account so it can be included
 * in ad-hoc provisioning profiles (for OTA install).
 *
 * Usage:
 *   ASC_API_KEY_ID=... ASC_API_ISSUER_ID=... \
 *     node scripts/register-device.mjs --udid <40-or-25-char-udid> --name "Friend's iPhone"
 *
 * The UDID is the device's real identifier (Settings flow or finder/itunes),
 * NOT the CoreDevice id shown by `devicectl`.
 */
import { readFile } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import { createPrivateKey, sign } from 'node:crypto';
import { join } from 'node:path';
import { homedir } from 'node:os';

const API = 'https://api.appstoreconnect.apple.com';
const die = (m) => { console.error(`✗ ${m}`); process.exit(1); };
const b64url = (b) => Buffer.from(b).toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

const a = { name: 'Friend iPhone' };
for (let i = 2; i < process.argv.length; i++) {
  if (process.argv[i] === '--udid') a.udid = process.argv[++i];
  else if (process.argv[i] === '--name') a.name = process.argv[++i];
}
if (!a.udid) die('--udid required');

const keyId = process.env.ASC_API_KEY_ID, issuer = process.env.ASC_API_ISSUER_ID;
if (!keyId || !issuer) die('Set ASC_API_KEY_ID and ASC_API_ISSUER_ID');
const p8Path = join(homedir(), '.appstoreconnect/private_keys', `AuthKey_${keyId}.p8`);
if (!existsSync(p8Path)) die(`Missing key: ${p8Path}`);

const header = { alg: 'ES256', kid: keyId, typ: 'JWT' };
const now = Math.floor(Date.now() / 1000);
const payload = { iss: issuer, iat: now, exp: now + 19 * 60, aud: 'appstoreconnect-v1' };
const input = `${b64url(JSON.stringify(header))}.${b64url(JSON.stringify(payload))}`;
const p8 = await readFile(p8Path, 'utf8');
const sig = sign('sha256', Buffer.from(input), { key: createPrivateKey(p8), dsaEncoding: 'ieee-p1363' });
const token = `${input}.${b64url(sig)}`;

async function api(method, path, body) {
  const res = await fetch(`${API}${path}`, {
    method, headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  let json = null; try { json = text ? JSON.parse(text) : null; } catch {}
  return { ok: res.ok, status: res.status, json, text };
}

// Already registered?
const list = await api('GET', `/v1/devices?filter[udid]=${encodeURIComponent(a.udid)}&limit=1`);
if (list.json?.data?.length) {
  const d = list.json.data[0];
  console.log(`✓ already registered: ${d.attributes.name} (${d.attributes.status})`);
  process.exit(0);
}

const res = await api('POST', '/v1/devices', {
  data: { type: 'devices', attributes: { name: a.name, platform: 'IOS', udid: a.udid } },
});
if (!res.ok) die(`register failed → ${res.status}: ${res.json?.errors?.map(e => `${e.title}: ${e.detail}`).join('; ') || res.text}`);
console.log(`✓ registered ${a.name} (${a.udid})`);
