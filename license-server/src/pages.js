// The web pages of the license server: download page for buyers, and the page that manages licenses.
import script from './admin-script.txt';   // plain text, so the build can't alter it

const esc = (s) => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const css = `:root{--bg:#0d1430;--card:#18214a;--line:#2f3b70;--ink:#eef1ff;--dim:#a9b4dc;--go:#8fa8ff;--goink:#0d1430;--bad:#ff9c94;--good:#7fdca8;color-scheme:dark}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.5 system-ui,"Segoe UI",sans-serif}h1{font-size:28px;line-height:1.2;margin:0}h2{font-size:18px;margin:0}
button,.btn{font:inherit;font-weight:600;border-radius:10px;border:1px solid var(--line);background:none;color:var(--ink);padding:8px 14px;cursor:pointer;text-decoration:none;display:inline-block}button:hover,.btn:hover{border-color:var(--go)}
.go{background:var(--go);border-color:var(--go);color:var(--goink)}:focus-visible{outline:3px solid var(--go);outline-offset:2px}
input{font:inherit;width:100%;padding:9px 11px;border-radius:10px;border:1px solid var(--line);background:var(--bg);color:var(--ink)}label{display:grid;gap:4px;color:var(--dim);font-size:14px}
.key{font:600 17px ui-monospace,Consolas,monospace;letter-spacing:.02em;overflow-wrap:anywhere;color:var(--ink)}.mid{min-height:100vh;display:grid;place-items:center;padding:20px}.box{background:var(--card);border-radius:20px;padding:32px;width:100%;max-width:520px;display:grid;gap:20px}`;
const page = (title, body, extra = '') => `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${esc(title)}</title><style>${css}${extra}</style></head><body>${body}</body></html>`;

export const messagePage = (title, msg) => page(title, `<main class="mid"><div class="box"><h1>${esc(title)}</h1><div>${esc(msg)}</div></div></main>`);

export function downloadPage(lic, v) {
  const mb = v?.size ? ` (${(v.size / 1048576).toFixed(1)} MB)` : '';
  return page('Your Household Budget', `<main class="mid"><div class="box"><h1>Your Household Budget</h1>
<div>Licensed to ${esc(lic.name)}</div>
${v?.url ? `<a class="btn go" style="text-align:center;padding:14px" href="/download/${esc(lic.key)}">Download version ${esc(v.version)} for Windows${mb}</a>` : `<div>The download isn't available right now. Try again in a few minutes.</div>`}
<div style="display:grid;gap:8px"><div>License key, asked for the first time you open the app</div>
<div style="display:flex;gap:12px;align-items:center;justify-content:space-between"><span class="key" id="k">${esc(lic.key)}</span><button id="c">Copy</button></div></div>
<div style="color:var(--dim)">Works on ${lic.pc_limit === 1 ? '1 PC' : `up to ${lic.pc_limit} PCs`}. Keep this link private: anyone who has it can use your license.</div></div></main>
<script>c.onclick=async()=>{try{await navigator.clipboard.writeText(k.textContent);c.textContent='Copied'}catch{getSelection().selectAllChildren(k)}}</script>`);
}

export const adminPage = () => page('Licenses', `<div class="mid" id="login"><form class="box" style="max-width:380px"><h1>Licenses</h1><label>Password<input type="password" id="pw" autocomplete="current-password" required autofocus></label><button class="go">Open</button><div id="lerr" role="alert" style="color:var(--bad)"></div></form></div>
<main id="app" hidden><header><h1>Licenses</h1><span id="rel"></span><button id="out">Sign out</button></header>
<form id="new"><label>Name<input id="nName" required maxlength="80"></label><label>Email<input id="nEmail" type="email" maxlength="120"></label><label>Note<input id="nNote" maxlength="300" placeholder="Order number, how they paid"></label><label>PCs<input id="nLim" type="number" min="1" max="50" value="2"></label><button class="go">Create license</button></form>
<div id="made" role="status"></div><input id="q" type="search" placeholder="Search by name, email, key or note" aria-label="Search licenses"><div id="list"></div></main>
<script>${script}</script>`, `
#app{max-width:1080px;margin:0 auto;padding:32px 20px 80px;display:grid;gap:22px}#app[hidden],#login[hidden]{display:none}header{display:flex;align-items:center;gap:18px}#rel{color:var(--dim);margin-left:auto}#rel.bad{color:var(--bad)}
#new{display:grid;grid-template-columns:1fr 1fr 1.3fr 80px auto;gap:12px;align-items:end;background:var(--card);padding:20px;border-radius:18px}#made:empty{display:none}#made{background:var(--card);border:1px solid var(--go);border-radius:18px;padding:20px;display:grid;gap:14px}#made pre{margin:0;white-space:pre-wrap;overflow-wrap:anywhere;font:inherit;color:var(--dim)}
.row{display:grid;grid-template-columns:minmax(150px,1fr) minmax(0,1.7fr) auto;gap:6px 20px;padding:16px 0;border-top:1px solid var(--line);align-items:start}.row .key{font-size:14px}.row small{color:var(--dim);display:block;overflow-wrap:anywhere;font-size:14px}.acts{display:flex;gap:8px;flex-wrap:wrap;justify-content:flex-end}.acts button,.pc button{padding:5px 11px;font-size:14px}.off b{text-decoration:line-through}.tag{color:var(--bad);font-weight:600}
.pc{display:flex;gap:10px;align-items:center;font-size:14px;color:var(--dim);margin-top:6px}.pc button{padding:2px 9px}@media(max-width:800px){#new,.row{grid-template-columns:1fr}.acts{justify-content:flex-start}}`);
