// D2 (#147): the cross-device picture journey at API level. Two independent sessions for one account,
// an upload from A, a read from B, a third account that must not see it, a replacement, and the
// private-cache headers. The client-side sign-out behaviour is covered by the component test in #151,
// because a token stays valid until it expires; this script proves the service half.
// Secrets come from .env and are never printed.
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { deflateSync } from 'node:zlib';
import { chromium } from 'playwright-core';

const root = fileURLToPath(new URL('../..', import.meta.url));
const env = Object.fromEntries(readFileSync(`${root}/.env`, 'utf8').split(/\r?\n/)
  .filter((line) => /^[A-Z_]+=/.test(line)).map((line) => [line.slice(0, line.indexOf('=')), line.slice(line.indexOf('=') + 1)]));

const results = [];
const check = (name, ok, detail = '') => { results.push(ok); console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${detail ? ' - ' + detail : ''}`); };
const digest = (bytes) => (bytes ? createHash('sha256').update(Buffer.from(bytes)).digest('hex').slice(0, 16) : 'missing');

// A real 1x1 PNG, generated so the fixture is guaranteed valid rather than hand-copied.
function crc32(buffer) {
  let crc = 0xffffffff;
  for (const byte of buffer) {
    crc ^= byte;
    for (let bit = 0; bit < 8; bit++) crc = crc & 1 ? (crc >>> 1) ^ 0xedb88320 : crc >>> 1;
  }
  return (crc ^ 0xffffffff) >>> 0;
}
function chunk(type, data) {
  const length = Buffer.alloc(4);
  length.writeUInt32BE(data.length);
  const typed = Buffer.concat([Buffer.from(type, 'ascii'), data]);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(typed));
  return Buffer.concat([length, typed, crc]);
}
function png(red, green, blue) {
  const header = Buffer.alloc(13);
  header.writeUInt32BE(1, 0); header.writeUInt32BE(1, 4);
  header[8] = 8; header[9] = 2; // 8-bit RGB
  const raw = Buffer.from([0, red, green, blue]); // filter 0 + one pixel
  return Buffer.concat([
    Buffer.from('89504e470d0a1a0a', 'hex'),
    chunk('IHDR', header),
    chunk('IDAT', deflateSync(raw)),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}
const PNG1 = png(255, 0, 0);
const PNG2 = png(0, 0, 255);
// JPEG magic bytes with a PNG body: the mismatch the receiver must refuse.
const JPEG = Buffer.concat([Buffer.from('ffd8ffe0', 'hex'), Buffer.from('not-really-a-jpeg')]);

const browser = await chromium.launch({ channel: 'msedge', headless: true });

/** Signs in through the real Keycloak screen and returns that session's token. */
async function signIn(username) {
  const context = await browser.newContext();
  const page = await context.newPage();
  let token;
  page.on('response', async (response) => {
    if (response.url().includes('/protocol/openid-connect/token') && response.request().method() === 'POST') {
      token = (await response.json().catch(() => null))?.access_token;
    }
  });
  await page.goto('http://localhost:5173/');
  await page.getByRole('button', { name: /Sign in/ }).first().click();
  await page.waitForURL(/localhost:8080\/realms\/quizarena/);
  await page.fill('#username', username);
  await page.fill('#password', env.QUIZARENA_DEMO_PASSWORD);
  await page.click('#kc-login');
  await page.waitForURL(/localhost:5173/);
  await page.locator('.player-name').waitFor();
  await context.close();
  return token;
}

const identity = 'http://localhost:5101';

/** A picture needs a profile first: the contract answers 404 for "no profile" and "no picture" alike. */
async function ensureProfile(token) {
  const response = await fetch(`${identity}/api/users/me`, {
    method: 'PUT',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ displayName: 'Journey Player' }),
  });
  return response.status;
}
async function call(token, method, path, body, contentType) {
  const response = await fetch(`${identity}${path}`, {
    method,
    headers: { Authorization: `Bearer ${token}`, ...(body ? { 'Content-Type': contentType } : {}) },
    body: body ?? undefined,
  });
  const type = response.headers.get('content-type') ?? '';
  return {
    status: response.status,
    type,
    cache: response.headers.get('cache-control'),
    nosniff: response.headers.get('x-content-type-options'),
    bytes: type.startsWith('image/') ? Buffer.from(await response.arrayBuffer()) : undefined,
    json: type.includes('json') ? await response.json().catch(() => undefined) : undefined,
  };
}

try {
  const deviceA = await signIn('player-a');
  const deviceB = await signIn('player-a');
  const other = await signIn('player-b');
  check('Two independent sessions for one account, plus a third account', Boolean(deviceA && deviceB && other));
  check('Device A and device B hold different tokens', deviceA !== deviceB);

  const profileA = await ensureProfile(deviceA);
  const profileOther = await ensureProfile(other);
  check('Both accounts have a profile before any picture work', profileA === 200 && profileOther === 200,
    `a=${profileA} other=${profileOther}`);

  // The third account is the isolation reference. A first run finds no picture; a rerun finds its own.
  // Record that state instead of assuming 404, so the same data can be reused (#181 review).
  const otherMetaBefore = await call(other, 'GET', '/api/users/me');
  const otherPictureBefore = otherMetaBefore.json?.picture ?? null;
  const otherBytesBefore = await call(other, 'GET', '/api/users/me/picture');
  check('The third account starts from a known picture state', [200, 404].includes(otherBytesBefore.status),
    `status=${otherBytesBefore.status} version=${otherPictureBefore?.version ?? 'none'}`);
  if (otherBytesBefore.status === 404) {
    check('An account with no picture gets 404, not an error', true, 'status=404');
  } else {
    console.log(`NOTE  Third account already owns a picture (version ${otherPictureBefore?.version}); the 404 case ran on an earlier run, and isolation is asserted against its own state instead`);
  }

  const upload = await call(deviceA, 'PUT', '/api/users/me/picture', PNG1, 'image/png');
  check('A uploads a PNG and the profile comes back with its metadata',
    upload.status === 200 && upload.json?.picture?.contentType === 'image/png' && Number.isInteger(upload.json?.picture?.version),
    `status=${upload.status} contentType=${upload.json?.picture?.contentType} version=${upload.json?.picture?.version}`);
  const uploaded = upload.json?.picture;

  const readB = await call(deviceB, 'GET', '/api/users/me/picture');
  check('B retrieves the same bytes without sharing a session',
    readB.status === 200 && digest(readB.bytes) === digest(PNG1), `status=${readB.status} hash=${readB.bytes ? digest(readB.bytes) : '-'}`);
  check('The bytes are private and never stored by a shared cache',
    readB.cache === 'private, no-store' && readB.nosniff === 'nosniff', `cache=${readB.cache} nosniff=${readB.nosniff}`);

  const metaB = await call(deviceB, 'GET', '/api/users/me');
  check('B reads the same picture reference A was given, not just the same bytes',
    metaB.status === 200 && metaB.json?.picture?.version === uploaded?.version &&
      metaB.json?.picture?.contentType === uploaded?.contentType &&
      Boolean(metaB.json?.picture?.updatedAt),
    `version=${metaB.json?.picture?.version} expected=${uploaded?.version} contentType=${metaB.json?.picture?.contentType}`);

  const replace = await call(deviceA, 'PUT', '/api/users/me/picture', PNG2, 'image/png');
  check('A replaces the picture and the version increments',
    replace.status === 200 && replace.json?.picture?.version === uploaded?.version + 1,
    `version=${uploaded?.version} -> ${replace.json?.picture?.version}`);
  const replaced = replace.json?.picture;

  const afterReplace = await call(deviceB, 'GET', '/api/users/me/picture');
  check('B sees the replacement, so the store is shared rather than per-device',
    afterReplace.status === 200 && digest(afterReplace.bytes) === digest(PNG2));
  const metaAfterReplace = await call(deviceB, 'GET', '/api/users/me');
  check('B sees the replacement reference too, not only the bytes',
    metaAfterReplace.json?.picture?.version === replaced?.version &&
      metaAfterReplace.json?.picture?.contentType === replaced?.contentType,
    `version=${metaAfterReplace.json?.picture?.version} expected=${replaced?.version}`);

  // Isolation is "A's writes did not move the third account", which holds whether that account has a
  // picture of its own or none at all.
  const otherBytesAfterA = await call(other, 'GET', '/api/users/me/picture');
  const otherMetaAfterA = await call(other, 'GET', '/api/users/me');
  check("A's uploads did not change the third account's picture",
    otherBytesAfterA.status === otherBytesBefore.status &&
      (otherBytesBefore.status !== 200 || digest(otherBytesAfterA.bytes) === digest(otherBytesBefore.bytes)) &&
      JSON.stringify(otherMetaAfterA.json?.picture ?? null) === JSON.stringify(otherPictureBefore),
    `before=${otherBytesBefore.status}/${otherPictureBefore?.version ?? 'none'} after=${otherBytesAfterA.status}/${otherMetaAfterA.json?.picture?.version ?? 'none'}`);

  const metaABeforeThirdWrite = await call(deviceA, 'GET', '/api/users/me');
  const expectedOtherVersion = otherPictureBefore ? otherPictureBefore.version + 1 : 1;
  const thirdReplace = await call(other, 'PUT', '/api/users/me/picture', PNG1, 'image/png');
  check("A third account can only replace its own picture",
    thirdReplace.status === 200 &&
      thirdReplace.json?.picture?.version === expectedOtherVersion &&
      thirdReplace.json?.picture?.contentType === 'image/png',
    `status=${thirdReplace.status} version=${thirdReplace.json?.picture?.version} expected=${expectedOtherVersion}`);

  const metaAAfterThirdWrite = await call(deviceA, 'GET', '/api/users/me');
  check("The third account's upload did not move A's picture reference either",
    metaAAfterThirdWrite.json?.picture?.version === metaABeforeThirdWrite.json?.picture?.version &&
      metaAAfterThirdWrite.json?.picture?.updatedAt === metaABeforeThirdWrite.json?.picture?.updatedAt,
    `version=${metaAAfterThirdWrite.json?.picture?.version} updatedAt=${metaAAfterThirdWrite.json?.picture?.updatedAt}`);

  const stillMine = await call(deviceA, 'GET', '/api/users/me/picture');

  check("The third account's upload did not touch A's picture bytes", digest(stillMine.bytes) === digest(PNG2));


  const unauthenticated = await fetch(`${identity}/api/users/me/picture`);
  check('The route refuses an unauthenticated read', unauthenticated.status === 401, `status=${unauthenticated.status}`);

  const wrongType = await call(deviceA, 'PUT', '/api/users/me/picture', Buffer.from('not an image'), 'text/plain');
  check('An unsupported content type is refused', wrongType.status === 415, `status=${wrongType.status}`);
  const mismatched = await call(deviceA, 'PUT', '/api/users/me/picture', JPEG, 'image/png');
  check('Magic bytes that do not match the declared type are refused with 400',
    mismatched.status === 400, `status=${mismatched.status}`);
  const tooBig = await call(deviceA, 'PUT', '/api/users/me/picture', Buffer.alloc(2_097_153, 1), 'image/png');
  check('One byte over the 2 MiB limit is refused', tooBig.status === 413, `status=${tooBig.status}`);
  const kept = await call(deviceA, 'GET', '/api/users/me/picture');
  check('A rejected upload keeps the previous picture', digest(kept.bytes) === digest(PNG2));
} catch (error) {
  check('Picture journey run', false, error.message.split('\n')[0]);
}

await browser.close();
console.log(`\n${results.filter(Boolean).length}/${results.length} checks passed`);
process.exit(results.every(Boolean) ? 0 : 1);
