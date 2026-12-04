// SEC-09 (#178): signing out on one device must not end the other device's session, and the signed-out
// page must stop reading the private picture. Two browser contexts, one account. Needs the stack from
// scripts/start-milestone3.ps1 and Microsoft Edge. Secrets come from .env and are never printed.
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { chromium } from 'playwright-core';

const root = fileURLToPath(new URL('../..', import.meta.url));
const env = Object.fromEntries(readFileSync(`${root}/.env`, 'utf8').split(/\r?\n/)
  .filter((line) => /^[A-Z_]+=/.test(line)).map((line) => [line.slice(0, line.indexOf('=')), line.slice(line.indexOf('=') + 1)]));

const results = [];
const check = (name, ok, detail = '') => { results.push(ok); console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${detail ? ' - ' + detail : ''}`); };
const note = (name, detail) => console.log(`NOTE  ${name} - ${detail}`);
const digest = (bytes) => (bytes ? createHash('sha256').update(Buffer.from(bytes)).digest('hex').slice(0, 16) : 'missing');

const app = 'http://localhost:5173';
const identity = 'http://localhost:5101';
const browser = await chromium.launch({ channel: 'msedge', headless: true });

async function signIn(label) {
  const context = await browser.newContext();
  const page = await context.newPage();
  const state = { token: undefined, pictureReadsAfterSignOut: 0, signedOutAt: 0 };
  page.on('response', async (response) => {
    if (response.url().includes('/protocol/openid-connect/token') && response.request().method() === 'POST') {
      state.token = (await response.json().catch(() => null))?.access_token;
    }
  });
  page.on('request', (request) => {
    if (state.signedOutAt && request.url().includes('/api/users/me/picture')) state.pictureReadsAfterSignOut += 1;
  });

  await page.goto(app);
  await page.getByRole('button', { name: /Sign in/ }).first().click();
  await page.waitForURL(/localhost:8080\/realms\/quizarena/);
  await page.fill('#username', 'player-a');
  await page.fill('#password', env.QUIZARENA_DEMO_PASSWORD);
  await page.click('#kc-login');
  await page.waitForURL(/localhost:5173/);
  await page.locator('.player-name').waitFor();
  console.log(`${label}: signed in`);
  return { context, page, state };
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
    bytes: type.startsWith('image/') ? Buffer.from(await response.arrayBuffer()) : undefined,
  };
}

try {
  const a = await signIn('device A');
  const b = await signIn('device B');
  check('Two separate browser contexts signed in as the same account', Boolean(a.state.token && b.state.token) && a.state.token !== b.state.token);

  // A picture has to exist so B has something to read after A leaves.
  await fetch(`${identity}/api/users/me`, {
    method: 'PUT',
    headers: { Authorization: `Bearer ${a.state.token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ displayName: 'Sign-out journey' }),
  });
  const beforeSignOut = await call(a.state.token, 'GET', '/api/users/me/picture');
  if (beforeSignOut.status !== 200) {
    const png = Buffer.from('89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c4890000000a49444154789c6360000002000154a24f5e0000000049454e44ae426082', 'hex');
    const uploaded = await fetch(`${identity}/api/users/me/picture`, {
      method: 'PUT',
      headers: { Authorization: `Bearer ${a.state.token}`, 'Content-Type': 'image/png' },
      body: png,
    });
    check('A has a picture before signing out', uploaded.status === 200 || uploaded.status === 204, `status=${uploaded.status}`);
  } else {
    check('A has a picture before signing out', true, `status=200 hash=${digest(beforeSignOut.bytes)}`);
  }
  const stored = await call(a.state.token, 'GET', '/api/users/me/picture');

  // A signs out through the UI, not by dropping a token.
  a.state.signedOutAt = Date.now();
  await a.page.locator('#main').getByRole('button', { name: 'Sign out' }).click();
  await a.page.getByRole('button', { name: 'Sign in' }).first().waitFor({ timeout: 20000 });
  check("A's page is anonymous after sign-out", true, 'sign-in button visible');

  await a.page.goto(`${app}/profile`);
  await a.page.waitForTimeout(1500);
  const aStillSignedIn = await a.page.locator('.player-name').count();
  check("A's profile route now asks for sign-in", aStillSignedIn === 0);

  await a.page.waitForTimeout(1500);
  check("A's page makes no picture requests after sign-out", a.state.pictureReadsAfterSignOut === 0,
    `requests=${a.state.pictureReadsAfterSignOut}`);

  // B never signed in again: its session and its access to the private picture must survive A's sign-out.
  const afterSignOutB = await call(b.state.token, 'GET', '/api/users/me/picture');
  check('B still reads the picture with 200 and the same bytes', afterSignOutB.status === 200 && digest(afterSignOutB.bytes) === digest(stored.bytes),
    `status=${afterSignOutB.status} hash=${digest(afterSignOutB.bytes)}`);
  const bPageStillIn = await b.page.locator('.player-name').count();
  check('B is still signed in in its own browser context', bPageStillIn > 0);

  // Recorded, not hidden: Keycloak logout ends the SSO session, it does not revoke an issued access token.
  const staleToken = await call(a.state.token, 'GET', '/api/users/me/picture');
  if (staleToken.status === 200) {
    note('Residual (SEC-09)', "A's token issued before sign-out is still accepted until it expires; only the browser session ended");
  } else {
    check("A's pre-sign-out token is already rejected", staleToken.status === 401, `status=${staleToken.status}`);
  }
} catch (error) {
  check('Two-device sign-out run', false, error.message.split('\n')[0]);
}

await browser.close();
console.log(`\n${results.filter(Boolean).length}/${results.length} checks passed`);
process.exit(results.every(Boolean) ? 0 : 1);
