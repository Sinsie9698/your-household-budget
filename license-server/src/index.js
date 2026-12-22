// Your Household Budget license server (Cloudflare Worker).
//   /d/KEY            the download page you send to a buyer
//   /download/KEY     the installer, only for a valid key
//   /admin            create, turn off and look after licenses (password)
//   /api/...          used by the app itself
// Settings live in Cloudflare, never in this file: ADMIN_PASSWORD, SIGNING_KEY, GITHUB_TOKEN (secrets), GITHUB_REPO, the database DB.
import { adminPage, downloadPage, messagePage } from './pages.js';

const utf8 = new TextEncoder();
const ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';   // no I, L, O, 0 or 1
const b64 = (buf) => btoa(String.fromCharCode(...new Uint8Array(buf))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const unb64 = (s) => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), c => c.charCodeAt(0));
const now = () => new Date().toISOString();
const json = (o, status = 200) => new Response(JSON.stringify(o), { status, headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' } });
const html = (s, status = 200) => new Response(s, { status, headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store', 'referrer-policy': 'no-referrer', 'x-robots-tag': 'noindex', 'x-frame-options': 'DENY' } });
const text = (v, max) => String(v ?? '').trim().slice(0, max);

export function newKey() {   // 20 random characters, about 99 bits, so keys can't be guessed
  let s = '';
  while (s.length < 20) for (const b of crypto.getRandomValues(new Uint8Array(32))) if (b < 248 && s.length < 20) s += ALPHABET[b % 31];
  return 'YHB-' + s.match(/.{5}/g).join('-');
}
export function cleanKey(v) {   // forgives spaces, lower case and missing dashes
  const s = String(v ?? '').toUpperCase().replace(/[^A-Z0-9]/g, '').replace(/^YHB/, '');
  return s.length === 20 ? 'YHB-' + s.match(/.{5}/g).join('-') : '';
}

/* ---- signed license: proves to the app, even offline, that this key was unlocked on this PC ---- */
let signer = null, checker = null;
async function keys(env) {
  if (!signer) {
    const jwk = JSON.parse(env.SIGNING_KEY), alg = { name: 'ECDSA', namedCurve: 'P-256' };
    signer = await crypto.subtle.importKey('jwk', { ...jwk, key_ops: ['sign'] }, alg, false, ['sign']);
    checker = await crypto.subtle.importKey('jwk', { kty: jwk.kty, crv: jwk.crv, x: jwk.x, y: jwk.y, key_ops: ['verify'] }, alg, false, ['verify']);
  }
}
const ECDSA = { name: 'ECDSA', hash: 'SHA-256' };
async function sign(env, payload) {
  await keys(env); const body = b64(utf8.encode(JSON.stringify(payload)));
  return body + '.' + b64(await crypto.subtle.sign(ECDSA, signer, utf8.encode(body)));
}
async function readToken(env, req) {
  try {
    await keys(env); const [body, sig] = (req.headers.get('authorization') || '').replace(/^Bearer /, '').split('.');
    if (!await crypto.subtle.verify(ECDSA, checker, unb64(sig), utf8.encode(body))) return null;
    return JSON.parse(new TextDecoder().decode(unb64(body)));
  } catch { return null; }
}
const getLicense = (env, key) => key ? env.DB.prepare('SELECT * FROM licenses WHERE key = ?').bind(key).first() : null;

// a copy that was unlocked before: is it still allowed? '' or the reason it isn't
async function tokenProblem(env, t, version) {
  if (!t) return 'bad-license';
  const lic = await getLicense(env, t.key);
  if (!lic) return 'unknown-key';
  if (lic.revoked) return 'revoked';
  const r = await env.DB.prepare('UPDATE pcs SET last = ?, version = ? WHERE key = ? AND pc = ?').bind(now(), text(version, 20), t.key, t.pc).run();
  return r.meta.changes ? '' : 'removed';
}

/* ---- the installer: newest release in the private GitHub repo ---- */
let latest = null, latestAt = 0;
async function newest(env) {
  if (latest && Date.now() - latestAt < 300000) return latest;
  const r = await fetch(`${env.GITHUB_API || 'https://api.github.com'}/repos/${env.GITHUB_REPO}/releases/latest`, { headers: gh(env, 'application/vnd.github+json') });
  if (!r.ok) { console.log('GitHub answered', r.status); if (latest) return latest; throw new Error('github-' + r.status); }
  const rel = await r.json(), a = (rel.assets || []).find(x => /Setup.*\.exe$/i.test(x.name));
  latest = { version: String(rel.tag_name).replace(/^v/i, ''), notes: rel.body || '', name: a?.name || '', size: a?.size || 0, url: a?.url || '' }; latestAt = Date.now();
  return latest;
}
const gh = (env, accept) => ({ accept, 'user-agent': 'YourHouseholdBudget-licenses', ...(env.GITHUB_TOKEN ? { authorization: 'Bearer ' + env.GITHUB_TOKEN } : {}) });
async function installer(env) {
  const v = await newest(env); if (!v.url) throw new Error('no-installer');
  let r = await fetch(v.url, { headers: gh(env, 'application/octet-stream'), redirect: 'manual' });
  if (r.status >= 300 && r.status < 400) r = await fetch(r.headers.get('location'), { headers: { 'user-agent': 'YourHouseholdBudget-licenses' } });   // GitHub's own short-lived link; the token isn't sent there
  if (!r.ok || !r.body) throw new Error('github-file-' + r.status);
  const h = { 'content-type': 'application/octet-stream', 'content-disposition': `attachment; filename="${v.name.replace(/[^\w.-]/g, '')}"`, 'cache-control': 'no-store' };
  if (!v.size) return new Response(r.body, { headers: h });
  const { readable, writable } = new FixedLengthStream(v.size);   // sends the size, so the app and the browser can show progress
  r.body.pipeTo(writable).catch(() => {});
  return new Response(readable, { headers: h });
}

/* ---- admin ---- */
async function isAdmin(env, req) {
  const given = (req.headers.get('authorization') || '').replace(/^Bearer /, ''); if (!env.ADMIN_PASSWORD || !given) return false;
  const [a, b] = await Promise.all([given, b64(utf8.encode(env.ADMIN_PASSWORD))].map(s => crypto.subtle.digest('SHA-256', utf8.encode(s))));
  const x = new Uint8Array(a), y = new Uint8Array(b); let d = 0; for (let i = 0; i < x.length; i++) d |= x[i] ^ y[i];
  return d === 0;
}
async function admin(env, req, what) {
  if (!await isAdmin(env, req)) { await new Promise(r => setTimeout(r, 1000)); return json({ ok: false, error: 'password' }, 401); }
  const o = await req.json().catch(() => ({})), key = cleanKey(o.key);
  if (what === 'list') {
    const [l, p] = await env.DB.batch([env.DB.prepare('SELECT * FROM licenses ORDER BY created DESC'), env.DB.prepare('SELECT * FROM pcs ORDER BY first')]);
    const by = {}; for (const x of p.results) (by[x.key] ||= []).push(x);
    let release = null; try { const v = await newest(env); release = { version: v.version, hasInstaller: !!v.url }; } catch (e) { release = { error: e.message }; }
    return json({ ok: true, release, licenses: l.results.map(x => ({ ...x, pcs: by[x.key] || [] })) });
  }
  if (what === 'create') {
    const name = text(o.name, 80); if (!name) return json({ ok: false, error: 'name' }, 400);
    const k = newKey(); await env.DB.prepare('INSERT INTO licenses (key, name, email, note, pc_limit, created) VALUES (?, ?, ?, ?, ?, ?)').bind(k, name, text(o.email, 120), text(o.note, 300), limit(o.limit), now()).run();
    return json({ ok: true, key: k });
  }
  if (!await getLicense(env, key)) return json({ ok: false, error: 'unknown-key' }, 404);
  if (what === 'revoke') await env.DB.prepare('UPDATE licenses SET revoked = ? WHERE key = ?').bind(o.on ? 1 : 0, key).run();
  else if (what === 'limit') await env.DB.prepare('UPDATE licenses SET pc_limit = ? WHERE key = ?').bind(limit(o.limit), key).run();
  else if (what === 'free-pc') await env.DB.prepare('DELETE FROM pcs WHERE key = ? AND pc = ?').bind(key, text(o.pc, 64)).run();
  else return json({ ok: false, error: 'not-found' }, 404);
  return json({ ok: true });
}
const limit = (n) => Math.min(50, Math.max(1, Math.round(+n) || 2));

export default {
  async fetch(req, env) {
    const u = new URL(req.url), p = u.pathname, post = req.method === 'POST', get = req.method === 'GET'; let m;
    try {
      if (get && p === '/admin') return html(adminPage());
      if (get && (m = p.match(/^\/(d|download)\/([^/]{1,60})$/))) {
        const lic = await getLicense(env, cleanKey(decodeURIComponent(m[2])));
        if (!lic) return html(messagePage('This link isn\'t valid', 'Check that you copied all of it from your message.'), 404);
        if (lic.revoked) return html(messagePage('This license has been turned off', 'Reply to the message it came in if you think that\'s a mistake.'), 403);
        if (m[1] === 'd') { let v = null; try { v = await newest(env); } catch {} return html(downloadPage(lic, v)); }
        const res = await installer(env);
        await env.DB.prepare('UPDATE licenses SET downloads = downloads + 1 WHERE key = ?').bind(lic.key).run();
        return res;
      }
      if (get && p === '/health') { await env.DB.prepare('SELECT 1 FROM licenses LIMIT 1').all(); await keys(env); return json({ ok: true, admin: !!env.ADMIN_PASSWORD, github: !!env.GITHUB_TOKEN }); }
      if (post && p === '/api/activate') {
        const o = await req.json().catch(() => ({})), pc = text(o.pc, 64), lic = await getLicense(env, cleanKey(o.key));
        if (!/^[0-9a-f]{32}$/.test(pc)) return json({ ok: false, error: 'bad-request' }, 400);
        if (!lic) return json({ ok: false, error: 'unknown-key' });
        if (lic.revoked) return json({ ok: false, error: 'revoked' });
        const t = now(), label = text(o.label, 60), version = text(o.version, 20);
        // one statement, so two PCs unlocking at the same moment can't slip past the limit
        const r = await env.DB.prepare(`INSERT INTO pcs (key, pc, label, first, last, version) SELECT ?1, ?2, ?3, ?4, ?4, ?5
          WHERE EXISTS (SELECT 1 FROM pcs WHERE key = ?1 AND pc = ?2) OR (SELECT COUNT(*) FROM pcs WHERE key = ?1) < ?6
          ON CONFLICT (key, pc) DO UPDATE SET label = ?3, last = ?4, version = ?5`).bind(lic.key, pc, label, t, version, lic.pc_limit).run();
        if (!r.meta.changes) return json({ ok: false, error: 'limit', limit: lic.pc_limit });
        return json({ ok: true, token: await sign(env, { key: lic.key, name: lic.name, pc, at: t }) });
      }
      if (post && (m = p.match(/^\/api\/(latest|installer|release-pc)$/))) {
        const t = await readToken(env, req), bad = await tokenProblem(env, t, req.headers.get('x-app-version'));
        if (bad) return json({ ok: false, error: bad }, m[1] === 'installer' ? 403 : 200);
        if (m[1] === 'installer') return await installer(env);
        if (m[1] === 'release-pc') { await env.DB.prepare('DELETE FROM pcs WHERE key = ? AND pc = ?').bind(t.key, t.pc).run(); return json({ ok: true }); }
        const v = await newest(env); return json({ ok: true, latest: v.version, notes: v.notes, canInstall: !!v.url });
      }
      if (post && (m = p.match(/^\/api\/admin\/([a-z-]+)$/))) return await admin(env, req, m[1]);
      return html(messagePage('Your Household Budget', 'Open the link from your purchase message to download.'), 404);
    } catch (e) {
      console.log('Error', p.replace(/YHB-[^/]+/, 'KEY'), e.message);
      return p.startsWith('/api/') ? json({ ok: false, error: 'server' }, 502) : html(messagePage('The download isn\'t available right now', 'Try again in a few minutes.'), 502);
    }
  },
};
