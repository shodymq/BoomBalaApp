// Regression tests for the admin session store (SEC-R1-03, PR70-B1).
// Run: npm test. No new dependencies: node:test + the already-installed vite
// (ssrLoadModule) load the real TypeScript store; fetch is stubbed per test.
import assert from 'node:assert/strict';
import { after, before, beforeEach, test } from 'node:test';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

import { createServer } from 'vite';
import { createPinia, setActivePinia } from 'pinia';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const STORAGE_KEY = 'star-kids.admin.session';

let server;
let mod;

class MemoryStorage {
  data = new Map();
  getItem(k) { return this.data.has(k) ? this.data.get(k) : null; }
  setItem(k, v) { this.data.set(k, String(v)); }
  removeItem(k) { this.data.delete(k); }
}

const user = (id) => ({ id, email: `u${id}@example.test`, full_name: `U${id}`, role: 'admin' });
const auth = (n) => ({ access_token: `ACC${n}`, refresh_token: `REF${n}`, user: user(n) });
const json = (body, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } });

// Route table: path suffix -> handler(request) => Response | Promise<Response>.
let handlers;
let calls;

function deferred() {
  let resolve;
  const promise = new Promise((r) => { resolve = r; });
  return { promise, resolve };
}

before(async () => {
  server = await createServer({
    root, logLevel: 'error', server: { middlewareMode: true }, appType: 'custom',
  });
  mod = await server.ssrLoadModule('/src/features/auth/stores/useSessionStore.ts');
});

after(async () => { await server.close(); });

beforeEach(() => {
  globalThis.window = { localStorage: new MemoryStorage() };
  globalThis.localStorage = globalThis.window.localStorage;
  setActivePinia(createPinia());
  calls = [];
  handlers = {};
  globalThis.fetch = async (url, init = {}) => {
    const path = String(url).replace(/^.*\/admin\/auth/, '');
    const headers = new Headers(init.headers);
    calls.push({ path, auth: headers.get('Authorization'), body: init.body });
    const handler = handlers[path];
    if (!handler) throw new Error(`unexpected request ${path}`);
    return handler({ init, headers });
  };
});

const persisted = () => globalThis.window.localStorage.getItem(STORAGE_KEY);
const seedPersisted = (n) =>
  globalThis.window.localStorage.setItem(
    STORAGE_KEY,
    JSON.stringify({ accessToken: `ACC${n}`, refreshToken: `REF${n}`, currentUser: user(n) }),
  );
const logoutCalls = () => calls.filter((c) => c.path === '/logout');
const settle = () => new Promise((r) => setTimeout(r, 0));

test('logout revokes the server session with the access token', async () => {
  handlers['/login'] = () => json(auth(1));
  handlers['/logout'] = () => new Response(null, { status: 204 });
  const store = mod.useSessionStore();
  await store.signIn('a@example.test', 'pw');
  assert.equal(store.isAuthenticated, true);

  const pending = store.signOut();
  assert.equal(store.accessToken, '', 'local state cleared synchronously');
  assert.equal(persisted(), null);
  assert.equal(await pending, true);
  assert.deepEqual(logoutCalls().map((c) => c.auth), ['Bearer ACC1']);
});

test('logout: already-invalid token counts as revoked', async () => {
  handlers['/login'] = () => json(auth(1));
  handlers['/logout'] = () => json({ error: { message: 'x' } }, 401);
  const store = mod.useSessionStore();
  await store.signIn('a@example.test', 'pw');
  assert.equal(await store.signOut(), true);
  assert.equal(store.errorMessage, '');
});

test('logout offline: signed out locally, notice shown, not revoked', async () => {
  handlers['/login'] = () => json(auth(1));
  handlers['/logout'] = () => { throw new TypeError('Failed to fetch'); };
  const store = mod.useSessionStore();
  await store.signIn('a@example.test', 'pw');
  assert.equal(await store.signOut(), false);
  assert.equal(store.isAuthenticated, false);
  assert.equal(persisted(), null);
  assert.notEqual(store.errorMessage, '');
});

test('logout hang: aborted after the bound, still signed out', async () => {
  handlers['/login'] = () => json(auth(1));
  handlers['/logout'] = ({ init }) =>
    new Promise((_, reject) =>
      init.signal.addEventListener('abort', () => reject(new DOMException('aborted', 'AbortError'))));
  const store = mod.useSessionStore();
  await store.signIn('a@example.test', 'pw');
  const started = Date.now();
  assert.equal(await store.signOut(), false);
  assert.ok(Date.now() - started >= 4900 && Date.now() - started < 8000);
  assert.equal(store.isAuthenticated, false);
});

