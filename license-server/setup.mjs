// Puts the license server online and points the app at it. Safe to run again: it keeps the same signing key, database and licenses.
//   node setup.mjs
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import { spawnSync } from 'node:child_process'; import { fileURLToPath } from 'node:url'; import readline from 'node:readline';

const here = path.dirname(fileURLToPath(import.meta.url)); process.chdir(here);
const NAME = 'your-household-budget-licenses', APP = path.join(here, '..', 'app', 'license.ps1');
const KEYDIR = path.join(process.env.APPDATA || os.homedir(), 'Your Household Budget Licensing'), KEYFILE = path.join(KEYDIR, 'signing-key.json');
const WRANGLER = process.env.YHB_WRANGLER || 'npx --yes wrangler@4';
const env = { ...process.env, WRANGLER_SEND_METRICS: 'false' };
const say = (s) => console.log('\n' + s), stop = (s) => { console.log('\nStopped: ' + s); process.exit(1); };
// see: shows wrangler's own questions; get: reads its answer; send: passes a secret without putting it on the command line
const see = (a, extra = {}) => spawnSync(`${WRANGLER} ${a}`, { shell: true, stdio: 'inherit', env: { ...env, ...extra } }).status === 0;
const get = (a) => { const r = spawnSync(`${WRANGLER} ${a}`, { shell: true, encoding: 'utf8', env }); return { ok: r.status === 0, out: (r.stdout || '') + (r.stderr || ''), std: r.stdout || '' }; };
const send = (name, value) => { const r = spawnSync(`${WRANGLER} secret put ${name}`, { shell: true, encoding: 'utf8', env, input: value }); if (r.status !== 0) stop(`Cloudflare didn't accept ${name}.\n${r.stderr || r.stdout}`); };
const ask = (q, hidden) => new Promise(done => { const rl = readline.createInterface({ input: process.stdin, output: process.stdout, terminal: true }); let quiet = false; const w = rl._writeToOutput.bind(rl); rl._writeToOutput = (s) => { if (!quiet) w(s); }; rl.question(q, a => { rl.close(); if (hidden) console.log(); done(a.trim()); }); quiet = !!hidden; });

say('1 of 5  Sign in to Cloudflare');
if (/not authenticated|not logged in/i.test(get('whoami').out) && !see('login')) stop('the Cloudflare sign-in didn\'t finish. Run this again.');

say('2 of 5  License database');
const findDb = () => { try { const s = get('d1 list --json').std; return JSON.parse(s.slice(s.indexOf('['))).find(d => d.name === NAME)?.uuid || ''; } catch { return ''; } };
let db = findDb(); if (!db) { const r = get(`d1 create ${NAME}`); db = findDb(); if (!db) stop('the database could not be created.\n' + r.out); }
fs.writeFileSync('wrangler.toml', fs.readFileSync('wrangler.toml', 'utf8').replace(/^database_id = ".*"/m, `database_id = "${db}"`));
{ const r = get(`d1 execute ${NAME} --remote --yes --file schema.sql`); if (!r.ok) stop('the database could not be set up.\n' + r.out); }
console.log('Ready');

say('3 of 5  Put the license server online');
const outFile = path.join(os.tmpdir(), `yhb-wrangler-${process.pid}.ndjson`);
if (!see('deploy', { WRANGLER_OUTPUT_FILE_PATH: outFile })) stop('the license server could not be put online. The message above says why.');
let url = ''; try { for (const l of fs.readFileSync(outFile, 'utf8').split('\n').filter(Boolean)) { const o = JSON.parse(l); if (o.type === 'deploy') url = (o.targets || []).find(t => /workers\.dev/.test(t)) || url; } fs.rmSync(outFile); } catch {}
if (!url) url = await ask('Paste the https://...workers.dev address shown above: ');
url = url.replace(/\/+$/, ''); if (!/^https:\/\//.test(url)) url = 'https://' + url;
if (!/^https:\/\/[a-z0-9.-]+$/.test(url)) stop('that address doesn\'t look right: ' + url);

say('4 of 5  Keys and passwords');
let jwk; try { jwk = JSON.parse(fs.readFileSync(KEYFILE, 'utf8')); } catch {
  if (/\$licX = '.+'/.test(fs.readFileSync(APP, 'utf8'))) stop(`this app already has a signing key, but ${KEYFILE} is missing. Restore that file from a backup. A new key would lock every copy already sold.`);
  const k = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']); const j = await crypto.subtle.exportKey('jwk', k.privateKey);
  jwk = { kty: j.kty, crv: j.crv, x: j.x, y: j.y, d: j.d }; fs.mkdirSync(KEYDIR, { recursive: true }); fs.writeFileSync(KEYFILE, JSON.stringify(jwk), { mode: 0o600 });
}
send('SIGNING_KEY', JSON.stringify(jwk));
const had = get('secret list').out; let pw = '';
for (;;) { pw = await ask(`Password for your licenses page, at least 12 characters${/ADMIN_PASSWORD/.test(had) ? ' (Enter keeps the current one)' : ''}. It stays hidden as you type: `, true); if ((!pw && /ADMIN_PASSWORD/.test(had)) || pw.length >= 12) break; console.log('That is too short.'); }
if (pw) send('ADMIN_PASSWORD', pw);
const tok = await ask(`GitHub token that can read the installer${/GITHUB_TOKEN/.test(had) ? ' (Enter keeps the current one)' : ''}. It stays hidden: `, true);
if (tok) { const r = await fetch('https://api.github.com/repos/Sinsie9698/your-household-budget/releases/latest', { headers: { authorization: 'Bearer ' + tok, 'user-agent': 'yhb-setup' } }).catch(() => null); if (r && !r.ok) stop('GitHub didn\'t accept that token (' + r.status + '). Run this again with a new one.'); send('GITHUB_TOKEN', tok); }

say('5 of 5  Check it, then lock the app');
let h = null; for (let i = 0; i < 20 && !h?.ok; i++) { await new Promise(r => setTimeout(r, 3000)); try { h = await (await fetch(url + '/health')).json(); } catch {} }
if (!h?.ok) stop(`${url} isn't answering yet. Wait a few minutes and run this again. The app has not been changed.`);
let s = fs.readFileSync(APP, 'utf8'); for (const [k, v] of [['licServer', url], ['licX', jwk.x], ['licY', jwk.y]]) s = s.replace(new RegExp(`^\\$${k} = '.*'`, 'm'), () => `$${k} = '${v}'`);
fs.writeFileSync(APP, s);
say(`Done. From the next version, the app asks for a license key.
Licenses page:  ${url}/admin
Signing key:    ${KEYFILE}
Back that file up somewhere private and never share it.${h.github ? '' : '\nNo GitHub token yet: downloads stop working once the repo is private. Run this again to add one.'}`);