test('late refresh response after logout does not revive the session and is revoked', async () => {
  handlers['/login'] = () => json(auth(1));
  const gate = deferred();
  handlers['/refresh'] = () => gate.promise;
  handlers['/logout'] = () => new Response(null, { status: 204 });
  const store = mod.useSessionStore();
  await store.signIn('a@example.test', 'pw');

  const refresh = store.refreshSession();
  const refreshOutcome = refresh.then(() => 'ok', (e) => e);
  await settle();
  await store.signOut();
  gate.resolve(json(auth(2))); // server rotated the tokens after we logged out
  const outcome = await refreshOutcome;

  assert.ok(outcome instanceof mod.StaleSessionError);
  assert.equal(store.accessToken, '');
  assert.equal(store.isAuthenticated, false);
  assert.equal(persisted(), null);
  await settle();
  assert.ok(logoutCalls().some((c) => c.auth === 'Bearer ACC2'), 'orphan session revoked');
});

test('late login response after logout is not adopted and is revoked', async () => {
  const gate = deferred();
  handlers['/login'] = () => gate.promise;
  handlers['/logout'] = () => new Response(null, { status: 204 });
  const store = mod.useSessionStore();

  const login = store.signIn('a@example.test', 'pw').then(() => 'ok', (e) => e);
  await settle();
  await store.signOut();
  gate.resolve(json(auth(1)));
  assert.ok((await login) instanceof mod.StaleSessionError);
  assert.equal(store.isAuthenticated, false);
  assert.equal(store.isLoading, false);
  assert.equal(persisted(), null);
  await settle();
  assert.ok(logoutCalls().some((c) => c.auth === 'Bearer ACC1'));
});

test('late refresh for account A cannot overwrite account B after re-login', async () => {
  const refreshGate = deferred();
  let loginCount = 0;
  handlers['/login'] = () => json(auth(++loginCount === 1 ? 1 : 3));
  handlers['/refresh'] = () => refreshGate.promise;
  handlers['/logout'] = () => new Response(null, { status: 204 });
  const store = mod.useSessionStore();
  await store.signIn('a@example.test', 'pw');

  const refresh = store.refreshSession().then(() => 'ok', (e) => e);
  await settle();
  await store.signOut();
  await store.signIn('b@example.test', 'pw'); // account B -> ACC3/REF3
  refreshGate.resolve(json(auth(2)));          // A's late rotation
  assert.ok((await refresh) instanceof mod.StaleSessionError);

  assert.equal(store.accessToken, 'ACC3');
  assert.equal(JSON.parse(persisted()).refreshToken, 'REF3');
  assert.equal(store.currentUser.id, 3);
  assert.equal(JSON.parse(persisted()).accessToken, 'ACC3');
});

test('late failed refresh for A does not clear B', async () => {
  const refreshGate = deferred();
  handlers['/login'] = () => json(auth(3));
  handlers['/refresh'] = () => refreshGate.promise;
  handlers['/logout'] = () => new Response(null, { status: 204 });
  seedPersisted(1);
  const store = mod.useSessionStore();
  handlers['/current-user'] = () => json({ error: { message: 'expired' } }, 401);
  const init = store.initialize(); // restore: current-user 401 -> refresh (pending)
  await settle(); await settle();
  await store.signOut();
  await store.signIn('b@example.test', 'pw');
  refreshGate.resolve(json({ error: { message: 'revoked' } }, 401));
  await init;
  assert.equal(store.accessToken, 'ACC3');
  assert.equal(store.isAuthenticated, true);
  assert.equal(JSON.parse(persisted()).refreshToken, 'REF3');
});

test('restore finishing after logout does not restore the session', async () => {
  const gate = deferred();
  seedPersisted(1);
  handlers['/current-user'] = () => gate.promise;
  handlers['/logout'] = () => new Response(null, { status: 204 });
  const store = mod.useSessionStore();
  const init = store.initialize();
  await settle();
  await store.signOut();
  gate.resolve(json(user(1)));
  await init;
  assert.equal(store.isAuthenticated, false);
  assert.equal(store.accessToken, '');
  assert.equal(persisted(), null);
});

test('concurrent refreshes share one request', async () => {
  handlers['/login'] = () => json(auth(1));
  handlers['/refresh'] = async () => json(auth(2));
  const store = mod.useSessionStore();
  await store.signIn('a@example.test', 'pw');
  await Promise.all([store.refreshSession(), store.refreshSession()]);
  assert.equal(calls.filter((c) => c.path === '/refresh').length, 1);
  assert.equal(store.accessToken, 'ACC2');
});
