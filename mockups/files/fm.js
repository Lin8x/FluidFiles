// FluidFiles file manager mockup, draft 16. Simulation only: made-up files, nothing leaves the page.
{
const $ = (s, r = document) => r.querySelector(s);
const esc = s => String(s).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const ic = (n, c = '') => n === 'blank' ? `<span class="i ${c}" aria-hidden="true" style="visibility:hidden">check</span>` : `<span class="i ${c}" aria-hidden="true">${n}</span>`;
const DAY = 864e5, NOW = new Date(2026, 11, 15, 0, 30).getTime();

/* ---------- files ---------- */
let uid = 0;
const byId = new Map(), parentOf = new Map();
const F = (name, mb, days, tag) => ({id: ++uid, name, mb, mtime: NOW - days * DAY, tag});
const D = (name, kids = [], days = 3, extra = {}) => ({id: ++uid, name, dir: true, kids, mtime: NOW - days * DAY, ...extra});
function index(node, parent) { byId.set(node.id, node); if (parent) parentOf.set(node.id, parent.id); if (node.dir) node.kids.forEach(k => index(k, node)); }

const home = D('Home', [
  D('Desktop', [F('Screenshot 2026-12-14 at 22.10.png', 1.2, 0.1), F('meeting-notes.md', 0.01, 0.2, 'blue'), F('todo.txt', 0.002, 1)], 0),
  D('Documents', [
    D('Taxes 2025', [F('W-2.pdf', 0.3, 300, 'red'), F('Receipts.xlsx', 0.2, 280), F('Notes.md', 0.01, 270)], 270),
    D('Work', [F('Quarterly report.docx', 0.9, 6, 'orange'), F('Pitch deck.pptx', 6.4, 21), F('Sales 2026.csv', 0.4, 4), F('api-spec.yaml', 0.02, 50)], 4),
    F('Resume 2026.docx', 0.08, 30, 'green'), F('Lease agreement.pdf', 1.4, 120), F('Budget.xlsx', 0.05, 9), F('The Hobbit.epub', 1.1, 90),
  ], 4),
  D('Downloads', [
    D('FluidFiles', [F('PXL_20261208_141322.jpg', 5.2, 7), F('Voice memo.m4a', 3.1, 20), F('Trip photos.zip', 920, 2)], 2),
    F('ubuntu-26.04-desktop-amd64.iso', 5900, 8), F('Recipe – lemon pasta.pdf', 0.6, 9), F('conference-talk.webm', 210, 10), F('photos-2018.zip', 340, 11), F('setup.exe', 88, 12), F('font-pack.7z', 44, 14),
  ], 1),
  D('Pictures', [
    D('Screenshots', [F('Screenshot 2026-12-01.png', 0.9, 14), F('Screenshot 2026-11-20.png', 1.1, 25)], 14),
    F('IMG_2201.jpg', 3.4, 2, 'purple'), F('IMG_2202.jpg', 3.1, 2), F('IMG_2203.heic', 2.4, 2), F('Wallpaper 5K.png', 8.2, 40), F('logo.svg', 0.01, 60), F('scan-0012.tiff', 24, 70), F('Beach panorama.jpg', 12, 120),
  ], 2),
  D('Music', [D('Album – Northern Lights', [F('01 Intro.flac', 22, 200), F('02 Aurora.flac', 31, 200)], 200), F('Mix.wav', 61, 160), F('Podcast ep 42.mp3', 38, 6)], 6),
  D('Videos', [F('Holiday 2025.mp4', 1800, 340), F('Screen recording.mov', 230, 3), F('Kids recital.mkv', 2600, 80)], 3),
  D('.config', [F('settings.json', 0.004, 1)], 1, {hidden: true}),
  F('.bashrc', 0.004, 30, null),
], 0);
byId.clear();
const pixel = D('Alex’s Pixel 8', [D('Camera', [F('PXL_20261213_181204.jpg', 4.1, 1), F('PXL_20261213_181155.jpg', 3.8, 1), F('PXL_20261212_093010.jpg', 2.6, 2), F('PXL_20261210_200501.mp4', 182, 4)], 1), D('Download', [F('Boarding pass LIS.pdf', 0.4, 0.3), F('invoice-1192.docx', 0.1, 3)], 0), D('Documents', [], 30), D('Music', [], 60)], 0, {device: 'phone'});
const s25 = D('Galaxy S25', [D('DCIM', [F('IMG_0004.jpg', 3.0, 0.5)], 0.5), D('Download', [], 9)], 0, {device: 'phone'});
const nas = D('Living-room NAS', [D('Backups', [D('Alex’s Pixel 8', [D('Mon 8 Dec', []), D('Sun 7 Dec', [])]), D('Alex-Desktop', [])]), D('Media', [D('Movies', []), D('TV', [])]), D('Shared', [])], 1, {device: 'nas'});
const usb = D('USB drive (E:)', [D('Backups 2019', []), F('Old resume.doc', 0.05, 2000), F('Photos 2018.zip', 4200, 2500)], 30, {drive: true});
const server = D('home-server (SFTP)', [D('www', [F('index.html', 0.01, 5)]), D('logs', [])], 2, {net: true});
const trash = D('Trash', [F('old-notes.txt', 0.003, 3)], 0, {trash: true});
for (const r of [home, pixel, s25, nas, usb, server, trash]) index(r, null);
const node = id => byId.get(id);
const kids = id => node(id)?.kids || [];
function pathTo(id) { const p = []; let cur = id; while (cur) { p.unshift(cur); cur = parentOf.get(cur); } return p; }
const isAncestor = (a, b) => pathTo(b).includes(a);
const findIn = (rootId, name) => kids(rootId).find(k => k.name === name);
const docs = findIn(home.id, 'Documents').id, downloads = findIn(home.id, 'Downloads').id, pics = findIn(home.id, 'Pictures').id;

/* kinds, icons, formats */
const KIND = {
  image:['image', '#30b0c7', 'jpg jpeg png heic webp gif bmp tiff svg avif'], video:['movie', '#bf5af2', 'mp4 mov mkv webm avi'], audio:['music_note', '#ff375f', 'mp3 m4a flac wav ogg opus'],
  pdf:['picture_as_pdf', '#ff453a', 'pdf'], doc:['description', '#0a84ff', 'docx doc odt rtf txt md'], sheet:['table_chart', '#30d158', 'xlsx xls ods csv'], slides:['slideshow', '#ff9f0a', 'pptx ppt odp key'],
  data:['data_object', '#64d2ff', 'json yaml yml xml toml'], ebook:['menu_book', '#e3b341', 'epub mobi'], archive:['folder_zip', '#ac8e68', 'zip 7z rar tar gz tgz bz2 tbz2 xz txz zst lz4 lzma lz z cab arj lzh lha cpio rpm deb iso img dmg wim vhd vhdx xar pkg jar war apkx sit sitx ace zipx 001 squashfs'], app:['deployed_code', '#8e8e93', 'exe dmg deb apk appimage'], code:['code', '#5e5ce6', 'html css js sh bashrc'],
};
const extOf = n => (n.match(/\.([a-z0-9]+)$/i)?.[1] || '').toLowerCase();
const kindOf = n => Object.keys(KIND).find(k => KIND[k][2].split(' ').includes(extOf(n))) || 'other';
const KNAME = {image:'Image', video:'Video', audio:'Audio', pdf:'PDF document', doc:'Document', sheet:'Spreadsheet', slides:'Presentation', data:'Data', ebook:'Ebook', archive:'Archive', app:'App', code:'Code', other:'File'};
const FORMATS = {image:['JPG', 'PNG', 'WebP', 'AVIF', 'HEIC', 'GIF', 'TIFF', 'PDF'], video:['MP4', 'WebM', 'MKV', 'MOV', 'GIF', 'MP3 (sound only)'], audio:['MP3', 'M4A', 'Opus', 'FLAC', 'WAV'], pdf:['JPG pages', 'PNG pages', 'Text', 'DOCX'], doc:['PDF', 'DOCX', 'ODT', 'Markdown', 'Text', 'HTML'], sheet:['CSV', 'XLSX', 'ODS', 'JSON', 'PDF'], slides:['PDF', 'PPTX', 'PNG slides'], data:['JSON', 'YAML', 'XML', 'CSV'], ebook:['EPUB', 'PDF', 'Text'], archive:['ZIP', '7Z', 'TAR.GZ']};
const hue = n => [205, 28, 150, 195, 15, 222, 165, 38][[...n].reduce((a, c) => a + c.charCodeAt(0), 0) % 8];
const sizeTxt = mb => mb == null ? '' : mb >= 1024 ? (mb / 1024).toFixed(1) + ' GB' : mb >= 1 ? (mb >= 100 ? Math.round(mb) : mb.toFixed(1)) + ' MB' : Math.max(1, Math.round(mb * 1024)) + ' KB';
const dirSize = n => n.dir ? n.kids.reduce((a, k) => a + dirSize(k), 0) : n.mb;
function dateTxt(t) {
  const d = new Date(t), days = (NOW - t) / DAY;
  const hm = d.toLocaleTimeString('en-US', {hour: 'numeric', minute: '2-digit'});
  if (days < 1 && d.getDate() === new Date(NOW).getDate()) return 'Today ' + hm;
  if (days < 2) return 'Yesterday ' + hm;
  return d.toLocaleDateString('en-US', {month: 'short', day: 'numeric', year: days > 300 ? 'numeric' : undefined});
}
function icon(n, size = 'sm') {
  if (n.dir) { const i = n.device === 'phone' ? 'smartphone' : n.device === 'nas' ? 'dns' : n.drive ? 'usb' : 'folder'; return size === 'sm' ? `<span class="ico dir">${ic(i, 'f')}</span>` : `<span class="big dir">${ic(i, 'f')}</span>`; }
  const k = kindOf(n.name), [i, col] = KIND[k] || ['draft', '#a0a3ad'];
  if (k === 'image' || k === 'video') return size === 'sm' ? `<span class="ico th" style="--h:${hue(n.name)}">${k === 'video' ? ic('play_arrow', 'f') : ''}</span>` : `<span class="big th" style="--h:${hue(n.name)}">${k === 'video' ? ic('play_circle', 'f') : ''}</span>`;
  return size === 'sm' ? `<span class="ico" style="--c:${col}">${ic(i, 'f')}</span>` : `<span class="big" style="--c:${col}">${ic(i, 'f')}</span>`;
}
const TAGS = {red:'#ff5f57', orange:'#ff9f0a', green:'#30d158', blue:'#0a84ff', purple:'#bf5af2'};

/* devices and people for Nearby */
const PEOPLE = [
  {id:'pixel', name:'Alex’s Pixel 8', mine:true, icon:'smartphone', via:'wifi', col:'#0a84ff', dir:pixel.id},
  {id:'s25', name:'Galaxy S25', mine:true, icon:'smartphone', via:'bluetooth', col:'#5e6ad2', dir:s25.id},
  {id:'maya', name:'Maya Chen', sub:'Pixel 9', initials:'MC', via:'bluetooth', col:'#ff375f'},
  {id:'sam', name:'Sam Ortiz', sub:'ThinkPad', initials:'SO', via:'wifi', col:'#2fa36b'},
  {id:'jo', name:'Jo’s iPad', sub:'Browser', icon:'tablet', via:'wifi', col:'#d38b1f'},
];
const VIA = {wifi:['wifi', 'Wi-Fi'], bluetooth:['bluetooth', 'Bluetooth'], usb:['usb', 'USB cable']};

/* ---------- state ---------- */
const pane = loc => ({loc, back: [], fwd: [], sel: new Set(), focus: null, anchor: null});
const S = {
  theme: 'dark', view: innerWidth >= 1250 ? 'both' : innerWidth >= 900 ? 'desk' : 'phone',
  tabs: [{panes: [pane({dir: docs})], active: 0}, {panes: [pane({dir: downloads})], active: 0}], tab: 0,
  mode: 'details', iconSize: 104, sort: {key: 'name', dir: 1}, hidden: false, info: true, filterOn: false, filter: '', term: false, q: '',
  clip: null, undo: [], ops: [], renaming: null, menu: null, toast: null, dlg: null, share: null, sending: {}, discover: 'everyone', band: null, pathEdit: false,
  ph: {loc: {dir: pixel.id}, back: [], sel: new Set(), sheet: null, toast: null, tab: 'files', send: {}},
};
const T = () => S.tabs[S.tab];
const P = (i = T().active) => T().panes[i];
let locName = loc => loc.app ? APPS[loc.app][0] : loc.nearby ? 'Nearby' : loc.recent ? 'Recent' : loc.tag ? loc.tag[0].toUpperCase() + loc.tag.slice(1) : loc.search ? 'Search' : node(loc.dir)?.name;
const sameLoc = (a, b) => JSON.stringify(a) === JSON.stringify(b);

function itemsAt(loc) {
  let list;
  if (loc.recent) list = [...byId.values()].filter(n => !n.dir && !pathTo(n.id).includes(trash.id) && pathTo(n.id)[0] === home.id && NOW - n.mtime < 10 * DAY);
  else if (loc.tag) list = [...byId.values()].filter(n => n.tag === loc.tag && !pathTo(n.id).includes(trash.id));
  else if (loc.dir) list = kids(loc.dir).slice();
  else list = [];
  if (!S.hidden) list = list.filter(n => !n.hidden && !n.name.startsWith('.'));
  const q = (S.filterOn ? S.filter : '') || S.q;
  if (q) list = list.filter(n => n.name.toLowerCase().includes(q.toLowerCase()));
  const {key, dir} = S.sort;
  const val = n => key === 'name' ? n.name.toLowerCase() : key === 'date' ? n.mtime : key === 'size' ? dirSize(n) : (n.dir ? '' : KNAME[kindOf(n.name)]);
  list.sort((a, b) => (b.dir - a.dir) || (val(a) > val(b) ? dir : val(a) < val(b) ? -dir : 0));
  return list;
}

/* ---------- file operations ---------- */
function detach(id) { const p = parentOf.get(id); if (p) node(p).kids = node(p).kids.filter(k => k.id !== id); }
function attach(id, to) { const n = node(id); let name = n.name; const taken = new Set(kids(to).map(k => k.name)); if (taken.has(name)) { const m = name.match(/^(.*?)(\.[^.]*)?$/); let i = 2; while (taken.has(`${m[1]} (${i})${m[2] || ''}`)) i++; name = `${m[1]} (${i})${m[2] || ''}`; } n.name = name; node(to).kids.push(n); parentOf.set(id, to); }
function clone(n) { const c = n.dir ? D(n.name, n.kids.map(clone), 0, {}) : F(n.name, n.mb, 0, n.tag); c.mtime = n.mtime; index(c, null); return c; }
function moveItems(ids, to, copy, label) {
  ids = ids.filter(id => id !== to && !isAncestor(id, to) && (copy || parentOf.get(id) !== to));
  if (!ids.length) return;
  const rec = {type: copy ? 'copy' : 'move', to, items: []};
  for (const id of ids) {
    if (copy) { const c = clone(node(id)); attach(c.id, to); rec.items.push({id: c.id}); }
    else { rec.items.push({id, from: parentOf.get(id), name: node(id).name}); detach(id); attach(id, to); }
  }
  S.undo.push(rec);
  const mb = ids.reduce((a, id) => a + dirSize(node(id)), 0), dest = node(to);
  const remote = pathTo(to)[0] !== home.id;
  if (mb > 50 || remote) addOp(`${remote ? 'Sending' : copy ? 'Copying' : 'Moving'} ${ids.length} item${ids.length > 1 ? 's' : ''} to ${dest.name}`, mb, remote);
  toast(`${copy ? 'Copied' : 'Moved'} ${ids.length} item${ids.length > 1 ? 's' : ''} to ${dest.name}`, true);
}
function trashItems(ids) {
  if (!ids.length) return;
  const rec = {type: 'trash', items: ids.map(id => ({id, from: parentOf.get(id)}))};
  ids.forEach(id => { detach(id); attach(id, trash.id); });
  S.undo.push(rec); toast(`Moved ${ids.length} item${ids.length > 1 ? 's' : ''} to Trash`, true);
}
function undo() {
  const r = S.undo.pop(); if (!r) return toast('Nothing to undo');
  if (r.type === 'move' || r.type === 'trash') r.items.forEach(({id, from, name}) => { detach(id); attach(id, from); if (name) node(id).name = name; });
  if (r.type === 'copy' || r.type === 'new') r.items.forEach(({id}) => detach(id));
  if (r.type === 'rename') node(r.id).name = r.old;
  toast('Undone');
}
let opT;
function addOp(title, mb, remote) {
  S.ops.push({title, pct: 0, mb, speed: remote ? 38 : 420}); clearInterval(opT);
  opT = setInterval(() => { S.ops.forEach(o => { if (!o.paused) o.pct = Math.min(100, o.pct + Math.max(4, 260 / Math.max(o.mb, 30))); }); if (S.ops.every(o => o.pct >= 100)) { clearInterval(opT); setTimeout(() => { S.ops = []; render(); }, 900); } renderOps(); }, 180);
}
let toastT;
function toast(msg, canUndo) { S.toast = {msg, canUndo}; clearTimeout(toastT); toastT = setTimeout(() => { S.toast = null; render(); }, 4200); }

/* sending to people nearby (AirDrop-style) */
function sendTo(pid, ids, on = 'desk') {
  const p = PEOPLE.find(x => x.id === pid); if (!p || !ids.length) return;
  const st = (on === 'desk' ? S.sending : S.ph.send);
  st[pid] = {pct: 0, status: p.mine ? 'Sending…' : 'Waiting…', n: ids.length};
  const xf = {id: 'x' + Date.now() + pid, dir: 'out', who: pid, what: ids.length === 1 ? node(ids[0])?.name : ids.length + ' items', n: ids.length, mb: ids.reduce((a, id) => a + (dirSize(node(id)) || 0), 0), pct: 0, state: p.mine ? 'running' : 'waiting', via: p.via, when: NOW}; XF.unshift(xf);
  const start = () => { const t = setInterval(() => { const s = st[pid]; if (!s) return clearInterval(t); s.status = 'Sending…'; s.pct = Math.min(100, s.pct + 9); xf.pct = s.pct; xf.state = s.pct >= 100 ? 'done' : 'running'; if (s.pct >= 100) { clearInterval(t); s.status = 'Sent'; if (p.dir) ids.forEach(id => { const c = clone(node(id)); attach(c.id, kids(p.dir)[0]?.id || p.dir); }); setTimeout(() => { delete st[pid]; render(); }, 2600); } render(); }, 160); };
  if (p.mine) start(); else setTimeout(() => { if (st[pid]) { st[pid].status = 'Accepted'; render(); start(); } }, 1600);
  render();
}
function ringSvg(pct) { const r = 38, C = 2 * Math.PI * r; return `<svg viewBox="0 0 82 82"><circle cx="41" cy="41" r="${r}" stroke="rgba(127,127,127,.25)"/><circle cx="41" cy="41" r="${r}" stroke="var(--acc)" stroke-linecap="round" stroke-dasharray="${C}" stroke-dashoffset="${C * (1 - pct / 100)}"/></svg>`; }
function avatar(p, st) { return `<span class="av" style="background:${p.col}">${p.icon ? ic(p.icon, 'f') : p.initials}${st ? ringSvg(st.pct) : ''}<span class="via" title="${VIA[p.via][1]}">${ic(VIA[p.via][0])}</span></span>`; }
function personBtn(p, st, attrs) { return `<button class="person" ${attrs}>${avatar(p, st)}<b>${esc(p.name)}</b><small class="${st?.status === 'Sent' ? 'ok' : ''}">${st ? esc(st.status) : esc(p.mine ? 'Your device' : p.sub)}</small></button>`; }

/* ---------- desktop rendering ---------- */
const desk = $('#desk');
function sideItem(loc, label, i, extra = '', drop = '', cls = '') {
  const cur = sameLoc(P().loc, loc);
  return `<button class="si ${cls}" aria-current="${cur}" data-go='${JSON.stringify(loc)}' ${drop ? `data-drop="${drop}"` : ''}>${i}<span class="n">${esc(label)}</span>${extra}</button>`;
}
function sidebar() {
  const h = (t) => `<div class="sh">${esc(t)}</div>`;
  const places = [['Desktop', 'desktop_windows'], ['Documents', 'description'], ['Downloads', 'download'], ['Pictures', 'image'], ['Music', 'music_note'], ['Videos', 'movie']];
  const recv = findIn(downloads, 'FluidFiles');
  const run = XF.filter(x => x.state === 'running' || x.state === 'waiting').length + Object.keys(S.bk.running).length + (S.incoming ? 1 : 0);
  const badge = n => n ? `<span class="badge">${n}</span>` : '';
  const ft = `${S.feat.send ? sideItem({nearby: true}, 'Nearby', ic('cell_tower'), '', 'nearby') : ''}${sideItem({app: 'activity'}, 'Activity', ic('swap_vert'), badge(run))}${S.feat.backup ? sideItem({app: 'backup'}, 'Backup', ic('backup'), PLANS.some(b => b.state === 'warn') ? '<span class="dot warn" title="Needs attention"></span>' : '') : ''}${sideItem({app: 'devices'}, 'Your devices', ic('devices'))}${S.feat.auto ? sideItem({app: 'auto'}, 'Automations', ic('bolt')) : ''}`;
  return `<nav class="side" aria-label="Places">${h('FluidFiles')}${ft}${h('Favourites')}${sideItem({recent: true}, 'Recent', ic('schedule'))}${sideItem({dir: home.id}, 'Home', ic('home'), '', 'dir:' + home.id)}${places.map(([n, i]) => { const d = findIn(home.id, n); return sideItem({dir: d.id}, n, ic(i), '', 'dir:' + d.id); }).join('')}${recv ? sideItem({dir: recv.id}, 'Received', ic('download_done'), '', 'dir:' + recv.id) : ''}
    ${h('Devices')}${[pixel, s25, nas].map(d => sideItem({dir: d.id}, d.name, ic(d.device === 'nas' ? 'dns' : 'smartphone'), '<span class="dot" title="Online"></span>', 'dir:' + d.id)).join('')}<button class="si off" data-toast="Alex’s MacBook Air is offline. Last seen 3 days ago.">${ic('laptop_mac')}<span class="n">Alex’s MacBook Air</span></button>
    ${h('Drives')}<button class="si" aria-current="${P().loc.app === 'storage'}" data-go='{"app":"storage"}' title="412 GB of 1 TB used">${ic('hard_drive')}<span class="n">Windows (C:)<span class="cap"><i style="width:41%"></i></span></span></button>${sideItem({dir: usb.id}, usb.name, ic('usb'), '', 'dir:' + usb.id)}
    ${h('Network')}${sideItem({dir: server.id}, server.name, ic('lan'), '', 'dir:' + server.id)}<button class="si" data-act="addnet">${ic('add')}<span class="n">Add network place</span></button>
    ${h('Tags')}${Object.entries(TAGS).map(([t, c]) => sideItem({tag: t}, t[0].toUpperCase() + t.slice(1), `<span class="tagdot" style="background:${c}"></span>`)).join('')}
    ${h(' ')}${sideItem({dir: trash.id}, 'Trash', ic(trash.kids.length ? 'delete' : 'delete_outline'), '', 'trash')}${sideItem({app: 'settings'}, 'Settings', ic('settings'))}</nav>`;
}
function crumbs(loc) {
  if (!loc.dir) return `<span class="crumb">${esc(locName(loc))}</span>`;
  const all = pathTo(loc.dir), cut = all.length > 3 ? all.length - 2 : 0;
  const ids = cut ? all.slice(cut) : all;
  return (cut ? `<button class="crumb" data-go='${JSON.stringify({dir: all[cut - 1]})}' title="${esc(all.slice(0, cut).map(id => node(id).name).join(' › '))}">…</button>` : '') + ids.map((id, i) => `${i || cut ? `<span class="csep">${ic('chevron_right')}</span>` : ''}<button class="crumb" data-go='${JSON.stringify({dir: id})}' data-drop="dir:${id}">${esc(node(id).name)}</button>`).join('');
}
function listHtml(pi) {
  const p = P(pi), loc = p.loc;
  if (loc.nearby) return nearbyHtml();
  if (loc.app) return appHtml(pi);
  const items = itemsAt(loc);
  if (!items.length) return `<div class="list" data-pane="${pi}" data-drop="${loc.dir ? 'dir:' + loc.dir : ''}"><div class="empty">${ic(loc.tag ? 'label' : S.q ? 'search_off' : 'folder_open')}<b>${S.q || S.filter ? 'No matches' : loc.dir === trash.id ? 'Trash is empty' : 'This folder is empty'}</b><span>${loc.dir ? 'Drop files here to add them.' : ''}</span></div></div>`;
  const cut = new Set(S.clip?.mode === 'cut' ? S.clip.ids : []);
  const ren = S.renaming && S.renaming.pane === pi ? S.renaming.id : null;
  const nameCell = n => `<span class="nm">${icon(n)}${ren === n.id ? `<input id="ren" value="${esc(n.name)}" aria-label="New name">` : `<span class="t">${esc(n.name)}</span>`}${n.tag ? `<span class="tagd" style="background:${TAGS[n.tag]}"></span>` : ''}</span>`;
  const cls = n => `${p.sel.has(n.id) ? 'sel' : ''} ${p.focus === n.id ? 'focus' : ''} ${cut.has(n.id) ? 'cut' : ''}`;
  const attrs = n => `data-id="${n.id}" draggable="true" ${n.dir ? `data-drop="dir:${n.id}"` : ''}`;
  let body;
  if (S.mode === 'icons') body = `<div class="grid" style="--cell:${S.iconSize}px">${items.map(n => `<div class="cell ${cls(n)}" ${attrs(n)}>${icon(n, 'lg')}${ren === n.id ? `<input id="ren" value="${esc(n.name)}">` : `<span class="t">${esc(n.name)}</span>`}<span class="s">${n.dir ? n.kids.length + ' items' : sizeTxt(n.mb)}</span></div>`).join('')}</div>`;
  else if (S.mode === 'list') body = `<div class="grid" style="--cell:220px;gap:0 6px">${items.map(n => `<div class="row ${cls(n)}" style="grid-template-columns:1fr;margin:0" ${attrs(n)}>${nameCell(n)}</div>`).join('')}</div>`;
  else {
    const gc = 'grid-template-columns:minmax(0,1fr) 150px 80px 120px';
    const col = (k, l) => `<button data-sort="${k}">${l}${S.sort.key === k ? ic(S.sort.dir > 0 ? 'arrow_upward' : 'arrow_downward') : ''}</button>`;
    body = `<div class="cols" style="${gc}">${col('name', 'Name')}${col('date', 'Date modified')}${col('size', 'Size')}${col('kind', 'Kind')}</div>${items.map(n => `<div class="row ${cls(n)}" style="${gc}" ${attrs(n)}>${nameCell(n)}<span>${dateTxt(n.mtime)}</span><span>${n.dir ? n.kids.length + ' items' : sizeTxt(n.mb)}</span><span>${n.dir ? (n.device ? 'Device' : 'Folder') : KNAME[kindOf(n.name)]}</span></div>`).join('')}`;
  }
  return `<div class="list" data-pane="${pi}" data-drop="${loc.dir ? 'dir:' + loc.dir : ''}" tabindex="-1">${body}<div style="height:40px"></div></div>`;
}
function nearbyHtml() {
  return `<div class="nearby" data-pane="${T().active}">${trayHtml()}<p class="lead">${S.tray.length ? 'Click someone to send them these files. Ctrl+click to pick several people.' : 'Add files above, or drop files on someone. People nearby see you when FluidFiles is open, over Wi-Fi or Bluetooth.'}</p>
    <div class="people">${PEOPLE.map(p => personBtn(p, S.sending[p.id], `data-drop="person:${p.id}" data-person="${p.id}" aria-pressed="${(S.pickP || []).includes(p.id)}"`)).join('')}</div>
    ${(S.pickP || []).length ? `<div class="sendbar"><span>${S.pickP.length} people picked</span><button class="btn" data-x="pclear">Clear</button><button class="btn primary" data-x="psend" ${S.tray.length ? '' : 'disabled'}>${ic('send')} Send to ${S.pickP.length}</button></div>` : ''}
    <p class="hint2">Not seeing someone? They need FluidFiles open and set to be discovered. Or <button class="lnk" data-act="link">send a link</button> instead.</p>
    <div class="disc">${ic('cell_tower')} Allow me to be discovered by: <select id="disc" aria-label="Who can discover me"><option value="everyone" ${S.discover === 'everyone' ? 'selected' : ''}>Everyone for 10 minutes</option><option value="contacts" ${S.discover === 'contacts' ? 'selected' : ''}>My devices only</option><option value="off" ${S.discover === 'off' ? 'selected' : ''}>No one</option></select></div></div>`;
}
function infoHtml() {
  const p = P(), sel = [...p.sel].map(node).filter(Boolean);
  if (p.loc.nearby || p.loc.app) return '';
  if (sel.length !== 1) {
    const here = p.loc.dir ? node(p.loc.dir) : null, mb = sel.reduce((a, n) => a + dirSize(n), 0);
    return `<aside class="info"><div class="pv" style="--c:var(--fold)">${ic(sel.length ? 'select_all' : here?.device ? 'smartphone' : 'folder', 'f')}</div><h4>${sel.length ? sel.length + ' items selected' : esc(locName(p.loc))}</h4><div class="kv">${sel.length ? `<span>Total</span><span>${sizeTxt(mb)}</span>` : `<span>Items</span><span>${itemsAt(p.loc).length}</span>${here ? `<span>Size</span><span>${sizeTxt(dirSize(here))}</span><span>Modified</span><span>${dateTxt(here.mtime)}</span>` : ''}`}</div>${sel.length ? `<div class="acts"><button class="btn primary" data-act="share">${ic('ios_share')} Share</button><button class="btn" data-act="convert">${ic('autorenew')} Convert</button><button class="btn" data-act="zip">${ic('folder_zip')} Compress</button></div>` : ''}</aside>`;
  }
  const n = sel[0], k = n.dir ? null : kindOf(n.name);
  const pv = n.dir ? `<div class="pv" style="--c:var(--fold)">${ic('folder', 'f')}</div>` : (k === 'image' || k === 'video') ? `<div class="pv th" style="--h:${hue(n.name)}">${k === 'video' ? ic('play_circle', 'f') : ''}</div>` : `<div class="pv" style="--c:${KIND[k]?.[1] || '#a0a3ad'}">${ic(KIND[k]?.[0] || 'draft', 'f')}</div>`;
  const extra = k === 'image' ? `<span>Dimensions</span><span>4032 × 3024</span><span>Camera</span><span>Pixel 8</span><span>Location</span><span>Lisbon, PT</span>` : k === 'video' ? `<span>Length</span><span>2:14</span><span>Resolution</span><span>1920 × 1080</span>` : k === 'audio' ? `<span>Length</span><span>4:31</span>` : '';
  return `<aside class="info">${pv}<h4>${esc(n.name)}</h4><div class="kv"><span>Kind</span><span>${n.dir ? 'Folder' : KNAME[k] + ' (' + extOf(n.name).toUpperCase() + ')'}</span><span>Size</span><span>${sizeTxt(dirSize(n))}</span><span>Modified</span><span>${dateTxt(n.mtime)}</span><span>Where</span><span>${esc(pathTo(n.id).slice(0, -1).map(id => node(id).name).join(' › '))}</span>${extra}${n.tag ? `<span>Tag</span><span><span class="tagd" style="display:inline-block;background:${TAGS[n.tag]}"></span> ${n.tag}</span>` : ''}</div>
    <div class="acts"><button class="btn primary" data-act="share">${ic('ios_share')} Share</button>${k && FORMATS[k] ? `<button class="btn" data-act="convert">${ic('autorenew')} Convert</button>` : ''}${k === 'image' ? `<button class="btn" data-act="meta">${ic('location_off')} Remove location</button>` : ''}<button class="btn" data-act="open">${ic('open_in_new')} Open</button></div></aside>`;
}
function render() {
  document.querySelectorAll('[data-view]').forEach(b => b.setAttribute('aria-pressed', b.dataset.view === S.view));
  document.querySelectorAll('[data-theme]').forEach(b => b.setAttribute('aria-pressed', b.dataset.theme === S.theme));
  $('#deskWrap').hidden = S.view === 'phone'; $('#phoneWrap').hidden = S.view === 'desk';
  renderDesk(); renderPhone();
}
function renderDesk() {
  desk.className = 'win fm' + (S.theme === 'light' ? ' light' : '') + (S.density === 'comfy' ? ' comfy' : '');
  if (S.accent) desk.style.setProperty('--acc', S.accent); else desk.style.removeProperty('--acc');
  const p = P(), loc = p.loc, sel = p.sel.size, t = T();
  const keepScroll = [...desk.querySelectorAll('.list')].map(l => l.scrollTop);
  const tabs = S.tabs.map((tb, i) => `<button class="tab" aria-current="${i === S.tab}" data-tab="${i}" data-drop="tab:${i}">${ic(locIcon(tb.panes[tb.active].loc))}<span>${esc(locName(tb.panes[tb.active].loc))}</span>${S.tabs.length > 1 ? `<span class="x" data-closetab="${i}" title="Close tab (Ctrl+W)">${ic('close')}</span>` : ''}</button>`).join('') + `<button class="tab add" data-act="newtab" title="New tab (Ctrl+T)">${ic('add')}</button>`;
  const tb = (act, i, title, dis = false, label = '', pressed) => `<button class="tb" data-act="${act}" title="${title}" ${dis ? 'disabled' : ''} ${pressed != null ? `aria-pressed="${pressed}"` : ''}>${ic(i)}${label ? `<span>${label}</span>` : ''}</button>`;
  const canUp = loc.dir && parentOf.get(loc.dir);
  const toolbar = `<div class="toolbar">${tb('back', 'arrow_back', 'Back (Alt+Left)', !p.back.length)}${tb('fwd', 'arrow_forward', 'Forward (Alt+Right)', !p.fwd.length)}${tb('up', 'arrow_upward', 'Up (Backspace)', !canUp)}
    <div class="path" data-act="pathedit" title="Click to type a path">${S.pathEdit && loc.dir ? `<input id="pathin" value="${esc(pathTo(loc.dir).map(id => node(id).name).join('/'))}">` : `${ic(locIcon(loc))}${crumbs(loc)}`}</div>
    <label class="search">${ic('search')}<input id="q" placeholder="Search ${esc(locName(loc))}" value="${esc(S.q)}" aria-label="Search"></label>
  </div>
    <div class="cmdbar">${tb('newmenu', 'add_circle', 'New', !loc.dir, 'New ▾')}${S.feat.send ? `<button class="tb primary" data-act="share" title="Send to people nearby, your devices or a link (Ctrl+Shift+S)" ${sel ? '' : 'disabled'}>${ic('ios_share')}<span>Share</span></button>` : ''}<span class="grow"></span>${xfBtn()}${tb('sortmenu', 'sort', 'Sort', false, 'Sort ▾')}${tb('viewmenu', {details: 'view_list', icons: 'grid_view', list: 'view_agenda', columns: 'view_column', gallery: 'view_carousel'}[S.mode], 'View', false, ({details: 'Details', icons: 'Icons', list: 'List', columns: 'Columns', gallery: 'Gallery'}[S.mode]) + ' ▾')}${tb('info', 'view_sidebar', 'Details pane (F11)', false, '', S.info)}${tb('more', 'more_horiz', 'More')}</div>`;
  const panes = t.panes.map((pp, i) => `<section class="pane ${t.panes.length > 1 && i !== t.active ? 'inactive' : ''}" data-panebox="${i}">${t.panes.length > 1 ? `<div class="phead">${ic(locIcon(pp.loc))} ${esc(locName(pp.loc))}</div>` : ''}${S.filterOn && i === t.active ? `<div class="filterbar">${ic('filter_alt')}<input id="filter" placeholder="Filter by name" value="${esc(S.filter)}"><button class="tb" data-act="filter">${ic('close')}</button></div>` : ''}${listHtml(i)}</section>`).join('');
  const items = loc.nearby ? [] : itemsAt(loc), selMb = [...p.sel].map(node).filter(Boolean).reduce((a, n) => a + dirSize(n), 0);
  const free = pathTo(loc.dir || home.id)[0] === pixel.id ? '38 GB free on Alex’s Pixel 8' : pathTo(loc.dir || home.id)[0] === usb.id ? '12 GB free' : '612 GB free';
  const status = `<div class="status"><span>${loc.app ? esc(APPS[loc.app][0]) : loc.nearby ? PEOPLE.length + ' nearby' + (S.tray.length ? ' · ' + S.tray.length + ' to send' : '') : items.length + ' items'}</span>${sel ? `<span>${sel} selected · ${sizeTxt(selMb)}</span>` : ''}${S.clip ? `<span>${S.clip.ids.length} on clipboard (${S.clip.mode})</span>` : ''}${statusExtra(loc)}<span class="grow"></span>${S.mode === 'icons' ? `<input type="range" min="72" max="180" value="${S.iconSize}" id="zoom" aria-label="Icon size">` : ''}<span>${free}</span></div>`;
  desk.innerHTML = `<div class="titlebar"><img src="logo.svg" alt=""><div class="tabs">${tabs}</div><span class="ctl"><span>—</span><span>▢</span><span>✕</span></span></div>${toolbar}
    <div class="mainrow">${sidebar()}<div class="panes">${panes}</div>${S.info ? infoHtml() : ''}</div>${S.term ? `<div class="term">alex@desktop:~/${esc(loc.dir ? pathTo(loc.dir).slice(1).map(id => node(id).name).join('/') : '')}$ ls<br>${items.slice(0, 8).map(n => esc(n.name)).join('&nbsp;&nbsp; ')}<br>alex@desktop:~$ <span style="opacity:.6">▌</span></div>` : ''}${status}
    ${S.ops.length ? `<div class="ops" id="ops"></div>` : ''}${S.toast ? `<div class="toast" role="status">${esc(S.toast.msg)}${S.toast.canUndo ? `<button data-act="undo">Undo</button>` : ''}</div>` : ''}${menuHtml()}${S.osm ? osMenuHtml(S.osm) : ''}${shareHtml()}${dlgHtml()}${S.linking ? linkDlg() : ''}${S.ql ? qlHtml() : ''}${S.pal ? palHtml() : ''}${incToast()}`;
  desk.querySelectorAll('.list').forEach((l, i) => { if (keepScroll[i]) l.scrollTop = keepScroll[i]; });
  renderOps();
  const ren = $('#ren', desk); if (ren) { ren.focus(); const dot = ren.value.lastIndexOf('.'); ren.setSelectionRange(0, dot > 0 && !node(S.renaming.id).dir ? dot : ren.value.length); }
  const pin = $('#pathin', desk); if (pin) { pin.focus(); pin.select(); }
  if (S.focusInput) { const el = $('#' + S.focusInput, desk); if (el) { el.focus(); el.setSelectionRange(el.value.length, el.value.length); } S.focusInput = null; }
}
function renderOps() {
  const el = $('#ops', desk); if (!el) return;
  el.innerHTML = S.ops.map(o => `<div class="op"><div class="top">${ic(o.pct >= 100 ? 'check_circle' : 'sync', o.pct >= 100 ? 'f' : '')}<b>${esc(o.title)}</b><small>${Math.floor(o.pct)}%</small></div><div class="meter"><i style="width:${o.pct}%"></i></div><small>${o.pct >= 100 ? 'Done · checked' : sizeTxt(o.mb * o.pct / 100) + ' of ' + sizeTxt(o.mb) + ' · ' + o.speed + ' MB/s'}</small></div>`).join('');
}

/* ---------- menus ---------- */
function mi(act, i, l, key = '', dis = false, cls = '') { return `<button class="mi ${cls}" data-act="${act}" ${dis ? 'disabled' : ''}>${ic(i)}<span class="l">${l}</span>${key ? `<kbd>${key}</kbd>` : ''}</button>`; }
function subm(i, l, inner, flip) { return `<div class="mi" tabindex="-1">${ic(i)}<span class="l">${l}</span><span class="i chev">chevron_right</span><div class="menu sub ${flip ? 'left' : ''}">${inner}</div></div>`; }
function menuHtml() {
  const m = S.menu; if (!m) return '';
  const p = P(), sel = [...p.sel].map(node).filter(Boolean), one = sel.length === 1 ? sel[0] : null;
  const flip = m.x > desk.clientWidth - 470;
  let h;
  if (m.kind === 'more') h = `${mi('hidden', S.hidden ? 'visibility_off' : 'visibility', S.hidden ? 'Hide hidden files' : 'Show hidden files', 'Ctrl+H')}${mi('filter', 'filter_alt', 'Filter bar', 'Ctrl+I')}${mi('term', 'terminal', S.term ? 'Hide terminal' : 'Terminal here', 'F4')}<hr>${mi('selectall', 'select_all', 'Select all', 'Ctrl+A')}${mi('invert', 'flip', 'Invert selection')}<hr>${subm('sort', 'Sort by', ['name', 'date', 'size', 'kind'].map(k => mi('sort-' + k, S.sort.key === k ? 'check' : 'blank', {name: 'Name', date: 'Date modified', size: 'Size', kind: 'Kind'}[k])).join(''), flip)}${mi('undo', 'undo', 'Undo', 'Ctrl+Z', !S.undo.length)}${mi('palette', 'search', 'Command palette', 'Ctrl+K')}<hr>${mi('settings', 'settings', 'Settings')}`;
  else if (m.kind === 'empty') h = `${mi('newfolder', 'create_new_folder', 'New folder', 'Ctrl+Shift+N', !p.loc.dir)}${subm('note_add', 'New file', mi('newtext', 'description', 'Text file') + mi('newdoc', 'article', 'Document') + mi('newsheet', 'table_chart', 'Spreadsheet'), flip)}${mi('paste', 'content_paste', 'Paste', 'Ctrl+V', !S.clip || !p.loc.dir)}<hr>${subm('view_list', 'View', mi('mode-details', S.mode === 'details' ? 'check' : 'blank', 'Details') + mi('mode-icons', S.mode === 'icons' ? 'check' : 'blank', 'Icons') + mi('mode-list', S.mode === 'list' ? 'check' : 'blank', 'List'), flip)}${subm('sort', 'Sort by', ['name', 'date', 'size', 'kind'].map(k => mi('sort-' + k, S.sort.key === k ? 'check' : 'blank', {name: 'Name', date: 'Date modified', size: 'Size', kind: 'Kind'}[k])).join(''), flip)}${mi('selectall', 'select_all', 'Select all', 'Ctrl+A')}<hr>${mi('term', 'terminal', 'Open terminal here', 'F4')}${mi('props', 'info', 'Properties', 'Alt+Enter')}<hr>${S.feat.osmenu ? mi('osmenu', 'more_horiz', 'Show more options', 'Shift+F10') : ''}`;
  else if (m.kind === 'side') h = `${mi('opentab', 'tab', 'Open in new tab')}${mi('opensplit', 'vertical_split', 'Open in other pane')}<hr>${mi('pin', 'push_pin', 'Pin to Favourites')}${mi('props', 'info', 'Properties')}`;
  else if (m.kind === 'trash') h = `${mi('emptytrash', 'delete_forever', 'Empty Trash', '', !trash.kids.length, 'danger')}${mi('restoreall', 'restore_from_trash', 'Put everything back', '', !trash.kids.length)}`;
  else {
    const kinds = [...new Set(sel.map(n => n.dir ? 'dir' : kindOf(n.name)))], k = kinds.length === 1 ? kinds[0] : null;
    const people = PEOPLE.map(pp => `<button class="mi" data-sendto="${pp.id}"><span class="i" style="color:${pp.col}">${pp.icon || 'account_circle'}</span><span class="l">${esc(pp.name)}</span><kbd>${ic(VIA[pp.via][0])}</kbd></button>`).join('');
    const inTrash = sel.some(n => parentOf.get(n.id) === trash.id);
    h = `<div class="mrow"><button data-act="cut" title="Cut">${ic('content_cut')}Cut</button><button data-act="copy" title="Copy">${ic('content_copy')}Copy</button><button data-act="rename" title="${one ? 'Rename' : 'Rename all'}">${ic('edit')}Rename</button><button data-act="share" title="Share">${ic('ios_share')}Share</button><button data-act="delete" title="Delete">${ic('delete')}Delete</button></div>
      ${inTrash ? mi('restore', 'restore_from_trash', 'Put back') : ''}${mi('open', 'open_in_new', 'Open', 'Enter', !one)}${mi('ql', 'visibility', 'Quick Look', 'Space')}${one && !one.dir ? subm('apps', 'Open with', mi('openwith', 'photo', 'Photos') + mi('openwith', 'smart_display', 'VLC') + mi('openwith', 'edit_note', 'Text editor') + '<hr>' + mi('openwith', 'apps', 'Choose another app…'), flip) : ''}${one?.dir ? mi('opentab', 'tab', 'Open in new tab') : ''}
      <hr>${S.feat.send ? subm('ios_share', 'Send to', people + '<hr>' + mi('addtray', 'playlist_add', 'Add to send list') + mi('link', 'link', 'Get a link…') + mi('sysshare', 'share', 'System share…'), flip) : ''}${k && FORMATS[k] && S.feat.convert ? subm('autorenew', 'Convert to', FORMATS[k].slice(0, 5).map(f => `<button class="mi" data-convto="${esc(f)}"><span class="i">arrow_right_alt</span><span class="l">${esc(f)}</span></button>`).join('') + '<hr>' + mi('convert', 'tune', 'More formats…'), flip) : ''}
      ${subm('build', 'Tools', mi('zip', 'folder_zip', 'Compress to ZIP') + (k === 'archive' ? mi('extract', 'unarchive', 'Extract here') : '') + mi('meta', 'location_off', 'Remove metadata') + (k === 'image' ? mi('quick', 'rotate_right', 'Rotate right') + mi('quick', 'photo_size_select_large', 'Resize…') : '') + (k === 'video' ? mi('quick', 'content_cut', 'Trim…') + mi('quick', 'compress', 'Compress…') : '') + mi('checksum', 'tag', 'Checksum') + mi('duplicate', 'library_add', 'Duplicate', 'Ctrl+D') + (sel.length > 1 ? mi('rename', 'drive_file_rename_outline', 'Batch rename…', 'F2') : '') + '<hr>' + mi('versions', 'history', 'Previous versions') + (one?.dir ? mi('bkfolder', 'backup', 'Back up this folder…') : ''), flip)}
      ${subm('label', 'Tag', Object.entries(TAGS).map(([t, c]) => `<button class="mi" data-tag="${t}"><span class="tagdot" style="width:10px;height:10px;border-radius:50%;background:${c}"></span><span class="l">${t[0].toUpperCase() + t.slice(1)}</span>${one?.tag === t ? ic('check') : ''}</button>`).join('') + '<hr>' + mi('untag', 'label_off', 'No tag'), flip)}${mi('copypath', 'content_paste_go', 'Copy path', 'Ctrl+Shift+C')}
      <hr>${mi('props', 'info', 'Properties', 'Alt+Enter')}${S.feat.osmenu ? mi('osmenu', 'more_horiz', 'Show more options', 'Shift+F10') : ''}`;
  }
  return `<div class="scrim" data-act="closemenu"></div><div class="menu" style="left:${Math.min(m.x, desk.clientWidth - 236)}px;top:${Math.max(4, Math.min(m.y, desk.clientHeight - (m.kind === 'item' ? 430 : 300)))}px">${h}</div>`;
}
function osMenuHtml(m) {
  const r = l => `<button class="mi" data-act="closemenu"><span class="l">${l}</span></button>`;
  return `<div class="scrim" data-act="closemenu"></div><div class="menu" style="left:${m.x}px;top:${m.y}px;font-family:'Segoe UI',system-ui;min-width:240px;max-width:260px"><div style="font-size:11px;color:var(--faint);padding:4px 8px">System menu (Windows)</div>${['Open', 'Open with ›', 'Edit with Photos', 'Share', 'Give access to ›', '7-Zip ›', 'Scan with Microsoft Defender', 'Restore previous versions', 'Send to ›', 'Copy as path', 'Create shortcut', 'Properties'].map(r).join('')}</div>`;
}
function shareHtml() {
  const s = S.share; if (!s) return '';
  const sel = [...P().sel];
  return `<div class="scrim" data-act="closeshare"></div><div class="share" style="left:${s.x}px;top:${s.y}px"><h4>Share ${sel.length} item${sel.length === 1 ? '' : 's'}</h4><div class="people">${PEOPLE.map(p => personBtn(p, S.sending[p.id], `data-sendto="${p.id}"`)).join('')}</div><div class="menu" style="position:static;box-shadow:none;border:0;padding:6px 0 0;max-width:none;background:none">${mi('link', 'link', 'Get a link anyone can open')}${mi('copylink', 'qr_code_2', 'Show QR code')}${mi('sysshare', 'share', 'More (system share)…')}</div></div>`;
}
function dlgHtml() {
  const d = S.dlg; if (!d) return '';
  const extra = {pick: pickDlg, plan: planDlg, newphone: newPhoneDlg, setup: setupDlg, rule: ruleDlg, dups: dupDlg, renameall: renameAllDlg, meta: metaDlg, keys: shortcutsDlg, report: reportDlg, encrypt: encryptDlg, unlock: unlockDlg, conflict: conflictDlg, compress: compressDlg, compare: compareDlg}[d.kind];
  if (extra) return extra();
  const sel = [...P().sel].map(node).filter(Boolean);
  if (d.kind === 'convert') {
    const k = [...new Set(sel.map(n => kindOf(n.name)))][0], f = FORMATS[k] || [];
    return `<div class="scrim dim" data-act="closedlg"><div class="dlg" data-stop><h3>Convert ${sel.length} file${sel.length === 1 ? '' : 's'}</h3><p>${esc(sel.slice(0, 3).map(n => n.name).join(', '))}${sel.length > 3 ? '…' : ''}</p><div class="opts">${f.map(x => `<button class="chip" data-pick="${esc(x)}" aria-pressed="${d.to === x}">${esc(x)}</button>`).join('') || '<p>These files can’t be converted.</p>'}</div>${['image', 'video', 'audio'].includes(k) ? `<p>Quality</p><div class="opts">${['Best', 'Balanced', 'Smallest'].map(x => `<button class="chip" data-q="${x}" aria-pressed="${(d.q || 'Best') === x}">${x}</button>`).join('')}</div>` : ''}<div class="opts"><label class="chip" style="display:inline-flex;align-items:center;gap:6px"><input type="checkbox" checked> Keep originals</label><label class="chip" style="display:inline-flex;align-items:center;gap:6px"><input type="checkbox" ${k === 'image' ? 'checked' : ''}> Remove metadata</label></div><div class="row2"><button class="btn" data-act="closedlg">Cancel</button><button class="btn primary" data-act="doconvert" ${d.to ? '' : 'disabled'}>Convert</button></div></div></div>`;
  }
  if (d.kind === 'props') {
    const n = sel[0] || (P().loc.dir && node(P().loc.dir));
    return `<div class="scrim dim" data-act="closedlg"><div class="dlg" data-stop><h3>${ic('info')} ${esc(n?.name || '')}</h3><div class="kv"><span>Kind</span><span>${n?.dir ? 'Folder' : KNAME[kindOf(n.name)]}</span><span>Size</span><span>${sizeTxt(dirSize(n))}</span><span>Location</span><span>${esc(pathTo(n.id).slice(0, -1).map(id => node(id).name).join(' › '))}</span><span>Modified</span><span>${dateTxt(n.mtime)}</span><span>SHA-256</span><span style="font-family:monospace;font-size:11px">9f2c…a71e</span><span>Permissions</span><span>Read and write</span></div><div class="row2"><button class="btn primary" data-act="closedlg">Done</button></div></div></div>`;
  }
  if (d.kind === 'link') return `<div class="scrim dim" data-act="closedlg"><div class="dlg" data-stop><h3>Link ready</h3><p>Anyone with this link can download ${sel.length || 'the'} file${sel.length === 1 ? '' : 's'} in a browser, end-to-end encrypted. It expires in 24 hours or after one download.</p><div class="opts"><span class="chip" style="display:inline-flex;align-items:center;font-family:monospace">fluid.link/7-guitar-ocean</span></div><div class="row2"><button class="btn" data-act="closedlg">Close</button><button class="btn primary" data-act="closedlg">Copy link</button></div></div></div>`;
  return '';
}

/* ---------- navigation and selection ---------- */
function go(loc, pi = T().active) { const p = P(pi); if (sameLoc(p.loc, loc)) return; if (loc.nearby && p.sel.size && !p.loc.app) S.tray = [...new Set([...S.tray, ...p.sel])]; if (loc.app !== 'backup') S.bk.restore = null; p.back.push(p.loc); p.fwd = []; p.loc = loc; p.sel.clear(); p.focus = null; S.q = ''; S.pathEdit = false; }
function openItem(n, pi) { if (n.dir) go({dir: n.id}, pi); else toast(`Opening ${n.name} in its default app`); }
function selectClick(pi, id, e) {
  T().active = pi; const p = P(pi), list = itemsAt(p.loc).map(n => n.id);
  if (e.shiftKey && p.anchor != null) { const a = list.indexOf(p.anchor), b = list.indexOf(id); if (!(e.ctrlKey || e.metaKey)) p.sel.clear(); list.slice(Math.min(a, b), Math.max(a, b) + 1).forEach(x => p.sel.add(x)); }
  else if (e.ctrlKey || e.metaKey) { p.sel.has(id) ? p.sel.delete(id) : p.sel.add(id); p.anchor = id; }
  else { if (!p.sel.has(id) || p.sel.size > 1 || e.type === 'mousedown') { p.sel.clear(); p.sel.add(id); } p.anchor = id; }
  p.focus = id;
}
function newFolder(type = 'folder') {
  const p = P(); if (!p.loc.dir) return;
  const n = type === 'folder' ? D('New folder', [], 0) : F({text: 'New text file.txt', doc: 'New document.docx', sheet: 'New spreadsheet.xlsx'}[type], 0, 0);
  index(n, null); attach(n.id, p.loc.dir); S.undo.push({type: 'new', items: [{id: n.id}]});
  p.sel = new Set([n.id]); p.focus = n.id; S.renaming = {pane: T().active, id: n.id};
}
function commitRename(val) {
  const r = S.renaming; if (!r) return; S.renaming = null;
  const n = node(r.id), v = (val ?? '').trim();
  if (v && v !== n.name) { if (kids(parentOf.get(n.id)).some(k => k.name === v && k.id !== n.id)) return toast(`“${v}” already exists here`); S.undo.push({type: 'rename', id: n.id, old: n.name}); n.name = v; }
}

/* ---------- actions ---------- */
const one0 = sel => node(sel[0])?.name || 'Folder';
function act(a, e) {
  const p = P(), sel = [...p.sel], t = T();
  const x = e?.clientX ? e.clientX - desk.getBoundingClientRect().left : 300, y = e?.clientY ? e.clientY - desk.getBoundingClientRect().top : 120;
  S.menu = a === 'more' ? {kind: 'more', x: x - 200, y: y + 14} : null;
  if (a.startsWith('mode-')) S.mode = a.slice(5);
  if (a.startsWith('sort-')) S.sort = {key: a.slice(5), dir: S.sort.key === a.slice(5) ? -S.sort.dir : 1};
  switch (a) {
    case 'back': if (p.back.length) { p.fwd.push(p.loc); p.loc = p.back.pop(); p.sel.clear(); } break;
    case 'fwd': if (p.fwd.length) { p.back.push(p.loc); p.loc = p.fwd.pop(); p.sel.clear(); } break;
    case 'up': if (p.loc.dir && parentOf.get(p.loc.dir)) { const from = p.loc.dir; go({dir: parentOf.get(p.loc.dir)}); P().sel = new Set([from]); P().focus = from; } break;
    case 'newfolder': newFolder(); break;
    case 'newtext': newFolder('text'); break; case 'newdoc': newFolder('doc'); break; case 'newsheet': newFolder('sheet'); break;
    case 'cut': case 'copy': if (sel.length) { S.clip = {mode: a, ids: sel}; toast(`${a === 'cut' ? 'Cut' : 'Copied'} ${sel.length} item${sel.length > 1 ? 's' : ''}`); } break;
    case 'paste': if (S.clip && p.loc.dir) { moveItems(S.clip.ids, p.loc.dir, S.clip.mode === 'copy'); if (S.clip.mode === 'cut') S.clip = null; } break;
    case 'rename': if (sel.length === 1) S.renaming = {pane: t.active, id: sel[0]}; else if (sel.length > 1) S.dlg = {kind: 'renameall', ids: sel, pat: '{name}'}; break;
    case 'delete': if (p.loc.dir === trash.id) { S.dlg = null; sel.forEach(detach); toast(`Deleted ${sel.length} item${sel.length > 1 ? 's' : ''} for good`); } else trashItems(sel); p.sel.clear(); break;
    case 'restore': sel.forEach(id => { detach(id); attach(id, home.id); }); toast('Put back'); p.sel.clear(); break;
    case 'emptytrash': trash.kids = []; toast('Trash emptied'); break;
    case 'restoreall': [...trash.kids].forEach(k => { detach(k.id); attach(k.id, home.id); }); toast('Everything put back'); break;
    case 'duplicate': if (p.loc.dir) moveItems(sel, p.loc.dir, true); break;
    case 'undo': undo(); break;
    case 'share': if (sel.length) S.share = {x: Math.min(x - 160, desk.clientWidth - 345), y: Math.min(y + 14, desk.clientHeight - 300)}; break;
    case 'closeshare': S.share = null; break;
    case 'convert': if (sel.length) S.dlg = {kind: 'convert'}; break;
    case 'doconvert': { const to = S.dlg.to; S.dlg = null; convertSel(to); break; }
    case 'closedlg': S.dlg = null; break;
    case 'props': S.dlg = {kind: 'props'}; break;
    case 'link': S.share = null; S.dlg = {kind: 'link'}; break;
    case 'copylink': S.share = null; toast('QR code shown (scan it with a phone camera)'); break;
    case 'sysshare': S.share = null; toast('Opens the system share sheet'); break;
    case 'open': if (sel.length === 1) openItem(node(sel[0])); break;
    case 'openwith': toast('Opens in that app'); break;
    case 'opentab': { const target = sel.length === 1 && node(sel[0]).dir ? {dir: sel[0]} : (S.ctxLoc || p.loc); S.tabs.push({panes: [pane(target)], active: 0}); S.tab = S.tabs.length - 1; break; }
    case 'opensplit': if (t.panes.length < 2) t.panes.push(pane(S.ctxLoc || p.loc)); else t.panes[1 - t.active].loc = S.ctxLoc || p.loc; break;
    case 'pin': toast('Pinned to Favourites'); break;
    case 'newtab': S.tabs.push({panes: [pane({dir: home.id})], active: 0}); S.tab = S.tabs.length - 1; break;
    case 'split': if (t.panes.length > 1) { t.panes.splice(1); t.active = 0; } else { t.panes.push(pane({...p.loc})); t.active = 1; } break;
    case 'info': S.info = !S.info; break;
    case 'hidden': S.hidden = !S.hidden; break;
    case 'filter': S.filterOn = !S.filterOn; S.filter = ''; if (S.filterOn) S.focusInput = 'filter'; break;
    case 'term': S.term = !S.term; break;
    case 'selectall': itemsAt(p.loc).forEach(n => p.sel.add(n.id)); break;
    case 'invert': { const all = itemsAt(p.loc).map(n => n.id); p.sel = new Set(all.filter(id => !p.sel.has(id))); break; }
    case 'zip': if (p.loc.dir && sel.length) { const z = F((sel.length === 1 ? node(sel[0]).name.replace(/\.[^.]+$/, '') : 'Archive') + '.zip', sel.reduce((a, id) => a + dirSize(node(id)), 0) * .6, 0); index(z, null); attach(z.id, p.loc.dir); S.undo.push({type: 'new', items: [{id: z.id}]}); p.sel = new Set([z.id]); toast('Compressed to ' + z.name, true); } break;
    case 'extract': toast('Extracted into a folder next to it'); break;
    case 'meta': toast(`Removed location, camera and author info from ${sel.length || 1} file${sel.length > 1 ? 's' : ''}`); break;
    case 'quick': toast('Opens the quick editor'); break;
    case 'checksum': toast('SHA-256 copied: 9f2c…a71e'); break;
    case 'copypath': toast('Path copied'); break;
    case 'untag': sel.forEach(id => node(id).tag = null); break;
    case 'osmenu': S.osm = {x: Math.min(x, desk.clientWidth - 270), y: Math.max(4, Math.min(y - 40, desk.clientHeight - 380))}; break;
    case 'closemenu': S.osm = null; break;
    case 'pathedit': if (!S.pathEdit && p.loc.dir) S.pathEdit = true; break;
    case 'addnet': toast('Add SMB, SFTP, FTP, WebDAV or a cloud drive'); break;
    case 'settings': go({app: 'settings'}); break;
    case 'ql': if (sel.length) S.ql = {id: sel[0]}; break;
    case 'addtray': S.tray = [...new Set([...S.tray, ...sel])]; toast(`${S.tray.length} in the send list`); break;
    case 'versions': S.bk.sel = 'b2'; go({app: 'backup'}); S.bk.restore = {snap: 1, chosen: new Set(sel)}; break;
    case 'bkfolder': S.dlg = {kind: 'plan', what: new Set([one0(sel)]), from: 'This computer', to: 'Living-room NAS', when: 'As files change', keep: '90 days'}; break;
    case 'palette': S.pal = {q: '', i: 0, items: []}; break;
  }
}
function convertSel(to) {
  const p = P(); if (!p.loc.dir) return;
  const sel = [...p.sel].map(node), ext = to.split(' ')[0].toLowerCase().replace('text', 'txt').replace('markdown', 'md');
  const made = sel.map(n => { const c = F(n.name.replace(/\.[^.]+$/, '') + '.' + ext, Math.max(0.01, n.mb * 0.6), 0); index(c, null); attach(c.id, p.loc.dir); return c.id; });
  S.undo.push({type: 'new', items: made.map(id => ({id}))});
  addOp(`Converting ${sel.length} file${sel.length > 1 ? 's' : ''} to ${to}`, sel.reduce((a, n) => a + n.mb, 0) || 1, false);
  p.sel = new Set(made); toast(`Converted to ${to}. Originals kept.`, true);
}

/* ---------- desktop events ---------- */
desk.addEventListener('mousedown', e => {
  if (e.button !== 0) return;
  const row = e.target.closest('[data-id]'); const list = e.target.closest('.list');
  if (row && !S.renaming) { const pi = +row.closest('[data-pane]').dataset.pane; const p = P(pi); if (!p.sel.has(+row.dataset.id) || e.ctrlKey || e.metaKey || e.shiftKey) { selectClick(pi, +row.dataset.id, e); render(); } else T().active = pi; return; }
  if (list && !row && e.target.closest('.list') && !e.target.closest('.cols')) {
    const pi = +list.dataset.pane; T().active = pi; const p = P(pi);
    if (!(e.ctrlKey || e.metaKey)) p.sel.clear();
    if (S.renaming) commitRename($('#ren', desk)?.value);
    const lr = list.getBoundingClientRect(), sx = e.clientX - lr.left + list.scrollLeft, sy = e.clientY - lr.top + list.scrollTop, base = new Set(p.sel);
    S.band = {pi, sx, sy}; render();
    const L = desk.querySelector(`.list[data-pane="${pi}"]`), band = document.createElement('div'); band.className = 'band'; L.appendChild(band);
    const move = ev => {
      const cx = ev.clientX - lr.left + L.scrollLeft, cy = ev.clientY - lr.top + L.scrollTop;
      const x1 = Math.min(sx, cx), y1 = Math.min(sy, cy), x2 = Math.max(sx, cx), y2 = Math.max(sy, cy);
      Object.assign(band.style, {left: x1 + 'px', top: y1 + 'px', width: x2 - x1 + 'px', height: y2 - y1 + 'px'});
      p.sel = new Set(base);
      L.querySelectorAll('[data-id]').forEach(r => { const rr = r.getBoundingClientRect(), rx = rr.left - lr.left + L.scrollLeft, ry = rr.top - lr.top + L.scrollTop; const hit = rx < x2 && rx + rr.width > x1 && ry < y2 && ry + rr.height > y1; r.classList.toggle('sel', hit || base.has(+r.dataset.id)); if (hit) p.sel.add(+r.dataset.id); });
    };
    const up = () => { removeEventListener('mousemove', move); removeEventListener('mouseup', up); S.band = null; render(); };
    addEventListener('mousemove', move); addEventListener('mouseup', up);
  }
});
desk.addEventListener('click', e => {
  const el = e.target.closest('[data-act],[data-go],[data-tab],[data-closetab],[data-sort],[data-sendto],[data-convto],[data-tag],[data-toast],[data-pick],[data-q],[data-person]');
  const stopEl = e.target.closest('[data-stop]'); if (stopEl && !(el && stopEl.contains(el))) return;
  const row = e.target.closest('[data-id]');
  if (!el && row && e.detail > 1) return;
  if (!el && row && !S.renaming && !(e.ctrlKey || e.metaKey || e.shiftKey)) { const pi = +row.closest('[data-pane]').dataset.pane; selectClick(pi, +row.dataset.id, e); render(); return; }
  if (!el) return;
  const d = el.dataset;
  if (d.closetab != null) { e.stopPropagation(); S.tabs.splice(+d.closetab, 1); S.tab = Math.min(S.tab, S.tabs.length - 1); }
  else if (d.tab != null) S.tab = +d.tab;
  else if (d.go) { const pi = el.closest('[data-panebox]') ? +el.closest('[data-panebox]').dataset.panebox : T().active; go(JSON.parse(d.go), pi); }
  else if (d.sort) S.sort = {key: d.sort, dir: S.sort.key === d.sort ? -S.sort.dir : 1};
  else if (d.sendto) { const ids = [...P().sel]; S.menu = null; sendTo(d.sendto, ids); const pp = PEOPLE.find(x => x.id === d.sendto); toast(`${pp.mine ? 'Sending' : 'Asking'} ${pp.name}${pp.mine ? '' : ' to accept'}…`); }
  else if (d.convto) { S.menu = null; convertSel(d.convto); }
  else if (d.tag) { [...P().sel].forEach(id => node(id).tag = d.tag); S.menu = null; }
  else if (d.toast) toast(d.toast);
  else if (d.pick) S.dlg.to = d.pick;
  else if (d.q) S.dlg.q = d.q;
  else if (d.person) { const pp = PEOPLE.find(q => q.id === d.person); if (e.ctrlKey || e.metaKey) { S.pickP = S.pickP || []; S.pickP = S.pickP.includes(pp.id) ? S.pickP.filter(i => i !== pp.id) : [...S.pickP, pp.id]; } else if (S.tray.length) { sendTo(pp.id, S.tray); toast(`${pp.mine ? 'Sending' : 'Asking'} ${pp.name}${pp.mine ? '' : ' to accept'}…`); } else { S.dlg = {kind: 'pick', chosen: new Set(), q: '', then: pp.id}; } }
  else if (d.act) act(d.act, e);
  render();
});
desk.addEventListener('dblclick', e => {
  const row = e.target.closest('[data-id]'); if (!row || S.renaming) return;
  openItem(node(+row.dataset.id), +row.closest('[data-pane]').dataset.pane); render();
});
desk.addEventListener('contextmenu', e => {
  e.preventDefault();
  const r = desk.getBoundingClientRect(), x = e.clientX - r.left, y = e.clientY - r.top;
  const row = e.target.closest('[data-id]'), side = e.target.closest('.si[data-go]'), list = e.target.closest('.list');
  S.share = null; S.osm = null;
  if (row) { const pi = +row.closest('[data-pane]').dataset.pane; T().active = pi; if (!P(pi).sel.has(+row.dataset.id)) { P(pi).sel = new Set([+row.dataset.id]); P(pi).anchor = +row.dataset.id; } P(pi).focus = +row.dataset.id; S.menu = {kind: 'item', x, y}; }
  else if (side) { const loc = JSON.parse(side.dataset.go); S.ctxLoc = loc; S.menu = {kind: loc.dir === trash.id ? 'trash' : 'side', x, y}; }
  else if (list) { T().active = +list.dataset.pane; P().sel.clear(); S.menu = {kind: 'empty', x, y}; }
  else return;
  render();
});
desk.addEventListener('input', e => {
  if (e.target.id === 'q') { S.q = e.target.value; P().sel.clear(); S.focusInput = 'q'; render(); }
  if (e.target.id === 'filter') { S.filter = e.target.value; S.focusInput = 'filter'; render(); }
  if (e.target.id === 'zoom') { S.iconSize = +e.target.value; desk.querySelectorAll('.grid').forEach(g => g.style.setProperty('--cell', S.iconSize + 'px')); }
});
desk.addEventListener('change', e => { if (e.target.id === 'disc') { S.discover = e.target.value; toast(e.target.value === 'off' ? 'Nobody can see you now' : e.target.value === 'contacts' ? 'Only your devices can see you' : 'Everyone nearby can see you for 10 minutes'); render(); } });
desk.addEventListener('keydown', e => {
  if (e.target.id === 'ren') { if (e.key === 'Enter') { commitRename(e.target.value); render(); desk.focus(); } if (e.key === 'Escape') { S.renaming = null; render(); desk.focus(); } return; }
  if (e.target.id === 'pathin') { if (e.key === 'Enter') { const parts = e.target.value.split('/').filter(Boolean); let cur = home; for (const part of parts.slice(1)) { const nx = (cur.kids || []).find(k => k.dir && k.name.toLowerCase() === part.toLowerCase()); if (!nx) { toast(`Can’t find “${part}”`); break; } cur = nx; } go({dir: cur.id}); S.pathEdit = false; render(); desk.focus(); } if (e.key === 'Escape') { S.pathEdit = false; render(); desk.focus(); } return; }
  if (e.target.matches('input,textarea')) { if (e.key === 'Escape') { e.target.blur(); desk.focus(); } return; }
  const p = P(), list = itemsAt(p.loc), ids = list.map(n => n.id), ctrl = e.ctrlKey || e.metaKey;
  const k = e.key;
  const mv = delta => { let i = ids.indexOf(p.focus); i = i < 0 ? 0 : Math.max(0, Math.min(ids.length - 1, i + delta)); const id = ids[i]; if (e.shiftKey) { const a = ids.indexOf(p.anchor ?? id); p.sel = new Set(ids.slice(Math.min(a, i), Math.max(a, i) + 1)); } else { p.sel = new Set([id]); p.anchor = id; } p.focus = id; };
  const perRow = S.mode === 'icons' ? Math.max(1, Math.floor((desk.querySelector('.list')?.clientWidth || 600) / (S.iconSize + 4))) : 1;
  let handled = true;
  if (k === 'ArrowDown') mv(perRow); else if (k === 'ArrowUp') mv(-perRow);
  else if (k === 'ArrowRight' && S.mode === 'icons') mv(1); else if (k === 'ArrowLeft' && S.mode === 'icons') mv(-1);
  else if (k === 'ArrowLeft' && e.altKey) act('back'); else if (k === 'ArrowRight' && e.altKey) act('fwd');
  else if (k === 'Enter' && e.altKey) act('props');
  else if (k === 'Enter') { if (p.sel.size === 1) openItem(node([...p.sel][0])); }
  else if (k === 'Backspace') act('up');
  else if (k === 'F2') act('rename'); else if (k === 'Delete') act('delete'); else if (k === 'F3') act('split'); else if (k === 'F4') act('term'); else if (k === 'F11') act('info');
  else if (k === 'Escape') { S.menu = null; S.share = null; S.dlg = null; S.osm = null; p.sel.clear(); }
  else if (ctrl && k.toLowerCase() === 'a') act('selectall'); else if (ctrl && k.toLowerCase() === 'c' && e.shiftKey) act('copypath');
  else if (ctrl && k.toLowerCase() === 'c') act('copy'); else if (ctrl && k.toLowerCase() === 'x') act('cut'); else if (ctrl && k.toLowerCase() === 'v') act('paste');
  else if (ctrl && k.toLowerCase() === 'z') act('undo'); else if (ctrl && k.toLowerCase() === 't') act('newtab'); else if (ctrl && k.toLowerCase() === 'w') { if (S.tabs.length > 1) { S.tabs.splice(S.tab, 1); S.tab = Math.max(0, S.tab - 1); } }
  else if (ctrl && k.toLowerCase() === 'n' && e.shiftKey) act('newfolder'); else if (ctrl && k.toLowerCase() === 'h') act('hidden'); else if (ctrl && k.toLowerCase() === 'i') act('filter'); else if (ctrl && k.toLowerCase() === 'd') act('duplicate'); else if (ctrl && k.toLowerCase() === 'f') { S.focusInput = 'q'; }
  else if (k === 'F10' && e.shiftKey) act('osmenu');
  else if (k.length === 1 && !ctrl && /\S/.test(k)) { S.typed = (Date.now() - (S.typedAt || 0) < 800 ? S.typed || '' : '') + k.toLowerCase(); S.typedAt = Date.now(); const hit = list.find(n => n.name.toLowerCase().startsWith(S.typed)); if (hit) { p.sel = new Set([hit.id]); p.focus = hit.id; p.anchor = hit.id; } }
  else handled = false;
  if (handled) { e.preventDefault(); render(); desk.focus(); const f = desk.querySelector('.focus'); f?.scrollIntoView({block: 'nearest'}); }
});
desk.addEventListener('focusout', e => { if (e.target.id === 'ren' && S.renaming) { commitRename(e.target.value); setTimeout(render); } });

/* drag and drop: rows to folders, panes, tabs, sidebar, devices and people; files from the computer into folders */
let drag = null, ghost = null;
desk.addEventListener('dragstart', e => {
  const row = e.target.closest('[data-id]'); if (!row) return;
  const pi = +row.closest('[data-pane]').dataset.pane, p = P(pi), id = +row.dataset.id;
  if (!p.sel.has(id)) { p.sel = new Set([id]); p.anchor = id; }
  drag = {ids: [...p.sel], pi};
  e.dataTransfer.effectAllowed = 'copyMove'; e.dataTransfer.setData('text/plain', drag.ids.map(i => node(i).name).join('\n'));
  ghost = document.createElement('div'); ghost.className = 'dragghost'; ghost.textContent = drag.ids.length === 1 ? node(drag.ids[0]).name : drag.ids.length + ' items'; ghost.style.top = '-100px'; document.body.appendChild(ghost);
  e.dataTransfer.setDragImage(ghost, -12, -6);
  setTimeout(() => desk.querySelectorAll('.sel').forEach(r => r.classList.add('ghost')));
});
desk.addEventListener('dragend', () => { drag = null; ghost?.remove(); desk.querySelectorAll('.ghost,.drop').forEach(r => r.classList.remove('ghost', 'drop')); });
const dropTarget = e => {
  let el = e.target.closest('[data-drop]');
  while (el && !el.dataset.drop) el = el.parentElement?.closest('[data-drop]');
  return el;
};
let tabHover;
desk.addEventListener('dragover', e => {
  const el = dropTarget(e); desk.querySelectorAll('.drop').forEach(r => r !== el && r.classList.remove('drop'));
  if (!el) return;
  const d = el.dataset.drop;
  if (drag && d.startsWith('dir:') && drag.ids.some(id => id === +d.slice(4) || isAncestor(id, +d.slice(4)))) return;
  e.preventDefault(); e.dataTransfer.dropEffect = (e.ctrlKey || e.altKey || d.startsWith('person') || !drag) ? 'copy' : 'move';
  if (el.classList.contains('list')) el.closest('.pane').classList.add('drop'); else el.classList.add('drop');
  if (d.startsWith('tab:') && +d.slice(4) !== S.tab) { clearTimeout(tabHover); tabHover = setTimeout(() => { S.tab = +d.slice(4); render(); }, 700); }
});
desk.addEventListener('dragleave', e => { const el = dropTarget(e); if (el && !el.contains(e.relatedTarget)) { el.classList.remove('drop'); el.closest('.pane')?.classList.remove('drop'); } });
desk.addEventListener('drop', e => {
  const el = dropTarget(e); if (!el) return; e.preventDefault(); clearTimeout(tabHover);
  const d = el.dataset.drop, copy = e.ctrlKey || e.altKey;
  if (!drag) {
    // Files dragged in from the computer.
    const fs = [...e.dataTransfer.files]; if (!fs.length) return;
    const to = d.startsWith('dir:') ? +d.slice(4) : P().loc.dir;
    if (d === 'tray') { const made = fs.map(f => { const n = F(f.name, f.size / 1048576, 0); index(n, null); attach(n.id, downloads); return n.id; }); S.tray.push(...made); }
    else if (d.startsWith('person:')) { const made = fs.map(f => { const n = F(f.name, f.size / 1048576, 0); index(n, null); return n.id; }); sendTo(d.slice(7), made); }
    else if (to) { fs.forEach(f => { const n = F(f.name, f.size / 1048576, 0); index(n, null); attach(n.id, to); }); toast(`Copied ${fs.length} file${fs.length > 1 ? 's' : ''} here`); }
    render(); return;
  }
  const ids = drag.ids;
  if (d.startsWith('dir:')) moveItems(ids, +d.slice(4), copy || pathTo(+d.slice(4))[0] !== pathTo(ids[0])[0]);
  else if (d === 'trash') trashItems(ids);
  else if (d.startsWith('tab:')) { const tb = S.tabs[+d.slice(4)], loc = tb.panes[tb.active].loc; if (loc.dir) moveItems(ids, loc.dir, copy); }
  else if (d.startsWith('person:')) { sendTo(d.slice(7), ids); }
  else if (d === 'nearby') { S.tray = [...new Set([...S.tray, ...ids])]; go({nearby: true}); toast('Added to the send list. Now click someone.'); }
  else if (d === 'tray') { S.tray = [...new Set([...S.tray, ...ids])]; }
  drag = null; ghost?.remove(); render();
});

/* ---------- phone ---------- */
const phone = $('#phone');
function phItems() { const l = S.ph.loc; return l.nearby ? [] : itemsAt(l); }
function renderPhone() {
  const ph = S.ph; phone.className = 'scr fm' + (S.theme === 'light' ? ' light' : '');
  const sel = ph.sel.size, loc = ph.loc, tab = ph.tab || 'files';
  const chips = [['nearby', 'Nearby', 'cell_tower', {nearby: true}], ['pixel', 'Phone', 'smartphone', {dir: pixel.id}], ['recent', 'Recent', 'schedule', {recent: true}], ['pc', 'Alex-Desktop', 'desktop_windows', {dir: home.id}], ['nas', 'NAS', 'dns', {dir: nas.id}], ['trash', 'Trash', 'delete', {dir: trash.id}]];
  const top = sel ? `<div class="psel"><button class="ib" data-pact="clear" aria-label="Clear">${ic('close')}</button><h2>${sel} selected</h2><button class="ib" data-pact="all" aria-label="Select all">${ic('select_all')}</button></div>`
    : `<div class="ptop">${ph.back.length ? `<button class="ib" data-pact="back" aria-label="Back">${ic('arrow_back')}</button>` : ''}<h2>${esc({files: 'Files', nearby: 'Nearby', activity: 'Activity', backup: 'Backup'}[tab])}</h2><button class="ib" data-pact="search" aria-label="Search">${ic('search')}</button><button class="ib" data-pact="more" aria-label="More">${ic('more_vert')}</button></div>`;
  const chipH = sel || tab !== 'files' ? '' : `<div class="pchips">${chips.map(([k, l, i, lc]) => `<button class="pchip" aria-pressed="${sameLoc(ph.root || {}, lc)}" data-pgo='${JSON.stringify(lc)}'>${ic(i)}${l}</button>`).join('')}</div>`;
  const crumb = loc.dir && !sel && tab === 'files' ? `<div class="pcrumb">${pathTo(loc.dir).map((id, i) => `${i ? ic('chevron_right') : ''}<button data-pdir="${id}">${esc(node(id).name)}</button>`).join('')}</div>` : '';
  let body;
  if (tab === 'activity') body = phActivity();
  else if (tab === 'backup') body = phBackup();
  else if (loc.nearby) body = `<div class="nearby" style="padding:12px">${phTray()}<p class="lead" style="margin:10px 0">${ph.tray?.size ? 'Tap someone to send these.' : 'Add files, then tap someone. They see you while FluidFiles is open, over Wi-Fi or Bluetooth.'}</p><div class="people" style="gap:10px 4px">${PEOPLE.filter(p => p.id !== 'pixel').concat([{id: 'pc', name: 'Alex-Desktop', mine: true, icon: 'desktop_windows', via: 'wifi', col: '#0a84ff'}]).map(p => personBtn(p, ph.send[p.id], `data-pperson="${p.id}"`)).join('')}</div><div class="disc">${ic('cell_tower')} Discoverable by everyone for 10 minutes</div></div>`;
  else {
    const items = phItems();
    body = `<div class="plist">${items.map(n => { const k = n.dir ? null : kindOf(n.name); const pic = n.dir ? `<span class="pic dir">${ic(n.device ? 'smartphone' : 'folder', 'f')}</span>` : (k === 'image' || k === 'video') ? `<span class="pic th" style="--h:${hue(n.name)}">${k === 'video' ? ic('play_arrow', 'f') : ''}</span>` : `<span class="pic" style="--c:${KIND[k]?.[1] || '#a0a3ad'}">${ic(KIND[k]?.[0] || 'draft', 'f')}</span>`; return `<button class="prow ${ph.sel.has(n.id) ? 'sel' : ''}" data-pid="${n.id}">${pic}<span class="t"><b>${esc(n.name)}</b><small>${n.dir ? n.kids.length + ' items' : sizeTxt(n.mb) + ' · ' + dateTxt(n.mtime)}</small></span>${sel ? `<span class="pck">${ph.sel.has(n.id) ? ic('check') : ''}</span>` : n.dir ? '' : `<span class="ib" data-pmenu="${n.id}" style="width:32px;height:32px">${ic('more_vert')}</span>`}</button>`; }).join('') || `<div class="empty">${ic('folder_open')}<b>Empty</b></div>`}</div>`;
  }
  const bar = sel ? `<div class="pbar"><button data-pact="share">${ic('ios_share')}Share</button><button data-pact="convert">${ic('autorenew')}Convert</button><button data-pact="move">${ic('drive_file_move')}Move</button><button data-pact="delete">${ic('delete')}Delete</button><button data-pact="more2">${ic('more_horiz')}More</button></div>`
    : `<div class="pbar">${[['files', 'folder', 'Files'], ['nearby', 'cell_tower', 'Nearby'], ['activity', 'swap_vert', 'Activity'], ['backup', 'backup', 'Backup']].map(([k, i, l]) => `<button aria-current="${tab === k}" data-ptab="${k}">${ic(i, tab === k ? 'f' : '')}${l}${k === 'activity' && S.incoming ? '<span class="pdot"></span>' : ''}</button>`).join('')}</div>`;
  phone.innerHTML = `<div class="sb"><span>12:30</span><span>${ic('wifi')}${ic('bluetooth')}${ic('battery_5_bar')}</span></div>${top}${chipH}${crumb}${body}${bar}<div class="gest"></div>${phSheet()}${ph.toast ? `<div class="ptoast">${esc(ph.toast)}</div>` : ''}`;
}
function phTray() {
  const ph = S.ph; ph.tray = ph.tray || new Set(); const items = [...ph.tray].map(node).filter(Boolean);
  return `<div class="tray ${items.length ? '' : 'empty'}" style="width:100%"><div class="trh"><b>${items.length ? items.length + ' to send' : 'Files to send'}</b><span class="grow"></span>${items.length ? `<button class="btn" data-pact="trayclear">Clear</button>` : ''}<button class="btn primary" data-pact="pick">${ic('add')} Add</button></div>${items.length ? `<div class="trl">${items.map(n => `<span class="tchip">${icon(n)}<span>${esc(n.name)}</span><button data-ptray="${n.id}">${ic('close')}</button></span>`).join('')}</div>` : ''}</div>`;
}
function phActivity() {
  const rows = XF.slice(0, 8).map(x => { const p = PEOPLE.find(q => q.id === x.who); const run = x.state === 'running' || x.state === 'paused'; return `<div class="prow" style="height:auto;padding:10px 16px"><span class="xav" style="background:${x.kind === 'convert' ? '#7a5af8' : x.kind === 'backup' ? '#2fa36b' : p?.col || '#6f717a'}">${ic(x.kind === 'convert' ? 'autorenew' : x.kind === 'backup' ? 'backup' : x.dir === 'in' ? 'south_west' : 'north_east')}</span><span class="t"><b>${x.kind ? esc(x.what) : (x.dir === 'in' ? 'From ' : 'To ') + esc(whoName(x.who))}</b><small>${x.kind ? x.n + ' files' : esc(x.what)} · ${run ? Math.floor(x.pct) + '%' : x.state === 'failed' ? esc(x.why || 'Failed') : ago(x.when)}</small>${run ? `<span class="meter"><i style="width:${x.pct}%"></i></span>` : ''}</span></div>`; }).join('');
  return `<div class="plist">${S.incoming ? `<div class="card inc ph">${incHtml()}</div>` : ''}${rows}</div>`;
}
function phBackup() {
  return `<div class="plist" style="padding:4px 12px">${PLANS.map(b => { const r = S.bk.running[b.id]; return `<div class="card pbk"><div class="bkh"><span class="xav" style="background:${b.state === 'warn' ? '#d38b1f' : '#2fa36b'}">${ic(b.fromIcon)}</span><div class="t"><b>${esc(b.name)}</b><small>${esc(b.to)}</small></div></div>${r ? `<div class="meter"><i style="width:${r.pct}%"></i></div>` : ''}<small class="mut">${r ? 'Backing up… ' + Math.floor(r.pct) + '%' : (b.state === 'warn' ? '⚠ ' : '') + 'Last ' + ago(b.last) + ' · next ' + esc(b.next)}</small><div class="row2" style="justify-content:flex-start"><button class="btn primary" data-pbk="${b.id}" ${r ? 'disabled' : ''}>Back up now</button><button class="btn" data-pact="toast" data-msg="Pick a date, then the files to bring back">Restore</button></div></div>`; }).join('')}<button class="btn" style="width:100%;height:40px;justify-content:center;margin:6px 0" data-pact="toast" data-msg="Pick what, where and when">${ic('add')} New backup</button><button class="btn" style="width:100%;height:40px;justify-content:center" data-pact="toast" data-msg="Open FluidFiles on the new phone to start">${ic('phonelink_setup')} Move to a new phone</button></div>`;
}
function phSheet() {
  const ph = S.ph, sh = ph.sheet; if (!sh) return '';
  const sel = [...ph.sel].map(node);
  if (sh.kind === 'share') return `<div class="psheet" data-pact="closesheet"><div data-pstop><div class="hd"></div><h4>Share ${sel.length} item${sel.length === 1 ? '' : 's'}</h4><p>People and devices nearby</p><div class="people">${PEOPLE.filter(p => p.id !== 'pixel').concat([{id: 'pc', name: 'Alex-Desktop', mine: true, icon: 'desktop_windows', via: 'wifi', col: '#0a84ff'}]).map(p => personBtn(p, ph.send[p.id], `data-pperson="${p.id}"`)).join('')}</div><div class="pact"><button data-pact="link">${ic('link')}Link</button><button data-pact="qr">${ic('qr_code_2')}QR code</button><button data-pact="convert">${ic('autorenew')}Convert</button><button data-pact="sys">${ic('share')}More apps</button></div></div></div>`;
  if (sh.kind === 'item') { const n = node(sh.id), k = kindOf(n.name); return `<div class="psheet" data-pact="closesheet"><div data-pstop><div class="hd"></div><h4>${esc(n.name)}</h4><p>${sizeTxt(n.mb)} · ${dateTxt(n.mtime)}</p><div class="pact"><button data-pact="share1">${ic('ios_share')}Share</button><button data-pact="open">${ic('open_in_new')}Open</button><button data-pact="convert1" ${FORMATS[k] ? '' : 'disabled'}>${ic('autorenew')}Convert</button><button data-pact="del1">${ic('delete')}Delete</button></div><div class="plistm"><button data-pact="toast" data-msg="Rename (a text field in the real app)">${ic('edit')}Rename</button><button data-pact="toast" data-msg="Copied. Paste it in another folder.">${ic('content_copy')}Copy</button><button data-pact="toast" data-msg="Pick a folder">${ic('drive_file_move')}Move to…</button><button data-pact="toast" data-msg="Removed location and camera info">${ic('location_off')}Remove metadata</button><button data-pact="toast" data-msg="Made a ZIP next to it">${ic('folder_zip')}Compress</button><button data-pact="toast" data-msg="Size, dates and checksum">${ic('info')}Details</button></div></div></div>`; }
  if (sh.kind === 'convert') { const k = kindOf(sel[0]?.name || node(sh.id || 0)?.name || ''); return `<div class="psheet" data-pact="closesheet"><div data-pstop><div class="hd"></div><h4>Convert to</h4><p>The originals are kept.</p><div class="opts" style="display:flex;flex-wrap:wrap;gap:6px">${(FORMATS[k] || []).map(f => `<button class="chip" data-pconv="${esc(f)}">${esc(f)}</button>`).join('')}</div></div></div>`; }
  if (sh.kind === 'pick') { const all = [...kids(kids(pixel.id)[0].id), ...kids(kids(pixel.id)[1].id)]; return `<div class="psheet" data-pact="closesheet"><div data-pstop><div class="hd"></div><h4>Add files to send</h4><p>${ph.tray.size} selected</p>${all.map(n => `<button class="prow ${ph.tray.has(n.id) ? 'sel' : ''}" data-ptray="${n.id}" style="padding:0 4px">${icon(n)}<span class="t"><b>${esc(n.name)}</b><small>${sizeTxt(n.mb)}</small></span><span class="pck">${ph.tray.has(n.id) ? ic('check') : ''}</span></button>`).join('')}<button class="btn primary" style="width:100%;height:40px;margin-top:10px;justify-content:center" data-pact="closesheet">Done</button></div></div>`; }
  if (sh.kind === 'settings') return `<div class="psheet" data-pact="closesheet"><div data-pstop><div class="hd"></div><h4>Settings</h4><p>Turn parts of the app on or off.</p><div class="card set">${FEATS.filter(f => f[0] !== 'deflt' && f[0] !== 'osmenu').map(([k, i, t, d]) => setRow(`${ic(i, 'si2')} ${t}`, d, sw('feat.' + k, S.feat[k]))).join('')}${setRow('Remove location from photos I send', '', sw('set.stripLoc', S.set.stripLoc))}${setRow('Accept from my devices without asking', '', sw('set.autoMine', S.set.autoMine))}</div></div></div>`;
  if (sh.kind === 'more') return `<div class="psheet" data-pact="closesheet"><div data-pstop><div class="hd"></div><div class="plistm" style="margin:0"><button data-pact="toast" data-msg="New folder">${ic('create_new_folder')}New folder</button><button data-pact="sort">${ic('sort')}Sort by name</button><button data-pact="toast" data-msg="Hidden files shown">${ic('visibility')}Show hidden files</button><button data-pact="settings">${ic('settings')}Settings</button><button data-pact="toast" data-msg="Link a device: it shows up on its own, then you check a 6-digit code once">${ic('add_link')}Link a device</button></div></div></div>`;
  return '';
}
let pressT, pressed = false;
phone.addEventListener('pointerdown', e => { const r = e.target.closest('[data-pid]'); if (!r || e.target.closest('[data-pmenu]')) return; pressed = false; pressT = setTimeout(() => { pressed = true; S.ph.sel.add(+r.dataset.pid); render(); }, 450); });
phone.addEventListener('pointerup', () => clearTimeout(pressT));
phone.addEventListener('click', e => {
  const ph = S.ph;
  if (e.target.closest('[data-pstop]') && !e.target.closest('[data-pact],[data-pperson],[data-pconv],[data-ptray],[data-x]')) return;
  const xb = e.target.closest('[data-x]'); if (xb && phone.contains(xb)) { x(xb.dataset.x, xb.dataset.arg, xb, e); render(); return; }
  const t = e.target.closest('[data-pact],[data-pgo],[data-pid],[data-pdir],[data-pperson],[data-pmenu],[data-pconv],[data-ptab],[data-ptray],[data-pbk]'); if (!t) return;
  const d = t.dataset;
  const ptoast = m => { ph.toast = m; clearTimeout(ph.tt); ph.tt = setTimeout(() => { ph.toast = null; render(); }, 2600); };
  if (d.ptab) { if (d.ptab === 'nearby') { ph.tray = new Set([...(ph.tray || []), ...ph.sel]); if (!ph.loc.nearby) ph.lastLoc = ph.loc; ph.loc = {nearby: true}; } else if (d.ptab === 'files') ph.loc = ph.lastLoc || ph.loc.nearby && {dir: pixel.id} || ph.loc; else if (!ph.loc.nearby) ph.lastLoc = ph.loc; ph.tab = d.ptab; ph.sel.clear(); ph.sheet = null; }
  else if (d.ptray) { const id = +d.ptray; ph.tray.has(id) ? ph.tray.delete(id) : ph.tray.add(id); }
  else if (d.pbk) { runBackup(d.pbk); }
  else if (d.pmenu) { e.stopPropagation(); ph.sheet = {kind: 'item', id: +d.pmenu}; }
  else if (d.pid) { if (pressed) { pressed = false; return; } const id = +d.pid, n = node(id); if (ph.sel.size) { ph.sel.has(id) ? ph.sel.delete(id) : ph.sel.add(id); } else if (n.dir) { ph.back.push(ph.loc); ph.loc = {dir: id}; } else ptoast('Opens ' + n.name); }
  else if (d.pgo) { const lc = JSON.parse(d.pgo); if (lc.nearby) { ph.tab = 'nearby'; ph.tray = new Set([...(ph.tray || []), ...ph.sel]); ph.lastLoc = ph.loc; ph.loc = lc; ph.sel.clear(); } else { ph.back.push(ph.loc); ph.loc = lc; ph.root = lc; ph.sel.clear(); } }
  else if (d.pdir) { ph.back.push(ph.loc); ph.loc = {dir: +d.pdir}; }
  else if (d.pperson) { const ids = ph.sel.size ? [...ph.sel] : ph.sheet?.id ? [ph.sheet.id] : ph.tray?.size ? [...ph.tray] : []; if (!ids.length) { ph.sheet = {kind: 'pick'}; ph.tray = ph.tray || new Set(); } else { sendTo(d.pperson === 'pc' ? 'pixel' : d.pperson, ids, 'phone'); if (d.pperson === 'pc') { ph.send.pc = ph.send.pixel; delete ph.send.pixel; } } }
  else if (d.pconv) { ph.sheet = null; ptoast(`Converting to ${d.pconv}. Originals kept.`); ph.sel.clear(); }
  else switch (d.pact) {
    case 'clear': ph.sel.clear(); break;
    case 'all': phItems().forEach(n => ph.sel.add(n.id)); break;
    case 'back': ph.loc = ph.back.pop() || ph.loc; ph.sel.clear(); break;
    case 'share': ph.sheet = {kind: 'share'}; break;
    case 'share1': ph.sel = new Set([ph.sheet.id]); ph.sheet = {kind: 'share'}; break;
    case 'convert': ph.sheet = {kind: 'convert'}; break;
    case 'convert1': ph.sel = new Set([ph.sheet.id]); ph.sheet = {kind: 'convert'}; break;
    case 'delete': { const ids = [...ph.sel]; ids.forEach(id => { detach(id); attach(id, trash.id); }); ph.sel.clear(); ptoast(`Moved ${ids.length} to Trash`); break; }
    case 'del1': detach(ph.sheet.id); attach(ph.sheet.id, trash.id); ph.sheet = null; ptoast('Moved to Trash'); break;
    case 'move': ptoast('Pick a folder to move them to'); break;
    case 'more': ph.sheet = {kind: 'more'}; break;
    case 'more2': ph.sheet = {kind: 'item', id: [...ph.sel][0]}; break;
    case 'closesheet': ph.sheet = null; break;
    case 'link': ph.sheet = null; ptoast('Link copied: fluid.link/7-guitar-ocean'); break;
    case 'qr': ph.sheet = null; ptoast('Shows a QR code to scan'); break;
    case 'sys': ph.sheet = null; ptoast('Opens the Android share sheet'); break;
    case 'open': ph.sheet = null; ptoast('Opens in its app'); break;
    case 'search': ptoast('Search across this phone and your devices'); break;
    case 'settings': ph.sheet = {kind: 'settings'}; break;
    case 'pick': ph.tray = ph.tray || new Set(); ph.sheet = {kind: 'pick'}; break;
    case 'trayclear': ph.tray = new Set(); break;
    case 'sort': ph.sheet = null; break;
    case 'toast': ph.sheet = null; ptoast(d.msg); break;
  }
  render();
});

/* ================= draft 9: everything from the old app, inside the file manager ================= */
const APPS = {
  activity: ['Activity', 'swap_vert'], backup: ['Backup', 'backup'], devices: ['Your devices', 'devices'],
  auto: ['Automations', 'bolt'], settings: ['Settings', 'settings'], storage: ['Storage', 'pie_chart'],
};
let locIcon = loc => loc.nearby ? 'cell_tower' : loc.app ? APPS[loc.app][1] : loc.tag ? 'label' : loc.recent ? 'schedule' : 'folder';
Object.assign(S, {
  tray: [], incoming: null, ql: null, pal: null, accent: null, density: 'compact',
  feat: {send: true, convert: true, backup: true, auto: true, web: true, bt: true, osmenu: true, deflt: false},
  set: {saveTo: 'Downloads › FluidFiles', sortRecv: false, autoMine: true, dup: 'ask', verify: true, conn: 'auto', askEach: false, internet: true, stripLoc: true, notif: true, notifDone: true, updates: 'ask'},
  bk: {sel: 'b1', restore: null, running: {}},
  linking: null,
});
const XF = [
  {id: 'x1', dir: 'out', who: 'pixel', what: 'Quarterly report.docx', n: 1, mb: 0.9, pct: 100, state: 'done', via: 'wifi', when: NOW - 0.1 * DAY},
  {id: 'x2', dir: 'in', who: 'maya', what: '12 photos', n: 12, mb: 46, pct: 100, state: 'done', via: 'bluetooth', when: NOW - 1.2 * DAY},
  {id: 'x3', dir: 'out', who: 'sam', what: 'Pitch deck.pptx', n: 1, mb: 6.4, pct: 100, state: 'failed', via: 'wifi', when: NOW - 2 * DAY, why: 'Sam declined'},
  {id: 'x4', dir: 'in', who: 's25', what: 'IMG_0004.jpg', n: 1, mb: 3, pct: 100, state: 'done', via: 'bluetooth', when: NOW - 3 * DAY},
  {id: 'c1', kind: 'convert', what: '3 HEIC photos to JPG', n: 3, mb: 9, pct: 100, state: 'done', when: NOW - 0.5 * DAY},
  {id: 'k1', kind: 'backup', what: 'Phone photos and videos', n: 41, mb: 380, pct: 100, state: 'done', when: NOW - 0.25 * DAY},
];
const PLANS = [
  {id: 'b1', name: 'Phone photos and videos', from: 'Alex’s Pixel 8', fromIcon: 'smartphone', what: ['Photos', 'Videos', 'Screenshots'], to: 'Living-room NAS', when: 'Every night when charging on Wi-Fi', last: NOW - 0.25 * DAY, next: 'Tonight, 2:00 AM', size: '48.2 GB', keep: 'Every version for 30 days, then one a month', state: 'ok', enc: true},
  {id: 'b2', name: 'Documents and Desktop', from: 'This computer', fromIcon: 'desktop_windows', what: ['Documents', 'Desktop'], to: 'Living-room NAS + USB drive (E:)', when: 'Every hour', last: NOW - 0.03 * DAY, next: 'In 38 minutes', size: '3.1 GB', keep: 'Every version for 90 days', state: 'ok', enc: true},
  {id: 'b3', name: 'Galaxy S25 everything', from: 'Galaxy S25', fromIcon: 'smartphone', what: ['Photos', 'Contacts', 'Messages', 'Apps', 'Downloads'], to: 'This computer', when: 'Every day', last: NOW - 3 * DAY, next: 'When it’s back on Wi-Fi', size: '21.7 GB', keep: 'Last 10 versions', state: 'warn', msg: 'Last backup was 3 days ago. The phone hasn’t been on your Wi-Fi since.', enc: false},
];
const SNAPS = [0.25, 1.25, 2.25, 3.25, 6.25, 13.25, 30.25, 61.25].map(d => NOW - d * DAY);
const LINKED = [
  {id: 'pixel', name: 'Alex’s Pixel 8', icon: 'smartphone', kind: 'Android phone', on: true, via: 'wifi', batt: 82, used: 92, cap: 128, dir: pixel.id},
  {id: 's25', name: 'Galaxy S25', icon: 'smartphone', kind: 'Android phone', on: true, via: 'bluetooth', batt: 41, used: 201, cap: 256, dir: s25.id},
  {id: 'nas', name: 'Living-room NAS', icon: 'dns', kind: 'Network storage', on: true, via: 'wifi', used: 2400, cap: 8000, dir: nas.id},
  {id: 'mac', name: 'Alex’s MacBook Air', icon: 'laptop_mac', kind: 'Mac', on: false, via: 'wifi', used: 180, cap: 512, seen: '3 days ago'},
];
const FOUND = [{id: 'think', name: 'Sam’s ThinkPad', icon: 'laptop', kind: 'Windows laptop'}, {id: 'tab', name: 'Kitchen tablet', icon: 'tablet_android', kind: 'Android tablet'}];
const RULES = [
  {id: 'r1', on: true, when: 'A file lands in Downloads', iff: 'It’s a picture, video, document or archive', then: 'Move it into a folder for its type', runs: 214},
  {id: 'r2', on: true, when: 'Photos arrive from Alex’s Pixel 8', iff: 'They are HEIC', then: 'Convert to JPG and remove location', runs: 87},
  {id: 'r3', on: false, when: 'Every Sunday', iff: 'Files in Downloads are older than 60 days', then: 'Move them to Trash', runs: 0},
  {id: 'r4', on: true, when: 'USB drive (E:) is plugged in', iff: '', then: 'Run the “Documents and Desktop” backup', runs: 12},
  {id: 'r5', on: true, when: 'I drop files in “Documents › To PDF”', iff: '', then: 'Convert to PDF and send to Alex’s Pixel 8', runs: 5},
];
const FEATS = [
  ['send', 'cell_tower', 'Send and receive', 'Nearby, links and your devices'],
  ['convert', 'autorenew', 'Convert', 'Change file types from the right-click menu'],
  ['backup', 'backup', 'Backup', 'Back up phones and folders, restore by date'],
  ['auto', 'bolt', 'Automations', 'Rules that sort, convert and clean up for you'],
  ['web', 'public', 'Over the internet', 'Send to people who aren’t nearby, with a link or code'],
  ['bt', 'bluetooth', 'Bluetooth', 'Find and send when there’s no Wi-Fi'],
  ['osmenu', 'right_click', 'System menus', 'Add Send and Convert to Explorer, Finder and Dolphin'],
  ['deflt', 'folder_special', 'Default file manager', 'Open folders here instead of the built-in one'],
];
const fileList = rootId => { const out = []; const walk = id => kids(id).forEach(k => { if (k.hidden || k.name.startsWith('.')) return; if (k.dir) walk(k.id); else out.push(k); }); walk(rootId); return out; };
const sw = (key, on, extra = '') => `<button class="sw" role="switch" aria-checked="${!!on}" data-x="toggle" data-arg="${key}" ${extra}><i></i></button>`;
const ago = t => { const m = (NOW - t) / 6e4; return m < 60 ? Math.max(1, Math.round(m)) + ' min ago' : m < 1440 ? Math.round(m / 60) + ' h ago' : (Math.round(m / 1440) === 1 ? '1 day ago' : Math.round(m / 1440) + ' days ago'); };
const whoName = id => PEOPLE.find(p => p.id === id)?.name || LINKED.find(p => p.id === id)?.name || id;

function appHtml(pi) {
  const a = P(pi).loc.app;
  return `<div class="apg" data-pane="${pi}">${({activity: activityHtml, backup: backupHtml, devices: devicesHtml, auto: autoHtml, settings: settingsHtml, storage: storageHtml})[a]()}</div>`;
}

/* ---- Nearby tray: pick several files, then click a person ---- */
function trayHtml() {
  const items = S.tray.map(node).filter(Boolean), mb = items.reduce((a, n) => a + dirSize(n), 0);
  return `<div class="tray ${items.length ? '' : 'empty'}" data-drop="tray">
    <div class="trh"><b>${items.length ? `${items.length} item${items.length > 1 ? 's' : ''} to send` : 'Files to send'}</b><small>${items.length ? sizeTxt(mb) + ' · click someone below to send' : 'Drop files here, or add them'}</small><span class="grow"></span>${items.length ? `<button class="btn" data-x="trayclear">Clear</button>` : ''}<button class="btn primary" data-x="pick">${ic('add')} Add files</button></div>
    ${items.length ? `<div class="trl">${items.map(n => `<span class="tchip">${icon(n)}<span>${esc(n.name)}</span><button data-x="trayrm" data-arg="${n.id}" aria-label="Remove ${esc(n.name)}">${ic('close')}</button></span>`).join('')}</div>` : ''}</div>`;
}
function pickDlg() {
  const d = S.dlg, q = (d.q || '').toLowerCase();
  const all = fileList(home.id).filter(n => !q || n.name.toLowerCase().includes(q)).sort((a, b) => b.mtime - a.mtime).slice(0, 40);
  return `<div class="scrim dim" data-act="closedlg"><div class="dlg wide" data-stop><h3>Add files to send</h3><label class="search" style="width:auto">${ic('search')}<input id="pickq" placeholder="Search your files" value="${esc(d.q || '')}"></label>
    <div class="pick">${all.map(n => `<label class="prow2"><input type="checkbox" data-x="pickone" data-arg="${n.id}" ${d.chosen.has(n.id) ? 'checked' : ''}>${icon(n)}<span class="t">${esc(n.name)}</span><small>${esc(node(parentOf.get(n.id)).name)}</small><small>${sizeTxt(n.mb)}</small></label>`).join('')}</div>
    <div class="row2"><span style="margin-right:auto;font-size:12px;color:var(--mut)">${d.chosen.size} selected</span><button class="btn" data-act="closedlg">Cancel</button><button class="btn primary" data-x="pickdone" ${d.chosen.size ? '' : 'disabled'}>Add ${d.chosen.size || ''}</button></div></div></div>`;
}

/* ---- Activity ---- */
function xfRow(x) {
  const p = PEOPLE.find(q => q.id === x.who);
  const ico = x.kind === 'convert' ? `<span class="xav" style="background:#7a5af8">${ic('autorenew')}</span>` : x.kind === 'backup' ? `<span class="xav" style="background:#2fa36b">${ic('backup')}</span>` : p ? `<span class="xav" style="background:${p.col}">${p.icon ? ic(p.icon) : p.initials}</span>` : `<span class="xav">${ic('devices')}</span>`;
  const title = x.kind === 'convert' ? `Converted ${x.what}` : x.kind === 'backup' ? `Backed up ${x.what}` : `${x.dir === 'in' ? 'From' : 'To'} ${esc(whoName(x.who))}`;
  const sub = x.kind ? `${x.n} files · ${sizeTxt(x.mb)}` : `${esc(x.what)} · ${sizeTxt(x.mb)}${x.via ? ' · ' + VIA[x.via][1] : ''}`;
  const run = x.state === 'running' || x.state === 'paused' || x.state === 'waiting';
  const right = run ? `<span class="xbtns">${x.state === 'waiting' ? '<small>Waiting to accept…</small>' : `<small>${Math.floor(x.pct)}%${x.state === 'paused' ? ' · paused' : ' · ' + (x.via === 'bluetooth' ? '2.1' : '84') + ' MB/s'}</small><button class="tb" data-x="xpause" data-arg="${x.id}" title="${x.state === 'paused' ? 'Resume' : 'Pause'}">${ic(x.state === 'paused' ? 'play_arrow' : 'pause')}</button>`}<button class="tb" data-x="xcancel" data-arg="${x.id}" title="Cancel">${ic('close')}</button></span>`
    : x.state === 'failed' ? `<span class="xbtns"><small class="bad">${esc(x.why || 'Failed')}</small><button class="btn" data-x="xretry" data-arg="${x.id}">Try again</button></span>`
    : `<span class="xbtns"><small>${ago(x.when)}</small><button class="tb" data-x="xreport" data-arg="${x.id}" title="Report">${ic('fact_check')}</button>${x.dir === 'in' || x.kind ? `<button class="tb" data-x="xshow" data-arg="${x.id}" title="Show in folder">${ic('folder_open')}</button>` : ''}</span>`;
  return `<div class="xrow">${ico}<span class="t"><b>${x.dir === 'in' ? ic('south_west', 'dir') : x.dir === 'out' ? ic('north_east', 'dir') : ''}${title}</b><small>${sub}</small>${run ? `<span class="meter"><i style="width:${x.pct}%"></i></span>` : ''}</span>${right}</div>`;
}
function activityHtml() {
  const f = S.actF || 'all';
  const list = XF.filter(x => f === 'all' || (f === 'xfer' ? !x.kind : x.kind === f));
  const run = list.filter(x => ['running', 'paused', 'waiting'].includes(x.state)), done = list.filter(x => !run.includes(x));
  return `<div class="apw"><div class="aph"><h2>Activity</h2><div class="seg2">${[['all', 'All'], ['xfer', 'Transfers'], ['convert', 'Conversions'], ['backup', 'Backups']].map(([k, l]) => `<button aria-pressed="${f === k}" data-x="actf" data-arg="${k}">${l}</button>`).join('')}</div><span class="grow"></span><button class="btn" data-x="simin">${ic('call_received')} Simulate incoming</button></div>
    ${S.incoming ? `<div class="card inc">${incHtml()}</div>` : ''}
    ${run.length ? `<h5>In progress</h5><div class="card">${run.map(xfRow).join('')}</div>` : ''}
    <h5>Earlier</h5><div class="card">${done.map(xfRow).join('') || '<p class="mut" style="padding:12px">Nothing yet.</p>'}</div>
    <p class="mut small">Transfers are end-to-end encrypted and every file is checked after it arrives. History is kept for 30 days.</p></div>`;
}
function incHtml() {
  const i = S.incoming, p = PEOPLE.find(q => q.id === i.from);
  return `<span class="xav lg" style="background:${p.col}">${p.initials || ic(p.icon)}</span><div class="t"><b>${esc(p.name)} wants to send you ${i.n} photos</b><small>${sizeTxt(i.mb)} · ${esc(i.names.join(', '))} · over ${VIA[p.via][1]}</small><small>Saves to ${esc(S.set.saveTo)}</small></div><button class="btn" data-x="decline">Decline</button><button class="btn primary" data-x="accept">Accept</button>`;
}
function startXfer(x, onDone) {
  XF.unshift(x); render();
  const t = setInterval(() => {
    if (!XF.includes(x) || x.state === 'failed') return clearInterval(t);
    if (x.state === 'paused' || x.state === 'waiting') return;
    x.pct = Math.min(100, x.pct + (x.via === 'bluetooth' ? 6 : 12));
    if (x.pct >= 100) { clearInterval(t); x.state = 'done'; x.when = NOW; onDone && onDone(); render(); return; }
    if (P().loc.app === 'activity' || S.ph.tab === 'activity') render();
  }, 220);
}

/* ---- Backup ---- */
function backupHtml() {
  if (S.bk.restore) return restoreHtml();
  const plan = PLANS.find(b => b.id === S.bk.sel) || PLANS[0], r = S.bk.running[plan.id];
  return `<div class="apw"><div class="aph"><h2>Backup</h2><span class="grow"></span><button class="btn" data-x="newphone">${ic('phonelink_setup')} Move to a new phone</button><button class="btn primary" data-x="newplan">${ic('add')} New backup</button></div>
    <div class="bkgrid"><div class="card plist2">${PLANS.map(b => `<button class="bkp" aria-current="${b.id === plan.id}" data-x="bksel" data-arg="${b.id}"><span class="xav" style="background:${b.state === 'warn' ? '#d38b1f' : '#2fa36b'}">${ic(b.fromIcon)}</span><span class="t"><b>${esc(b.name)}</b><small>${S.bk.running[b.id] ? 'Backing up… ' + Math.floor(S.bk.running[b.id].pct) + '%' : (b.state === 'warn' ? '⚠ ' : '') + 'Last ' + ago(b.last)}</small></span></button>`).join('')}</div>
    <div class="card bkd"><div class="bkh"><span class="xav lg" style="background:${plan.state === 'warn' ? '#d38b1f' : '#2fa36b'}">${ic(plan.fromIcon)}</span><div class="t"><b>${esc(plan.name)}</b><small>${esc(plan.from)} → ${esc(plan.to)}</small></div><button class="btn primary" data-x="bknow" data-arg="${plan.id}" ${r ? 'disabled' : ''}>${ic('backup')} ${r ? 'Backing up…' : 'Back up now'}</button></div>
      ${r ? `<div class="meter big"><i style="width:${r.pct}%"></i></div><small class="mut">${Math.floor(r.pct * 0.41)} of 41 new files · only changes are copied</small>` : ''}
      ${plan.msg ? `<div class="warnbox">${ic('warning')} ${esc(plan.msg)}</div>` : ''}
      <div class="kv2"><span>What</span><span>${plan.what.map(w => `<span class="pill">${esc(w)}</span>`).join(' ')}</span><span>Where</span><span>${esc(plan.to)}</span><span>When</span><span>${esc(plan.when)}</span><span>Next</span><span>${esc(plan.next)}</span><span>Keep</span><span>${esc(plan.keep)}</span><span>Size</span><span>${plan.size}</span><span>Encrypted</span><span>${plan.enc ? 'Yes, with your password' : 'No'}</span></div>
      <h5>Versions</h5><div class="snaps">${SNAPS.map((t, i) => `<button class="snap" data-x="restore" data-arg="${i}"><b>${new Date(t).toLocaleDateString('en-US', {weekday: 'short', month: 'short', day: 'numeric'})}</b><small>${i === 0 ? 'Latest' : ago(t)}</small></button>`).join('')}</div>
      <div class="row2" style="justify-content:flex-start"><button class="btn" data-x="restore" data-arg="0">${ic('settings_backup_restore')} Restore…</button><button class="btn" data-x="bkbrowse">${ic('folder_open')} Browse backup</button><button class="btn" data-x="bkedit">${ic('edit')} Edit</button><button class="btn" data-x="bkpause">${ic('pause')} Pause</button></div></div></div></div>`;
}
function restoreHtml() {
  const rs = S.bk.restore, plan = PLANS.find(b => b.id === S.bk.sel), t = SNAPS[rs.snap];
  const files = plan.id === 'b2' ? fileList(docs) : kids(kids(pixel.id)[0].id);
  return `<div class="apw"><div class="aph"><button class="tb" data-x="restoreback" title="Back">${ic('arrow_back')}</button><h2>Restore from ${esc(plan.name)}</h2></div>
    <div class="tline">${SNAPS.slice().reverse().map((s, i, arr) => { const idx = SNAPS.length - 1 - i; return `<button class="tdot" aria-current="${idx === rs.snap}" data-x="snap" data-arg="${idx}" title="${new Date(s).toDateString()}"><i></i><small>${new Date(s).toLocaleDateString('en-US', {month: 'short', day: 'numeric'})}</small></button>`; }).join('')}</div>
    <div class="card"><div class="xrow head"><input type="checkbox" data-x="rsall" ${rs.chosen.size === files.length ? 'checked' : ''} aria-label="Select all"><span class="t"><b>As it was on ${new Date(t).toLocaleString('en-US', {weekday: 'long', month: 'long', day: 'numeric', hour: 'numeric', minute: '2-digit'})}</b></span></div>
    ${files.map(n => `<label class="xrow"><input type="checkbox" data-x="rsone" data-arg="${n.id}" ${rs.chosen.has(n.id) ? 'checked' : ''}>${icon(n)}<span class="t"><b>${esc(n.name)}</b><small>${sizeTxt(n.mb)} · ${n.mtime <= t ? 'same as now' : 'older version'}</small></span></label>`).join('')}</div>
    <div class="row2 rsbar"><span class="mut">Put them back in</span><select id="rsto" class="dd"><option>Their original places</option><option>A new folder in Downloads</option><option>Alex’s Pixel 8</option><option>Galaxy S25</option><option>Another device…</option></select><label class="mut"><input type="checkbox" checked> Keep current files too</label><span class="grow"></span><button class="btn primary" data-x="dorestore" ${rs.chosen.size ? '' : 'disabled'}>Restore ${rs.chosen.size || ''} item${rs.chosen.size === 1 ? '' : 's'}</button></div></div>`;
}
function planDlg() {
  const d = S.dlg, ch = (k, v, l) => `<button class="chip" data-x="dlgpick" data-arg="${k}:${v}" aria-pressed="${k === 'what' ? d.what.has(v) : d[k] === v}">${l || v}</button>`;
  return `<div class="scrim dim" data-act="closedlg"><div class="dlg wide" data-stop><h3>New backup</h3>
    <p>Back up from</p><div class="opts">${['This computer', 'Alex’s Pixel 8', 'Galaxy S25'].map(v => ch('from', v)).join('')}</div>
    <p>What</p><div class="opts">${['Photos', 'Videos', 'Music', 'Documents', 'Downloads', 'Desktop', 'Contacts', 'Messages', 'Call log', 'Apps', 'Wi-Fi settings'].map(v => ch('what', v)).join('')}<button class="chip" data-x="addfolder">${ic('add')} Add a folder…</button></div>
    <p>Where to</p><div class="opts">${['Living-room NAS', 'USB drive (E:)', 'This computer', 'home-server (SFTP)', 'Alex’s Pixel 8'].map(v => ch('to', v)).join('')}</div>
    <p>When</p><div class="opts">${['As files change', 'Every hour', 'Every night', 'Every week', 'Only when I start it'].map(v => ch('when', v)).join('')}</div>
    <div class="opts"><label class="chip lab"><input type="checkbox" checked> Only on Wi-Fi</label><label class="chip lab"><input type="checkbox" checked> Only while charging</label><label class="chip lab"><input type="checkbox" checked> Encrypt with a password</label></div>
    <p>Keep old versions</p><div class="opts">${['30 days', '90 days', '1 year', 'Forever (thin out old ones)'].map(v => ch('keep', v)).join('')}</div>
    <div class="row2"><button class="btn" data-act="closedlg">Cancel</button><button class="btn primary" data-x="saveplan" ${d.what.size ? '' : 'disabled'}>Create backup</button></div></div></div>`;
}
function newPhoneDlg() {
  const d = S.dlg, items = [['Photos and videos', '18.4 GB'], ['Contacts', '612'], ['Messages', '9,204'], ['Call log', '1,880'], ['Apps (with their data where allowed)', '64 apps'], ['Music and downloads', '6.1 GB'], ['Wi-Fi networks', '14'], ['Wallpaper and ringtones', '']];
  return `<div class="scrim dim" data-act="closedlg"><div class="dlg wide" data-stop><h3>${ic('phonelink_setup')} Move to a new phone</h3><p>Open FluidFiles on the new phone and pick it below. Everything goes straight across, phone to phone, over Wi-Fi Direct or a USB cable.</p>
    <div class="opts">${['Galaxy S25 → new phone', 'Alex’s Pixel 8 → new phone'].map(v => `<button class="chip" data-x="dlgpick" data-arg="from:${v}" aria-pressed="${d.from === v}">${v}</button>`).join('')}</div>
    <div class="card">${items.map(([l, s], i) => `<label class="xrow"><input type="checkbox" ${i < 7 ? 'checked' : ''}><span class="t"><b>${l}</b></span><small class="mut">${s}</small></label>`).join('')}</div>
    <p>About 26 GB. Over Wi-Fi Direct this takes about 9 minutes.</p><div class="row2"><button class="btn" data-act="closedlg">Cancel</button><button class="btn primary" data-x="startmove">Start</button></div></div></div>`;
}

/* ---- Devices ---- */
function devicesHtml() {
  return `<div class="apw"><div class="aph"><h2>Your devices</h2><span class="grow"></span><button class="btn primary" data-x="link">${ic('add_link')} Link a device</button></div>
    <div class="devs">${LINKED.map(d => `<div class="card dv ${d.on ? '' : 'off'}"><div class="bkh"><span class="xav lg" style="background:${d.on ? '#0a84ff' : '#6f717a'}">${ic(d.icon)}</span><div class="t"><b>${esc(d.name)}</b><small>${d.kind} · ${d.on ? `${ic(VIA[d.via][0], 'tiny')} ${VIA[d.via][1]}${d.batt ? ' · ' + d.batt + '% battery' : ''}` : 'Offline · last seen ' + d.seen}</small></div><button class="tb" data-x="devmenu" data-arg="${d.id}" title="More">${ic('more_vert')}</button></div>
      <div class="meter"><i style="width:${d.used / d.cap * 100}%"></i></div><small class="mut">${d.used >= 1000 ? (d.used / 1000).toFixed(1) + ' TB' : d.used + ' GB'} of ${d.cap >= 1000 ? d.cap / 1000 + ' TB' : d.cap + ' GB'} used</small>
      <div class="row2" style="justify-content:flex-start">${d.dir ? `<button class="btn" data-go='${JSON.stringify({dir: d.dir})}'>${ic('folder_open')} Browse</button>` : ''}<button class="btn" data-x="devsend" data-arg="${d.id}" ${d.on ? '' : 'disabled'}>${ic('ios_share')} Send files</button>${d.id !== 'nas' ? `<button class="btn" data-x="devbk" data-arg="${d.id}" ${d.on ? '' : 'disabled'}>${ic('backup')} Back up</button>` : ''}</div>
      ${S.devmenu === d.id ? `<div class="menu" style="right:10px;top:44px;left:auto">${['Rename', 'Accept files without asking', 'Use as a backup place', 'Ring this device', 'Connection: Wi-Fi, Bluetooth, USB'].map(l => `<button class="mi" data-x="devmi" data-arg="${l}"><span class="l">${l}</span></button>`).join('')}<hr><button class="mi danger" data-x="unlink" data-arg="${d.id}"><span class="l">Unlink</span></button></div>` : ''}</div>`).join('')}</div>
    <h5>Who can send to you</h5><div class="card set">${setRow('Nearby people', 'Anyone near you can ask to send. You always tap Accept.', `<select class="dd" data-set="discover">${[['everyone', 'Everyone for 10 minutes'], ['contacts', 'My devices only'], ['off', 'No one']].map(([v, l]) => `<option value="${v}" ${S.discover === v ? 'selected' : ''}>${l}</option>`).join('')}</select>`)}${setRow('Accept from my devices without asking', 'Files from your linked devices save straight away', sw('set.autoMine', S.set.autoMine))}${setRow('Receive over the internet', 'People with your code can send when you’re not nearby', sw('set.internet', S.set.internet))}</div></div>`;
}
function linkDlg() {
  const l = S.linking;
  if (l.step === 'code') { const d = FOUND.find(f => f.id === l.dev); return `<div class="scrim dim" data-x="linkclose"><div class="dlg" data-stop><h3>Check the code</h3><p>Make sure ${esc(d.name)} shows the same code. You only do this once.</p><div class="mcode">482 913</div><div class="row2"><button class="btn" data-x="linkclose">It doesn’t match</button><button class="btn primary" data-x="linkok">They match</button></div></div></div>`; }
  if (l.step === 'qr') return `<div class="scrim dim" data-x="linkclose"><div class="dlg" data-stop><h3>Scan with the other device</h3><div class="qr">${Array.from({length: 121}, (_, i) => `<i style="opacity:${(i * 7919 % 13) > 5 ? 1 : 0}"></i>`).join('')}</div><p>Or type this code in FluidFiles on it: <b>7-guitar-ocean</b></p><div class="row2"><button class="btn" data-x="linkback">Back</button></div></div></div>`;
  if (l.step === 'addr') return `<div class="scrim dim" data-x="linkclose"><div class="dlg" data-stop><h3>Connect by address</h3><p>For devices on another network or a VPN.</p><input class="inp" placeholder="192.168.1.20 or name.local" value="100.84.12.7"><div class="row2"><button class="btn" data-x="linkback">Back</button><button class="btn primary" data-x="linkpick" data-arg="think">Connect</button></div></div></div>`;
  return `<div class="scrim dim" data-x="linkclose"><div class="dlg" data-stop><h3>Link a device</h3><p>Open FluidFiles on the other device. It shows up here on its own.</p>
    <div class="card"><div class="xrow head"><span class="spin"></span><span class="t"><small>Looking on Wi-Fi and Bluetooth…</small></span></div>${FOUND.map(f => `<button class="xrow" data-x="linkpick" data-arg="${f.id}"><span class="xav">${ic(f.icon)}</span><span class="t"><b>${esc(f.name)}</b><small>${f.kind}</small></span>${ic('chevron_right')}</button>`).join('')}</div>
    <p>Not showing up?</p><div class="opts"><button class="chip" data-x="linkstep" data-arg="qr">${ic('qr_code_2')} Show a QR code</button><button class="chip" data-x="linkstep" data-arg="qr">${ic('pin')} Use a code</button><button class="chip" data-x="linkstep" data-arg="addr">${ic('lan')} Connect by address</button></div>
    <div class="row2"><button class="btn" data-x="linkclose">Cancel</button></div></div></div>`;
}

/* ---- Settings ---- */
function setRow(t, d, ctl) { return `<div class="srow"><div class="t"><b>${t}</b>${d ? `<small>${d}</small>` : ''}</div>${ctl}</div>`; }
const selSet = (key, opts) => `<select class="dd" data-set="${key}">${opts.map(([v, l]) => `<option value="${v}" ${S.set[key] === v ? 'selected' : ''}>${l}</option>`).join('')}</select>`;
function settingsHtml() {
  const sec = S.setSec || 'features';
  const secs = [['features', 'toggle_on', 'Features'], ['receive', 'download', 'Receiving'], ['conn', 'wifi', 'Connection'], ['privacy', 'shield', 'Privacy'], ['look', 'palette', 'Look and feel'], ['integr', 'right_click', 'System integration'], ['notif', 'notifications', 'Notifications'], ['about', 'info', 'About and updates']];
  let body = '';
  if (sec === 'features') body = `<p class="mut">Turn on only what you want. Everything off still leaves a fast file manager.</p><div class="card set">${FEATS.map(([k, i, t, d]) => setRow(`${ic(i, 'si2')} ${t}`, d, sw('feat.' + k, S.feat[k]))).join('')}</div><button class="btn" data-x="setup">${ic('restart_alt')} Run setup again</button>`;
  if (sec === 'receive') body = `<div class="card set">${setRow('Save received files to', esc(S.set.saveTo), `<button class="btn" data-x="toastx" data-arg="Pick a folder">Change…</button>`)}${setRow('Sort received files by type', 'Photos to Pictures, documents to Documents, and so on', sw('set.sortRecv', S.set.sortRecv))}${setRow('If a file with the same name exists', '', selSet('dup', [['ask', 'Ask me'], ['both', 'Keep both'], ['replace', 'Replace'], ['skip', 'Skip']]))}${setRow('Accept from my devices without asking', '', sw('set.autoMine', S.set.autoMine))}${setRow('Check every file after it arrives', 'Compares checksums, so nothing arrives broken', sw('set.verify', S.set.verify))}${setRow('Show a report when a transfer ends', '', sw('set.notifDone', S.set.notifDone))}</div>`;
  if (sec === 'conn') body = `<div class="card set">${setRow('How to connect', 'Auto picks the fastest that works', selSet('conn', [['auto', 'Auto'], ['wifi', 'Wi-Fi'], ['direct', 'Wi-Fi Direct'], ['bt', 'Bluetooth'], ['usb', 'USB cable'], ['tether', 'USB tethering']]))}${setRow('Ask on each send', 'Choose Wi-Fi, cable or Bluetooth every time', sw('set.askEach', S.set.askEach))}${setRow('Use Bluetooth when there’s no Wi-Fi', 'Finds devices with Bluetooth, then sends over Wi-Fi Direct', sw('feat.bt', S.feat.bt))}${setRow('Send over the internet', 'Through an encrypted relay when not on the same network', sw('set.internet', S.set.internet))}${setRow('LocalSend compatible', 'Send to and receive from the LocalSend app', sw('set.ls', S.set.ls ?? true))}</div><p class="mut small">FluidFiles never changes your Wi-Fi. If Wi-Fi is off it offers to open Wi-Fi settings.</p>`;
  if (sec === 'privacy') body = `<div class="card set">${setRow('Remove location from photos I send', 'Camera and date are kept', sw('set.stripLoc', S.set.stripLoc))}${setRow('Who can see me', '', `<select class="dd" data-set="discover">${[['everyone', 'Everyone for 10 minutes'], ['contacts', 'My devices only'], ['off', 'No one']].map(([v, l]) => `<option value="${v}" ${S.discover === v ? 'selected' : ''}>${l}</option>`).join('')}</select>`)}${setRow('End-to-end encryption', 'Always on. Devices check each other’s keys.', `<span class="pill">${ic('lock', 'tiny')} On</span>`)}${setRow('Clean metadata in bulk', 'Remove location, camera and author info from files in a date range', `<button class="btn" data-x="metadlg">Choose files…</button>`)}${setRow('Clear history', '', `<button class="btn" data-x="toastx" data-arg="History cleared">Clear</button>`)}</div>`;
  if (sec === 'look') body = `<div class="card set">${setRow('Theme', '', `<div class="seg2">${['dark', 'light'].map(t => `<button aria-pressed="${S.theme === t}" data-x="theme" data-arg="${t}">${t[0].toUpperCase() + t.slice(1)}</button>`).join('')}<button data-x="theme" data-arg="dark" title="Follows your system">System</button></div>`)}${setRow('Accent colour', '', `<div class="swatches">${['#0a84ff', '#7a5af8', '#2fa36b', '#ff375f', '#d38b1f', '#8e8e93'].map(c => `<button style="background:${c}" aria-pressed="${(S.accent || '#0a84ff') === c}" data-x="accent" data-arg="${c}" aria-label="${c}"></button>`).join('')}</div>`)}${setRow('Density', 'Compact fits more rows', `<div class="seg2">${['compact', 'comfy'].map(t => `<button aria-pressed="${S.density === t}" data-x="density" data-arg="${t}">${t === 'compact' ? 'Compact' : 'Comfortable'}</button>`).join('')}</div>`)}${setRow('Show file extensions', '', sw('set.ext', S.set.ext ?? true))}${setRow('Folders first', '', sw('set.ff', S.set.ff ?? true))}${setRow('Thumbnails', 'For photos, videos, PDFs and documents', sw('set.thumbs', S.set.thumbs ?? true))}</div>`;
  if (sec === 'integr') body = `<div class="card set">${setRow('Use as the default file manager', 'Folders you open anywhere open here', sw('feat.deflt', S.feat.deflt))}${setRow('Add to the system right-click menu', 'Send to device and Convert in Explorer, Finder and Dolphin', sw('feat.osmenu', S.feat.osmenu))}${setRow('Show in the share menu', 'Android share sheet and macOS Share', sw('set.sharemenu', S.set.sharemenu ?? true))}${setRow('Start when I sign in', 'Stay ready to receive in the tray or menu bar', sw('set.login', S.set.login ?? true))}${setRow('Global shortcut', 'Open Nearby from anywhere', `<kbd class="key">Ctrl+Alt+S</kbd>`)}</div>`;
  if (sec === 'notif') body = `<div class="card set">${setRow('Incoming requests', '', sw('set.notif', S.set.notif))}${setRow('Transfer finished', '', sw('set.notifDone', S.set.notifDone))}${setRow('Backup problems', '', sw('set.nbk', S.set.nbk ?? true))}${setRow('Progress in the taskbar and status bar', '', sw('set.nprog', S.set.nprog ?? true))}</div>`;
  if (sec === 'about') body = `<div class="card set">${setRow('FluidFiles 0.3.0', 'Checked today', `<button class="btn" data-x="upd" data-arg="found">Check for updates</button>`)}${setRow('Updates', S.set.updates === 'off' ? 'Only when you press Check for updates' : 'Looks once a day', selSet('updates', [['ask', 'Ask first'], ['auto', 'Download, then ask'], ['off', 'Off']]))}${setRow('Source code', 'Open source on GitHub', `<button class="btn" data-x="toastx" data-arg="Opens github.com/Lin8x/FluidFiles">Open</button>`)}${setRow('Help', '', `<button class="btn" data-x="shortcuts">Keyboard shortcuts</button>`)}</div>`;
  return `<div class="setw"><nav class="setnav">${secs.map(([k, i, l]) => `<button aria-current="${k === sec}" data-x="setsec" data-arg="${k}">${ic(i)}${l}</button>`).join('')}</nav><div class="apw"><div class="aph"><h2>${(secs.find(s => s[0] === sec) || ['', '', ''])[2]}</h2></div>${body}</div></div>`;
}
function setupDlg() {
  const st = S.dlg.step || 0;
  const steps = [
    `<div class="hero">${'<img src="logo.svg" alt="" width="56" height="56">'}<h3>Welcome to FluidFiles</h3><p>One file manager for all your devices. Send, convert and back up, built in.</p></div>`,
    `<h3>What do you want to use?</h3><p>You can change this later in Settings.</p><div class="fgrid">${FEATS.map(([k, i, t, d]) => `<label class="fcard"><input type="checkbox" data-x="toggle" data-arg="feat.${k}" ${S.feat[k] ? 'checked' : ''}>${ic(i)}<b>${t}</b><small>${d}</small></label>`).join('')}</div>`,
    `<h3>A few permissions</h3><p>Only what your choices need.</p><div class="card set">${[['folder', 'Files and folders', 'To show and manage your files'], ['wifi', 'Local network', 'To find your devices nearby'], ['bluetooth', 'Bluetooth', 'To find devices without Wi-Fi'], ['notifications', 'Notifications', 'To tell you when someone sends something']].map(([i, t, d], n) => setRow(`${ic(i, 'si2')} ${t}`, d, (S.dlg.ok || []).includes(n) ? `<span class="pill ok">${ic('check', 'tiny')} Allowed</span>` : `<button class="btn" data-x="perm" data-arg="${n}">Allow</button>`)).join('')}</div>`,
    `<div class="hero">${ic('check_circle', 'huge')}<h3>You’re set</h3><p>Your files are on the left. Drop files on someone in Nearby to send them.</p></div>`,
  ];
  return `<div class="scrim dim"><div class="dlg wide" data-stop>${steps[st]}<div class="row2"><span class="dots">${steps.map((_, i) => `<i class="${i === st ? 'on' : ''}"></i>`).join('')}</span><span class="grow"></span>${st ? `<button class="btn" data-x="setupstep" data-arg="${st - 1}">Back</button>` : ''}<button class="btn primary" data-x="${st === steps.length - 1 ? 'setupdone' : 'setupstep'}" data-arg="${st + 1}">${st === steps.length - 1 ? 'Start' : 'Next'}</button></div></div></div>`;
}

/* ---- Automations ---- */
function autoHtml() {
  return `<div class="apw"><div class="aph"><h2>Automations</h2><span class="grow"></span><button class="btn primary" data-x="newrule">${ic('add')} New rule</button></div><p class="mut">Rules run on this computer and on your phones. Each one shows what it did in Activity, and you can undo it.</p>
    <div class="card">${RULES.map(r => `<div class="xrow rule ${r.on ? '' : 'off'}"><span class="xav" style="background:${r.on ? '#7a5af8' : '#6f717a'}">${ic('bolt')}</span><span class="t"><b>${esc(r.then)}</b><small>When ${esc(r.when.charAt(0).toLowerCase() + r.when.slice(1))}${r.iff ? ' · if ' + esc(r.iff.charAt(0).toLowerCase() + r.iff.slice(1)) : ''}</small><small class="faint">${r.runs ? `Ran ${r.runs} times` : 'Hasn’t run yet'}</small></span><button class="tb" data-x="runrule" data-arg="${r.id}" title="Run now">${ic('play_arrow')}</button>${sw('rule.' + r.id, r.on)}</div>`).join('')}</div>
    <h5>Ideas</h5><div class="ideas">${['Watch a folder and convert anything dropped in', 'Send new screenshots to my phone', 'Back up a folder when it changes', 'Remove location from photos before they leave', 'Rename photos by date taken', 'Empty Trash after 30 days'].map(t => `<button class="chip" data-x="newrule" data-arg="${esc(t)}">${ic('add')} ${t}</button>`).join('')}</div></div>`;
}
function ruleDlg() {
  const s = (l, o) => `<label class="rl"><span>${l}</span><select class="dd">${o.map(x => `<option>${x}</option>`).join('')}</select></label>`;
  return `<div class="scrim dim" data-act="closedlg"><div class="dlg wide" data-stop><h3>New rule</h3>${S.dlg.idea ? `<p>${esc(S.dlg.idea)}</p>` : ''}
    ${s('When', ['A file lands in a folder', 'A device connects', 'A USB drive is plugged in', 'Photos arrive from a phone', 'At a set time', 'Someone sends me files'])}
    ${s('Folder or device', ['Downloads', 'Desktop', 'Pictures › Screenshots', 'Alex’s Pixel 8', 'USB drive (E:)'])}
    ${s('If', ['Any file', 'It’s a picture', 'It’s a video', 'It’s a document', 'Name contains…', 'Older than…', 'Bigger than…'])}
    ${s('Then', ['Move to a folder', 'Convert to…', 'Send to a device', 'Remove metadata', 'Rename with a pattern', 'Compress', 'Move to Trash', 'Run a backup'])}
    <div class="opts"><label class="chip lab"><input type="checkbox" checked> Ask before running the first time</label><label class="chip lab"><input type="checkbox"> Also on my phones</label></div>
    <div class="row2"><button class="btn" data-act="closedlg">Cancel</button><button class="btn primary" data-x="saverule">Save rule</button></div></div></div>`;
}

/* ---- Storage map and duplicates ---- */
function storageHtml() {
  const tops = kids(home.id).filter(k => !k.name.startsWith('.')).map(k => ({n: k, mb: dirSize(k)})).sort((a, b) => b.mb - a.mb);
  const tot = tops.reduce((a, t) => a + t.mb, 0) || 1;
  const byKind = {}; fileList(home.id).forEach(f => { const k = kindOf(f.name); byKind[k] = (byKind[k] || 0) + f.mb; });
  const kinds = Object.entries(byKind).sort((a, b) => b[1] - a[1]);
  const big = fileList(home.id).sort((a, b) => b.mb - a.mb).slice(0, 6);
  return `<div class="apw"><div class="aph"><h2>Storage · Windows (C:)</h2><span class="grow"></span><button class="btn" data-x="dups">${ic('content_copy')} Find duplicates</button><button class="btn" data-x="toastx" data-arg="Cleaned 2.4 GB of temporary files">${ic('cleaning_services')} Clean up</button></div>
    <div class="card"><div class="dbar"><i style="width:41%"></i></div><small class="mut">412 GB of 1 TB used · 612 GB free</small></div>
    <h5>Home folder by size</h5><div class="tmap">${tops.map(t => `<button class="tm" style="flex:${Math.max(t.mb / tot, 0.04)};--h:${hue(t.n.name)}" data-go='${JSON.stringify({dir: t.n.id})}' title="${esc(t.n.name)} · ${sizeTxt(t.mb)}"><b>${esc(t.n.name)}</b><small>${sizeTxt(t.mb)}</small></button>`).join('')}</div>
    <div class="bkgrid"><div><h5>By kind</h5><div class="card">${kinds.map(([k, mb]) => `<div class="xrow"><span class="xav" style="background:${KIND[k]?.[1] || '#6f717a'}">${ic(KIND[k]?.[0] || 'draft')}</span><span class="t"><b>${KNAME[k]}</b><span class="meter"><i style="width:${mb / kinds[0][1] * 100}%"></i></span></span><small class="mut">${sizeTxt(mb)}</small></div>`).join('')}</div></div>
    <div><h5>Largest files</h5><div class="card">${big.map(n => `<div class="xrow">${icon(n)}<span class="t"><b>${esc(n.name)}</b><small>${esc(pathTo(n.id).slice(1, -1).map(id => node(id).name).join(' › '))}</small></span><small class="mut">${sizeTxt(n.mb)}</small><button class="tb" data-x="reveal" data-arg="${n.id}" title="Show in folder">${ic('folder_open')}</button></div>`).join('')}</div></div></div></div>`;
}
function dupDlg() {
  const groups = [['IMG_2201.jpg', ['Pictures', 'Downloads › FluidFiles', 'Alex’s Pixel 8 › Camera'], 3.4], ['photos-2018.zip', ['Downloads', 'USB drive (E:)'], 340], ['Resume 2026.docx', ['Documents', 'Desktop'], 0.08]];
  return `<div class="scrim dim" data-act="closedlg"><div class="dlg wide" data-stop><h3>Duplicates</h3><p>3 groups · 690 MB you could free. Files are compared by content, not just name.</p>
    <div class="card">${groups.map(([n, where, mb]) => `<div class="xrow head"><span class="t"><b>${esc(n)}</b><small>${where.length} copies · ${sizeTxt(mb)} each</small></span></div>${where.map((w, i) => `<label class="xrow"><input type="checkbox" ${i ? 'checked' : ''}><span class="t"><small>${esc(w)}</small></span><small class="mut">${i ? '' : 'Keep (newest)'}</small></label>`).join('')}`).join('')}</div>
    <div class="row2"><button class="btn" data-act="closedlg">Close</button><button class="btn primary" data-x="dupgo">Move checked to Trash</button></div></div></div>`;
}

/* ---- Batch rename ---- */
function renameAllDlg() {
  const d = S.dlg, sel = d.ids.map(node);
  const out = sel.map((n, i) => { const m = n.name.match(/^(.*?)(\.[^.]*)?$/); let base = m[1]; if (d.find) base = base.split(d.find).join(d.repl || ''); if (d.pat) base = d.pat.replace('{name}', base).replace('{n}', String(i + (+d.start || 1)).padStart(2, '0')).replace('{date}', new Date(n.mtime).toISOString().slice(0, 10)); if (d.caseT === 'lower') base = base.toLowerCase(); if (d.caseT === 'upper') base = base.toUpperCase(); return base + (m[2] || ''); });
  return `<div class="scrim dim" data-act="closedlg"><div class="dlg wide" data-stop><h3>Rename ${sel.length} items</h3>
    <div class="rgrid"><label class="rl"><span>Find</span><input class="inp" data-rn="find" value="${esc(d.find || '')}" placeholder="text to replace"></label><label class="rl"><span>Replace with</span><input class="inp" data-rn="repl" value="${esc(d.repl || '')}"></label>
    <label class="rl"><span>Pattern</span><input class="inp" data-rn="pat" value="${esc(d.pat ?? '{name}')}" placeholder="{name} {n} {date}"></label><label class="rl"><span>Start at</span><input class="inp" data-rn="start" value="${esc(d.start || '1')}"></label></div>
    <div class="opts">${['{name}', 'Trip {n}', '{date} {name}', '{name} – copy'].map(p => `<button class="chip" data-x="rnpat" data-arg="${esc(p)}">${esc(p)}</button>`).join('')}${[['keep', 'Keep case'], ['lower', 'lowercase'], ['upper', 'UPPERCASE']].map(([v, l]) => `<button class="chip" data-x="rncase" data-arg="${v}" aria-pressed="${(d.caseT || 'keep') === v}">${l}</button>`).join('')}</div>
    <div class="card rprev">${sel.map((n, i) => `<div class="xrow"><span class="t"><small>${esc(n.name)}</small></span>${ic('arrow_forward', 'faint')}<span class="t"><b class="${out[i] !== n.name ? 'chg' : ''}">${esc(out[i])}</b></span></div>`).join('')}</div>
    <div class="row2"><button class="btn" data-act="closedlg">Cancel</button><button class="btn primary" data-x="rnapply">Rename</button></div></div></div>`;
}
function metaDlg() {
  return `<div class="scrim dim" data-act="closedlg"><div class="dlg wide" data-stop><h3>${ic('location_off')} Remove metadata</h3><p>Clean location, camera, author and edit history from many files at once. Copies are kept until you empty Trash.</p>
    <div class="rgrid"><label class="rl"><span>From</span><input class="inp" type="date" value="2025-01-01"></label><label class="rl"><span>To</span><input class="inp" type="date" value="2026-12-15"></label><label class="rl"><span>In</span><select class="dd"><option>Pictures</option><option>Whole home folder</option><option>Alex’s Pixel 8</option></select></label><label class="rl"><span>Kinds</span><select class="dd"><option>Photos and videos</option><option>Documents and PDFs</option><option>Everything</option></select></label></div>
    <div class="opts">${['Location', 'Camera and lens', 'Date taken', 'Author and company', 'Edit history', 'Thumbnails inside the file'].map((t, i) => `<label class="chip lab"><input type="checkbox" ${i !== 2 ? 'checked' : ''}> ${t}</label>`).join('')}</div>
    <p>214 files match.</p><div class="row2"><button class="btn" data-act="closedlg">Cancel</button><button class="btn primary" data-x="metago">Clean 214 files</button></div></div></div>`;
}
function shortcutsDlg() {
  const k = [['Ctrl+K', 'Command palette'], ['Space', 'Quick Look'], ['F2', 'Rename (many selected: batch rename)'], ['F3', 'Split view'], ['F4', 'Terminal'], ['F11', 'Info panel'], ['Ctrl+T / Ctrl+W', 'New / close tab'], ['Ctrl+Shift+N', 'New folder'], ['Ctrl+H', 'Hidden files'], ['Ctrl+I', 'Filter'], ['Ctrl+Z', 'Undo'], ['Ctrl+Shift+S', 'Share selected'], ['Alt+Enter', 'Properties'], ['Ctrl+1/2/3', 'Details, Icons, List']];
  return `<div class="scrim dim" data-act="closedlg"><div class="dlg wide" data-stop><h3>Keyboard shortcuts</h3><div class="kv2 keys">${k.map(([a, b]) => `<span><kbd class="key">${a}</kbd></span><span>${b}</span>`).join('')}</div><div class="row2"><button class="btn primary" data-act="closedlg">Done</button></div></div></div>`;
}
function reportDlg() {
  const x = XF.find(y => y.id === S.dlg.id);
  return `<div class="scrim dim" data-act="closedlg"><div class="dlg" data-stop><h3>${ic(x.state === 'failed' ? 'error' : 'task_alt')} ${x.kind === 'backup' ? 'Backup report' : x.kind === 'convert' ? 'Conversion report' : 'Transfer report'}</h3>
    <div class="kv2"><span>${x.kind ? 'What' : x.dir === 'in' ? 'From' : 'To'}</span><span>${esc(x.kind ? x.what : whoName(x.who))}</span><span>Files</span><span>${x.n} · ${sizeTxt(x.mb)}</span>${x.via ? `<span>Over</span><span>${VIA[x.via][1]}</span>` : ''}<span>Took</span><span>${x.via === 'bluetooth' ? '22 s' : '4 s'}</span><span>Checked</span><span>${x.state === 'failed' ? '—' : 'All files match (SHA-256)'}</span><span>Skipped</span><span>${x.n > 5 ? '2 already there' : 'None'}</span>${x.dir === 'in' ? `<span>Saved to</span><span>${esc(S.set.saveTo)}</span>` : ''}</div>
    <div class="row2">${x.dir === 'in' || x.kind ? `<button class="btn" data-x="xshow" data-arg="${x.id}">Show in folder</button>` : ''}<button class="btn primary" data-act="closedlg">Done</button></div></div></div>`;
}

/* ---- command palette and Quick Look ---- */
const CMDS = [
  ['Go to Nearby', 'cell_tower', () => go({nearby: true})], ['Go to Activity', 'swap_vert', () => go({app: 'activity'})], ['Go to Backup', 'backup', () => go({app: 'backup'})], ['Go to Your devices', 'devices', () => go({app: 'devices'})], ['Go to Automations', 'bolt', () => go({app: 'auto'})], ['Open Settings', 'settings', () => go({app: 'settings'})], ['Storage map', 'pie_chart', () => go({app: 'storage'})],
  ['Back up everything now', 'backup', () => PLANS.forEach(b => runBackup(b.id))], ['Link a device', 'add_link', () => { S.linking = {step: 'find'}; }], ['Find duplicates', 'content_copy', () => { S.dlg = {kind: 'dups'}; }], ['Remove metadata from files…', 'location_off', () => { S.dlg = {kind: 'meta'}; }],
  ['New folder', 'create_new_folder', () => act('newfolder')], ['New tab', 'tab', () => act('newtab')], ['Split view', 'vertical_split', () => act('split')], ['Toggle hidden files', 'visibility', () => act('hidden')], ['Open terminal here', 'terminal', () => act('term')], ['Switch theme', 'contrast', () => { S.theme = S.theme === 'dark' ? 'light' : 'dark'; }], ['Keyboard shortcuts', 'keyboard', () => { S.dlg = {kind: 'keys'}; }], ['Run setup again', 'restart_alt', () => { S.dlg = {kind: 'setup', step: 0}; }],
  ['Go to Downloads', 'download', () => go({dir: downloads})], ['Go to Documents', 'description', () => go({dir: docs})], ['Go to Pictures', 'image', () => go({dir: pics})], ['Browse Alex’s Pixel 8', 'smartphone', () => go({dir: pixel.id})], ['Browse Living-room NAS', 'dns', () => go({dir: nas.id})],
];
function palHtml() {
  const q = S.pal.q.toLowerCase();
  const files = q.length > 1 ? fileList(home.id).filter(n => n.name.toLowerCase().includes(q)).slice(0, 5) : [];
  const cmds = CMDS.filter(c => !q || c[0].toLowerCase().includes(q)).slice(0, 9);
  S.pal.items = [...cmds.map(c => ({c})), ...files.map(f => ({f}))];
  const i0 = Math.min(S.pal.i, S.pal.items.length - 1);
  return `<div class="scrim" data-x="palclose"><div class="pal" data-stop><label class="search" style="width:auto;height:38px">${ic('search')}<input id="palq" placeholder="Type a command or a file name" value="${esc(S.pal.q)}"></label><div class="pall">${S.pal.items.map((it, i) => it.c ? `<button class="mi ${i === i0 ? 'open' : ''}" data-x="palrun" data-arg="${i}">${ic(it.c[1])}<span class="l">${esc(it.c[0])}</span></button>` : `<button class="mi ${i === i0 ? 'open' : ''}" data-x="palrun" data-arg="${i}">${ic(KIND[kindOf(it.f.name)]?.[0] || 'draft')}<span class="l">${esc(it.f.name)}</span><kbd>${esc(node(parentOf.get(it.f.id)).name)}</kbd></button>`).join('') || '<p class="mut" style="padding:8px">No matches</p>'}</div></div></div>`;
}
function qlHtml() {
  const n = node(S.ql.id); if (!n) return '';
  const k = n.dir ? null : kindOf(n.name);
  const body = n.dir ? `<div class="qlb" style="--c:var(--fold)">${ic('folder', 'f')}</div>` : (k === 'image' || k === 'video') ? `<div class="qlb th" style="--h:${hue(n.name)}">${k === 'video' ? ic('play_circle', 'f') : ''}</div>` : k === 'doc' || k === 'pdf' || k === 'code' || k === 'data' ? `<div class="qlb doc"><h4>${esc(n.name.replace(/\.[^.]+$/, ''))}</h4>${Array.from({length: 9}, (_, i) => `<i style="width:${60 + (i * 37 % 40)}%"></i>`).join('')}</div>` : k === 'audio' ? `<div class="qlb aud">${ic('graphic_eq', 'f')}<span class="meter"><i style="width:34%"></i></span><small>1:32 / 4:31</small></div>` : `<div class="qlb" style="--c:${KIND[k]?.[1] || '#a0a3ad'}">${ic(KIND[k]?.[0] || 'draft', 'f')}</div>`;
  return `<div class="scrim dim" data-x="qlclose"><div class="ql" data-stop><div class="qlh"><b>${esc(n.name)}</b><small>${n.dir ? n.kids.length + ' items' : sizeTxt(n.mb)} · ${dateTxt(n.mtime)}</small><span class="grow"></span><button class="btn" data-x="qlshare">${ic('ios_share')} Share</button><button class="btn" data-x="qlopen">Open</button><button class="tb" data-x="qlclose" title="Close (Space)">${ic('close')}</button></div>${body}<small class="mut" style="text-align:center">← → to flip through · Space to close</small></div></div>`;
}
function incToast() {
  if (!S.incoming || P().loc.app === 'activity') return '';
  return `<div class="notif">${incHtml()}</div>`;
}

/* ---- running things ---- */
function runBackup(id) {
  if (S.bk.running[id]) return; const b = PLANS.find(p => p.id === id); S.bk.running[id] = {pct: 0};
  const t = setInterval(() => { const r = S.bk.running[id]; r.pct = Math.min(100, r.pct + 7); if (r.pct >= 100) { clearInterval(t); delete S.bk.running[id]; b.last = NOW; b.state = 'ok'; b.msg = null; XF.unshift({id: 'k' + Date.now(), kind: 'backup', what: b.name, n: 41, mb: 380, pct: 100, state: 'done', when: NOW}); toast(`Backed up ${b.name}`); } render(); }, 200);
}
function receiveIncoming() {
  const i = S.incoming; S.incoming = null;
  const x = {id: 'x' + Date.now(), dir: 'in', who: i.from, what: i.n + ' photos', n: i.n, mb: i.mb, pct: 0, state: 'running', via: PEOPLE.find(p => p.id === i.from).via, when: NOW};
  startXfer(x, () => { const recv = findIn(downloads, 'FluidFiles'); i.names.forEach(nm => { const f = F(nm, i.mb / i.n, 0); index(f, null); attach(f.id, recv.id); }); toast(`Got ${i.n} photos from ${whoName(i.from)}`); if (S.set.notifDone) S.dlg = {kind: 'report', id: x.id}; });
}
function simIncoming() { S.incoming = {from: 'maya', n: 3, mb: 12.4, names: ['IMG_4410.jpg', 'IMG_4411.jpg', 'IMG_4415.jpg']}; }

function x(action, arg, el, e) {
  const p = P(), [k1, k2] = String(arg || '').split('.');
  switch (action) {
    case 'toggle': if (k1 === 'feat') S.feat[k2] = !S.feat[k2]; else if (k1 === 'set') S.set[k2] = !(S.set[k2] ?? (k2 === 'ls' || k2 === 'ext' || k2 === 'ff' || k2 === 'thumbs' || k2 === 'sharemenu' || k2 === 'login' || k2 === 'nbk' || k2 === 'nprog')); else if (k1 === 'rule') { const r = RULES.find(q => q.id === k2); r.on = !r.on; } break;
    case 'trayclear': S.tray = []; break;
    case 'trayrm': S.tray = S.tray.filter(id => id !== +arg); break;
    case 'pick': S.dlg = {kind: 'pick', chosen: new Set(S.tray), q: ''}; break;
    case 'pickone': S.dlg.chosen.has(+arg) ? S.dlg.chosen.delete(+arg) : S.dlg.chosen.add(+arg); break;
    case 'pickdone': { S.tray = [...S.dlg.chosen]; const to = S.dlg.then; S.dlg = null; if (to) { sendTo(to, S.tray); toast(`Sending to ${whoName(to)}…`); } break; }
    case 'pclear': S.pickP = []; break;
    case 'psend': S.pickP.forEach(id => sendTo(id, S.tray)); toast(`Sending to ${S.pickP.length} people`); S.pickP = []; break;
    case 'actf': S.actF = arg; break;
    case 'simin': simIncoming(); break;
    case 'accept': receiveIncoming(); break;
    case 'decline': S.incoming = null; toast('Declined. Maya sees “Declined”.'); break;
    case 'xpause': { const t = XF.find(q => q.id === arg); t.state = t.state === 'paused' ? 'running' : 'paused'; break; }
    case 'xcancel': { const t = XF.find(q => q.id === arg); t.state = 'failed'; t.why = 'Cancelled'; break; }
    case 'xretry': { const t = XF.find(q => q.id === arg); XF.splice(XF.indexOf(t), 1); startXfer({...t, id: 'x' + Date.now(), pct: 0, state: 'running', why: null}); break; }
    case 'xreport': S.dlg = {kind: 'report', id: arg}; break;
    case 'xshow': S.dlg = null; go({dir: findIn(downloads, 'FluidFiles').id}); break;
    case 'bksel': S.bk.sel = arg; break;
    case 'bknow': runBackup(arg); break;
    case 'restore': S.bk.restore = {snap: +arg, chosen: new Set()}; break;
    case 'snap': S.bk.restore.snap = +arg; break;
    case 'restoreback': S.bk.restore = null; break;
    case 'rsone': S.bk.restore.chosen.has(+arg) ? S.bk.restore.chosen.delete(+arg) : S.bk.restore.chosen.add(+arg); break;
    case 'rsall': { const plan = PLANS.find(b => b.id === S.bk.sel); const files = plan.id === 'b2' ? fileList(docs) : kids(kids(pixel.id)[0].id); S.bk.restore.chosen = S.bk.restore.chosen.size === files.length ? new Set() : new Set(files.map(f => f.id)); break; }
    case 'dorestore': { const n = S.bk.restore.chosen.size; addOp(`Restoring ${n} item${n > 1 ? 's' : ''}`, 40, true); S.bk.restore = null; toast(`Restored ${n} item${n > 1 ? 's' : ''}. Current files were kept as “(current)”.`); break; }
    case 'bkbrowse': go({dir: findIn(nas.id, 'Backups').id}); break;
    case 'bkedit': S.dlg = {kind: 'plan', what: new Set(PLANS.find(b => b.id === S.bk.sel).what), from: 'Alex’s Pixel 8', to: 'Living-room NAS', when: 'Every night', keep: '30 days'}; break;
    case 'bkpause': toast('Paused until you resume it'); break;
    case 'newplan': S.dlg = {kind: 'plan', what: new Set(['Photos', 'Videos']), from: 'Alex’s Pixel 8', to: 'Living-room NAS', when: 'Every night', keep: '30 days'}; break;
    case 'dlgpick': { const [k, ...v] = arg.split(':'); const val = v.join(':'); if (k === 'what') S.dlg.what.has(val) ? S.dlg.what.delete(val) : S.dlg.what.add(val); else S.dlg[k] = val; break; }
    case 'addfolder': S.dlg.what.add('Music › Album – Northern Lights'); break;
    case 'saveplan': { const d = S.dlg; PLANS.push({id: 'b' + Date.now(), name: [...d.what].slice(0, 2).join(' and ') + ([...d.what].length > 2 ? ' and more' : ''), from: d.from, fromIcon: d.from === 'This computer' ? 'desktop_windows' : 'smartphone', what: [...d.what], to: d.to, when: d.when, last: NOW, next: 'Soon', size: '—', keep: d.keep, state: 'ok', enc: true}); S.bk.sel = PLANS.at(-1).id; S.dlg = null; runBackup(S.bk.sel); break; }
    case 'newphone': S.dlg = {kind: 'newphone', from: 'Galaxy S25 → new phone'}; break;
    case 'startmove': S.dlg = null; addOp('Moving to the new phone (26 GB)', 26000, true); toast('Copying to the new phone over Wi-Fi Direct'); break;
    case 'link': S.linking = {step: 'find'}; break;
    case 'linkclose': S.linking = null; break;
    case 'linkstep': S.linking.step = arg; break;
    case 'linkback': S.linking.step = 'find'; break;
    case 'linkpick': S.linking = {step: 'code', dev: arg}; break;
    case 'linkok': { const d = FOUND.find(f => f.id === S.linking.dev); LINKED.push({id: d.id, name: d.name, icon: d.icon, kind: d.kind, on: true, via: 'wifi', used: 120, cap: 512}); FOUND.splice(FOUND.indexOf(d), 1); S.linking = null; toast(`Linked ${d.name}. Next time it’s one tap.`); break; }
    case 'devmenu': S.devmenu = S.devmenu === arg ? null : arg; break;
    case 'devmi': S.devmenu = null; toast(arg); break;
    case 'unlink': { const i = LINKED.findIndex(d => d.id === arg); toast(`Unlinked ${LINKED[i].name}`); LINKED.splice(i, 1); S.devmenu = null; break; }
    case 'devsend': S.tray = S.tray.length ? S.tray : []; go({nearby: true}); toast('Add files, then click the device'); break;
    case 'devbk': go({app: 'backup'}); runBackup(arg === 's25' ? 'b3' : 'b1'); break;
    case 'setsec': S.setSec = arg; break;
    case 'theme': S.theme = arg; break;
    case 'accent': S.accent = arg; break;
    case 'density': S.density = arg; break;
    case 'toastx': toast(arg); break;
    case 'setup': S.dlg = {kind: 'setup', step: 0}; break;
    case 'setupstep': S.dlg.step = +arg; break;
    case 'setupdone': S.dlg = null; toast('Setup done'); break;
    case 'perm': S.dlg.ok = [...(S.dlg.ok || []), +arg]; break;
    case 'metadlg': S.dlg = {kind: 'meta'}; break;
    case 'metago': S.dlg = null; addOp('Removing metadata from 214 files', 400, false); toast('Cleaned 214 files', true); break;
    case 'shortcuts': S.dlg = {kind: 'keys'}; break;
    case 'newrule': S.dlg = {kind: 'rule', idea: arg || ''}; break;
    case 'saverule': RULES.push({id: 'r' + Date.now(), on: true, when: 'A file lands in Downloads', iff: '', then: S.dlg.idea || 'Move to a folder', runs: 0}); S.dlg = null; toast('Rule saved'); break;
    case 'runrule': { const r = RULES.find(q => q.id === arg); r.runs++; toast(`Ran “${r.then}”`, true); break; }
    case 'dups': S.dlg = {kind: 'dups'}; break;
    case 'dupgo': S.dlg = null; toast('Moved 4 copies to Trash · 690 MB freed', true); break;
    case 'reveal': { const id = +arg; go({dir: parentOf.get(id)}); P().sel = new Set([id]); P().focus = id; break; }
    case 'rnpat': S.dlg.pat = arg; break;
    case 'rncase': S.dlg.caseT = arg; break;
    case 'rnapply': { const html = renameAllDlg(); const tmp = document.createElement('div'); tmp.innerHTML = html; const outs = [...tmp.querySelectorAll('.rprev b')].map(b => b.textContent); S.dlg.ids.forEach((id, i) => { S.undo.push({type: 'rename', id, old: node(id).name}); node(id).name = outs[i]; }); toast(`Renamed ${outs.length} items`, true); S.dlg = null; break; }
    case 'palclose': S.pal = null; break;
    case 'palrun': { const it = S.pal.items[+arg]; S.pal = null; if (it.c) it.c[2](); else { go({dir: parentOf.get(it.f.id)}); P().sel = new Set([it.f.id]); P().focus = it.f.id; } break; }
    case 'qlclose': S.ql = null; break;
    case 'qlshare': { const id = S.ql.id; S.ql = null; P().sel = new Set([id]); S.share = {x: desk.clientWidth / 2 - 165, y: 120}; break; }
    case 'qlopen': toast('Opening ' + node(S.ql.id).name); S.ql = null; break;
  }
}

/* ---- events for the new parts ---- */
desk.addEventListener('click', e => {
  const el = e.target.closest('[data-x]'); if (!el || !desk.contains(el)) return;
  const stopEl = e.target.closest('[data-stop]'); if (stopEl && el.contains(stopEl)) return;
  if (el.matches('input[type=checkbox]') || el.closest('label') && el.tagName === 'INPUT') { /* let the box tick, then re-render */ }
  else e.preventDefault();
  e.stopPropagation(); x(el.dataset.x, el.dataset.arg, el, e); render();
}, true);
desk.addEventListener('change', e => {
  const k = e.target.dataset?.set; if (!k) return;
  if (k === 'discover') S.discover = e.target.value; else S.set[k] = e.target.value;
  toast('Saved'); render();
});
desk.addEventListener('input', e => {
  if (e.target.id === 'pickq') { S.dlg.q = e.target.value; render(); const i = $('#pickq', desk); i.focus(); i.setSelectionRange(i.value.length, i.value.length); }
  if (e.target.id === 'palq') { S.pal.q = e.target.value; S.pal.i = 0; render(); const i = $('#palq', desk); i.focus(); i.setSelectionRange(i.value.length, i.value.length); }
  if (e.target.dataset?.rn) { const f = e.target.dataset.rn; S.dlg[f] = e.target.value; render(); const i = desk.querySelector(`[data-rn="${f}"]`); i.focus(); i.setSelectionRange(i.value.length, i.value.length); }
}, true);
document.addEventListener('keydown', e => {
  if (!desk.contains(e.target) && e.target !== document.body) return;
  if (S.view === 'phone') return;
  const ctrl = e.ctrlKey || e.metaKey;
  if (S.pal) {
    if (e.key === 'Escape') { S.pal = null; } else if (e.key === 'ArrowDown') S.pal.i = Math.min(S.pal.i + 1, S.pal.items.length - 1); else if (e.key === 'ArrowUp') S.pal.i = Math.max(0, S.pal.i - 1); else if (e.key === 'Enter') { x('palrun', String(Math.min(S.pal.i, S.pal.items.length - 1))); } else return;
    e.preventDefault(); e.stopPropagation(); render(); if (S.pal) { const i = $('#palq', desk); i?.focus(); } else desk.focus(); return;
  }
  if (S.ql) {
    const ids = itemsAt(P().loc).map(n => n.id); let i = ids.indexOf(S.ql.id);
    if (e.key === ' ' || e.key === 'Escape') S.ql = null; else if (e.key === 'ArrowRight' || e.key === 'ArrowDown') i = Math.min(ids.length - 1, i + 1); else if (e.key === 'ArrowLeft' || e.key === 'ArrowUp') i = Math.max(0, i - 1); else return;
    if (S.ql) { S.ql.id = ids[i]; P().sel = new Set([ids[i]]); P().focus = ids[i]; }
    e.preventDefault(); e.stopPropagation(); render(); desk.focus(); return;
  }
  if (e.target.matches('input,select,textarea')) return;
  if (e.target === document.body && !(ctrl && e.key.toLowerCase() === 'k')) return;
  if (ctrl && e.key.toLowerCase() === 'k') { S.pal = {q: '', i: 0, items: []}; e.preventDefault(); e.stopPropagation(); render(); $('#palq', desk)?.focus(); return; }
  if (e.key === ' ' && P().sel.size && !P().loc.app) { S.ql = {id: P().focus && P().sel.has(P().focus) ? P().focus : [...P().sel][0]}; e.preventDefault(); e.stopPropagation(); render(); desk.focus(); return; }
  if (e.key === 'F2' && P().sel.size > 1) { S.dlg = {kind: 'renameall', ids: [...P().sel], pat: '{name}'}; e.preventDefault(); e.stopPropagation(); render(); return; }
  if (ctrl && ['1', '2', '3'].includes(e.key)) { S.mode = ['details', 'icons', 'list'][+e.key - 1]; e.preventDefault(); e.stopPropagation(); render(); desk.focus(); return; }
  if (ctrl && e.shiftKey && e.key.toLowerCase() === 's' && P().sel.size) { S.share = {x: desk.clientWidth / 2 - 165, y: 120}; e.preventDefault(); e.stopPropagation(); render(); return; }
}, true);
setTimeout(() => { if (!S.incoming && !S.seenInc) { S.seenInc = true; simIncoming(); render(); } }, 9000);

/* ================= draft 10: status badges, encryption, and the features Explorer, Finder and Dolphin users ask for ================= */
Object.assign(S, {group: 'none', checks: false, tree: false, exp: new Set([home.id]), closed: [], qs: {where: 'here', kind: 'any', date: 'any', size: 'any'}, smart: [], folderSizes: true, unlocked: new Set()});
// Made-up states: Taxes is an encrypted folder, the lease is an encrypted file.
findIn(docs, 'Taxes 2025').enc = true; findIn(docs, 'Lease agreement.pdf').enc = true;
findIn(docs, 'Work').color = '#ff9f0a';
findIn(docs, 'Work').note = 'Shared with the team on the NAS';
const encRoot = n => pathTo(n.id).map(node).find(x => x?.enc);
const isLocked = n => { const r = encRoot(n); return !!r && !S.unlocked.has(r.id); };
function bkOf(n) {
  if (n.bk) return n.bk;
  const top = pathTo(n.id), root = top[0];
  if (root === trash.id) return null;
  if (root === pixel.id) return 'ok';
  if (root === s25.id) return 'old';
  if (root !== home.id) return null;
  const second = node(top[1])?.name;
  if (['Documents', 'Desktop'].includes(second)) return NOW - n.mtime < 0.25 * DAY && !n.dir ? 'sync' : 'ok';
  if (second === 'Pictures') return 'ok';
  return 'none';
}
const BK = {ok: ['cloud_done', 'Backed up to Living-room NAS', 'var(--mut)'], sync: ['sync', 'Backing up now', 'var(--acc)'], old: ['cloud_off', 'Last backup 3 days ago', 'var(--warn)'], none: ['cloud_off', 'Not backed up', 'var(--faint)']};
function badges(n) {
  let h = '';
  const e = encRoot(n);
  if (e && !S.unlocked.has(e.id)) h += `<b class="bdg enc ${S.unlocked.has(e.id) ? 'open' : ''}" title="${S.unlocked.has(e.id) ? 'Encrypted · unlocked on this device' : 'Encrypted · locked'}">${ic(S.unlocked.has(e.id) ? 'lock_open' : 'lock', 'f')}</b>`;
  const b = bkOf(n);
  if (b === 'sync' || b === 'old') h += `<b class="bdg bk ${b}" title="${BK[b][1]}">${ic(BK[b][0], 'f')}</b>`;
  return h ? `<span class="bdgs">${h}</span>` : '';
}
const icon0 = icon;
icon = function (n, size = 'sm') {
  let h = icon0(n, size);
  if (n.dir && n.color) h = h.replace('class="ico dir"', `class="ico dir" style="color:${n.color}"`).replace('class="big dir"', `class="big dir" style="color:${n.color}"`);
  const b = badges(n); if (!b) return h;
  return h.replace(/<\/span>$/, b + '</span>');
};
function statusCell(n) {
  const b = bkOf(n), e = encRoot(n);
  const word = e ? (S.unlocked.has(e.id) ? 'Unlocked' : 'Locked') : b ? {ok: 'Backed up', sync: 'Backing up', old: 'Old backup', none: 'Not backed up'}[b] : '';
  return `<span class="stc">${b ? `<span class="i ${b === 'sync' ? 'spinning' : ''}" style="color:${BK[b][2]}" title="${BK[b][1]}">${BK[b][0]}</span>` : ''}${e ? `<span class="i" style="color:${S.unlocked.has(e.id) ? 'var(--faint)' : 'var(--ink)'}" title="${S.unlocked.has(e.id) ? 'Encrypted · unlocked' : 'Encrypted · locked'}">${S.unlocked.has(e.id) ? 'lock_open' : 'lock'}</span>` : ''}<span class="stw">${word}</span></span>`;
}

/* ---- smart folders and search ---- */
const SMART = {
  large: ['Large files', 'weight', n => !n.dir && n.mb >= 100],
  week: ['Changed this week', 'update', n => !n.dir && NOW - n.mtime < 7 * DAY],
  shots: ['Screenshots', 'screenshot_monitor', n => !n.dir && /screenshot/i.test(n.name)],
  nobk: ['Not backed up', 'cloud_off', n => !n.dir && bkOf(n) === 'none'],
  enc: ['Encrypted', 'lock', n => n.enc],
};
const allNodes = roots => { const out = []; const walk = id => kids(id).forEach(k => { out.push(k); if (k.dir) walk(k.id); }); roots.forEach(walk); return out; };
function smartList(key) {
  if (key.startsWith('q:')) { const q = key.slice(2).toLowerCase(); return allNodes([home.id]).filter(n => n.name.toLowerCase().includes(q)); }
  return allNodes([home.id]).filter(SMART[key][2]);
}
function passFilters(n) {
  const f = S.qs, k = n.dir ? 'dir' : kindOf(n.name);
  if (f.kind !== 'any' && !(f.kind === 'image' ? k === 'image' : f.kind === 'video' ? k === 'video' : f.kind === 'doc' ? ['doc', 'pdf', 'sheet', 'slides', 'ebook'].includes(k) : f.kind === 'dir' ? n.dir : true)) return false;
  if (f.date !== 'any' && NOW - n.mtime > {today: 1, week: 7, year: 365}[f.date] * DAY) return false;
  if (f.size !== 'any' && (n.dir || n.mb < {big: 100, huge: 1000}[f.size])) return false;
  return true;
}
const itemsAt0 = itemsAt;
itemsAt = function (loc) {
  if (loc.smart) { let l = smartList(loc.smart); if (!S.hidden) l = l.filter(n => !n.name.startsWith('.')); return l.sort((a, b) => (b.dir - a.dir) || a.name.localeCompare(b.name)); }
  if (loc.dir && isLocked(node(loc.dir))) return [];
  if (S.q && S.qs.where !== 'here') {
    const roots = S.qs.where === 'all' ? [home.id, pixel.id, s25.id, nas.id, usb.id] : [home.id];
    const q = S.q.toLowerCase();
    return allNodes(roots).filter(n => n.name.toLowerCase().includes(q) && !n.name.startsWith('.') && passFilters(n)).slice(0, 200);
  }
  const l = itemsAt0(loc);
  return S.q ? l.filter(passFilters) : l;
};
function searchBar() {
  if (!S.q) return '';
  const ch = (k, v, l) => `<button class="fchip" aria-pressed="${S.qs[k] === v}" data-x="qs" data-arg="${k}:${v}">${l}</button>`;
  return `<div class="sbar"><span class="mut">Search in</span>${ch('where', 'here', 'This folder')}${ch('where', 'home', 'Everywhere')}${ch('where', 'all', 'All my devices')}<span class="vsep"></span>${ch('kind', 'any', 'Any kind')}${ch('kind', 'image', 'Images')}${ch('kind', 'video', 'Videos')}${ch('kind', 'doc', 'Documents')}${ch('kind', 'dir', 'Folders')}<span class="vsep"></span>${ch('date', 'any', 'Any date')}${ch('date', 'today', 'Today')}${ch('date', 'week', 'This week')}${ch('date', 'year', 'This year')}<span class="vsep"></span>${ch('size', 'any', 'Any size')}${ch('size', 'big', '>100 MB')}${ch('size', 'huge', '>1 GB')}<span class="grow"></span><button class="btn" data-x="savesmart">${ic('bookmark_add')} Save search</button></div>`;
}

/* ---- folder tree (Dolphin's Folders panel) ---- */
function treeHtml(id, depth = 0) {
  return kids(id).filter(k => k.dir && !k.name.startsWith('.')).map(k => {
    const open = S.exp.has(k.id), has = k.kids.some(c => c.dir);
    return `<div class="tr" style="--d:${depth}"><button class="tcar" data-x="texp" data-arg="${k.id}" ${has ? '' : 'disabled'}>${has ? ic(open ? 'expand_more' : 'chevron_right') : ''}</button><button class="si" aria-current="${P().loc.dir === k.id}" data-go='${JSON.stringify({dir: k.id})}' data-drop="dir:${k.id}">${icon(k)}<span class="n">${esc(k.name)}</span></button></div>${open ? treeHtml(k.id, depth + 1) : ''}`;
  }).join('');
}

/* ---- Columns view (Finder) and Gallery view ---- */
function columnsHtml(pi) {
  const p = P(pi), loc = p.loc;
  if (!loc.dir) return null;
  const path = pathTo(loc.dir), cols = path.slice(Math.max(0, path.length - 3));
  const selOne = p.sel.size === 1 ? node([...p.sel][0]) : null;
  const col = (dirId, isCur) => {
    const items = isCur ? itemsAt(loc) : kids(dirId).filter(n => S.hidden || !n.name.startsWith('.')).sort((a, b) => (b.dir - a.dir) || a.name.localeCompare(b.name));
    const next = path[path.indexOf(dirId) + 1];
    return `<div class="mcol">${items.map(n => isCur
      ? `<div class="row mrw ${p.sel.has(n.id) ? 'sel' : ''} ${p.focus === n.id ? 'focus' : ''}" data-id="${n.id}" draggable="true" ${n.dir ? `data-drop="dir:${n.id}"` : ''} style="grid-template-columns:1fr auto"><span class="nm">${icon(n)}<span class="t">${esc(n.name)}</span></span>${n.dir ? ic('chevron_right', 'faint') : ''}</div>`
      : `<div class="row mrw ${n.id === next ? 'onpath' : ''}" data-x="colgo" data-arg="${n.id}" ${n.dir ? `data-drop="dir:${n.id}"` : ''} style="grid-template-columns:1fr auto"><span class="nm">${icon(n)}<span class="t">${esc(n.name)}</span></span>${n.dir ? ic('chevron_right', 'faint') : ''}</div>`).join('') || '<p class="mut" style="padding:10px">Empty</p>'}</div>`;
  };
  let last = '';
  if (selOne?.dir) last = `<div class="mcol">${kids(selOne.id).map(n => `<div class="row mrw" data-x="colgo" data-arg="${n.id}" style="grid-template-columns:1fr"><span class="nm">${icon(n)}<span class="t">${esc(n.name)}</span></span></div>`).join('') || '<p class="mut" style="padding:10px">Empty</p>'}</div>`;
  else if (selOne) last = `<div class="mcol prevc">${icon(selOne, 'lg')}<b>${esc(selOne.name)}</b><small>${KNAME[kindOf(selOne.name)]} · ${sizeTxt(selOne.mb)}</small><small>${dateTxt(selOne.mtime)}</small></div>`;
  return `<div class="list mcols" data-pane="${pi}" data-drop="dir:${loc.dir}" tabindex="-1">${cols.map(id => col(id, id === loc.dir)).join('')}${last}</div>`;
}
function galleryHtml(pi) {
  const p = P(pi), items = itemsAt(p.loc); if (!items.length) return null;
  const cur = node(p.focus && p.sel.has(p.focus) ? p.focus : [...p.sel][0]) || items[0];
  const k = cur.dir ? null : kindOf(cur.name);
  const big = (k === 'image' || k === 'video') ? `<div class="gbig th" style="--h:${hue(cur.name)}">${k === 'video' ? ic('play_circle', 'f') : ''}</div>` : `<div class="gbig" style="--c:${cur.dir ? cur.color || '#5aa9ff' : KIND[k]?.[1] || '#a0a3ad'}">${ic(cur.dir ? 'folder' : KIND[k]?.[0] || 'draft', 'f')}</div>`;
  return `<div class="list gal" data-pane="${pi}" data-drop="${p.loc.dir ? 'dir:' + p.loc.dir : ''}" tabindex="-1"><div class="gtop">${big}<div class="gmeta"><b>${esc(cur.name)}</b><small>${cur.dir ? cur.kids.length + ' items' : KNAME[k] + ' · ' + sizeTxt(cur.mb)} · ${dateTxt(cur.mtime)}</small>${k === 'image' ? '<small>4032 × 3024 · Pixel 8 · f/1.7</small>' : ''}<div class="row2" style="display:flex;gap:6px;margin-top:6px"><button class="btn" data-act="quick">${ic('rotate_right')} Rotate</button><button class="btn" data-act="quick">${ic('draw')} Markup</button><button class="btn" data-act="share">${ic('ios_share')} Share</button></div></div></div>
    <div class="strip">${items.map(n => `<div class="cell sc ${p.sel.has(n.id) ? 'sel' : ''}" data-id="${n.id}" draggable="true" ${n.dir ? `data-drop="dir:${n.id}"` : ''} title="${esc(n.name)}">${icon(n, 'lg')}</div>`).join('')}</div></div>`;
}
function lockedHtml(pi, n) {
  return `<div class="list" data-pane="${pi}"><div class="empty locked">${ic('lock', 'f')}<b>${esc(n.name)} is encrypted</b><span>Unlock it once and it opens like any other folder until you lock it again.</span><div style="display:flex;gap:8px;margin-top:8px"><button class="btn primary" data-x="unlock" data-arg="${n.id}">${ic('fingerprint')} Unlock</button></div></div></div>`;
}

/* ---- encryption ---- */
function encryptDlg() {
  const d = S.dlg, items = d.ids.map(node);
  return `<div class="scrim dim" data-act="closedlg"><div class="dlg wide" data-stop><h3>${ic('lock')} Encrypt ${items.length === 1 ? esc(items[0].name) : items.length + ' items'}</h3>
    <p>Files are encrypted on disk with AES-256. On this computer they open like normal files once unlocked. Anyone who copies the disk or steals it sees only scrambled data.</p>
    <h5 class="dh">Unlock with</h5><div class="card set">${setRow(`${ic('fingerprint', 'si2')} Windows Hello, Touch ID or fingerprint`, 'One touch, no password to type', sw('enc.bio', d.bio))}${setRow(`${ic('password', 'si2')} A password`, 'Works on any device, and for people you share with', sw('enc.pw', d.pw))}${setRow(`${ic('devices', 'si2')} My linked devices`, 'Your phones and computers can open it with their own unlock', sw('enc.devs', d.devs))}</div>
    ${d.pw ? `<input class="inp" type="password" placeholder="Password" value="correct horse"><small class="mut">Strong</small>` : ''}
    <h5 class="dh">Lock again</h5><div class="opts">${['When I lock the computer', 'After 15 minutes idle', 'Only when I press Lock'].map(v => `<button class="chip" data-x="dlgpick" data-arg="relock:${v}" aria-pressed="${d.relock === v}">${v}</button>`).join('')}</div>
    <div class="warnbox" style="color:var(--mut);background:var(--s1)">${ic('key')} A recovery key is saved to your other devices, so you can’t lock yourself out. <button class="lnk" data-x="toastx" data-arg="Recovery key: 4F2K-9QXA-77MB-TT3C (also saved on Alex’s Pixel 8)">Show it</button></div>
    <div class="row2"><button class="btn" data-act="closedlg">Cancel</button><button class="btn primary" data-x="doencrypt">${ic('lock')} Encrypt</button></div></div></div>`;
}
function unlockDlg() {
  const d = S.dlg, n = node(d.id);
  return `<div class="scrim dim" data-act="closedlg"><div class="dlg unl" data-stop><div class="hero">${d.busy ? '<span class="spin big"></span>' : ic('fingerprint', 'huge2')}<h3>Unlock ${esc(n.name)}</h3><p>${d.busy ? 'Checking…' : 'Touch the fingerprint sensor, or use Windows Hello.'}</p></div>
    ${d.pwMode ? `<input class="inp" id="unpw" type="password" placeholder="Password" autofocus>` : ''}
    <div class="row2" style="justify-content:space-between"><button class="lnk" data-x="unpwmode">${d.pwMode ? '' : 'Use password instead'}</button><span><button class="btn" data-act="closedlg">Cancel</button> <button class="btn primary" data-x="unlockgo">${d.pwMode ? 'Unlock' : 'Use Windows Hello'}</button></span></div></div></div>`;
}
function doUnlock(id) {
  S.dlg.busy = true; render();
  setTimeout(() => { S.unlocked.add(id); const then = S.dlg?.then; S.dlg = null; toast(`${node(id).name} unlocked until you lock the computer`); if (then) then(); render(); }, 650);
}
function needUnlock(n, then) { const r = encRoot(n); if (r && !S.unlocked.has(r.id)) { S.dlg = {kind: 'unlock', id: r.id, then}; return true; } return false; }

/* ---- conflicts, compress, compare ---- */
const moveItems0 = moveItems;
moveItems = function (ids, to, copy, label) {
  const names = new Set(kids(to).map(k => k.name));
  const clash = ids.filter(id => parentOf.get(id) !== to && names.has(node(id).name));
  if (clash.length && !S.resolving) { S.dlg = {kind: 'conflict', ids, to, copy, clash}; return; }
  moveItems0(ids, to, copy, label);
};
function conflictDlg() {
  const d = S.dlg, a = node(d.clash[0]), b = kids(d.to).find(k => k.name === a.name);
  const side = (n, l) => `<div class="cside"><small class="mut">${l}</small>${icon(n, 'lg')}<b>${esc(n.name)}</b><small>${sizeTxt(dirSize(n))} · ${dateTxt(n.mtime)}</small>${n.mtime > (l === 'Already there' ? a : b).mtime ? '<span class="pill ok">Newer</span>' : ''}</div>`;
  return `<div class="scrim dim" data-act="closedlg"><div class="dlg wide" data-stop><h3>${d.clash.length} item${d.clash.length > 1 ? 's have' : ' has'} the same name in ${esc(node(d.to).name)}</h3>
    <div class="cmp">${side(a, 'Coming in')}${side(b, 'Already there')}</div>
    <div class="opts"><label class="chip lab"><input type="checkbox" checked> Do this for all ${d.clash.length > 1 ? d.clash.length : ''}</label><label class="chip lab"><input type="checkbox"> Skip if identical</label></div>
    <div class="row2"><button class="btn" data-x="cres" data-arg="skip">Skip</button><button class="btn" data-x="cres" data-arg="both">Keep both</button><button class="btn primary" data-x="cres" data-arg="replace">Replace</button></div></div></div>`;
}
function compressDlg() {
  const d = S.dlg;
  return `<div class="scrim dim" data-act="closedlg"><div class="dlg" data-stop><h3>${ic('folder_zip')} Compress ${d.ids.length} item${d.ids.length > 1 ? 's' : ''}</h3>
    <label class="rl"><span>Name</span><input class="inp" value="${esc(d.name)}"></label>
    <p>Format</p><div class="opts">${['ZIP', '7z', 'TAR.GZ', 'TAR.ZST'].map(v => `<button class="chip" data-x="dlgpick" data-arg="fmt:${v}" aria-pressed="${d.fmt === v}">${v}</button>`).join('')}</div>
    <p>Size</p><div class="opts">${['Fastest', 'Balanced', 'Smallest'].map(v => `<button class="chip" data-x="dlgpick" data-arg="lvl:${v}" aria-pressed="${d.lvl === v}">${v}</button>`).join('')}</div>
    <div class="opts"><label class="chip lab"><input type="checkbox" data-x="dlgflag" data-arg="pw" ${d.pw ? 'checked' : ''}> Protect with a password</label><label class="chip lab"><input type="checkbox"> Split into 2 GB parts</label></div>
    ${d.pw ? '<input class="inp" type="password" value="hunter22" placeholder="Password">' : ''}
    <div class="row2"><button class="btn" data-act="closedlg">Cancel</button><button class="btn primary" data-x="docompress">Compress</button></div></div></div>`;
}
function compareDlg() {
  const [a, b] = S.dlg.ids.map(node);
  return `<div class="scrim dim" data-act="closedlg"><div class="dlg wide" data-stop><h3>${ic('compare')} Compare</h3><div class="cmp">${[a, b].map(n => `<div class="cside">${icon(n, 'lg')}<b>${esc(n.name)}</b><small>${sizeTxt(dirSize(n))} · ${dateTxt(n.mtime)}</small><small class="mut" style="font-family:monospace">SHA-256 ${n.id % 2 ? '9f2c…a71e' : '41be…07cd'}</small></div>`).join('')}</div><p>${a.mb === b.mb ? 'Same size, different content.' : 'Different size and content.'} ${['doc', 'code', 'data'].includes(kindOf(a.name)) ? 'Open a side-by-side text diff to see what changed.' : ''}</p><div class="row2"><button class="btn" data-act="closedlg">Close</button><button class="btn primary" data-x="toastx" data-arg="Opens a side-by-side diff">Show differences</button></div></div></div>`;
}

/* ---- render hooks ---- */
const listHtml0 = listHtml;
listHtml = function (pi) {
  const p = P(pi), loc = p.loc;
  if (loc.dir && isLocked(node(loc.dir))) return lockedHtml(pi, encRoot(node(loc.dir)));
  if (!loc.nearby && !loc.app && S.mode === 'columns') { const h = columnsHtml(pi); if (h) return h; }
  if (!loc.nearby && !loc.app && S.mode === 'gallery') { const h = galleryHtml(pi); if (h) return h; }
  let h = listHtml0(pi);
  if (S.q && !loc.app && !loc.nearby && pi === T().active) h = searchBar() + h;
  return h;
};
const sidebar0 = sidebar;
sidebar = function () {
  let h = sidebar0();
  const sw2 = `<div class="ptabs"><button aria-pressed="${!S.tree}" data-x="tree" data-arg="0">Places</button><button aria-pressed="${S.tree}" data-x="tree" data-arg="1">Folders</button></div>`;
  if (S.tree) return `<nav class="side" aria-label="Folders">${sw2}<div class="tr" style="--d:0"><button class="tcar" data-x="texp" data-arg="${home.id}">${ic(S.exp.has(home.id) ? 'expand_more' : 'chevron_right')}</button>${sideItem({dir: home.id}, 'Home', ic('home'), '', 'dir:' + home.id)}</div>${S.exp.has(home.id) ? treeHtml(home.id, 1) : ''}</nav>`;
  const smart = `<div class="sh">Smart folders</div>${Object.entries(SMART).map(([k, [l, i]]) => sideItem({smart: k}, l, ic(i), k === 'enc' && S.unlocked.size ? `<span class="lockall" data-x="lockall" title="Lock all">${ic('lock')}</span>` : '')).join('')}${S.smart.map(q => sideItem({smart: 'q:' + q}, '“' + q + '”', ic('saved_search'))).join('')}`;
  h = h.replace('<nav class="side" aria-label="Places">', `<nav class="side" aria-label="Places">${sw2}`);
  return h.replace('<div class="sh">Tags</div>', smart + '<div class="sh">Tags</div>');
};
const locName0 = locName;
locName = loc => loc.smart ? (loc.smart.startsWith('q:') ? '“' + loc.smart.slice(2) + '”' : SMART[loc.smart][0]) : locName0(loc);
const locIcon0 = locIcon;
locIcon = loc => loc.smart ? (loc.smart.startsWith('q:') ? 'saved_search' : SMART[loc.smart][1]) : locIcon0(loc);
const infoHtml0 = infoHtml;
infoHtml = function () {
  let h = infoHtml0(); const p = P(); if (!h || p.sel.size !== 1) return h;
  const n = node([...p.sel][0]), b = bkOf(n), e = encRoot(n);
  const st = `<div class="kv">${b ? `<span>Backup</span><span style="color:${BK[b][2]}">${ic(BK[b][0], 'tiny')} ${b === 'ok' ? 'Living-room NAS · 2 h ago' : BK[b][1]}</span>` : ''}${e ? `<span>Encrypted</span><span>${ic(S.unlocked.has(e.id) ? 'lock_open' : 'lock', 'tiny')} ${S.unlocked.has(e.id) ? 'Unlocked' : 'Locked'}${e !== n ? ' (by ' + esc(e.name) + ')' : ''}</span>` : ''}</div>`;
  const acts = `<div class="acts">${e ? (S.unlocked.has(e.id) ? `<button class="btn" data-x="lock" data-arg="${e.id}">${ic('lock')} Lock</button>` : `<button class="btn" data-x="unlock" data-arg="${e.id}">${ic('fingerprint')} Unlock</button>`) : `<button class="btn" data-act="encrypt">${ic('lock')} Encrypt</button>`}${b === 'none' ? `<button class="btn" data-act="bkfolder">${ic('backup')} Back up</button>` : `<button class="btn" data-act="versions">${ic('history')} Versions</button>`}</div>`;
  const note = `<label class="rl"><span>Comments</span><textarea class="inp ta" data-note="${n.id}" placeholder="Add a note to this file">${esc(n.note || '')}</textarea></label>`;
  return h.replace(/<\/aside>$/, st + acts + note + '</aside>');
};
const renderOps0 = renderOps;
renderOps = function () {
  renderOps0(); const el = $('#ops', desk); if (!el) return;
  el.querySelectorAll('.op').forEach((d, i) => { const o = S.ops[i]; if (!o || o.pct >= 100) return; const top = d.querySelector('.top'); top.insertAdjacentHTML('beforeend', `<button class="tb sm" data-x="oppause" data-arg="${i}" title="${o.paused ? 'Resume' : 'Pause'}">${ic(o.paused ? 'play_arrow' : 'pause')}</button><button class="tb sm" data-x="opcancel" data-arg="${i}" title="Cancel">${ic('close')}</button>`); if (o.paused) d.querySelector('small:last-child').textContent = 'Paused'; });
  if (S.ops.length > 1) el.insertAdjacentHTML('afterbegin', `<div class="ophead"><b>${S.ops.filter(o => o.pct < 100).length} in the queue</b><small class="mut">Runs one at a time on the same disk</small></div>`);
};

/* ---- actions ---- */
const act0 = act;
act = function (a, e) {
  const p = P(), sel = [...p.sel];
  const bt = e?.target?.closest?.('button'), br = bt?.getBoundingClientRect(), dr = desk.getBoundingClientRect();
  const at = kind => { S.menu = {kind, x: br ? Math.min(br.left - dr.left, desk.clientWidth - 240) : 200, y: br ? br.bottom - dr.top + 4 : 90}; };
  switch (a) {
    case 'newmenu': at('new'); return;
    case 'viewmenu': at('view'); return;
    case 'sortmenu': at('sort'); return;
    case 'encrypt': if (sel.length) S.dlg = {kind: 'encrypt', ids: sel, bio: true, pw: false, devs: true, relock: 'When I lock the computer'}; return;
    case 'unencrypt': sel.forEach(id => { const n = node(id); if (n.enc) { if (needUnlock(n, () => { n.enc = false; toast('Encryption removed'); })) return; n.enc = false; toast('Encryption removed'); } }); return;
    case 'lockit': sel.forEach(id => { const r = encRoot(node(id)); if (r) S.unlocked.delete(r.id); }); toast('Locked'); return;
    case 'compress': if (sel.length) S.dlg = {kind: 'compress', ids: sel, name: (sel.length === 1 ? node(sel[0]).name.replace(/\.[^.]+$/, '') : 'Archive'), fmt: 'ZIP', lvl: 'Balanced', pw: false}; return;
    case 'compare': if (sel.length === 2) S.dlg = {kind: 'compare', ids: sel}; return;
    case 'refresh': toast('Refreshed'); S.menu = null; return;
    case 'checks': S.checks = !S.checks; S.menu = null; return;
    case 'mklink': if (p.loc.dir && sel.length === 1) { const n = F(node(sel[0]).name + ' – link', 0.001, 0); n.link = true; index(n, null); attach(n.id, p.loc.dir); toast('Made a link'); } S.menu = null; return;
    case 'newwin': toast('Opens in a new window'); S.menu = null; return;
    case 'admin': toast('Opens with administrator rights after you confirm'); S.menu = null; return;
    case 'tabdup': { const t = S.tabs[S.menu?.tab ?? S.tab]; S.tabs.splice(S.tab + 1, 0, {panes: t.panes.map(pp => pane({...pp.loc})), active: 0}); S.menu = null; return; }
    case 'tabwin': toast('Tab moved to a new window. You can also drag a tab out of the window.'); S.menu = null; return;
    case 'tabothers': { const keep = S.tabs[S.menu?.tab ?? S.tab]; S.closed.push(...S.tabs.filter(t => t !== keep)); S.tabs = [keep]; S.tab = 0; S.menu = null; return; }
    case 'tabreopen': if (S.closed.length) { S.tabs.push(S.closed.pop()); S.tab = S.tabs.length - 1; } else toast('No closed tabs'); S.menu = null; return;
    case 'tabpin': toast('Tab pinned. Pinned tabs come back every time.'); S.menu = null; return;
  }
  if (a.startsWith('group-')) { S.group = a.slice(6); S.menu = null; return; }
  if (a === 'open' && sel.length === 1 && needUnlock(node(sel[0]), () => openItem(node(sel[0])))) { S.menu = null; return; }
  return act0(a, e);
};
const openItem0 = openItem;
openItem = function (n, pi) { if (needUnlock(n, () => openItem0(n, pi))) return; openItem0(n, pi); };
const menuHtml0 = menuHtml;
menuHtml = function () {
  const m = S.menu; if (!m) return '';
  const drop = h => `<div class="scrim" data-act="closemenu"></div><div class="menu" style="left:${m.x}px;top:${m.y}px">${h}</div>`;
  if (m.kind === 'new') return drop(mi('newfolder', 'create_new_folder', 'Folder', 'Ctrl+Shift+N') + '<hr>' + mi('newtext', 'description', 'Text file') + mi('newdoc', 'article', 'Document') + mi('newsheet', 'table_chart', 'Spreadsheet') + '<hr>' + mi('mklink', 'link', 'Link'));
  if (m.kind === 'view') return drop(['details', 'icons', 'list', 'columns', 'gallery'].map((v, i) => mi('mode-' + v, S.mode === v ? 'check' : 'blank', {details: 'Details', icons: 'Icons', list: 'List', columns: 'Columns', gallery: 'Gallery'}[v], 'Ctrl+' + (i + 1))).join('') + '<hr>' + subm('workspaces', 'Group by', ['none', 'kind', 'date'].map(g => mi('group-' + g, S.group === g ? 'check' : 'blank', {none: 'None', kind: 'Kind', date: 'Date modified'}[g])).join(''), m.x > desk.clientWidth - 470) + mi('checks', S.checks ? 'check' : 'blank', 'Item checkboxes') + mi('hidden', S.hidden ? 'check' : 'blank', 'Hidden files', 'Ctrl+H') + mi('folsizes', S.folderSizes ? 'check' : 'blank', 'Folder sizes') + '<hr>' + mi('info', S.info ? 'check' : 'blank', 'Details pane', 'F11') + mi('split', T().panes.length > 1 ? 'check' : 'blank', 'Split view', 'F3') + mi('term', S.term ? 'check' : 'blank', 'Terminal', 'F4'));
  if (m.kind === 'sort') return drop(['name', 'date', 'size', 'kind'].map(k => mi('sort-' + k, S.sort.key === k ? (S.sort.dir > 0 ? 'arrow_upward' : 'arrow_downward') : 'blank', {name: 'Name', date: 'Date modified', size: 'Size', kind: 'Kind'}[k])).join(''));
  if (m.kind === 'tab') return `<div class="scrim" data-act="closemenu"></div><div class="menu" style="left:${m.x}px;top:${m.y}px">${mi('newtab', 'add', 'New tab', 'Ctrl+T')}${mi('tabdup', 'content_copy', 'Duplicate tab')}${mi('tabpin', 'push_pin', 'Pin tab')}${mi('tabwin', 'open_in_new', 'Move to new window')}<hr>${mi('tabothers', 'tab_close', 'Close other tabs')}${mi('tabreopen', 'undo', 'Reopen closed tab', 'Ctrl+Shift+T', !S.closed.length)}</div>`;
  let h = menuHtml0();
  const p = P(), sel = [...p.sel].map(node).filter(Boolean), one = sel.length === 1 ? sel[0] : null;
  const flip = m.x > desk.clientWidth - 470;
  if (m.kind === 'item') {
    const e = one ? encRoot(one) : null;
    const encItem = e ? (S.unlocked.has(e.id) ? mi('lockit', 'lock', 'Lock now') : mi('open', 'fingerprint', 'Unlock')) + (one.enc ? mi('unencrypt', 'no_encryption', 'Remove encryption') : '') : mi('encrypt', 'lock', 'Encrypt…');
    const colors = one?.dir ? subm('palette', 'Folder colour', ['#5aa9ff', '#ff9f0a', '#30d158', '#ff375f', '#bf5af2', '#8e8e93'].map(c => `<button class="mi" data-fcol="${c}"><span class="tagdot" style="width:12px;height:12px;border-radius:3px;background:${c}"></span><span class="l">${{'#5aa9ff': 'Blue', '#ff9f0a': 'Orange', '#30d158': 'Green', '#ff375f': 'Pink', '#bf5af2': 'Purple', '#8e8e93': 'Grey'}[c]}</span></button>`).join(''), flip) : '';
    h = h.replace(`${mi('copypath', 'content_paste_go', 'Copy path', 'Ctrl+Shift+C')}`, `${encItem}${colors}${mi('copypath', 'content_paste_go', 'Copy path', 'Ctrl+Shift+C')}`);
    h = h.replace(mi('zip', 'folder_zip', 'Compress to ZIP'), mi('compress', 'folder_zip', 'Compress…') + (sel.length === 2 ? mi('compare', 'compare', 'Compare') : '') + mi('mklink', 'link', 'Create link'));
    if (one?.dir) h = h.replace(mi('opentab', 'tab', 'Open in new tab'), mi('opentab', 'tab', 'Open in new tab') + mi('newwin', 'open_in_new', 'Open in new window'));
    if (one && !one.dir && kindOf(one.name) === 'archive') h = h.replace(mi('extract', 'unarchive', 'Extract here'), mi('extract', 'unarchive', 'Extract here') + mi('extract', 'drive_folder_upload', 'Extract to folder') + mi('extract', 'key', 'Extract with password…'));
    if (one && !one.dir && kindOf(one.name) === 'app') h = h.replace(mi('ql', 'visibility', 'Quick Look', 'Space'), mi('ql', 'visibility', 'Quick Look', 'Space') + mi('admin', 'shield_person', 'Run as administrator'));
  }
  if (m.kind === 'empty') {
    h = h.replace(`${mi('selectall', 'select_all', 'Select all', 'Ctrl+A')}<hr>`, `${subm('workspaces', 'Group by', ['none', 'kind', 'date'].map(g => mi('group-' + g, S.group === g ? 'check' : 'blank', {none: 'None', kind: 'Kind', date: 'Date modified'}[g])).join(''), flip)}${mi('selectall', 'select_all', 'Select all', 'Ctrl+A')}${mi('refresh', 'refresh', 'Refresh', 'F5')}<hr>`);
    h = h.replace(mi('mode-list', S.mode === 'list' ? 'check' : 'blank', 'List'), mi('mode-list', S.mode === 'list' ? 'check' : 'blank', 'List') + mi('mode-columns', S.mode === 'columns' ? 'check' : 'blank', 'Columns') + mi('mode-gallery', S.mode === 'gallery' ? 'check' : 'blank', 'Gallery'));
    h = h.replace(mi('props', 'info', 'Properties', 'Alt+Enter'), mi('admin', 'shield_person', 'Open as administrator') + mi('props', 'info', 'Properties', 'Alt+Enter'));
  }
  if (m.kind === 'more') h = h.replace(mi('filter', 'filter_alt', 'Filter bar', 'Ctrl+I'), mi('filter', 'filter_alt', 'Filter bar', 'Ctrl+I') + mi('checks', S.checks ? 'check_box' : 'check_box_outline_blank', 'Item checkboxes') + mi('folsizes', S.folderSizes ? 'check' : 'blank', 'Calculate folder sizes') + subm('workspaces', 'Group by', ['none', 'kind', 'date'].map(g => mi('group-' + g, S.group === g ? 'check' : 'blank', {none: 'None', kind: 'Kind', date: 'Date modified'}[g])).join(''), flip) + mi('tabreopen', 'undo', 'Reopen closed tab', 'Ctrl+Shift+T', !S.closed.length));
  return h;
};

/* ---- details view: Status column, folder sizes, group headers, checkboxes ---- */
const listDetails0 = listHtml0;
function detailsBody(pi, items) {
  const p = P(pi), gc = `grid-template-columns:${S.checks ? '26px ' : ''}minmax(0,1fr) ${S.statusCol ? '116px ' : ''}124px 72px 116px`, nst = S.statusCol ? '' : ' nost';
  const col = (k, l) => `<button data-sort="${k}">${l}${S.sort.key === k ? ic(S.sort.dir > 0 ? 'arrow_upward' : 'arrow_downward') : ''}</button>`;
  const cut = new Set(S.clip?.mode === 'cut' ? S.clip.ids : []);
  const ren = S.renaming && S.renaming.pane === pi ? S.renaming.id : null;
  const row = n => `<div class="row${nst} ${p.sel.has(n.id) ? 'sel' : ''} ${p.focus === n.id ? 'focus' : ''} ${cut.has(n.id) ? 'cut' : ''}" style="${gc}" data-id="${n.id}" draggable="true" ${n.dir ? `data-drop="dir:${n.id}"` : ''}>${S.checks ? `<span class="ckc" data-ck="${n.id}">${ic(p.sel.has(n.id) ? 'check_box' : 'check_box_outline_blank', p.sel.has(n.id) ? 'f on' : '')}</span>` : ''}<span class="nm">${icon(n)}${ren === n.id ? `<input id="ren" value="${esc(n.name)}" aria-label="New name">` : `<span class="t">${esc(n.name)}</span>`}${n.tag ? `<span class="tagd" style="background:${TAGS[n.tag]}"></span>` : ''}${n.link ? ic('link', 'faint') : ''}</span>${S.statusCol ? statusCell(n) : ''}<span>${dateTxt(n.mtime)}</span><span>${n.dir ? (S.folderSizes ? sizeTxt(dirSize(n)) || '0 KB' : n.kids.length + ' items') : sizeTxt(n.mb)}</span><span>${n.dir ? (n.device ? 'Device' : 'Folder') : KNAME[kindOf(n.name)]}</span></div>`;
  let rows;
  if (S.group === 'none') rows = items.map(row).join('');
  else {
    const key = n => S.group === 'kind' ? (n.dir ? 'Folders' : KNAME[kindOf(n.name)]) : (NOW - n.mtime < DAY ? 'Today' : NOW - n.mtime < 7 * DAY ? 'Earlier this week' : NOW - n.mtime < 31 * DAY ? 'Earlier this month' : NOW - n.mtime < 365 * DAY ? 'This year' : 'A long time ago');
    const groups = new Map(); items.forEach(n => { const k = key(n); if (!groups.has(k)) groups.set(k, []); groups.get(k).push(n); });
    rows = [...groups].map(([k, l]) => `<div class="ghead">${esc(k)} <small>${l.length}</small></div>${l.map(row).join('')}`).join('');
  }
  return `<div class="cols${nst}" style="${gc}">${S.checks ? '<span></span>' : ''}${col('name', 'Name')}${S.statusCol ? '<button title="Backup and encryption">Status</button>' : ''}${col('date', 'Date modified')}${col('size', 'Size')}${col('kind', 'Kind')}</div>${rows}`;
}
const listHtml1 = listHtml;
listHtml = function (pi) {
  const h = listHtml1(pi);
  if (S.mode !== 'details' || !h.includes('class="cols"')) return h;
  const items = itemsAt(P(pi).loc);
  return h.replace(/<div class="cols"[\s\S]*?(<div style="height:40px"><\/div><\/div>)$/, detailsBody(pi, items) + '$1');
};

/* ---- events ---- */
const x0 = x;
x = function (action, arg, el, e) {
  const p = P();
  switch (action) {
    case 'qs': { const [k, v] = arg.split(':'); S.qs[k] = v; return; }
    case 'savesmart': if (S.q && !S.smart.includes(S.q)) { S.smart.push(S.q); toast(`Saved “${S.q}” to Smart folders. It updates on its own.`); } return;
    case 'tree': S.tree = arg === '1'; return;
    case 'texp': { const id = +arg; S.exp.has(id) ? S.exp.delete(id) : S.exp.add(id); return; }
    case 'colgo': { const n = node(+arg); if (n.dir) { if (needUnlock(n, () => go({dir: n.id}))) return; go({dir: n.id}); } else { go({dir: parentOf.get(n.id)}); P().sel = new Set([n.id]); P().focus = n.id; } return; }
    case 'unlock': S.dlg = {kind: 'unlock', id: +arg}; return;
    case 'unlockgo': doUnlock(S.dlg.id); return;
    case 'unpwmode': S.dlg.pwMode = true; return;
    case 'lock': S.unlocked.delete(+arg); toast('Locked'); return;
    case 'lockall': S.unlocked.clear(); toast('Everything encrypted is locked'); return;
    case 'doencrypt': { const ids = S.dlg.ids; S.dlg = null; const mb = ids.reduce((a, id) => a + dirSize(node(id)), 0); addOp(`Encrypting ${ids.length === 1 ? node(ids[0]).name : ids.length + ' items'}`, Math.max(mb, 60), false); ids.forEach(id => { node(id).enc = true; S.unlocked.add(id); }); toast('Encrypted. It stays unlocked on this computer until you lock it.'); return; }
    case 'cres': { const d = S.dlg; S.dlg = null; S.resolving = true; if (arg === 'skip') moveItems0(d.ids.filter(id => !d.clash.includes(id)), d.to, d.copy); else if (arg === 'replace') { d.clash.forEach(id => { const old = kids(d.to).find(k => k.name === node(id).name); if (old) { detach(old.id); attach(old.id, trash.id); } }); moveItems0(d.ids, d.to, d.copy); } else moveItems0(d.ids, d.to, d.copy); S.resolving = false; return; }
    case 'dlgflag': S.dlg[arg] = !S.dlg[arg]; return;
    case 'docompress': { const d = S.dlg; S.dlg = null; const ext = {ZIP: '.zip', '7z': '.7z', 'TAR.GZ': '.tar.gz', 'TAR.ZST': '.tar.zst'}[d.fmt]; const mb = d.ids.reduce((a, id) => a + dirSize(node(id)), 0); const z = F(d.name + ext, mb * (d.lvl === 'Smallest' ? 0.45 : 0.6), 0); if (d.pw) z.enc = true; index(z, null); attach(z.id, p.loc.dir); S.undo.push({type: 'new', items: [{id: z.id}]}); if (d.pw) S.unlocked.add(z.id); p.sel = new Set([z.id]); addOp('Compressing to ' + z.name, Math.max(mb, 20), false); toast('Made ' + z.name + (d.pw ? ', password protected' : ''), true); return; }
    case 'oppause': { const o = S.ops[+arg]; o.paused = !o.paused; renderOps(); return; }
    case 'opcancel': S.ops.splice(+arg, 1); toast('Cancelled. Nothing was half-copied.'); return;
  }
  if (action === 'toggle' && String(arg).startsWith('enc.')) { const k = arg.slice(4); S.dlg[k] = !S.dlg[k]; return; }
  return x0(action, arg, el, e);
};
desk.addEventListener('click', e => {
  const fc = e.target.closest('[data-fcol]'); if (fc) { [...P().sel].forEach(id => { const n = node(id); if (n.dir) n.color = fc.dataset.fcol; }); S.menu = null; e.stopPropagation(); render(); return; }
  const ck = e.target.closest('[data-ck]'); if (ck) { const id = +ck.dataset.ck, p = P(); p.sel.has(id) ? p.sel.delete(id) : p.sel.add(id); p.anchor = id; p.focus = id; e.stopPropagation(); render(); return; }
  const fs = e.target.closest('[data-act="folsizes"]'); if (fs) { S.folderSizes = !S.folderSizes; S.menu = null; e.stopPropagation(); render(); }
}, true);
desk.addEventListener('mousedown', e => { if (e.target.closest('[data-ck]')) e.stopPropagation(); }, true);
desk.addEventListener('input', e => { if (e.target.dataset?.note) node(+e.target.dataset.note).note = e.target.value; }, true);
desk.addEventListener('contextmenu', e => {
  const tab = e.target.closest('.tab[data-tab]'); if (!tab) return;
  e.preventDefault(); e.stopPropagation();
  const r = desk.getBoundingClientRect(); S.menu = {kind: 'tab', tab: +tab.dataset.tab, x: e.clientX - r.left, y: e.clientY - r.top}; render();
}, true);
// remember closed tabs
desk.addEventListener('click', e => { const c = e.target.closest('[data-closetab]'); if (c) S.closed.push(S.tabs[+c.dataset.closetab]); }, true);
document.addEventListener('keydown', e => {
  if (!desk.contains(e.target) && e.target !== document.body) return;
  if (S.view === 'phone' || S.pal || S.ql) return;
  if (e.target.id === 'unpw' && e.key === 'Enter') { doUnlock(S.dlg.id); e.preventDefault(); return; }
  if (e.target.matches('input,select,textarea')) return;
  const ctrl = e.ctrlKey || e.metaKey, k = e.key.toLowerCase();
  let done = true;
  if (ctrl && e.shiftKey && k === 't') act('tabreopen');
  else if (ctrl && k === 'l' || ctrl && e.shiftKey && k === 'g') { if (P().loc.dir) S.pathEdit = true; }
  else if (e.key === 'F5') act('refresh');
  else if (e.key === 'F9') S.tree = !S.tree;
  else if (ctrl && k === 'e' && e.shiftKey) act('encrypt');
  else if (ctrl && ['4', '5'].includes(e.key)) S.mode = e.key === '4' ? 'columns' : 'gallery';
  else if (ctrl && e.key === '3') S.mode = 'list';
  else done = false;
  if (done) { e.preventDefault(); e.stopPropagation(); render(); }
}, true);
// spring-loaded folders: hold a dragged file over a folder to open it
let springT, springId;
desk.addEventListener('dragover', e => {
  const el = e.target.closest('.row[data-drop^="dir:"], .cell[data-drop^="dir:"], .si[data-drop^="dir:"]');
  const id = el ? +el.dataset.drop.slice(4) : null;
  if (id === springId) return; springId = id; clearTimeout(springT);
  if (id && drag && !drag.ids.includes(id)) springT = setTimeout(() => { if (isLocked(node(id))) return; go({dir: id}); render(); springId = null; }, 900);
}, true);
desk.addEventListener('drop', () => { clearTimeout(springT); springId = null; }, true);
desk.addEventListener('dragend', () => { clearTimeout(springT); springId = null; }, true);
// phone: badges on rows
const renderPhone0 = renderPhone;
renderPhone = function () {
  renderPhone0();
  phone.querySelectorAll('.prow[data-pid]').forEach(r => { const n = node(+r.dataset.pid); const b = badges(n); if (b) r.querySelector('.pic')?.insertAdjacentHTML('beforeend', b); });
};
function statusExtra(loc) {
  if (!loc.dir) return '';
  const n = node(loc.dir), b = bkOf(n), e = encRoot(n);
  return `${b ? `<span style="color:${BK[b][2]}">${ic(BK[b][0], 'tiny')} ${b === 'ok' ? 'Backed up' : BK[b][1]}</span>` : ''}${e ? `<span>${ic('lock_open', 'tiny')} Encrypted, unlocked</span>` : ''}${S.unlocked.size ? `<button class="lnk small" data-x="lockall">${ic('lock', 'tiny')} Lock all (${S.unlocked.size})</button>` : ''}`;
}

/* ================= draft 11: Finder-style animations, a cleaner Details pane, any window size ================= */
const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)').matches;

/* ---- Details pane, laid out like Finder's preview pane ---- */
function infoRow(l, v) { return `<div class="ir"><span>${l}</span><span>${v}</span></div>`; }
infoHtml = function () {
  const p = P(); if (p.loc.nearby || p.loc.app) return '';
  const sel = [...p.sel].map(node).filter(Boolean);
  const qa = (act, i, l, attr = 'data-act') => `<button class="qa" ${attr}="${act}">${ic(i)}<span>${l}</span></button>`;
  if (sel.length !== 1) {
    const here = p.loc.dir ? node(p.loc.dir) : null, mb = sel.reduce((a, n) => a + dirSize(n), 0);
    const items = itemsAt(p.loc);
    const head = sel.length
      ? `<div class="pvw stack">${sel.slice(0, 3).map((n, i) => `<span class="st" style="--r:${(i - 1) * 7}deg">${icon(n, 'lg')}</span>`).join('')}</div><h4>${sel.length} items</h4><p class="sub">${sizeTxt(mb)}</p>`
      : `<div class="pvw">${here ? icon(here, 'lg') : `<span class="big" style="--c:var(--fold)">${ic(locIcon(p.loc), 'f')}</span>`}</div><h4>${esc(locName(p.loc))}</h4><p class="sub">${items.length} items${here ? ' · ' + sizeTxt(dirSize(here)) : ''}</p>`;
    const b = here ? bkOf(here) : null;
    return `<aside class="info">${head}
      ${here && !sel.length ? `<h5>Information</h5>${infoRow('Modified', dateTxt(here.mtime))}${infoRow('Where', esc(pathTo(here.id).slice(0, -1).map(id => node(id).name).join(' › ') || '—'))}${b ? infoRow('Backup', `<span style="color:${BK[b][2]}">${ic(BK[b][0], 'tiny')} ${b === 'ok' ? 'Backed up' : BK[b][1]}</span>`) : ''}` : ''}
      ${sel.length ? `<div class="qas">${S.feat.send ? qa('share', 'ios_share', 'Share') : ''}${S.feat.convert ? qa('convert', 'autorenew', 'Convert') : ''}${qa('compress', 'folder_zip', 'Compress')}${qa('encrypt', 'lock', 'Encrypt')}</div>` : ''}</aside>`;
  }
  const n = sel[0], k = n.dir ? null : kindOf(n.name), b = bkOf(n), e = encRoot(n);
  const pv = (k === 'image' || k === 'video') ? `<div class="pvw"><span class="thumb" style="--h:${hue(n.name)}">${k === 'video' ? ic('play_circle', 'f') : ''}</span></div>` : `<div class="pvw">${icon(n, 'lg')}</div>`;
  const kindTxt = n.dir ? 'Folder' : `${KNAME[k]} (${extOf(n.name).toUpperCase()})`;
  const extra = k === 'image' ? infoRow('Dimensions', '4032 × 3024') + infoRow('Camera', 'Pixel 8') + infoRow('Location', 'Lisbon, PT') : k === 'video' ? infoRow('Length', '2:14') + infoRow('Resolution', '1920 × 1080') : k === 'audio' ? infoRow('Length', '4:31') : '';
  const more = S.infoMore ? infoRow('Created', dateTxt(n.mtime - 40 * DAY)) + infoRow('Opened', dateTxt(n.mtime + DAY)) + infoRow('Where', esc(pathTo(n.id).slice(0, -1).map(id => node(id).name).join(' › '))) : '';
  const quick = [S.feat.send ? qa('share', 'ios_share', 'Share') : '', k && FORMATS[k] && S.feat.convert ? qa('convert', 'autorenew', 'Convert') : '', k === 'image' ? qa('quick', 'rotate_left', 'Rotate') : '', k === 'image' || k === 'pdf' ? qa('quick', 'draw', 'Markup') : '', e ? (S.unlocked.has(e.id) ? qa(e.id, 'lock', 'Lock', 'data-x="lock" data-arg') : qa(e.id, 'fingerprint', 'Unlock', 'data-x="unlock" data-arg')) : qa('encrypt', 'lock', 'Encrypt'), qa('more', 'more_horiz', 'More')].filter(Boolean).slice(0, 4).join('');
  return `<aside class="info">${pv}<h4>${esc(n.name)}</h4><p class="sub">${kindTxt} · ${sizeTxt(dirSize(n)) || 'Empty'}</p>
    ${n.tag ? `<div class="tagrow"><span class="tagpill"><i style="background:${TAGS[n.tag]}"></i>${n.tag[0].toUpperCase() + n.tag.slice(1)}</span></div>` : ''}
    <h5>Information <button class="lnk small" data-x="infomore">${S.infoMore ? 'Show less' : 'Show more'}</button></h5>
    ${infoRow('Modified', dateTxt(n.mtime))}${extra}${more}
    ${b || e ? `<h5>Status</h5>` : ''}${b ? infoRow('Backup', `<span style="color:${BK[b][2]}">${ic(BK[b][0], 'tiny')} ${b === 'ok' ? 'Living-room NAS' : BK[b][1]}</span>`) : ''}${e ? infoRow('Encrypted', `${ic(S.unlocked.has(e.id) ? 'lock_open' : 'lock', 'tiny')} ${S.unlocked.has(e.id) ? 'Unlocked' : 'Locked'}`) : ''}
    <div class="qas">${quick}</div>
    ${S.noteOpen || n.note ? `<textarea class="inp ta" data-note="${n.id}" placeholder="Add a comment">${esc(n.note || '')}</textarea>` : `<button class="lnk small" data-x="noteopen" style="align-self:flex-start">${ic('add_comment', 'tiny')} Add a comment</button>`}</aside>`;
};

/* ---- animations ---- */
const seen = new WeakSet(), seenIds = new Set(), lastLoc = [];
function fly(fromRect, toSel, html, opts = {}) {
  if (reduceMotion || !fromRect) return;
  const to = desk.querySelector(toSel) || document.querySelector(toSel); if (!to) return;
  const tr = to.getBoundingClientRect();
  const el = document.createElement('div'); el.className = 'flyer fm' + (S.theme === 'light' ? ' light' : ''); el.innerHTML = html;
  Object.assign(el.style, {left: fromRect.left + fromRect.width / 2 - 24 + 'px', top: fromRect.top + fromRect.height / 2 - 24 + 'px'});
  document.body.appendChild(el);
  const dx = tr.left + tr.width / 2 - (fromRect.left + fromRect.width / 2), dy = tr.top + tr.height / 2 - (fromRect.top + fromRect.height / 2);
  const lift = opts.lift ?? -80;
  el.animate([
    {transform: 'translate(0,0) scale(1)', opacity: 1},
    {transform: `translate(${dx * .5}px,${dy * .5 + lift}px) scale(${opts.mid ?? .9})`, opacity: 1, offset: .5},
    {transform: `translate(${dx}px,${dy}px) scale(.25)`, opacity: .2},
  ], {duration: opts.ms ?? 650, easing: 'cubic-bezier(.4,0,.2,1)', delay: opts.delay ?? 0, fill: 'both'}).onfinish = () => {
    el.remove();
    const t2 = desk.querySelector(toSel) || document.querySelector(toSel);
    t2?.animate([{transform: 'scale(1)'}, {transform: 'scale(1.18)'}, {transform: 'scale(.96)'}, {transform: 'scale(1)'}], {duration: 380, easing: 'ease-out'});
  };
}
const rowRect = id => desk.querySelector(`[data-id="${id}"] .ico, [data-id="${id}"] .big`)?.getBoundingClientRect();
const flyIcon = n => `<span class="fly1">${icon(n, 'lg')}</span>`;

const trashItems0 = trashItems;
trashItems = function (ids) {
  const rects = ids.slice(0, 5).map(id => [id, rowRect(id)]);
  trashItems0(ids);
  requestAnimationFrame(() => rects.forEach(([id, r], i) => fly(r, '.si[data-drop="trash"]', flyIcon(node(id)), {delay: i * 60, lift: -30})));
};
const moveItems1 = moveItems;
moveItems = function (ids, to, copy, label) {
  const rects = ids.slice(0, 5).map(id => [id, rowRect(id)]);
  moveItems1(ids, to, copy, label);
  if (S.dlg?.kind === 'conflict') return;
  if (to === P().loc.dir) return;
  requestAnimationFrame(() => rects.forEach(([id, r], i) => fly(r, `.side [data-drop="dir:${to}"], .list [data-drop="dir:${to}"]`, flyIcon(node(id)), {delay: i * 60, lift: -40})));
};
const sendTo1 = sendTo;
sendTo = function (pid, ids, on = 'desk') {
  if (on === 'desk') {
    const rects = ids.slice(0, 4).map(id => [id, rowRect(id) || desk.querySelector(`.tchip button[data-arg="${id}"]`)?.parentElement.getBoundingClientRect()]);
    requestAnimationFrame(() => rects.forEach(([id, r], i) => fly(r, `.person[data-person="${pid}"] .av, .person[data-sendto="${pid}"] .av`, flyIcon(node(id)), {delay: i * 70, lift: -60})));
  }
  return sendTo1(pid, ids, on);
};
// Receiving like AirDrop: the files fly into Downloads › FluidFiles, then fill in with a progress bar on each icon.
receiveIncoming = function () {
  const i = S.incoming; S.incoming = null;
  const from = (desk.querySelector('.notif') || desk.querySelector('.card.inc') || phone.querySelector('.card.inc'))?.getBoundingClientRect();
  const recv = findIn(downloads, 'FluidFiles');
  const files = i.names.map(nm => { const f = F(nm, i.mb / i.n, 0); f.dl = 0; index(f, null); attach(f.id, recv.id); return f; });
  const x = {id: 'x' + Date.now(), dir: 'in', who: i.from, what: i.n + ' photos', n: i.n, mb: i.mb, pct: 0, state: 'running', via: PEOPLE.find(p => p.id === i.from).via, when: NOW};
  XF.unshift(x);
  render();
  requestAnimationFrame(() => files.forEach((f, k) => fly(from, `.si[data-go='{"dir":${recv.id}}']`, flyIcon(f), {delay: k * 110, ms: 750, lift: -50})));
  const t = setInterval(() => {
    x.pct = Math.min(100, x.pct + (x.via === 'bluetooth' ? 5 : 11)); files.forEach((f, k) => f.dl = Math.min(100, Math.max(0, x.pct * 1.15 - k * 8)));
    if (x.pct >= 100) { clearInterval(t); files.forEach(f => { f.dl = null; f.born = Date.now(); }); x.state = 'done'; x.when = NOW; toast(`Got ${i.n} photos from ${whoName(i.from)}`); if (S.set.notifDone) S.dlg = {kind: 'report', id: x.id}; }
    render();
  }, 240);
};
// progress on a file that is still arriving (Finder shows a bar under the icon)
const icon1 = icon;
icon = function (n, size = 'sm') {
  const h = icon1(n, size);
  if (n.dl == null) return h;
  return h.replace(/<\/span>$/, `<i class="pie" style="--p:${n.dl}"></i></span>`).replace(/^<span class="/, '<span class="dling ');
};
const detailsBody0 = detailsBody;
detailsBody = function (pi, items) {
  return detailsBody0(pi, items).replace(/(<div class="row [^"]*" style="[^"]*" data-id="(\d+)"[\s\S]*?<\/span><span>[^<]*<\/span><span>)([^<]*)(<\/span>)/g, (m, a, id, size, b) => { const n = node(+id); return n?.dl != null ? `${a}<span class="dlbar"><i style="width:${n.dl}%"></i></span>${b}` : m; });
};

/* ---- render: fresh menus, dialogs and new rows animate in once ---- */
const render0 = render;
render = function () {
  render0();
  if (reduceMotion) return;
  const pairs = [['menu', '.menu:not(.sub)'], ['osm', '.menu:not(.sub)'], ['dlg', '.dlg'], ['share', '.share'], ['pal', '.pal'], ['ql', '.ql'], ['incoming', '.notif'], ['toast', '.toast'], ['linking', '.dlg']];
  for (const [k, sel] of pairs) { const o = S[k]; if (o && typeof o === 'object' && !seen.has(o)) { seen.add(o); desk.querySelectorAll(sel).forEach(el => el.classList.add('enter')); } }
  T().panes.forEach((pp, i) => { if (lastLoc[i] !== pp.loc) { if (lastLoc[i]) desk.querySelector(`.pane[data-panebox="${i}"] .list, .pane[data-panebox="${i}"] .apg, .pane[data-panebox="${i}"] .nearby`)?.classList.add('navin'); lastLoc[i] = pp.loc; } });
  desk.querySelectorAll('[data-id]').forEach(r => { const n = node(+r.dataset.id); if (n?.born && Date.now() - n.born < 1500 && !seenIds.has(n.id)) { seenIds.add(n.id); r.classList.add('born'); } });
  if (S.ph.sheet && !seen.has(S.ph.sheet)) { seen.add(S.ph.sheet); phone.querySelector('.psheet')?.classList.add('enter'); }
};
const attach0 = attach;
attach = function (id, to) { attach0(id, to); const n = node(id); if (to !== trash.id) n.born = Date.now(); };
x = (x2 => function (action, arg, el, e) {
  if (action === 'infomore') { S.infoMore = !S.infoMore; return; }
  if (action === 'noteopen') { S.noteOpen = true; return; }
  return x2(action, arg, el, e);
})(x);

/* ---- any window size ---- */
addEventListener('resize', () => { S.menu = null; S.osm = null; S.share = null; render(); });

/* ---------- page controls ---------- */
document.addEventListener('keydown', e => { if (e.key === 'Escape' && !desk.contains(document.activeElement)) { S.menu = null; S.share = null; S.dlg = null; S.osm = null; S.ph.sheet = null; render(); } });
document.addEventListener('click', e => {
  const v = e.target.closest('[data-view]'); if (v) { S.view = v.dataset.view; render(); }
  const th = e.target.closest('[data-theme]'); if (th) { S.theme = th.dataset.theme; render(); }
});
/* ---- draft 13: one app. Files first; sending, transfers, backup and devices live inside it ---- */
S.statusCol = false;
function xfBtn() {
  const live = XF.filter(q => ['running', 'waiting', 'paused'].includes(q.state));
  const recent = XF.some(q => NOW - q.when < DAY) || live.length || S.incoming;
  if (!recent) return '';
  const pct = live.length ? Math.round(live.reduce((a, q) => a + q.pct, 0) / live.length) : 100;
  return `<button class="tb xfb ${live.length ? 'live' : ''}" data-act="xfpop" title="Transfers" style="--p:${pct}">${ic(live.length ? 'downloading' : 'swap_vert')}${live.length ? `<span class="xfn">${live.length}</span>` : ''}</button>`;
}
function xfPop() {
  const m = S.menu, list = XF.slice().sort((a, b) => (['running', 'waiting', 'paused'].includes(b.state) - ['running', 'waiting', 'paused'].includes(a.state)) || b.when - a.when).slice(0, 6);
  const row = q => {
    const live = ['running', 'waiting', 'paused'].includes(q.state);
    const i = q.kind === 'convert' ? 'autorenew' : q.kind === 'backup' ? 'backup' : q.dir === 'in' ? 'south_west' : 'north_east';
    const sub = q.kind === 'convert' ? 'Converted' : q.kind === 'backup' ? 'Backed up to Living-room NAS' : (q.dir === 'in' ? 'From ' : 'To ') + whoName(q.who);
    const st = live ? `${q.pct}% · ${sizeTxt(q.mb * q.pct / 100)} of ${sizeTxt(q.mb)}` : q.state === 'failed' ? (q.why || 'Didn’t finish') : sizeTxt(q.mb);
    return `<div class="xfi ${q.state}"><span class="xi">${ic(i)}</span><span class="t"><b>${esc(q.what)}</b><small>${esc(sub)} · ${esc(st)}</small>${live ? `<span class="bar"><i style="width:${q.pct}%"></i></span>` : ''}</span>${q.state === 'failed' ? `<button class="tb sm" data-x="xretry" data-arg="${q.id}" title="Try again">${ic('refresh')}</button>` : !live && !q.kind && q.dir === 'in' ? `<button class="tb sm" data-x="xfshow" title="Show in folder">${ic('folder_open')}</button>` : ''}</div>`;
  };
  return `<div class="scrim" data-act="closemenu"></div><div class="menu xfp" style="left:${m.x}px;top:${m.y}px"><div class="xfh"><b>Transfers</b><span class="grow"></span><button class="lnk" data-x="xfall">Show all</button></div>${list.map(row).join('')}</div>`;
}
const menuHtml12 = menuHtml;
menuHtml = function () {
  const m = S.menu; if (!m) return '';
  if (m.kind === 'xf') return xfPop();
  let h = menuHtml12();
  if (m.kind === 'more') {
    const p = P(), sel = p.sel.size, t = T();
    const top = `${mi('cut', 'content_cut', 'Cut', 'Ctrl+X', !sel)}${mi('copy', 'content_copy', 'Copy', 'Ctrl+C', !sel)}${mi('paste', 'content_paste', 'Paste', 'Ctrl+V', !S.clip || !p.loc.dir)}${mi('rename', 'edit', 'Rename', 'F2', !sel)}${mi('delete', 'delete', 'Move to Trash', 'Del', !sel)}<hr>${S.feat.convert ? mi('convert', 'autorenew', 'Convert…', '', !sel) : ''}${mi('encrypt', 'lock', 'Encrypt…', 'Ctrl+Shift+E', !sel)}${mi('compress', 'folder_zip', 'Compress…', '', !sel)}<hr>${mi('split', 'vertical_split', t.panes.length > 1 ? 'Close split view' : 'Split view', 'F3')}${S.mode === 'details' ? mi('statuscol', S.statusCol ? 'check' : 'blank', 'Status column') : ''}`;
    h = h.replace('<div class="menu" style="' , '<div class="menu" style="').replace(/(<div class="menu"[^>]*>)/, `$1${top}<hr>`);
  }
  return h;
};
const act12 = act;
act = function (a, e) {
  if (a === 'xfpop') { const bt = e?.target?.closest?.('button'), br = bt?.getBoundingClientRect(), dr = desk.getBoundingClientRect(); S.menu = {kind: 'xf', x: br ? Math.max(8, Math.min(br.right - dr.left - 330, desk.clientWidth - 340)) : 300, y: br ? br.bottom - dr.top + 4 : 90}; return; }
  if (a === 'statuscol') { S.statusCol = !S.statusCol; S.menu = null; return; }
  return act12(a, e);
};
x = (x3 => function (action, arg, el, e) {
  if (action === 'xfall') { S.menu = null; go({app: 'activity'}); return; }
  if (action === 'xfshow') { S.menu = null; const r = findIn(downloads, 'FluidFiles'); if (r) go({dir: r.id}); return; }
  if (action === 'bkdir') { const n = node(+arg); n.bk = bkOf(n) && bkOf(n) !== 'none' ? 'none' : 'ok'; const walk = d => (d.kids || []).forEach(k => { const c = typeof k === 'object' ? k : node(k); c.bk = n.bk; walk(c); }); walk(n); toast(n.bk === 'ok' ? `“${n.name}” is now backed up to Living-room NAS` : `Stopped backing up “${n.name}”`); return; }
  return x3(action, arg, el, e);
})(x);
/* sidebar: just places, like Finder. Nearby sits with your devices */
const sidebar12 = sidebar;
sidebar = function () {
  let h = sidebar12();
  h = h.replace(/<div class="sh">FluidFiles<\/div>[\s\S]*?(?=<div class="sh">Favourites<\/div>)/, '');
  h = h.replace(/<div class="sh">Smart folders<\/div>[\s\S]*?(?=<div class="sh">Tags<\/div>)/, '');
  if (S.feat.send) h = h.replace('<div class="sh">Devices</div>', '<div class="sh">Devices</div>' + sideItem({nearby: true}, 'Nearby', ic('cell_tower'), '', 'nearby'));
  return h;
};
/* backup is a switch on each folder */
const infoHtml12 = infoHtml;
infoHtml = function () {
  let h = infoHtml12(); const p = P(); if (!h || p.sel.size !== 1 || !S.feat.backup) return h;
  const n = node([...p.sel][0]); if (!n?.dir || pathTo(n.id)[0] !== home.id) return h;
  const on = bkOf(n) && bkOf(n) !== 'none';
  const row = `<div class="bkrow"><span>${ic('backup', 'si2')}<span><b>Back up this folder</b><small>${on ? 'To Living-room NAS · every hour' : 'Keeps copies on your NAS or another device'}</small></span></span><button class="sw" role="switch" aria-checked="${on}" data-x="bkdir" data-arg="${n.id}"><i></i></button></div>`;
  return h.replace(/(<div class="qas")/, row + '$1');
};
/* the app's own pages move into Settings */
const settingsHtml12 = settingsHtml;
const EXTRA_SECS = {backup: ['backup', 'Backup', () => backupHtml()], devices: ['devices', 'Your devices', () => devicesHtml()], auto: ['bolt', 'Automations', () => autoHtml()]};
settingsHtml = function () {
  const sec = S.setSec || 'features';
  let h = EXTRA_SECS[sec] ? settingsHtml12.call(null, S.setSec = 'features') : settingsHtml12();
  const extra = Object.entries(EXTRA_SECS).filter(([k]) => k !== 'backup' || S.feat.backup).filter(([k]) => k !== 'auto' || S.feat.auto).map(([k, [i, l]]) => `<button aria-current="${k === sec}" data-x="setsec" data-arg="${k}">${ic(i)}${l}</button>`).join('');
  h = h.replace(/(<nav class="setnav">)(<button[^]*?<\/button>)/, `$1$2${extra}<span class="setsep"></span>`);
  if (EXTRA_SECS[sec]) { S.setSec = sec; h = h.replace(/aria-current="true" data-x="setsec" data-arg="features"/, 'aria-current="false" data-x="setsec" data-arg="features"').replace(/<div class="apw"><div class="aph"><h2>[^]*$/, `<div class="setpg">${EXTRA_SECS[sec][2]()}</div></div>`); }
  return h;
};

/* ---- draft 14: one app. The layout follows the window's own width and height, never the device ---- */
S.view = 'desk'; S.size = 'fit'; S.infoSmall = false; S.sideOpen = false;
const BP = {compact: 600, medium: 840, large: 1600, short: 480, tiny: 360};   // the one place breakpoints live
function shape() {
  const w = desk.offsetWidth, h = desk.offsetHeight;
  return {w: w < BP.compact ? 'compact' : w < BP.medium ? 'medium' : w < BP.large ? 'expanded' : 'large', h: h < BP.tiny ? 'tiny' : h < BP.short ? 'short' : 'normal'};
}
const SIZES = {fit: null, phone: [390, 800], land: [800, 370], fold: [700, 780], laptop: [1366, 800], ultra: [2560, 1080], short: [1280, 340]};
function applySize() {
  const wrap = $('#deskWrap'), s = SIZES[S.size];
  document.querySelectorAll('[data-size]').forEach(b => b.setAttribute('aria-pressed', b.dataset.size === S.size));
  if (!s) { Object.assign(desk.style, {width: '', height: '', transform: '', minHeight: '', maxHeight: '', maxWidth: ''}); Object.assign(wrap.style, {width: '', height: '', flex: ''}); return; }
  const [w, h] = s, availW = wrap.parentElement.clientWidth - 24, availH = innerHeight - 146, k = Math.min(1, availW / w, availH / h);
  Object.assign(desk.style, {width: w + 'px', height: h + 'px', minHeight: '0', maxHeight: 'none', maxWidth: 'none', transform: k < 1 ? `scale(${k})` : '', transformOrigin: 'top left'});
  Object.assign(wrap.style, {width: w * k + 'px', height: h * k + 'px', flex: 'none'});
}
const small = sh => sh.w === 'compact' || sh.w === 'medium' || sh.h === 'tiny';
const render13 = render;
render = function () {
  const sh = shape(); desk.dataset.w = sh.w; desk.dataset.h = sh.h;
  const info = S.info, sc = S.statusCol;
  S.info = small(sh) ? S.infoSmall : info;
  if (sh.w === 'large') S.statusCol = true;
  try { render13(); } finally { S.info = info; S.statusCol = sc; }
  if (small(sh) && S.infoSmall) { const el = desk.querySelector('.info'); if (el) { el.classList.add('pop'); el.insertAdjacentHTML('beforebegin', '<div class="popscrim" data-act="info"></div>'); el.insertAdjacentHTML('afterbegin', `<div class="grab"></div><button class="tb popx" data-act="info" title="Close">${ic('close')}</button>`); } }
  desk.querySelector('.cmdbar [data-act=info]')?.setAttribute('aria-pressed', small(sh) ? S.infoSmall : S.info);
  if (sh.w === 'compact') {
    const loc = P().loc, cur = l => sameLoc(loc, l);
    const b = (attr, i, l, on) => `<button ${attr} aria-current="${on}">${ic(i, on ? 'f' : '')}<span>${l}</span></button>`;
    desk.querySelector('.status')?.insertAdjacentHTML('beforebegin', `<nav class="bnav" aria-label="Main">${b('data-act="places"', 'folder', 'Files', !!loc.dir && !S.sideOpen)}${b(`data-go='{"recent":true}'`, 'schedule', 'Recent', cur({recent: true}))}${S.feat.send ? b(`data-go='{"nearby":true}'`, 'cell_tower', 'Nearby', !!loc.nearby) : ''}${b(`data-go='{"app":"settings"}'`, 'settings', 'Settings', loc.app === 'settings')}</nav>`);
    if (S.sideOpen) { const sd = desk.querySelector('.side'); sd?.classList.add('open'); sd?.insertAdjacentHTML('beforebegin', '<div class="popscrim" data-act="places"></div>'); }
  }
};
const act13 = act;
act = function (a, e) {
  if (a === 'info' && small(shape())) { S.infoSmall = !S.infoSmall; return; }
  if (a === 'places') { if (P().loc.dir || S.sideOpen) S.sideOpen = !S.sideOpen; else go({dir: home.id}); return; }
  return act13(a, e);
};
go = (g => function (loc, pi) { S.sideOpen = false; return g(loc, pi); })(go);
let lastShape = '';
new ResizeObserver(() => { const s = shape(), k = s.w + s.h; if (k !== lastShape) { lastShape = k; S.menu = null; render(); } }).observe(desk);
addEventListener('resize', applySize);
document.addEventListener('click', e => { const z = e.target.closest('[data-size]'); if (z) { S.size = z.dataset.size; applySize(); render(); } });
applySize();

/* ---- draft 14: full Properties, and right-click that matches each system ---- */
S.set.os = S.set.os || 'win11'; S.set.ctx = S.set.ctx || 'app'; S.set.winStyle = S.set.winStyle || 'auto';
const OSN = {win11: 'Windows 11', win10: 'Windows 10', mac: 'macOS', kde: 'Linux (KDE)', gnome: 'Linux (GNOME)', android: 'Android'};
const sysProps = () => ({win11: 'Windows Properties', win10: 'Windows Properties', mac: 'Get Info in Finder', kde: 'Dolphin Properties', gnome: 'Files Properties', android: 'Android file details'})[S.set.os];
const sysMenuName = () => ({win11: winNew() ? 'Show more options' : 'Windows menu', win10: 'Windows menu', mac: 'Finder menu', kde: 'Dolphin menu', gnome: 'Files menu', android: 'Android share menu'})[S.set.os];
const winNew = () => S.set.os === 'win11' && S.set.winStyle !== 'classic';
osMenuHtml = function (m) {
  const os = S.set.os, sel = [...P().sel].map(node).filter(Boolean), one = sel[0], k = one && !one.dir ? kindOf(one.name) : null;
  const r = (l, i = '', sub = false) => `<button class="mi" data-act="closemenu">${i ? ic(i) : ic('blank')}<span class="l">${l}</span>${sub ? ic('chevron_right', 'faint') : ''}</button>`;
  const ft = S.feat.osmenu ? `<hr>${r('Send with FluidFiles', 'ios_share', true)}${S.feat.convert ? r('Convert with FluidFiles', 'autorenew', true) : ''}` : '';
  let body, title = 'System menu · ' + (os === 'win11' ? (winNew() ? 'Windows 11' : 'Windows 11, classic') : OSN[os]), cls = 'osm ' + os;
  if (winNew()) { cls += ' w11'; body = `<div class="w11top">${[['content_cut', 'Cut'], ['content_copy', 'Copy'], ['edit', 'Rename'], ['ios_share', 'Share'], ['delete', 'Delete']].map(([i, t]) => `<button class="tb" data-act="closemenu" title="${t}">${ic(i)}</button>`).join('')}</div>${r('Open', 'open_in_new')}${r('Open with', 'apps', true)}${k === 'image' ? r('Set as desktop background', 'wallpaper') + r('Rotate right', 'rotate_right') : ''}${r('Compress to…', 'folder_zip', true)}${r('Copy as path', 'content_paste_go')}${r('Properties', 'info')}${ft}<hr>${r('Show more options', 'more_horiz')}`; }
  else if (os === 'win11' || os === 'win10') body = ['Open', 'Open with ›', k === 'image' ? 'Edit with Photos' : '', 'Share', 'Give access to ›', '7-Zip ›', 'Scan with Microsoft Defender', 'Restore previous versions', 'Send to ›', 'Cut', 'Copy', 'Create shortcut', 'Delete', 'Rename', 'Properties'].filter(Boolean).map(l => r(l.replace(' ›', ''), '', l.endsWith('›'))).join('') + ft;
  else if (os === 'mac') body = `${r('Open')}${r('Open With', '', true)}<hr>${r('Move to Trash')}<hr>${r('Get Info')}${r('Rename')}${r('Compress “' + esc(one?.name || 'item') + '”')}${r('Duplicate')}${r('Make Alias')}${r('Quick Look')}<hr>${r('Copy')}${r('Share…')}<hr><div class="tagrow">${Object.values(TAGS).map(c => `<span class="tagdot" style="background:${c}"></span>`).join('')}</div>${r('Tags…')}<hr>${r('Quick Actions', '', true)}${r('Services', '', true)}${ft}`;
  else if (os === 'kde') body = `${r('Open with', 'apps', true)}<hr>${r('Cut', 'content_cut')}${r('Copy', 'content_copy')}${r('Copy Location', 'link')}${r('Rename…', 'edit')}${r('Move to Trash', 'delete')}<hr>${r('Compress', 'folder_zip', true)}${r('Activities', 'dashboard', true)}${r('Actions', 'bolt', true)}${ft}<hr>${r('Properties', 'info')}`;
  else if (os === 'gnome') body = `${r('Open')}${r('Open With…')}<hr>${r('Cut')}${r('Copy')}${r('Move to…')}${r('Copy to…')}${r('Rename…')}${r('Compress…')}${r('Move to Trash')}${ft}<hr>${r('Properties')}`;
  else body = `${r('Share', 'share')}${r('Open with', 'apps', true)}${r('Details', 'info')}${ft}`;
  return `<div class="scrim" data-act="closemenu"></div><div class="menu ${cls}" style="left:${m.x}px;top:${m.y}px"><div class="osh">${esc(title)}</div>${body}</div>`;
};
// the app menu names the system menu for this system
const menuHtml14 = menuHtml;
menuHtml = function () { let h = menuHtml14(); if (h && S.feat.osmenu) h = h.replace('<span class="l">Show more options</span>', `<span class="l">${sysMenuName()}</span>`); if (h && S.menu?.kind === 'item') h = h.replace(/(<button class="mi [^"]*" data-act="props"[^>]*>[^]*?<\/button>)/, `$1${mi('sysprops', 'open_in_new', sysProps())}`); return h; };
// right-click can open the system's own menu straight away
const render14 = render;
render = function () {
  if (S.set.ctx === 'system' && S.menu && ['item', 'empty'].includes(S.menu.kind)) { S.osm = {x: Math.min(S.menu.x, desk.clientWidth - 270), y: Math.max(4, Math.min(S.menu.y, desk.clientHeight - 420))}; S.menu = null; }
  render14();
};
// Properties: tabs, more you can change, and the system's own window for anything else
const PERM = [['Alex (you)', 'person', 'rw-'], ['Everyone on this computer', 'group', 'r--'], ['Guests', 'public', '---']];
function propsDlg() {
  const d = S.dlg, sel = [...P().sel].map(node).filter(Boolean), n = sel[0] || (P().loc.dir && node(P().loc.dir));
  if (!n) return '';
  const k = n.dir ? null : kindOf(n.name), tab = d.tab || 'general', many = sel.length > 1;
  const tabs = [['general', 'General'], ['perm', 'Permissions'], [k === 'image' || k === 'pdf' || k === 'audio' || k === 'video' || k === 'doc' ? 'meta' : '', 'Details'], ['sums', 'Checksums'], ['vers', 'Versions']].filter(t => t[0]);
  const row = (l, v) => `<span>${l}</span><span>${v}</span>`;
  const cb = (key, l, on) => `<label class="pchk"><input type="checkbox" data-x="propflag" data-arg="${key}" ${on ? 'checked' : ''}> ${l}</label>`;
  let body = '';
  if (tab === 'general') body = `<div class="pgen"><div class="pvic">${icon(n, 'lg')}</div><input class="inp" value="${esc(many ? sel.length + ' items' : n.name)}" ${many ? 'disabled' : ''} aria-label="Name"></div>
    <div class="kv2">${row('Kind', n.dir ? 'Folder' : KNAME[k])}${!n.dir ? row('Opens with', `${{image: 'Photos', pdf: 'Edge', doc: 'Word', sheet: 'Excel', video: 'Films & TV', audio: 'Media Player', ebook: 'Books'}[k] || 'Notepad'} <button class="lnk" data-x="toastx" data-arg="Pick the app that opens these files">Change…</button>`) : ''}${row('Where', esc(pathTo(n.id).slice(0, -1).map(id => node(id).name).join(' › ')))}${row('Size', sizeTxt(dirSize(n)) + ' <span class="mut">(' + sizeTxt(dirSize(n) * 1.004) + ' on disk)</span>')}${n.dir ? row('Contains', (n.kids?.length || 0) + ' items') : ''}${row('Created', dateTxt(n.mtime - 40 * DAY))}${row('Modified', dateTxt(n.mtime))}${row('Opened', 'Today')}</div>
    <div class="pflags">${cb('ro', 'Read-only', n.ro)}${cb('hid', 'Hidden', n.hid)}${n.dir ? cb('idx', 'Include in search', true) : cb('lock', 'Locked (can’t be changed or deleted)', n.lck)}${cb('enc', 'Encrypted', !!encRoot(n))}${cb('bk', 'Backed up', bkOf(n) && bkOf(n) !== 'none')}${n.dir ? cb('sync', 'Keep on my other devices', false) : ''}</div>
    <div class="kv2">${row('Colour tag', `<span class="tagrow">${Object.entries(TAGS).map(([t, c]) => `<button class="tagdot ${n.tag === t ? 'on' : ''}" style="background:${c}" data-x="toastx" data-arg="Tagged ${t}" title="${t}"></button>`).join('')}</span>`)}${row('Comments', `<textarea class="inp ta" data-note="${n.id}" placeholder="Add a comment">${esc(n.note || '')}</textarea>`)}</div>`;
  if (tab === 'perm') body = `<div class="kv2">${row('Owner', 'Alex <button class="lnk" data-x="toastx" data-arg="Pick an owner">Change…</button>')}${row('Group', 'users')}</div><div class="ptbl"><span></span><b>Read</b><b>Change</b><b>Run</b>${PERM.map(([w, i, p]) => `<span>${ic(i, 'si2')}${w}</span>${[0, 1, 2].map(j => `<input type="checkbox" ${p[j] !== '-' ? 'checked' : ''} data-x="toastx" data-arg="Saved">`).join('')}`).join('')}</div>
    <div class="kv2">${row(S.set.os.startsWith('win') ? 'Security' : 'Mode', S.set.os.startsWith('win') ? 'Inherited from Documents' : '<code>-rw-r----- (640)</code>')}${n.dir ? row('Apply to', '<select class="dd"><option>This folder only</option><option>This folder and everything in it</option></select>') : ''}</div><p class="mut">Advanced rules, auditing and special permissions are in ${esc(sysProps())}.</p>`;
  if (tab === 'meta') body = `<p class="mut">Edit or remove what this file says about itself.</p><div class="kv2 edit">${(k === 'image' ? [['Title', ''], ['Taken', 'Dec 13, 2026 · 4:12 PM'], ['Camera', 'Pixel 8'], ['Location', 'Lisbon, PT'], ['Dimensions', '4032 × 3024'], ['Author', 'Alex']] : k === 'audio' ? [['Title', n.name.replace(/\.[^.]+$/, '')], ['Artist', ''], ['Album', ''], ['Year', '2026']] : [['Title', n.name.replace(/\.[^.]+$/, '')], ['Author', 'Alex'], ['Company', ''], ['Pages', '12']]).map(([l, v]) => row(l, `<input class="inp" value="${esc(v)}" placeholder="None">`)).join('')}</div><div class="row2" style="justify-content:flex-start"><button class="btn" data-x="toastx" data-arg="Location removed">${ic('location_off')} Remove location</button><button class="btn" data-x="toastx" data-arg="All personal info removed">${ic('cleaning_services')} Remove all personal info</button></div>`;
  if (tab === 'sums') body = `<div class="kv2 mono">${row('MD5', '3b5d…e91a')}${row('SHA-1', 'a94a8fe5…c3e4')}${row('SHA-256', '9f86d081884c7d65…b0f00a08')}</div><label class="rl"><span>Compare with</span><input class="inp" placeholder="Paste a checksum to check this file"></label><div class="row2" style="justify-content:flex-start"><button class="btn" data-x="toastx" data-arg="Copied all checksums">${ic('content_copy')} Copy all</button></div>`;
  if (tab === 'vers') body = `<div class="card">${['Today, 2:00 AM · Living-room NAS', 'Yesterday · Living-room NAS', 'Dec 12 · Living-room NAS', 'Dec 1 · Alex’s Pixel 8'].map(v => `<div class="xrow"><span class="xav">${ic('history')}</span><span class="t"><b>${v.split(' · ')[0]}</b><small>${v.split(' · ')[1]}</small></span><button class="btn" data-x="toastx" data-arg="Opened a copy">Open</button><button class="btn" data-x="toastx" data-arg="Restored">Restore</button></div>`).join('')}</div>`;
  return `<div class="scrim dim" data-act="closedlg"><div class="dlg props" data-stop><h3>${esc(many ? sel.length + ' items' : n.name)} <span class="mut">Properties</span></h3><div class="ptabs">${tabs.map(([t, l]) => `<button aria-pressed="${t === tab}" data-x="proptab" data-arg="${t}">${l}</button>`).join('')}</div><div class="pbody">${body}</div><div class="row2"><button class="btn" data-x="sysprops">${ic('open_in_new')} ${esc(sysProps())}</button><span class="grow"></span><button class="btn" data-act="closedlg">Cancel</button><button class="btn primary" data-x="propok">OK</button></div></div></div>`;
}
const dlgHtml14 = dlgHtml;
dlgHtml = function () { return S.dlg?.kind === 'props' ? propsDlg() : dlgHtml14(); };
x = (x4 => function (action, arg, el, e) {
  if (action === 'proptab') { S.dlg.tab = arg; return; }
  if (action === 'propok') { S.dlg = null; toast('Saved'); return; }
  if (action === 'sysprops') { S.dlg = null; S.menu = null; toast(`Opening ${sysProps()}…`); return; }
  if (action === 'propflag') { const n = [...P().sel].map(node)[0] || node(P().loc.dir); if (n) { if (arg === 'ro') n.ro = !n.ro; if (arg === 'hid') n.hid = !n.hid; if (arg === 'lock') n.lck = !n.lck; } return; }
  return x4(action, arg, el, e);
})(x);
const act14 = act;
act = function (a, e) { if (a === 'sysprops') { S.menu = null; toast(`Opening ${sysProps()}…`); return; } return act14(a, e); };
// Settings › System integration: which system, and what right-click opens
const settingsHtml14 = settingsHtml;
settingsHtml = function () {
  let h = settingsHtml14(); if ((S.setSec || 'features') !== 'integr') return h;
  const rows = `${setRow('This computer', 'Detected automatically. Changes the system menus and windows FluidFiles opens', selSet('os', Object.entries(OSN)))}${setRow('Right-click opens', 'You can always reach the other one from the bottom of the menu', selSet('ctx', [['app', 'FluidFiles menu'], ['system', `The ${OSN[S.set.os]} menu`]]))}${S.set.os === 'win11' ? setRow('Windows menu style', 'Match Windows, or always show the full classic menu', selSet('winStyle', [['auto', 'Match Windows (new menu)'], ['new', 'New Windows 11 menu'], ['classic', 'Classic menu with everything']])) : ''}${setRow('Properties button opens', '', selSet('propsWhich', [['app', 'FluidFiles Properties'], ['sys', sysProps()]]))}`;
  return h.replace('<div class="card set">', `<div class="card set">${rows}`);
};

/* ---- draft 14: archives open like folders, Open with per file and per type, Organize ---- */
const ARCH = [['ZIP, ZIPX', 'Open, extract, create'], ['7z', 'Open, extract, create'], ['RAR, RAR5', 'Open, extract'], ['TAR, TAR.GZ, TGZ, TAR.BZ2, TAR.XZ, TAR.ZST', 'Open, extract, create'], ['GZ, BZ2, XZ, ZST, LZ4, LZMA, LZ, Z', 'Open, extract, create'], ['ISO, IMG, DMG, VHD, VHDX, WIM, SquashFS', 'Open, extract'], ['CAB, ARJ, LZH, LHA, ACE, SIT, SITX', 'Open, extract'], ['DEB, RPM, PKG, XAR, CPIO', 'Open, extract'], ['JAR, WAR, APK, EPUB, DOCX (as archives)', 'Open, extract'], ['Split archives (.001, .z01, .part1.rar)', 'Open, extract']];
const APPS2 = {image: ['Photos', 'GIMP', 'Paint'], video: ['Films & TV', 'VLC', 'mpv'], audio: ['Media Player', 'VLC', 'Audacity'], pdf: ['Edge', 'Acrobat Reader', 'Okular'], doc: ['Word', 'LibreOffice Writer', 'Notepad'], sheet: ['Excel', 'LibreOffice Calc'], slides: ['PowerPoint', 'LibreOffice Impress'], archive: ['FluidFiles', '7-Zip', 'WinRAR'], code: ['VS Code', 'Notepad'], data: ['VS Code', 'Notepad'], ebook: ['Books', 'Calibre'], app: ['Run it'], other: ['Notepad']};
S.openFile = {}; S.openType = {};
const appsFor = n => APPS2[kindOf(n.name)] || APPS2.other;
const openWithOf = n => S.openFile[n.id] || S.openType[extOf(n.name)] || null;
function arcFolder(n) {
  if (n.arc) return n.arc;
  const b = n.name.replace(/\.(tar\.)?[^.]+$/, '');
  const inner = /font/i.test(n.name) ? [F('Inter-Regular.ttf', 0.4, 30), F('Inter-Bold.ttf', 0.4, 30), F('OFL.txt', 0.01, 30), D('web', [F('inter.woff2', 0.1, 30)], 30)] : /photo|trip/i.test(n.name) ? [F('IMG_0101.jpg', 4.1, 40), F('IMG_0102.jpg', 3.8, 40), F('IMG_0103.jpg', 4.4, 40), D('Edited', [F('IMG_0101-edit.jpg', 3.2, 38)], 38)] : /iso|img/i.test(n.name) ? [D('boot', [], 60), D('casper', [], 60), F('md5sum.txt', 0.01, 60), F('README.diskdefines', 0.01, 60)] : [F(b + '.txt', 0.02, 10), D(b, [F('readme.md', 0.01, 10)], 10)];
  n.arc = D(n.name, inner, Math.round((NOW - n.mtime) / DAY), {arcOf: n.id}); index(n.arc, null); parentOf.set(n.arc.id, parentOf.get(n.id));
  return n.arc;
}
const openItem14 = openItem;
openItem = function (n, pi) {
  if (n.dir) return openItem14(n, pi);
  if (kindOf(n.name) === 'archive' && !openWithOf(n)) { go({dir: arcFolder(n).id}, pi); return; }
  const app = openWithOf(n); toast(`Opening ${n.name} in ${app || appsFor(n)[0] + ' (system default)'}`);
};
const listHtml14 = listHtml;
listHtml = function (pi) {
  const h = listHtml14(pi), d = node(P(pi).loc.dir);
  if (!d?.arcOf) return h;
  return `<div class="arcbar">${ic('folder_zip')}<span>Inside <b>${esc(d.name)}</b> · open it like a folder, drag files out to extract them</span><span class="grow"></span><button class="btn" data-x="arcx" data-arg="${d.arcOf}">${ic('unarchive')} Extract all</button></div>` + h;
};
// Open with: system default first, then remember per file or per file type
const menuHtml14b = menuHtml;
menuHtml = function () {
  let h = menuHtml14b(); const m = S.menu; if (!h || m?.kind !== 'item') return h;
  const sel = [...P().sel].map(node).filter(Boolean), one = sel.length === 1 ? sel[0] : null; if (!one || one.dir) return h;
  const apps = appsFor(one), cur = openWithOf(one), ext = extOf(one.name);
  const inner = apps.map((a, i) => `<button class="mi" data-x="owpick" data-arg="${esc(a)}">${ic(cur ? (cur === a ? 'check' : 'blank') : i === 0 ? 'check' : 'blank')}<span class="l">${esc(a)}${i === 0 ? ' <span class="mut">(system default)</span>' : ''}</span></button>`).join('') + `<hr><button class="mi" data-x="owdlg">${ic('tune')}<span class="l">Choose app and remember…</span></button>${cur ? `<button class="mi" data-x="owreset">${ic('restart_alt')}<span class="l">Back to system default</span></button>` : ''}`;
  return h.replace(/<div class="mi" tabindex="-1">(<span class="i[^"]*">apps<\/span>)<span class="l">Open with<\/span>([^]*?)<div class="menu sub([^"]*)">[^]*?<\/div><\/div>/, `<div class="mi" tabindex="-1">$1<span class="l">Open with</span>$2<div class="menu sub$3">${inner}</div></div>`);
};
function owDlg() {
  const d = S.dlg, n = node(d.id), apps = appsFor(n), ext = extOf(n.name);
  return `<div class="scrim dim" data-act="closedlg"><div class="dlg" data-stop><h3>Open “${esc(n.name)}” with</h3><div class="card">${[...apps, 'Choose from this computer…'].map((a, i) => `<button class="xrow" data-x="owsel" data-arg="${esc(a)}" aria-pressed="${d.app === a}"><span class="xav">${ic(i === apps.length ? 'folder_open' : 'apps')}</span><span class="t"><b>${esc(a)}</b>${i === 0 ? '<small>What ' + esc(OSN[S.set.os]) + ' uses now</small>' : ''}</span>${d.app === a ? ic('check_circle', 'f') : ''}</button>`).join('')}</div>
    <p>Remember this for</p><div class="opts">${[['once', 'Just this time'], ['file', 'This file'], ['type', `All .${ext} files`], ['kind', `All ${KNAME[kindOf(n.name)].toLowerCase()} files`]].map(([k, l]) => `<button class="chip" data-x="owscope" data-arg="${k}" aria-pressed="${d.scope === k}">${l}</button>`).join('')}</div>
    <div class="row2"><button class="btn" data-act="closedlg">Cancel</button><button class="btn primary" data-x="owok">Open</button></div></div></div>`;
}
// Organize: sort the current folder into subfolders in one go, with a preview and Undo
const ORG = [['kind', 'category', 'Type', 'Pictures, Documents, Music…'], ['ext', 'description', 'Extension', '.jpg, .pdf, .zip…'], ['month', 'calendar_month', 'Month', '2026-12, 2026-11…'], ['year', 'event', 'Year', '2026, 2025…'], ['size', 'straighten', 'Size', 'Small, Medium, Large, Huge'], ['letter', 'sort_by_alpha', 'First letter', 'A–F, G–M…'], ['tag', 'sell', 'Colour tag', 'Red, Green, Untagged'], ['from', 'devices', 'Where it came from', 'Downloads, Alex’s Pixel 8, Maya…']];
function orgKey(n, by) {
  const dt = new Date(n.mtime), k = kindOf(n.name);
  if (by === 'kind') return {image: 'Pictures', video: 'Videos', audio: 'Music', pdf: 'Documents', doc: 'Documents', sheet: 'Documents', slides: 'Documents', ebook: 'Books', archive: 'Archives', app: 'Apps', code: 'Code', data: 'Code'}[k] || 'Other';
  if (by === 'ext') return (extOf(n.name) || 'no extension').toUpperCase();
  if (by === 'month') return dt.getFullYear() + '-' + String(dt.getMonth() + 1).padStart(2, '0');
  if (by === 'year') return String(dt.getFullYear());
  if (by === 'size') return n.mb < 1 ? 'Small (under 1 MB)' : n.mb < 100 ? 'Medium' : n.mb < 1000 ? 'Large' : 'Huge (over 1 GB)';
  if (by === 'letter') { const c = n.name[0].toUpperCase(); return c < 'G' ? 'A–F' : c < 'N' ? 'G–M' : c < 'T' ? 'N–S' : 'T–Z'; }
  if (by === 'tag') return n.tag ? n.tag[0].toUpperCase() + n.tag.slice(1) : 'Untagged';
  return /^(IMG|PXL)_/.test(n.name) ? 'Alex’s Pixel 8' : k === 'image' ? 'Maya Chen' : 'This computer';
}
function orgDlg() {
  const d = S.dlg, dir = P().loc.dir, files = kids(dir).filter(n => !n.dir && (!d.onlySel || P().sel.has(n.id)));
  const groups = new Map(); files.forEach(n => { const k = orgKey(n, d.by); groups.set(k, (groups.get(k) || 0) + 1); });
  return `<div class="scrim dim" data-act="closedlg"><div class="dlg org" data-stop><h3>${ic('auto_awesome_mosaic')} Organize ${esc(node(dir).name)}</h3><p>Sort ${files.length} file${files.length === 1 ? '' : 's'} into folders by</p><div class="orgg">${ORG.map(([k, i, l, s]) => `<button class="ocard" data-x="orgby" data-arg="${k}" aria-pressed="${d.by === k}">${ic(i)}<b>${l}</b><small>${s}</small></button>`).join('')}</div>
    <p>Preview</p><div class="orgp">${[...groups].sort((a, b) => b[1] - a[1]).map(([k, c]) => `<span class="chip">${ic('folder', 'f')} ${esc(k)} <small>${c}</small></span>`).join('') || '<span class="mut">Nothing to sort here</span>'}</div>
    <div class="pflags" style="border:0;padding:0"><label class="pchk"><input type="checkbox" data-x="orgsel" ${d.onlySel ? 'checked' : ''} ${P().sel.size ? '' : 'disabled'}> Only the selected files</label><label class="pchk"><input type="checkbox" checked> Leave folders where they are</label><label class="pchk"><input type="checkbox" data-x="orgauto" ${d.auto ? 'checked' : ''}> Keep doing this for new files</label></div>
    <div class="row2"><button class="btn" data-act="closedlg">Cancel</button><button class="btn primary" data-x="orggo" ${files.length ? '' : 'disabled'}>Organize</button></div></div></div>`;
}
const dlgHtml14b = dlgHtml;
dlgHtml = function () { const k = S.dlg?.kind; return k === 'ow' ? owDlg() : k === 'org' ? orgDlg() : dlgHtml14b(); };
x = (x5 => function (action, arg, el, e) {
  const one = [...P().sel].map(node)[0];
  switch (action) {
    case 'arcx': { const a = node(+arg), f = D(a.name.replace(/\.(tar\.)?[^.]+$/, ''), arcFolder(a).kids.map(clone), 0); index(f, null); attach(f.id, parentOf.get(a.id)); go({dir: f.id}); toast(`Extracted to “${f.name}”`); return; }
    case 'owpick': S.menu = null; if (one) { S.openFile[one.id] = arg === appsFor(one)[0] ? undefined : arg; toast(`Opening ${one.name} in ${arg}`); } return;
    case 'owdlg': S.menu = null; if (one) S.dlg = {kind: 'ow', id: one.id, app: openWithOf(one) || appsFor(one)[0], scope: 'file'}; return;
    case 'owreset': S.menu = null; if (one) { delete S.openFile[one.id]; delete S.openType[extOf(one.name)]; toast(`${one.name} opens with the system default again`); } return;
    case 'owsel': S.dlg.app = arg; return;
    case 'owscope': S.dlg.scope = arg; return;
    case 'owok': { const d = S.dlg, n = node(d.id); if (d.scope === 'file') S.openFile[n.id] = d.app; if (d.scope === 'type') S.openType[extOf(n.name)] = d.app; if (d.scope === 'kind') Object.keys(KIND).length && kids(parentOf.get(n.id)).filter(q => !q.dir && kindOf(q.name) === kindOf(n.name)).forEach(q => S.openType[extOf(q.name)] = d.app); S.dlg = null; toast(`Opening ${n.name} in ${d.app}` + (d.scope === 'once' ? '' : ' · remembered')); return; }
    case 'orgby': S.dlg.by = arg; return;
    case 'orgsel': S.dlg.onlySel = !S.dlg.onlySel; return;
    case 'orgauto': S.dlg.auto = !S.dlg.auto; return;
    case 'orggo': {
      const d = S.dlg, dir = P().loc.dir, files = kids(dir).filter(n => !n.dir && (!d.onlySel || P().sel.has(n.id))), groups = new Map();
      files.forEach(n => { const k = orgKey(n, d.by); if (!groups.has(k)) groups.set(k, []); groups.get(k).push(n.id); });
      S.dlg = null;
      groups.forEach((ids, k) => { let f = kids(dir).find(q => q.dir && q.name === k); if (!f) { f = D(k, [], 0); index(f, null); attach(f.id, dir); } moveItems(ids, f.id, false, 'Organize'); });
      toast(`Sorted ${files.length} files into ${groups.size} folders` + (d.auto ? ' · new files will be sorted too' : '')); return;
    }
  }
  return x5(action, arg, el, e);
})(x);
const act14b = act;
act = function (a, e) { if (a === 'organize') { S.menu = null; if (P().loc.dir) S.dlg = {kind: 'org', by: 'kind', onlySel: P().sel.size > 1}; return; } return act14b(a, e); };
const menuHtml14c = menuHtml;
menuHtml = function () {
  let h = menuHtml14c(); const m = S.menu; if (!h) return h;
  if (m.kind === 'more' || m.kind === 'empty') h = h.replace(/(<div class="menu"[^>]*>)/, `$1${mi('organize', 'auto_awesome_mosaic', 'Organize…', '', !P().loc.dir)}`);
  return h;
};
// Settings › File types: what opens what, and every archive format
const settingsHtml14b = settingsHtml;
settingsHtml = function () {
  let h = settingsHtml14b(); const sec = S.setSec || 'features';
  h = h.replace(/(<button aria-current="[^"]*" data-x="setsec" data-arg="integr">[^]*?<\/button>)/, `$1<button aria-current="${sec === 'types'}" data-x="setsec" data-arg="types">${ic('extension')}File types</button>`);
  if (sec !== 'types') return h;
  const types = [['jpg', 'image'], ['png', 'image'], ['heic', 'image'], ['mp4', 'video'], ['mkv', 'video'], ['mp3', 'audio'], ['flac', 'audio'], ['pdf', 'pdf'], ['docx', 'doc'], ['xlsx', 'sheet'], ['zip', 'archive'], ['7z', 'archive'], ['rar', 'archive'], ['iso', 'archive'], ['epub', 'ebook'], ['json', 'data']];
  const body = `<p class="mut">Everything opens with what ${esc(OSN[S.set.os])} picks, unless you change it here, per file type, or per file from Open with.</p>
    <div class="card set">${types.map(([e, k]) => setRow(`.${e}`, KNAME[k], `<select class="dd" data-x="owtype" data-arg="${e}">${['', ...APPS2[k]].map((a, i) => `<option value="${esc(a)}" ${(S.openType[e] || '') === a ? 'selected' : ''}>${i === 0 ? `System default (${esc(APPS2[k][0])})` : esc(a)}</option>`).join('')}</select>`)).join('')}${setRow('Other types', 'Over 400 more', `<button class="btn" data-x="toastx" data-arg="Search all file types">Show all…</button>`)}</div>
    <h5>Archives</h5><p class="mut">Opened by FluidFiles itself, so they work the same on every system. Open any of them like a folder.</p>
    <div class="card set">${ARCH.map(([f, c]) => setRow(f, c, ic('check_circle', 'f ok'))).join('')}${setRow('Open archives like folders', 'Double-click goes inside instead of extracting', sw('set.arcFolder', S.set.arcFolder ?? true))}${setRow('After extracting', '', selSet('arcAfter', [['open', 'Open the new folder'], ['stay', 'Stay here'], ['trash', 'Move the archive to Trash']]))}</div>`;
  return h.replace(/<div class="apw"><div class="aph"><h2>[^]*$/, `<div class="apw"><div class="aph"><h2>File types</h2></div>${body}</div></div>`);
};
desk.addEventListener('change', e => { const t = e.target; if (t.dataset?.x === 'owtype') { if (t.value) S.openType[t.dataset.arg] = t.value; else delete S.openType[t.dataset.arg]; toast(`.${t.dataset.arg} files open with ${t.value || 'the system default'}`); render(); } });

/* "Show more options" opens the system menu exactly where you right-clicked, replacing the app's menu (like Windows 11) */
const render14c = render;
render = function () { if (S.menu && ['item', 'empty', 'side', 'trash'].includes(S.menu.kind)) S.ctxAt = {x: S.menu.x, y: S.menu.y}; render14c(); };
const act14c = act;
act = function (a, e) {
  if (a === 'osmenu' && S.ctxAt) { const {x: cx, y: cy} = S.ctxAt; S.menu = null; S.osm = {x: Math.max(4, Math.min(cx, desk.clientWidth - 284)), y: Math.max(4, Math.min(cy, desk.clientHeight - 440))}; return; }
  return act14c(a, e);
};

/* Settings on narrow windows: a list of sections, then one section with a back button, like a phone */
S.setPicked = false;
const settingsHtml14c = settingsHtml;
settingsHtml = function () {
  return settingsHtml14c().replace('<div class="setw">', `<div class="setw ${S.setPicked ? 'picked' : ''}">`).replace('</nav>', `</nav><button class="setback" data-x="setback">${ic('arrow_back')} Settings</button>`);
};
x = (x6 => function (action, arg, el, e) {
  if (action === 'setsec') { S.setPicked = true; }
  if (action === 'setback') { S.setPicked = false; return; }
  return x6(action, arg, el, e);
})(x);
go = (g => function (loc, pi) { if (loc.app === 'settings') S.setPicked = false; return g(loc, pi); })(go);
const render14d = render;
render = function () { render14d(); if (P().loc.app) desk.querySelectorAll('.cmdbar').forEach(c => c.classList.add('appg')); };

/* ---- Network and drives: found automatically, with a manual refresh ---- */
APPS.network = ['Network', 'lan'];
S.netScan = 0; S.netPlaces = []; S.extraDrives = []; S.netAuto = true;
const NETDEV = [
  {id: 'nas', name: 'LIVING-ROOM-NAS', icon: 'dns', kind: 'NAS', proto: ['SMB', 'NFS', 'WebDAV'], shares: ['Media', 'Backups', 'Shared', 'Photos']},
  {id: 'desk', name: 'DESKTOP-ALEX', icon: 'desktop_windows', kind: 'Windows PC', proto: ['SMB'], shares: ['Users', 'Games']},
  {id: 'mac', name: 'Jo’s MacBook', icon: 'laptop_mac', kind: 'Mac', proto: ['SMB', 'AFP'], shares: ['Jo’s Public Folder']},
  {id: 'srv', name: 'home-server', icon: 'lan', kind: 'Linux server', proto: ['SFTP', 'NFS'], shares: ['www', 'logs']},
  {id: 'tv', name: 'Living-room TV', icon: 'tv', kind: 'Media server (DLNA)', proto: ['DLNA'], shares: ['Videos', 'Music']},
  {id: 'rtr', name: 'Router USB storage', icon: 'router', kind: 'Router', proto: ['SMB', 'FTP'], shares: ['usb1']},
];
const LATE_DRIVE = () => { const d = D('SD card (F:)', [D('DCIM', [F('DSC_0001.JPG', 6.1, 1), F('DSC_0002.JPG', 5.8, 1)], 1)], 1, {drive: true}); index(d, null); return d; };
function scanAll(manual) {
  S.netScan = Date.now();
  setTimeout(() => { S.netScan = 0; if (!S.extraDrives.length) { const d = LATE_DRIVE(); d.born = Date.now(); S.extraDrives.push(d); toast(`Found ${d.name}`); } else if (manual) toast('Everything is up to date'); render(); }, 1300);
}
function networkHtml() {
  const scanning = !!S.netScan;
  const dev = d => `<div class="card ndev"><div class="bkh"><span class="xav lg">${ic(d.icon)}</span><div class="t"><b>${esc(d.name)}</b><small>${d.kind} · ${d.proto.join(', ')}</small></div></div><div class="opts">${d.shares.map(s => { const on = S.netPlaces.some(p => p.name === `${s} on ${d.name}`); return `<button class="chip" data-x="netopen" data-arg="${esc(d.id)}|${esc(s)}" aria-pressed="${on}">${ic(on ? 'folder_open' : 'folder_shared')} ${esc(s)}</button>`; }).join('')}</div></div>`;
  return `<div class="apw"><div class="aph"><h2>Network</h2><span class="grow"></span><button class="btn" data-x="netscan" ${scanning ? 'disabled' : ''}>${scanning ? '<span class="spin"></span> Looking…' : ic('refresh') + ' Refresh'}</button><button class="btn primary" data-x="netconnect">${ic('add_link')} Connect to server</button></div>
    <p class="mut">Found on your network with SMB, NFS, WebDAV, SFTP, FTP, AFP and DLNA. Click a shared folder to open it; it stays in the sidebar.</p>
    <h5>Computers and devices</h5><div class="devs">${NETDEV.map(dev).join('')}</div>
    <h5>Drives on this computer</h5><div class="card">${[{n: 'Windows (C:)', i: 'hard_drive', s: '412 GB of 1 TB used'}, {n: usb.name, i: 'usb', s: '12 GB free · removable'}, ...S.extraDrives.map(d => ({n: d.name, i: 'sd_card', s: '58 GB free · removable', id: d.id}))].map(d => `<div class="xrow ${d.id && node(d.id)?.born && Date.now() - node(d.id).born < 3000 ? 'born' : ''}"><span class="xav">${ic(d.i)}</span><span class="t"><b>${esc(d.n)}</b><small>${d.s}</small></span>${d.i !== 'hard_drive' ? `<button class="btn" data-x="eject" data-arg="${esc(d.n)}">${ic('eject')} Eject</button>` : ''}</div>`).join('')}</div>
    <div class="card set">${setRow('Look for network places automatically', 'Checks again when you join a network or plug something in', sw('set.netAuto', S.set.netAuto ?? true))}${setRow('Show new drives in the sidebar', 'USB drives, SD cards, phones and disk images', sw('set.drvAuto', S.set.drvAuto ?? true))}${setRow('Reconnect saved places at start', '', sw('set.netRe', S.set.netRe ?? true))}</div></div>`;
}
function netConnDlg() {
  const d = S.dlg;
  return `<div class="scrim dim" data-act="closedlg"><div class="dlg" data-stop><h3>Connect to server</h3><p>Type an address. FluidFiles works out the rest.</p><input class="inp" id="netaddr" value="${esc(d.addr || '')}" placeholder="smb://nas.local/Media  or  \\\\NAS\\Media  or  sftp://me@server"><div class="opts">${['smb://', 'sftp://', 'ftp://', 'webdav://', 'nfs://', 'afp://'].map(p => `<button class="chip" data-x="netproto" data-arg="${p}">${p}</button>`).join('')}</div>
    <div class="pflags" style="border:0;padding:0"><label class="pchk"><input type="checkbox" checked> Add to the sidebar</label><label class="pchk"><input type="checkbox"> ${S.set.os?.startsWith('win') ? 'Map as drive Z:' : 'Mount at login'}</label><label class="pchk"><input type="checkbox" checked> Remember the password</label></div>
    <div class="row2"><button class="btn" data-act="closedlg">Cancel</button><button class="btn primary" data-x="netgo">Connect</button></div></div></div>`;
}
const appHtml14 = appHtml;
appHtml = function (pi) { return P(pi).loc.app === 'network' ? `<div class="apg" data-pane="${pi}">${networkHtml()}</div>` : appHtml14(pi); };
const dlgHtml14c = dlgHtml;
dlgHtml = function () { return S.dlg?.kind === 'netconn' ? netConnDlg() : dlgHtml14c(); };
const sidebar14 = sidebar;
sidebar = function () {
  let h = sidebar14();
  h = h.replace('<div class="sh">Drives</div>', `<div class="sh shx">Drives<button class="shbtn ${S.netScan ? 'spinning' : ''}" data-x="netscan" title="Look for drives and network places">${ic('refresh')}</button></div>`);
  const extra = S.extraDrives.map(d => sideItem({dir: d.id}, d.name, ic('sd_card'), `<span class="ej" data-x="eject" data-arg="${esc(d.name)}" title="Eject">${ic('eject')}</span>`, 'dir:' + d.id, d.born && Date.now() - d.born < 3000 ? 'born' : '')).join('');
  h = h.replace(/(<div class="sh">Network<\/div>)/, `${extra}<div class="sh">Network</div>${sideItem({app: 'network'}, 'Network', ic('lan'))}${S.netPlaces.map(p => sideItem({dir: p.id}, p.name, ic('folder_shared'), '', 'dir:' + p.id)).join('')}`);
  return h;
};
x = (x7 => function (action, arg, el, e) {
  switch (action) {
    case 'netscan': scanAll(true); return;
    case 'netconnect': S.dlg = {kind: 'netconn', addr: ''}; return;
    case 'netproto': S.dlg.addr = arg; return;
    case 'netgo': { const a = (document.getElementById('netaddr')?.value || '').trim() || 'smb://nas.local/Media'; const n = D(a.replace(/^\w+:\/\//, '').replace(/\\\\/g, ''), [D('Folder', [])], 0, {net: true}); index(n, null); S.netPlaces.push(n); S.dlg = null; go({dir: n.id}); toast(`Connected to ${a}`); return; }
    case 'netopen': { const [id, share] = arg.split('|'), d = NETDEV.find(q => q.id === id), name = `${share} on ${d.name}`; let n = S.netPlaces.find(p => p.name === name); if (!n) { n = D(name, [D('Folder', []), F('readme.txt', 0.01, 30)], 3, {net: true}); index(n, null); S.netPlaces.push(n); toast(`Connected to ${name}`); } go({dir: n.id}); return; }
    case 'eject': { const i = S.extraDrives.findIndex(d => d.name === arg); if (i >= 0) { const d = S.extraDrives[i]; S.extraDrives.splice(i, 1); T().panes.forEach(pp => { if (pp.loc.dir && pathTo(pp.loc.dir)[0] === d.id) pp.loc = {dir: home.id}; }); } toast(`${arg} can be removed safely`); return; }
  }
  return x7(action, arg, el, e);
})(x);
setTimeout(() => scanAll(false), 15000);  // a drive "plugged in" a little after start

/* ---- customize everything: theme presets, every colour, file-type icons, toolbar and sidebar ---- */
S.custom = {}; S.preset = 'ff-dark'; S.extIcon = {}; S.uiScale = 100; S.font = 'Inter'; S.iconFill = true;
S.tbShow = {newmenu: true, share: true, xfpop: true, cloudpop: true, sortmenu: true, viewmenu: true, info: true, more: true};
S.sideHide = {};
const CVARS = [['--bg', 'Background'], ['--side', 'Sidebar'], ['--bar', 'Bars and menus'], ['--s1', 'Surface'], ['--s2', 'Raised surface'], ['--line', 'Lines'], ['--hover', 'Hover'], ['--ink', 'Text'], ['--mut', 'Secondary text'], ['--faint', 'Faint text'], ['--acc', 'Accent'], ['--rowsel', 'Selected row'], ['--rowsel2', 'Selected row, other pane'], ['--fold', 'Folders'], ['--ok', 'Success'], ['--warn', 'Warning'], ['--err', 'Error']];
const PRESETS = {
  'ff-dark': ['FluidFiles Dark', 'dark', {}],
  'ff-light': ['FluidFiles Light', 'light', {}],
  finder: ['Finder', 'dark', {'--bg': '#1e1e1e', '--side': '#2b2b2d', '--bar': '#2c2c2e', '--acc': '#0a84ff', '--rowsel': '#0058d0', '--fold': '#4fa4f7'}],
  win11: ['Windows 11', 'dark', {'--bg': '#202020', '--side': '#1c1c1c', '--bar': '#2b2b2b', '--s1': '#2d2d2d', '--s2': '#383838', '--acc': '#4cc2ff', '--rowsel': '#2d4b62', '--fold': '#f8d775'}],
  breeze: ['Breeze (KDE)', 'dark', {'--bg': '#232629', '--side': '#2a2e32', '--bar': '#31363b', '--s1': '#2f3439', '--s2': '#3b4045', '--acc': '#3daee9', '--rowsel': '#2a6f96', '--fold': '#3daee9'}],
  nord: ['Nord', 'dark', {'--bg': '#2e3440', '--side': '#3b4252', '--bar': '#353c4a', '--s1': '#3b4252', '--s2': '#434c5e', '--ink': '#eceff4', '--mut': '#a3abba', '--faint': '#7b8394', '--acc': '#88c0d0', '--rowsel': '#5e81ac', '--fold': '#81a1c1'}],
  dracula: ['Dracula', 'dark', {'--bg': '#282a36', '--side': '#21222c', '--bar': '#2c2e3b', '--s1': '#343746', '--s2': '#44475a', '--ink': '#f8f8f2', '--mut': '#b6b9cc', '--faint': '#7f83a0', '--acc': '#bd93f9', '--rowsel': '#6272a4', '--fold': '#8be9fd'}],
  solar: ['Solarized Light', 'light', {'--bg': '#fdf6e3', '--side': '#eee8d5', '--bar': '#f5efdc', '--s1': '#eee8d5', '--s2': '#e4ddc8', '--ink': '#073642', '--mut': '#586e75', '--faint': '#93a1a1', '--acc': '#268bd2', '--rowsel': '#268bd2', '--rowsel2': '#e4ddc8', '--fold': '#b58900'}],
  oled: ['OLED black', 'dark', {'--bg': '#000000', '--side': '#000000', '--bar': '#0a0a0a', '--s1': '#111111', '--s2': '#1c1c1c', '--rowsel2': '#1c1c1c'}],
  hc: ['High contrast', 'dark', {'--bg': '#000000', '--side': '#000000', '--bar': '#000000', '--s1': '#000000', '--s2': '#1a1a1a', '--line': '#ffffff', '--ink': '#ffffff', '--mut': '#ffffff', '--faint': '#d0d0d0', '--acc': '#ffff00', '--rowsel': '#1a1aff', '--fold': '#ffff00'}],
};
const GLYPHS = ['description', 'article', 'picture_as_pdf', 'table_chart', 'slideshow', 'image', 'movie', 'music_note', 'folder_zip', 'code', 'data_object', 'menu_book', 'deployed_code', 'terminal', 'draft', 'star', 'favorite', 'bolt', 'lock', 'receipt_long'];
function toHex(c) { const cv = toHex.cv || (toHex.cv = document.createElement('canvas').getContext('2d')); cv.fillStyle = '#000'; cv.fillStyle = c.trim(); const f = cv.fillStyle; if (f.startsWith('#')) return f; const m = f.match(/[\d.]+/g); return m ? '#' + m.slice(0, 3).map(v => (+v).toString(16).padStart(2, '0')).join('') : '#000000'; }
function applyLook() {
  const cs = getComputedStyle(desk);
  CVARS.forEach(([v]) => desk.style.removeProperty(v));
  Object.entries(S.custom).forEach(([v, c]) => desk.style.setProperty(v, c));
  desk.style.zoom = S.uiScale !== 100 ? S.uiScale / 100 : '';
  desk.style.fontFamily = {Inter: '', System: 'system-ui,sans-serif', Rounded: '"SF Pro Rounded",ui-rounded,system-ui', Mono: 'ui-monospace,monospace'}[S.font] || '';
  desk.classList.toggle('outline-icons', !S.iconFill);
}
const icon14 = icon;
icon = function (n, size = 'sm') {
  const h = icon14(n, size); if (n.dir) return h;
  const c = S.extIcon[extOf(n.name)]; if (!c) return h;
  const cls = size === 'sm' ? 'ico' : 'big', b = (h.match(/<span class="bdgs">[^]*<\/span>(?=<\/span>$)/) || [''])[0];
  return `<span class="${cls}" style="--c:${c[1]}">${ic(c[0], 'f')}${b}</span>`;
};
const render14e = render;
render = function () {
  if (S.preset && PRESETS[S.preset]) S.theme = PRESETS[S.preset][1];
  render14e(); applyLook();
  const cb = desk.querySelector('.cmdbar'); if (cb) {
    cb.querySelectorAll('[data-act]').forEach(b => { const a = b.dataset.act; if (a in S.tbShow && !S.tbShow[a]) b.remove(); });
    const extra = [['cut', 'content_cut', 'Cut'], ['copy', 'content_copy', 'Copy'], ['paste', 'content_paste', 'Paste'], ['rename', 'edit', 'Rename'], ['delete', 'delete', 'Delete'], ['organize', 'auto_awesome_mosaic', 'Organize'], ['split', 'vertical_split', 'Split'], ['encrypt', 'lock', 'Encrypt'], ['convert', 'autorenew', 'Convert']].filter(([a]) => S.tbShow[a]);
    const sel = P().sel.size;
    if (extra.length) cb.querySelector('.grow')?.insertAdjacentHTML('beforebegin', extra.map(([a, i, l]) => `<button class="tb" data-act="${a}" title="${l}" ${['cut', 'copy', 'rename', 'delete', 'encrypt', 'convert'].includes(a) && !sel ? 'disabled' : ''}>${ic(i)}<span>${l}</span></button>`).join(''));
  }
};
const sidebar14b = sidebar;
sidebar = function () { let h = sidebar14b(); for (const [s, off] of Object.entries(S.sideHide)) if (off) h = h.replace(new RegExp(`<div class="sh[^"]*">${s}[^]*?(?=<div class="sh|<\\/nav>)`), ''); return h; };
// Settings: Appearance, File icons, Toolbar and sidebar
const settingsHtml14e = settingsHtml;
settingsHtml = function () {
  const sec = S.setSec || 'features';
  let h = settingsHtml14e();
  h = h.replace('Look and feel</button>', 'Appearance</button>');
  h = h.replace(/(<button aria-current="[^"]*" data-x="setsec" data-arg="look">[^]*?<\/button>)/, `$1<button aria-current="${sec === 'icons'}" data-x="setsec" data-arg="icons">${ic('interests')}File icons</button><button aria-current="${sec === 'layout'}" data-x="setsec" data-arg="layout">${ic('dashboard_customize')}Toolbar and sidebar</button>`);
  let title, body;
  if (sec === 'look') {
    const cs = getComputedStyle(desk);
    title = 'Appearance';
    body = `<h5>Presets</h5><div class="presets">${Object.entries(PRESETS).map(([k, [l, base, v]]) => { const g = n => v[n] || (base === 'light' ? {'--bg': '#ffffff', '--side': '#f3f3f5', '--acc': '#007aff', '--fold': '#3d8ef0', '--ink': '#1d1d1f', '--rowsel': '#0a6cff'} : {'--bg': '#1e1e1e', '--side': '#252526', '--acc': '#0a84ff', '--fold': '#5aa9ff', '--ink': '#ececee', '--rowsel': '#0a64d8'})[n]; return `<button class="pcard" data-x="preset" data-arg="${k}" aria-pressed="${S.preset === k}"><span class="pv" style="background:${g('--bg')}"><i style="background:${g('--side')}"></i><b style="background:${g('--rowsel')}"></b><em style="color:${g('--fold')}">${ic('folder', 'f')}</em><u style="background:${g('--ink')}"></u></span><span>${l}</span></button>`; }).join('')}<button class="pcard" data-x="toastx" data-arg="Pick a theme file to import" aria-pressed="false"><span class="pv dash">${ic('upload')}</span><span>Import…</span></button></div>
      <h5>Colours ${S.preset === 'custom' ? '<span class="mut">· custom</span>' : ''}</h5><div class="card set cgrid">${CVARS.map(([v, l]) => { const val = toHex(S.custom[v] || cs.getPropertyValue(v) || '#000'); return `<label class="crow"><input type="color" data-cvar="${v}" value="${val}"><span>${l}</span><code>${val}</code></label>`; }).join('')}</div>
      <div class="row2" style="justify-content:flex-start"><button class="btn" data-x="lookreset">${ic('restart_alt')} Reset to preset</button><button class="btn" data-x="toastx" data-arg="Saved FluidFiles theme.json">${ic('download')} Export theme</button><button class="btn" data-x="toastx" data-arg="Theme link copied">${ic('share')} Share theme</button></div>
      <h5>Text and shapes</h5><div class="card set">${setRow('Light or dark', 'Presets set this too', `<div class="seg2">${['dark', 'light'].map(t => `<button aria-pressed="${S.theme === t}" data-x="lookbase" data-arg="${t}">${t[0].toUpperCase() + t.slice(1)}</button>`).join('')}<button data-x="toastx" data-arg="Follows your system">System</button></div>`)}${setRow('Font', '', `<select class="dd" data-x="lookfont">${['Inter', 'System', 'Rounded', 'Mono'].map(f => `<option ${S.font === f ? 'selected' : ''}>${f}</option>`).join('')}</select>`)}${setRow('Interface size', S.uiScale + '%', `<input type="range" min="80" max="140" step="5" value="${S.uiScale}" data-x="lookscale">`)}${setRow('Density', 'Compact fits more rows', `<div class="seg2">${['compact', 'comfy'].map(t => `<button aria-pressed="${S.density === t}" data-x="density" data-arg="${t}">${t === 'compact' ? 'Compact' : 'Comfortable'}</button>`).join('')}</div>`)}${setRow('Icon style', '', `<div class="seg2"><button aria-pressed="${S.iconFill}" data-x="iconfill" data-arg="1">Filled</button><button aria-pressed="${!S.iconFill}" data-x="iconfill" data-arg="0">Outlined</button></div>`)}${setRow('Show file extensions', '', sw('set.ext', S.set.ext ?? true))}${setRow('Thumbnails', 'For photos, videos, PDFs and documents', sw('set.thumbs', S.set.thumbs ?? true))}</div>`;
  } else if (sec === 'icons') {
    title = 'File icons';
    const exts = ['pdf', 'docx', 'xlsx', 'pptx', 'txt', 'md', 'zip', '7z', 'rar', 'mp3', 'flac', 'mp4', 'json', 'html', 'js', 'exe', 'apk', 'epub'];
    body = `<div class="card set">${setRow('Icon set', 'System uses the icons from ' + esc(OSN[S.set.os]), selSet('iconset', [['system', 'System icons'], ['ff', 'FluidFiles colours'], ['mono', 'Monochrome'], ['pack', 'Icon pack from a folder…']]))}${setRow('Folder colour', 'Each folder can also have its own, from right-click', `<input type="color" data-cvar="--fold" value="${toHex(S.custom['--fold'] || getComputedStyle(desk).getPropertyValue('--fold'))}">`)}</div>
      <h5>By file type</h5><p class="mut">Pick any icon and colour for an extension. Thumbnails still show for photos and videos unless you set one here.</p><div class="card">${exts.map(e => { const n = {name: 'x.' + e}, c = S.extIcon[e], k = kindOf(n.name), d = KIND[k] || ['draft', '#98989d']; return `<div class="xrow eirow"><span class="ico" style="--c:${c ? c[1] : d[1]}">${ic(c ? c[0] : d[0], 'f')}</span><span class="t"><b>.${e}</b><small>${esc(KNAME[k] || 'File')}${c ? ' · custom' : ''}</small></span><select class="dd" data-x="eiglyph" data-arg="${e}">${GLYPHS.map(g => `<option value="${g}" ${(c ? c[0] : d[0]) === g ? 'selected' : ''}>${g.replace(/_/g, ' ')}</option>`).join('')}</select><input type="color" data-x="eicol" data-arg="${e}" value="${toHex(c ? c[1] : d[1])}">${c ? `<button class="tb sm" data-x="eireset" data-arg="${e}" title="Reset">${ic('restart_alt')}</button>` : '<span class="tb sm"></span>'}</div>`; }).join('')}<button class="xrow" data-x="toastx" data-arg="Type an extension to customise"><span class="xav">${ic('add')}</span><span class="t"><b>Add a file type…</b></span></button></div>`;
  } else if (sec === 'layout') {
    title = 'Toolbar and sidebar';
    const tbi = [['newmenu', 'New'], ['share', 'Share'], ['xfpop', 'Transfers'], ['cloudpop', 'Cloud and backup'], ['sortmenu', 'Sort'], ['viewmenu', 'View'], ['info', 'Details pane'], ['more', 'More'], ['up', 'Up one folder'], ['cut', 'Cut'], ['copy', 'Copy'], ['paste', 'Paste'], ['rename', 'Rename'], ['delete', 'Delete'], ['organize', 'Organize'], ['split', 'Split view'], ['encrypt', 'Encrypt'], ['convert', 'Convert']];
    body = `<h5>Toolbar buttons</h5><div class="card set tbgrid">${tbi.map(([a, l]) => `<label class="pchk"><input type="checkbox" data-x="tbtog" data-arg="${a}" ${S.tbShow[a] ? 'checked' : ''} ${a === 'more' ? 'disabled' : ''}> ${l}</label>`).join('')}</div>
      <h5>Sidebar sections</h5><div class="card set">${['Favourites', 'Devices', 'Drives', 'Network', 'Tags'].map(s => setRow(s, '', `<button class="sw" role="switch" aria-checked="${!S.sideHide[s]}" data-x="sidetog" data-arg="${s}"><i></i></button>`)).join('')}${setRow('Reorder and rename', 'Drag places in the sidebar; right-click to rename or remove', '')}</div>
      <h5>Everything else</h5><div class="card set">${setRow('Keyboard shortcuts', 'Change any shortcut', `<button class="btn" data-x="toastx" data-arg="Shortcut editor">Edit…</button>`)}${setRow('Right-click menu items', 'Show, hide and reorder', `<button class="btn" data-x="toastx" data-arg="Menu editor">Edit…</button>`)}${setRow('Details columns', 'Pick and order columns per folder or everywhere', `<button class="btn" data-x="toastx" data-arg="Column editor">Edit…</button>`)}${setRow('Start in', '', selSet('startIn', [['home', 'Home'], ['last', 'Where I left off'], ['recent', 'Recent']]))}</div>`;
  } else return h;
  return h.replace(/<div class="apw"><div class="aph"><h2>[^]*$/, `<div class="apw"><div class="aph"><h2>${title}</h2></div>${body}</div></div>`);
};
x = (x8 => function (action, arg, el, e) {
  switch (action) {
    case 'preset': S.preset = arg; S.custom = {...PRESETS[arg][2]}; S.theme = PRESETS[arg][1]; toast(PRESETS[arg][0]); return;
    case 'lookreset': S.custom = S.preset && PRESETS[S.preset] ? {...PRESETS[S.preset][2]} : {}; if (S.preset === 'custom') S.preset = S.theme === 'light' ? 'ff-light' : 'ff-dark'; toast('Colours reset'); return;
    case 'lookbase': S.theme = arg; if (PRESETS[S.preset]?.[1] !== arg) S.preset = 'custom'; return;
    case 'iconfill': S.iconFill = arg === '1'; return;
    case 'eireset': delete S.extIcon[arg]; return;
    case 'tbtog': S.tbShow[arg] = !S.tbShow[arg]; return;
    case 'sidetog': S.sideHide[arg] = !S.sideHide[arg]; return;
  }
  return x8(action, arg, el, e);
})(x);
desk.addEventListener('input', e => {
  const t = e.target;
  if (t.dataset?.cvar) { S.custom[t.dataset.cvar] = t.value; S.preset = 'custom'; applyLook(); const c = t.parentElement.querySelector('code'); if (c) c.textContent = t.value; }
  if (t.dataset?.x === 'lookscale') { S.uiScale = +t.value; applyLook(); }
  if (t.dataset?.x === 'eicol') { const e2 = t.dataset.arg, d = KIND[kindOf('x.' + e2)] || ['draft']; S.extIcon[e2] = [(S.extIcon[e2] || d)[0], t.value]; }
});
desk.addEventListener('change', e => {
  const t = e.target;
  if (t.dataset?.cvar || t.dataset?.x === 'lookscale' || t.dataset?.x === 'eicol') render();
  if (t.dataset?.x === 'lookfont') { S.font = t.value; render(); }
  if (t.dataset?.x === 'eiglyph') { const e2 = t.dataset.arg, d = KIND[kindOf('x.' + e2)] || ['draft', '#98989d']; S.extIcon[e2] = [t.value, (S.extIcon[e2] || d)[1]]; render(); }
});

/* ---- This computer (drives) and Space (see what takes space, like WizTree) ---- */
APPS.pc = ['This computer', 'computer']; APPS.space = ['Space', 'donut_large'];
S.spRoot = null; S.spExp = new Set(); S.spTab = 'files';
const driveList = () => [{id: home.id, name: 'Windows (C:)', icon: 'hard_drive', used: 412, cap: 1000, sys: true}, {id: usb.id, name: usb.name, icon: 'usb', used: 52, cap: 64}, ...S.extraDrives.map(d => ({id: d.id, name: d.name, icon: 'sd_card', used: 6, cap: 64}))];
function pcHtml() {
  const dv = d => `<div class="card drv ${node(d.id)?.born && Date.now() - node(d.id).born < 3000 ? 'born' : ''}"><div class="bkh"><span class="xav lg">${ic(d.icon)}</span><div class="t"><b>${esc(d.name)}</b><small>${d.cap - d.used} GB free of ${d.cap >= 1000 ? d.cap / 1000 + ' TB' : d.cap + ' GB'}</small></div></div><div class="meter big ${d.used / d.cap > .9 ? 'warn' : ''}"><i style="width:${d.used / d.cap * 100}%"></i></div><div class="opts"><button class="btn" data-go='${JSON.stringify({dir: d.id})}'>${ic('folder_open')} Open</button><button class="btn" data-x="space" data-arg="${d.id}">${ic('donut_large')} See what takes space</button>${d.sys ? '' : `<button class="btn" data-x="eject" data-arg="${esc(d.name)}">${ic('eject')} Eject</button>`}</div></div>`;
  return `<div class="apw"><div class="aph"><h2>This computer</h2><span class="grow"></span><button class="btn" data-x="drvscan" ${S.netScan ? 'disabled' : ''}>${S.netScan ? '<span class="spin"></span> Looking…' : ic('refresh') + ' Refresh'}</button></div>
    <p class="mut">Drives show up here on their own when you plug them in: USB drives, SD cards, phones and disk images.</p>
    <h5>Drives</h5><div class="devs">${driveList().map(dv).join('')}</div>
    <h5>Connected devices</h5><div class="card">${[pixel, s25, nas].map(d => `<button class="xrow" data-go='${JSON.stringify({dir: d.id})}'><span class="xav">${ic(d.device === 'nas' ? 'dns' : 'smartphone')}</span><span class="t"><b>${esc(d.name)}</b><small>${d.device === 'nas' ? 'Over Wi-Fi' : 'Phone · over Wi-Fi or USB'}</small></span>${ic('chevron_right', 'faint')}</button>`).join('')}</div>
    <div class="card set">${setRow('Show new drives in the sidebar', 'Checks when you plug something in', sw('set.drvAuto', S.set.drvAuto ?? true))}${setRow('Open new drives automatically', '', sw('set.drvOpen', S.set.drvOpen ?? false))}</div></div>`;
}
function tmLayout(items, x, y, w, h, vert, depth, out) {
  const tot = items.reduce((a, i) => a + i.mb, 0) || 1; let off = 0;
  items.forEach(it => {
    const f = it.mb / tot, r = vert ? {x, y: y + off * h, w, h: f * h} : {x: x + off * w, y, w: f * w, h}; off += f;
    out.push({...r, n: it.n, depth});
    if (it.n.dir && depth < 2 && r.w > 6 && r.h > 6) { const ks = it.n.kids.map(k => ({n: k, mb: dirSize(k)})).filter(k => k.mb > 0).sort((a, b) => b.mb - a.mb); if (ks.length) tmLayout(ks, r.x + .4, r.y + (depth === 0 ? 3.2 : .6), r.w - .8, r.h - (depth === 0 ? 3.6 : 1.2), !vert, depth + 1, out); }
  });
  return out;
}
function spaceHtml() {
  const root = node(S.spRoot) || home, tot = dirSize(root) || 1, drives = driveList();
  const items = root.kids.map(k => ({n: k, mb: dirSize(k)})).filter(k => k.mb > 0).sort((a, b) => b.mb - a.mb);
  const boxes = tmLayout(items, 0, 0, 100, 100, false, 0, []);
  const colOf = n => n.dir ? 'transparent' : (KIND[kindOf(n.name)]?.[1] || '#8e8e93');
  const tm = boxes.map(b => `<button class="sq ${b.n.dir ? 'd' : 'f'} l${b.depth}" style="left:${b.x}%;top:${b.y}%;width:${b.w}%;height:${b.h}%;--c:${colOf(b.n)}" ${b.n.dir ? `data-x="spgo" data-arg="${b.n.id}"` : `data-x="reveal" data-arg="${b.n.id}"`} title="${esc(b.n.name)} · ${sizeTxt(dirSize(b.n))}">${b.depth === 0 && b.w > 9 && b.h > 7 ? `<span>${esc(b.n.name)} <small>${sizeTxt(dirSize(b.n))}</small></span>` : ''}</button>`).join('');
  const row = (n, lvl) => { const mb = dirSize(n), open = S.spExp.has(n.id), cnt = n.dir ? fileList(n.id).length : 0; return `<div class="trw" style="--l:${lvl}"><span class="nm">${n.dir ? `<button class="tcar" data-x="spexp" data-arg="${n.id}">${ic(open ? 'expand_more' : 'chevron_right')}</button>` : '<span class="tcar"></span>'}${icon(n)}<span class="t">${esc(n.name)}</span></span><span class="pc"><i style="width:${mb / tot * 100}%"></i><em>${(mb / tot * 100).toFixed(1)}%</em></span><span class="sz">${sizeTxt(mb)}</span><span class="ct">${n.dir ? cnt : ''}</span></div>${open && n.dir ? n.kids.map(k => ({k, mb: dirSize(k)})).sort((a, b) => b.mb - a.mb).map(o => row(o.k, lvl + 1)).join('') : ''}`; };
  const files = fileList(root.id).sort((a, b) => b.mb - a.mb).slice(0, 12);
  const byExt = {}; fileList(root.id).forEach(f => { const e = extOf(f.name) || '(none)'; (byExt[e] = byExt[e] || {n: 0, mb: 0}); byExt[e].n++; byExt[e].mb += f.mb; });
  const exts = Object.entries(byExt).sort((a, b) => b[1].mb - a[1].mb).slice(0, 12);
  const crumbs = pathTo(root.id).map(id => `<button class="crumb" data-x="spgo" data-arg="${id}">${esc(id === home.id ? 'Windows (C:)' : node(id).name)}</button>`).join(`<span class="csep">${ic('chevron_right')}</span>`);
  return `<div class="apw wide"><div class="aph"><h2>Space</h2><select class="dd" data-x="spdrive">${drives.map(d => `<option value="${d.id}" ${pathTo(root.id)[0] === d.id ? 'selected' : ''}>${esc(d.name)}</option>`).join('')}<option value="${nas.id}" ${pathTo(root.id)[0] === nas.id ? 'selected' : ''}>${esc(nas.name)}</option><option value="${pixel.id}" ${pathTo(root.id)[0] === pixel.id ? 'selected' : ''}>${esc(pixel.name)}</option></select><span class="grow"></span><button class="btn" data-x="toastx" data-arg="Scanned 412 GB in 1.8 s">${ic('refresh')} Rescan</button><button class="btn" data-x="dups">${ic('content_copy')} Duplicates</button><button class="btn" data-x="toastx" data-arg="Cleaned 2.4 GB of temporary files">${ic('cleaning_services')} Clean up</button></div>
    <div class="spcr">${crumbs}<span class="grow"></span><small class="mut">${sizeTxt(tot)} · ${fileList(root.id).length} files</small></div>
    <div class="spgrid"><div class="card trtbl"><div class="trw head"><span>Name</span><span>% of ${esc(root === home ? 'drive' : root.name)}</span><span class="sz">Size</span><span class="ct">Files</span></div>${items.map(o => row(o.n, 0)).join('')}</div>
    <div class="tmwrap"><div class="tm2">${tm}</div><div class="tmleg">${['image', 'video', 'audio', 'doc', 'archive', 'app'].map(k => `<span><i style="background:${KIND[k][1]}"></i>${KNAME[k]}</span>`).join('')}</div></div></div>
    <div class="ptabs" style="width:max-content"><button aria-pressed="${S.spTab === 'files'}" data-x="sptab" data-arg="files">Largest files</button><button aria-pressed="${S.spTab === 'ext'}" data-x="sptab" data-arg="ext">By file type</button></div>
    <div class="card">${S.spTab === 'files' ? files.map(n => `<div class="xrow">${icon(n)}<span class="t"><b>${esc(n.name)}</b><small>${esc(pathTo(n.id).slice(1, -1).map(id => node(id).name).join(' › ') || 'Top level')}</small></span><small class="mut">${sizeTxt(n.mb)}</small><button class="tb" data-x="reveal" data-arg="${n.id}" title="Show in folder">${ic('folder_open')}</button><button class="tb" data-x="sptrash" data-arg="${n.id}" title="Move to Trash">${ic('delete')}</button></div>`).join('') : exts.map(([e, v]) => `<div class="xrow"><span class="ico" style="--c:${KIND[kindOf('x.' + e)]?.[1] || '#8e8e93'}">${ic(KIND[kindOf('x.' + e)]?.[0] || 'draft', 'f')}</span><span class="t"><b>.${esc(e)}</b><span class="meter"><i style="width:${v.mb / exts[0][1].mb * 100}%"></i></span></span><small class="mut">${v.n} file${v.n === 1 ? '' : 's'} · ${sizeTxt(v.mb)}</small></div>`).join('')}</div></div>`;
}
const appHtml14b = appHtml;
appHtml = function (pi) { const a = P(pi).loc.app; if (a === 'pc') return `<div class="apg" data-pane="${pi}">${pcHtml()}</div>`; if (a === 'space' || a === 'storage') return `<div class="apg" data-pane="${pi}">${spaceHtml()}</div>`; return appHtml14b(pi); };
// Network page is just the network now
const networkHtml14 = networkHtml;
networkHtml = function () { return networkHtml14().replace(/<h5>Drives on this computer<\/h5><div class="card">[^]*?<\/div><div class="card set">/, '<div class="card set">').replace(/\$\{setRow\('Show new drives/, ''); };
const sidebar14c = sidebar;
sidebar = function () {
  let h = sidebar14c();
  h = h.replace(/(<div class="sh shx">Drives<button[^]*?<\/button><\/div>)/, `$1${sideItem({app: 'pc'}, 'This computer', ic('computer'))}`);
  h = h.replace(/(data-go='\{"app":"storage"\}')/, `data-go='{"dir":${home.id}}'`);
  return h;
};
x = (x9 => function (action, arg, el, e) {
  switch (action) {
    case 'drvscan': scanAll(true); return;
    case 'space': S.spRoot = +arg || home.id; S.spExp = new Set(); go({app: 'space'}); return;
    case 'spgo': S.spRoot = +arg; return;
    case 'spexp': S.spExp.has(+arg) ? S.spExp.delete(+arg) : S.spExp.add(+arg); return;
    case 'sptab': S.spTab = arg; return;
    case 'sptrash': { const n = node(+arg); moveItems([n.id], trash.id, false, 'Trash'); toast(`Moved ${n.name} to Trash · ${sizeTxt(n.mb)} freed`); return; }
  }
  return x9(action, arg, el, e);
})(x);
desk.addEventListener('change', e => { if (e.target.dataset?.x === 'spdrive') { S.spRoot = +e.target.value; S.spExp = new Set(); render(); } });
const act14e = act;
act = function (a, e) { if (a === 'spacehere') { S.menu = null; const one = [...P().sel].map(node).find(n => n?.dir); S.spRoot = one ? one.id : (P().loc.dir || home.id); S.spExp = new Set(); go({app: 'space'}); return; } return act14e(a, e); };
const menuHtml14e = menuHtml;
menuHtml = function () { let h = menuHtml14e(); const m = S.menu; if (!h) return h; if (m.kind === 'more' || m.kind === 'empty' || (m.kind === 'item' && [...P().sel].map(node).some(n => n?.dir))) h = h.replace(/(<button class="mi [^"]*" data-act="organize"[^>]*>[^]*?<\/button>)|(<button class="mi [^"]*" data-act="props")/, (m0, a, b) => a ? a + mi('spacehere', 'donut_large', 'See what takes space') : mi('spacehere', 'donut_large', 'See what takes space') + b); return h; };

APPS.cloud = ['Cloud and backup', 'cloud'];
/* ---- draft 14.5: Cloud and backup as its own place: accounts in the sidebar, one upload queue, power-user controls ---- */
const PROV = {
  gdrive: ['Google Drive', '#1a73e8', 'G'], onedrive: ['OneDrive', '#0364b8', 'O'], dropbox: ['Dropbox', '#0061fe', 'D'], icloud: ['iCloud Drive', '#3693f3', 'i'],
  box: ['Box', '#0061d5', 'b'], mega: ['MEGA', '#d9272e', 'M'], pcloud: ['pCloud', '#17bed0', 'p'], proton: ['Proton Drive', '#6d4aff', 'P'],
  s3: ['S3 (AWS, B2, Wasabi, R2)', '#e47911', 'S3'], webdav: ['WebDAV or Nextcloud', '#0082c9', 'W'], sftp: ['SFTP server', '#5f6368', '>_'], rclone: ['Import from rclone config', '#3f79ad', 'rc'],
};
const ptile = (p, big) => `<span class="ptile ${big ? 'lg' : ''}" style="--pc:${PROV[p][1]}">${PROV[p][2]}</span>`;
function cloudRoot(name, kids) { const n = D(name, kids, 1, {cloud: true}); index(n, null); return n; }
const CLOUD = [
  {id: 'gd', prov: 'gdrive', label: 'Personal', email: 'alex.rivera@gmail.com', used: 61, total: 100, mode: 'ondemand', root: cloudRoot('Google Drive', [D('My Drive', [D('Taxes 2026', [F('W-2.pdf', 0.4, 9), F('receipts.xlsx', 0.2, 4)]), D('Photos backup', [F('IMG_2201.heic', 3.1, 2), F('IMG_2202.heic', 2.9, 2)]), F('Resume.docx', 0.1, 20), F('Trip plan.gdoc', 0.01, 1)]), D('Shared with me', [F('Wedding photos.zip', 840, 30), F('Band setlist.pdf', 0.3, 6)]), D('Computers', [D('This computer', [])])])},
  {id: 'od', prov: 'onedrive', label: 'Work', email: 'alex.rivera@northwind.com', used: 412, total: 1024, mode: 'mirror', root: cloudRoot('OneDrive', [D('Documents', [F('Q4 report.pptx', 18, 1), F('Budget.xlsx', 1.2, 2)]), D('Desktop', [F('notes.txt', 0.01, 0)]), D('Shared', [F('Team roadmap.docx', 0.6, 5)])])},
  {id: 'db', prov: 'dropbox', label: 'Personal', email: 'alex.rivera@gmail.com', used: 1.6, total: 2, mode: 'ondemand', root: cloudRoot('Dropbox', [D('Camera Uploads', [F('2026-12-20 18.04.jpg', 4.2, 3)]), D('Music projects', [F('mix-v3.wav', 92, 7)])])},
];
const cloudOf = id => { const top = pathTo(id)[0]; return CLOUD.find(c => c.root.id === top); };
S.cOpen = {gd: true}; S.cTab = 'up'; S.cFilter = 'all'; S.upPaused = false; S.upLimit = 0; S.cAdv = {};
const UPQ = [
  {id: 'u1', file: 'Q4 report.pptx', acct: 'od', mb: 18, pct: 64, state: 'run', from: 'Documents'},
  {id: 'u2', file: 'mix-v3.wav', acct: 'db', mb: 92, pct: 22, state: 'run', from: 'Music projects'},
  {id: 'u3', file: 'IMG_4410.jpg … and 11 more', acct: 'gd', mb: 46, pct: 0, state: 'wait', from: 'Phone photos'},
  {id: 'u4', file: 'Kids recital.mkv', acct: 'gd', mb: 2500, pct: 0, state: 'wait', from: 'Videos'},
  {id: 'u5', file: 'Documents and Desktop', acct: 'nas', mb: 210, pct: 41, state: 'run', from: 'Backup plan', backup: true},
  {id: 'u6', file: 'Budget.xlsx', acct: 'od', mb: 1.2, pct: 0, state: 'fail', from: 'Documents', why: 'File is open in another app'},
  {id: 'u7', file: 'Resume.docx', acct: 'gd', mb: 0.1, pct: 100, state: 'done', from: 'My Drive', when: NOW - 0.01 * DAY},
  {id: 'u8', file: 'Phone photos and videos', acct: 'nas', mb: 380, pct: 100, state: 'done', from: 'Backup plan', backup: true, when: NOW - 0.25 * DAY},
];
const acctName = a => a === 'nas' ? 'Living-room NAS' : (c => `${PROV[c.prov][0]} · ${c.email}`)(CLOUD.find(c => c.id === a));
const acctTile = a => a === 'nas' ? `<span class="ptile" style="--pc:#2fa36b">${ic('dns')}</span>` : ptile(CLOUD.find(c => c.id === a).prov);
const upLive = () => UPQ.filter(u => u.state === 'run' || u.state === 'wait' || u.state === 'pause');
const upLeft = () => upLive().reduce((s, u) => s + u.mb * (100 - u.pct) / 100, 0);
const upSpeed = () => S.upLimit || 11.5;  // MB/s
const etaTxt = mb => { const s = mb / upSpeed(); return s < 60 ? 'less than a minute' : s < 3600 ? `about ${Math.round(s / 60)} min` : `about ${(s / 3600).toFixed(1)} h`; };
setInterval(() => {
  if (S.upPaused) return;
  let ch = false, run = UPQ.filter(u => u.state === 'run');
  if (run.length < 3) { const w = UPQ.find(u => u.state === 'wait'); if (w) { w.state = 'run'; run.push(w); } }
  let flip = false;
  run.forEach(u => { u.pct = Math.min(100, u.pct + Math.max(0.4, 60 / Math.max(u.mb, 4)) * (S.upLimit ? S.upLimit / 11.5 : 1)); ch = true; if (u.pct >= 100) { u.state = 'done'; u.when = NOW; flip = true; } });
  if (!ch) return;
  const busy = document.activeElement && /INPUT|TEXTAREA|SELECT/.test(document.activeElement.tagName);
  if (flip && !busy && !S.drag && (P().loc.app === 'cloud' || S.menu?.kind === 'cloud')) { render(); return; }
  // otherwise update bars and numbers in place, so clicks and typing are never interrupted
  desk.querySelectorAll('.upr[data-u]').forEach(el => { const u = UPQ.find(q => q.id === el.dataset.u); if (!u) return; const t = document.createElement('div'); t.innerHTML = upRow(u, el.dataset.full === '1'); const n = t.firstElementChild; const s1 = el.querySelector('small'), s2 = n.querySelector('small'); if (s1 && s2) s1.innerHTML = s2.innerHTML; const b1 = el.querySelector('.bar i'), b2 = n.querySelector('.bar i'); if (b1 && b2) b1.style.width = b2.style.width; });
  const live = upLive(), pct = live.length ? Math.round(live.reduce((a, u) => a + u.pct, 0) / live.length) : 100;
  desk.querySelectorAll('.cbtn,.cring').forEach(el => el.style.setProperty('--p', pct));
  const hd = desk.querySelector('.cpop .xfh b'); if (hd && live.length && !S.upPaused) hd.textContent = `Uploading ${live.length} · ${sizeTxt(upLeft())} left · ${etaTxt(upLeft())}`;
  const cs = desk.querySelector('.cstat .t b'); if (cs && live.length && !S.upPaused) cs.textContent = `${live.length} uploading · ${sizeTxt(upLeft())} left`;
}, 700);
function cloudBtn() {
  const live = upLive(), fail = UPQ.some(u => u.state === 'fail');
  const pct = live.length ? Math.round(live.reduce((a, u) => a + u.pct, 0) / live.length) : 100;
  const i = S.upPaused && live.length ? 'pause_circle' : live.length ? 'cloud_sync' : fail ? 'cloud_off' : 'cloud_done';
  return `<button class="tb cbtn ${live.length && !S.upPaused ? 'live' : ''} ${fail ? 'bad' : ''}" data-act="cloudpop" title="Cloud and backup: ${live.length ? live.length + ' uploading' : 'up to date'}" style="--p:${pct}">${ic(i)}${live.length ? `<span class="xfn ${fail ? 'w' : ''}">${live.length}</span>` : ''}</button>`;
}
function upRow(u, full) {
  const live = u.state === 'run' || u.state === 'pause' || u.state === 'wait';
  const st = u.state === 'run' ? `${Math.floor(u.pct)}% · ${sizeTxt(u.mb * u.pct / 100)} of ${sizeTxt(u.mb)}${full ? ' · ' + etaTxt(u.mb * (100 - u.pct) / 100) + ' left' : ''}` : u.state === 'wait' ? `Waiting · ${sizeTxt(u.mb)}` : u.state === 'pause' ? `Paused at ${Math.floor(u.pct)}%` : u.state === 'fail' ? u.why : `${u.backup ? 'Backed up' : 'Uploaded'} ${ago(u.when)}`;
  const btns = u.state === 'fail' ? `<button class="tb sm" data-x="upretry" data-arg="${u.id}" title="Try again">${ic('refresh')}</button>`
    : live ? `<button class="tb sm" data-x="uppause" data-arg="${u.id}" title="${u.state === 'pause' ? 'Resume' : 'Pause'}">${ic(u.state === 'pause' ? 'play_arrow' : 'pause')}</button>${full ? `<button class="tb sm" data-x="uptop" data-arg="${u.id}" title="Upload this next">${ic('vertical_align_top')}</button><button class="tb sm" data-x="upcancel" data-arg="${u.id}" title="Cancel">${ic('close')}</button>` : ''}`
    : `<button class="tb sm" data-x="upshow" data-arg="${u.acct}" title="Show in ${esc(acctName(u.acct))}">${ic('folder_open')}</button>`;
  return `<div class="upr ${u.state}" data-u="${u.id}" data-full="${full ? 1 : 0}">${acctTile(u.acct)}<span class="t"><b>${esc(u.file)}</b><small>${esc(u.from)} → ${esc(acctName(u.acct))} · ${esc(st)}</small>${live ? `<span class="bar"><i style="width:${u.pct}%"></i></span>` : ''}</span>${btns}</div>`;
}
function cloudPop() {
  const m = S.menu, live = upLive(), fail = UPQ.filter(u => u.state === 'fail');
  const order = {run: 0, pause: 1, fail: 2, wait: 3, done: 4};
  const list = UPQ.slice().sort((a, b) => order[a.state] - order[b.state]).slice(0, 6);
  const head = live.length ? (S.upPaused ? `Paused · ${live.length} waiting` : `Uploading ${live.length} · ${sizeTxt(upLeft())} left · ${etaTxt(upLeft())}`) : fail.length ? `${fail.length} couldn’t upload` : 'Everything is up to date';
  return `<div class="scrim" data-act="closemenu"></div><div class="menu xfp cpop" style="left:${m.x}px;top:${m.y}px">
    <div class="xfh"><b>${head}</b><span class="grow"></span><button class="tb sm" data-x="uppauseall" title="${S.upPaused ? 'Resume all' : 'Pause all'}">${ic(S.upPaused ? 'play_arrow' : 'pause')}</button><button class="tb sm" data-x="cgo" data-arg="accts" title="Accounts and settings">${ic('settings')}</button></div>
    <div class="cacc">${CLOUD.map(c => `<button class="cac" data-x="cgoacct" data-arg="${c.id}" title="${esc(PROV[c.prov][0])} · ${esc(c.email)} · ${c.used} of ${c.total} GB">${ptile(c.prov)}<span class="meter"><i style="width:${c.used / c.total * 100}%"></i></span></button>`).join('')}</div>
    ${list.map(u => upRow(u, false)).join('')}
    <div class="xff"><button class="lnk" data-x="cgo" data-arg="up">See all uploads</button></div></div>`;
}
function cloudHtml() {
  const tab = S.cTab, live = upLive(), fail = UPQ.filter(u => u.state === 'fail');
  const tabs = [['up', 'Uploads', live.length], ['accts', 'Accounts', 0], ['backup', 'Backup plans', 0]];
  let body = '';
  if (tab === 'up') {
    const f = S.cFilter, keep = u => f === 'all' || (f === 'live' ? ['run', 'wait', 'pause'].includes(u.state) : u.state === f);
    const groups = ['nas', ...CLOUD.map(c => c.id)].map(a => [a, UPQ.filter(u => u.acct === a && keep(u))]).filter(g => g[1].length);
    body = `<div class="card cstat"><span class="cring" style="--p:${live.length ? Math.round(live.reduce((a, u) => a + u.pct, 0) / live.length) : 100}">${ic(live.length ? 'cloud_upload' : 'cloud_done')}</span><span class="t"><b>${live.length ? (S.upPaused ? 'Uploads paused' : `${live.length} uploading · ${sizeTxt(upLeft())} left`) : 'Everything is up to date'}</b><small>${live.length && !S.upPaused ? `${upSpeed().toFixed(1)} MB/s · done in ${etaTxt(upLeft())}` : 'New and changed files upload on their own'}${fail.length ? ` · <span class="warnc">${fail.length} need${fail.length > 1 ? '' : 's'} you</span>` : ''}</small></span>
      <button class="btn" data-x="uppauseall">${ic(S.upPaused ? 'play_arrow' : 'pause')} ${S.upPaused ? 'Resume all' : 'Pause all'}</button></div>
      <div class="cfil"><div class="seg2">${[['all', 'All'], ['live', 'In progress'], ['fail', 'Failed'], ['done', 'Done']].map(([k, l]) => `<button aria-pressed="${f === k}" data-x="cfil" data-arg="${k}">${l}</button>`).join('')}</div><span class="grow"></span>${fail.length ? `<button class="btn" data-x="upretryall">${ic('refresh')} Retry failed</button>` : ''}<button class="btn" data-x="upcleardone">${ic('clear_all')} Clear done</button></div>
      ${groups.length ? groups.map(([a, us]) => `<h5>${esc(acctName(a))}</h5><div class="card">${us.map(u => upRow(u, true)).join('')}</div>`).join('') : `<div class="card empty1">${ic('cloud_done')} Nothing here</div>`}`;
  } else if (tab === 'accts') {
    body = `<div class="cgrid">${CLOUD.map(c => { const a = S.cAdv[c.id]; return `<div class="card cacct">
      <div class="bkh">${ptile(c.prov, true)}<div class="t"><b>${esc(PROV[c.prov][0])} · ${esc(c.label)}</b><small>${esc(c.email)}</small></div><button class="btn" data-go='${JSON.stringify({dir: c.root.id})}'>${ic('folder_open')} Open</button></div>
      <div class="cuse"><span class="meter"><i style="width:${c.used / c.total * 100}%"></i></span><small>${c.used} GB of ${c.total >= 1024 ? c.total / 1024 + ' TB' : c.total + ' GB'} used</small></div>
      ${setRow('Keep files', c.mode === 'mirror' ? 'Every file is also on this computer' : 'Files download when you open them', `<select class="dd" data-x2="cmode" data-arg="${c.id}"><option value="ondemand" ${c.mode === 'ondemand' ? 'selected' : ''}>When opened</option><option value="mirror" ${c.mode === 'mirror' ? 'selected' : ''}>Always on this computer</option><option value="up" ${c.mode === 'up' ? 'selected' : ''}>Upload only</option></select>`)}
      <button class="adv" data-x="cadv" data-arg="${c.id}" aria-expanded="${!!a}">${ic(a ? 'expand_less' : 'expand_more')} Advanced</button>
      ${a ? `<div class="advb">${setRow('Folders to sync', 'Pick which cloud folders come to this computer', `<button class="btn" data-x="csel" data-arg="${c.id}">Choose…</button>`)}${setRow('Upload limit', '', `<select class="dd"><option>No limit</option><option>5 MB/s</option><option>1 MB/s</option><option>Only at night</option></select>`)}${setRow('Download limit', '', `<select class="dd"><option>No limit</option><option>10 MB/s</option></select>`)}${setRow('Skip files matching', 'One pattern per line', `<textarea class="inp mono" rows="2">node_modules/\n*.tmp\n~$*</textarea>`)}${setRow('When both sides changed', '', `<select class="dd"><option>Keep both copies</option><option>Newest wins</option><option>This computer wins</option><option>Cloud wins</option><option>Ask me</option></select>`)}${setRow('Encrypt before upload', 'Only FluidFiles can read the files in the cloud', sw('cenc.' + c.id, false))}${setRow('On metered networks', '', `<select class="dd"><option>Pause</option><option>Small files only</option><option>Keep going</option></select>`)}${setRow('Keep old versions', '', `<select class="dd"><option>Use the service’s setting</option><option>30 days</option><option>Forever</option></select>`)}${setRow('Command line', 'Use this account in scripts', `<code class="cli">fluidfiles cloud sync ${c.id}</code>`)}<div class="row2" style="justify-content:flex-start"><button class="btn" data-x="cverify" data-arg="${c.id}">${ic('fact_check')} Check all files</button><button class="btn" data-x="csignout" data-arg="${c.id}">${ic('logout')} Sign out</button></div></div>` : ''}
    </div>`; }).join('')}<button class="card cadd" data-x="caddacct">${ic('add_circle')}<b>Add an account</b><small>Google Drive, OneDrive, Dropbox, iCloud, S3, WebDAV and more</small></button></div>
    <h5>For every account</h5><div class="card set">${setRow('Show cloud accounts in the sidebar', '', sw('set.cside', S.set.cside ?? true))}${setRow('Upload at most', 'Files at the same time', `<select class="dd"><option>3</option><option>1</option><option>6</option><option>12</option></select>`)}${setRow('Speed limit', S.upLimit ? `${S.upLimit} MB/s` : 'No limit', `<select class="dd" data-x2="uplimit"><option value="0">No limit</option><option value="5" ${S.upLimit === 5 ? 'selected' : ''}>5 MB/s</option><option value="1" ${S.upLimit === 1 ? 'selected' : ''}>1 MB/s</option></select>`)}${setRow('Pause uploads on battery', '', sw('set.cbatt', S.set.cbatt ?? false))}${setRow('Free up space', 'Make files you haven’t opened in 30 days online-only', sw('set.cfree', S.set.cfree ?? false))}</div>`;
  } else body = `<div class="cbk">${backupHtml()}</div>`;
  return `<div class="apw cloudp"><div class="aph"><h2>Cloud and backup</h2><span class="grow"></span><button class="btn" data-x="caddacct">${ic('add')} Add account</button></div>
    <div class="ptabs ctabs">${tabs.map(([k, l, n]) => `<button aria-pressed="${tab === k}" data-x="ctab" data-arg="${k}">${l}${n ? ` <span class="badge">${n}</span>` : ''}</button>`).join('')}</div>${body}</div>`;
}
function addAcctDlg() {
  const d = S.dlg;
  if (d.step === 'sign') return `<div class="scrim dim" data-act="closedlg"><div class="dlg" data-stop><h3>${ptile(d.prov)} ${esc(PROV[d.prov][0])}</h3><p>${['s3', 'webdav', 'sftp'].includes(d.prov) ? 'Enter the server details.' : 'Your browser opens so you can sign in. FluidFiles never sees your password.'}</p>
    ${['s3', 'webdav', 'sftp'].includes(d.prov) ? `<input class="inp" placeholder="${d.prov === 's3' ? 'Endpoint, e.g. s3.us-west-004.backblazeb2.com' : d.prov === 'sftp' ? 'sftp://me@server' : 'https://cloud.example.com/remote.php/dav'}"><input class="inp" placeholder="${d.prov === 's3' ? 'Access key ID' : 'User name'}"><input class="inp" type="password" placeholder="${d.prov === 's3' ? 'Secret key' : 'Password'}">` : ''}
    ${['s3', 'webdav', 'sftp'].includes(d.prov) ? '' : `<div class="cpick"><small>Signed in as</small>${(d.prov === 'gdrive' || d.prov === 'dropbox' ? ['alex.rivera@gmail.com', 'alex.school@gmail.com'] : ['alex.rivera@northwind.com', 'alex.rivera@outlook.com']).map((m, i) => `<label class="pchk"><input type="radio" name="cem" value="${m}" ${i === 0 ? 'checked' : ''}> ${m}</label>`).join('')}<label class="pchk"><input type="radio" name="cem" value=""> Use another account…</label></div>`}<input class="inp" placeholder="Nickname in the sidebar (optional, e.g. School)" id="caname">
    <div class="row2"><button class="btn" data-x="caddacct">Back</button><button class="btn primary" data-x="caddgo" data-arg="${d.prov}">${['s3', 'webdav', 'sftp'].includes(d.prov) ? 'Connect' : 'Sign in'}</button></div></div></div>`;
  return `<div class="scrim dim" data-act="closedlg"><div class="dlg wide" data-stop><h3>Add an account</h3><p>Each account gets its own place in the sidebar. You can add the same service more than once.</p>
    <div class="pgrid">${Object.keys(PROV).map(p => `<button class="pcard" data-x="cprov" data-arg="${p}">${ptile(p, true)}<span>${esc(PROV[p][0])}</span></button>`).join('')}</div>
    <div class="row2"><button class="btn" data-act="closedlg">Cancel</button></div></div></div>`;
}
const appHtml145 = appHtml;
appHtml = function (pi) { return P(pi).loc.app === 'cloud' ? `<div class="apg" data-pane="${pi}">${cloudHtml()}</div>` : appHtml145(pi); };
const dlgHtml145 = dlgHtml;
dlgHtml = function () { return S.dlg?.kind === 'cacct' ? addAcctDlg() : dlgHtml145(); };
const menuHtml145 = menuHtml;
menuHtml = function () { if (S.menu?.kind === 'cloud') return cloudPop(); let h = menuHtml145(); const m = S.menu;
  if (h && m && m.kind === 'item' && [...P().sel].some(id => cloudOf(id))) h = h.replace(/(<button class="mi [^"]*" data-act="props")/, mi('cpin', 'download_for_offline', 'Always keep on this device') + mi('cfree', 'cloud', 'Free up space') + mi('clink', 'link', 'Copy share link') + mi('cweb', 'open_in_new', 'Open in browser') + '<hr>$1');
  return h; };
const sidebar145 = sidebar;
sidebar = function () {
  let h = sidebar145();
  if (!(S.set.cside ?? true)) return h;
  const live = upLive().length;
  const sec = `<div class="sh shx">Cloud and backup<button class="shbtn on" data-act="cloudpop" title="Uploads">${ic(live ? 'cloud_sync' : 'cloud_done')}</button></div>`
    + sideItem({app: 'cloud'}, 'Uploads and backup', ic('cloud_upload'), live ? `<span class="badge">${live}</span>` : PLANS.some(b => b.state === 'warn') ? '<span class="dot warn" title="A backup needs attention"></span>' : '')
    + CLOUD.map(c => { const o = S.cOpen[c.id], cur = P().loc.dir && cloudOf(P().loc.dir) === c;
      return `<div class="cgrp ${o ? 'open' : ''}"><button class="si cacc1 ${cur && !o ? 'curp' : ''}" aria-current="${P().loc.dir === c.root.id}" data-go='${JSON.stringify({dir: c.root.id})}' data-drop="dir:${c.root.id}" title="${esc(PROV[c.prov][0])} · ${esc(c.label)} · ${esc(c.email)}">${ptile(c.prov)}<span class="n">${esc(c.label === 'Personal' || c.label === 'Work' || !c.label ? PROV[c.prov][0].split(' (')[0] : c.label)}<small>${esc(c.email)}</small></span><span class="chev" data-x="cfold" data-arg="${c.id}" title="${o ? 'Fold' : 'Unfold'}">${ic('chevron_right')}</span></button>${o ? `<div class="ckids">${c.root.kids.filter(k => k.dir).map(k => sideItem({dir: k.id}, k.name, ic(k.name === 'Shared with me' || k.name === 'Shared' ? 'folder_shared' : k.name === 'Computers' ? 'devices' : 'folder'), '', 'dir:' + k.id, 'ck')).join('')}</div>` : ''}</div>`; }).join('')
    + `<button class="si" data-x="caddacct">${ic('add')}<span class="n">Add account</span></button>`;
  return h.replace(/<div class="sh[^"]*">Drives/, m => sec + m);
};
x = (x145 => function (action, arg, el, e) {
  const u = UPQ.find(q => q.id === arg);
  switch (action) {
    case 'cfold': e?.stopPropagation?.(); e?.preventDefault?.(); S.cOpen[arg] = !S.cOpen[arg]; return;
    case 'cgo': S.menu = null; S.cTab = arg; go({app: 'cloud'}); return;
    case 'cgoacct': S.menu = null; go({dir: CLOUD.find(c => c.id === arg).root.id}); return;
    case 'ctab': S.cTab = arg; return;
    case 'cfil': S.cFilter = arg; return;
    case 'cadv': S.cAdv[arg] = !S.cAdv[arg]; return;
    case 'uppause': if (u) u.state = u.state === 'pause' ? 'run' : 'pause'; return;
    case 'uppauseall': S.upPaused = !S.upPaused; toast(S.upPaused ? 'Uploads paused' : 'Uploads resumed'); return;
    case 'upretry': if (u) { u.state = 'wait'; u.pct = 0; } return;
    case 'upretryall': UPQ.forEach(q => { if (q.state === 'fail') { q.state = 'wait'; q.pct = 0; } }); return;
    case 'uptop': { const i = UPQ.indexOf(u); UPQ.splice(i, 1); UPQ.unshift(u); if (u.state === 'wait') u.state = 'run'; toast(`${u.file} uploads next`); return; }
    case 'upcancel': UPQ.splice(UPQ.indexOf(u), 1); toast('Upload cancelled'); return;
    case 'upcleardone': for (let i = UPQ.length - 1; i >= 0; i--) if (UPQ[i].state === 'done') UPQ.splice(i, 1); return;
    case 'upshow': S.menu = null; if (arg === 'nas') go({dir: nas.id}); else go({dir: CLOUD.find(c => c.id === arg).root.id}); return;
    case 'caddacct': S.menu = null; S.dlg = {kind: 'cacct'}; return;
    case 'cprov': if (arg === 'rclone') { S.dlg = null; toast('Found 3 remotes in rclone.conf: added b2-photos, gdrive-work and nextcloud'); return; } S.dlg = {kind: 'cacct', step: 'sign', prov: arg}; return;
    case 'caddgo': { const label = (document.getElementById('caname')?.value || '').trim() || 'Personal', email = desk.querySelector('input[name=cem]:checked')?.value || (document.querySelector('.dlg .inp[placeholder*="User"],.dlg .inp[placeholder*="Access"]')?.value) || 'alex.new@gmail.com'; const id = 'c' + Date.now(); CLOUD.push({id, prov: arg, label, email, used: 0.2, total: 15, mode: 'ondemand', root: cloudRoot(PROV[arg][0].split(' (')[0], [D('Files', [])])}); S.cOpen[id] = true; S.dlg = null; toast(`${PROV[arg][0]} · ${email} added`); return; }
    case 'cverify': toast('Checking every file against the cloud… all 1,284 match'); return;
    case 'csignout': { const i = CLOUD.findIndex(c => c.id === arg); const c = CLOUD[i]; CLOUD.splice(i, 1); toast(`Signed out of ${c.email} on ${PROV[c.prov][0]} · files stay in the cloud`); return; }
    case 'csel': toast('Choose folders: pick which cloud folders sync to this computer'); return;
  }
  return x145(action, arg, el, e);
})(x);
desk.addEventListener('change', e => { const t = e.target; if (t.dataset?.x2 === 'cmode') { CLOUD.find(c => c.id === t.dataset.arg).mode = t.value; render(); } if (t.dataset?.x2 === 'uplimit') { S.upLimit = +t.value; render(); } });
const act145 = act;
act = function (a, e) {
  if (a === 'cloudpop') { const bt = e?.target?.closest?.('button'), br = bt?.getBoundingClientRect(), dr = desk.getBoundingClientRect(), sc = dr.width / desk.offsetWidth || 1; S.menu = {kind: 'cloud', x: br ? Math.max(8, Math.min((br.left - dr.left) / sc - 160, desk.clientWidth - 350)) : 300, y: br ? (br.bottom - dr.top) / sc + 4 : 90}; return; }
  if (['cpin', 'cfree', 'clink', 'cweb'].includes(a)) { const n = [...P().sel].length; S.menu = null; toast({cpin: `${n} item${n > 1 ? 's' : ''} will stay on this device`, cfree: `${n} item${n > 1 ? 's are' : ' is'} now online-only`, clink: 'Share link copied', cweb: 'Opened in your browser'}[a]); if (a === 'cpin') [...P().sel].forEach(id => { node(id).pin = true; }); if (a === 'cfree') [...P().sel].forEach(id => { node(id).pin = false; }); return; }
  return act145(a, e);
};
// cloud status on each file: online-only, on this device, uploading
const icon145 = icon;
icon = function (n, size = 'sm') {
  const h = icon145(n, size); if (n.dir || !cloudOf(n.id)) return h;
  const upl = UPQ.find(u => u.file === n.name && ['run', 'wait'].includes(u.state));
  const s = upl ? ['sync', 'Uploading', 'var(--acc)'] : n.pin ? ['check_circle', 'Always on this device', '#2fa36b'] : n.mb > 50 ? ['cloud', 'Online-only', 'var(--mut)'] : ['check_circle', 'On this device', 'var(--mut)'];
  return h.replace(/<\/span>$/, `<span class="cst" title="${s[1]}" style="color:${s[2]}">${ic(s[0], 'f')}</span></span>`);
};
// toolbar button next to transfers, and a Cloud tab on phones
const render145 = render;
render = function () {
  render145();
  const cb = desk.querySelector('.cmdbar'); if (cb && (S.tbShow.cloudpop ?? true)) { const at = cb.querySelector('[data-act=xfpop]') || cb.querySelector('[data-act=sortmenu]'); at?.insertAdjacentHTML(at.dataset.act === 'xfpop' ? 'afterend' : 'beforebegin', cloudBtn()); }
  const bn = desk.querySelector('.bnav'); if (bn && !bn.querySelector('[data-cl]')) { const st = bn.querySelector('[data-go*="settings"]'); const cur = P().loc.app === 'cloud'; st?.insertAdjacentHTML('beforebegin', `<button data-cl data-go='{"app":"cloud"}' aria-current="${cur}">${ic('cloud', cur ? 'f' : '')}<span>Cloud</span>${upLive().length ? '<span class="pdot"></span>' : ''}</button>`); }
};

/* ---- draft 14.6: Cloud and backup is one simple list; details open on their own page ---- */
S.cView = null; S.cShowDone = false;
function cloudHub() {
  const live = upLive(), fail = UPQ.filter(u => u.state === 'fail'), done = UPQ.filter(u => u.state === 'done');
  const rows = UPQ.filter(u => u.state !== 'done' || S.cShowDone).sort((a, b) => ({run: 0, pause: 1, fail: 2, wait: 3, done: 4})[a.state] - ({run: 0, pause: 1, fail: 2, wait: 3, done: 4})[b.state]);
  const gb = c => c.total >= 1024 ? c.total / 1024 + ' TB' : c.total + ' GB';
  return `<div class="card cstat"><span class="cring" style="--p:${live.length ? Math.round(live.reduce((a, u) => a + u.pct, 0) / live.length) : 100}">${ic(live.length ? 'cloud_upload' : 'cloud_done')}</span><span class="t"><b>${live.length ? (S.upPaused ? 'Uploads paused' : `${live.length} uploading · ${sizeTxt(upLeft())} left`) : 'Everything is up to date'}</b><small>${live.length && !S.upPaused ? `${upSpeed().toFixed(1)} MB/s · done in ${etaTxt(upLeft())}` : 'New and changed files upload on their own'}${fail.length ? ` · <span class="warnc">${fail.length} need${fail.length > 1 ? '' : 's'} you</span>` : ''}</small></span>${live.length ? `<button class="btn" data-x="uppauseall">${ic(S.upPaused ? 'play_arrow' : 'pause')} ${S.upPaused ? 'Resume' : 'Pause'}</button>` : ''}</div>
    <div class="h5r"><h5>Accounts</h5></div>
    <div class="card">${CLOUD.map(c => `<button class="lrow" data-x="copen" data-arg="${c.id}">${ptile(c.prov, true)}<span class="t"><b>${esc(PROV[c.prov][0].split(' (')[0])}${c.label && !['Personal', 'Work'].includes(c.label) ? ' · ' + esc(c.label) : ''}</b><small>${esc(c.email)}</small></span><span class="lmeta"><span class="meter"><i style="width:${c.used / c.total * 100}%"></i></span><small>${c.used} GB of ${gb(c)}</small></span>${ic('chevron_right')}</button>`).join('')}<button class="lrow add" data-x="caddacct"><span class="ptile lg addt">${ic('add')}</span><span class="t"><b>Add account</b><small>Google Drive, OneDrive, Dropbox, iCloud, S3, WebDAV…</small></span></button></div>
    <div class="h5r"><h5>Uploads</h5><span class="grow"></span>${fail.length ? `<button class="lnk" data-x="upretryall">Retry failed</button>` : ''}${done.length ? `<button class="lnk" data-x="cdone">${S.cShowDone ? 'Hide finished' : `Show finished (${done.length})`}</button>` : ''}</div>
    <div class="card">${rows.length ? rows.map(u => upRow(u, true)).join('') : `<div class="empty1">${ic('cloud_done')} Nothing uploading</div>`}</div>
    <div class="h5r"><h5>Backup plans</h5></div>
    <div class="card">${PLANS.map(b => { const r = S.bk.running[b.id]; return `<button class="lrow" data-x="cplan" data-arg="${b.id}"><span class="xav" style="background:${b.state === 'warn' ? '#d38b1f' : '#2fa36b'}">${ic(b.fromIcon)}</span><span class="t"><b>${esc(b.name)}</b><small>${r ? 'Backing up… ' + Math.floor(r.pct) + '%' : `${b.state === 'warn' ? '<span class="warnc">Last backup ' + ago(b.last) + '</span>' : 'Backed up ' + ago(b.last)} · to ${esc(b.to)}`}</small></span>${ic('chevron_right')}</button>`; }).join('')}<button class="lrow add" data-x="newplan"><span class="xav addt">${ic('add')}</span><span class="t"><b>New backup</b><small>Pick what, where and when</small></span></button></div>
    <div class="card" style="margin-top:14px"><button class="lrow" data-x="cview" data-arg="set">${ic('tune', 'li')}<span class="t"><b>Upload settings</b><small>Speed limit, files at once, battery, free up space</small></span>${ic('chevron_right')}</button></div>`;
}
function cloudAcct(c) {
  return `<div class="card cacct">
      <div class="bkh">${ptile(c.prov, true)}<div class="t"><b>${esc(PROV[c.prov][0])}</b><small>${esc(c.email)}</small></div><button class="btn" data-go='${JSON.stringify({dir: c.root.id})}'>${ic('folder_open')} Open</button></div>
      <div class="cuse"><span class="meter"><i style="width:${c.used / c.total * 100}%"></i></span><small>${c.used} GB of ${c.total >= 1024 ? c.total / 1024 + ' TB' : c.total + ' GB'} used</small></div></div>
    <div class="card set">${setRow('Nickname', 'Shown in the sidebar', `<input class="inp" style="max-width:180px" value="${esc(c.label || '')}" data-x2="cnick" data-arg="${c.id}">`)}${setRow('Keep files', c.mode === 'mirror' ? 'Every file is also on this computer' : c.mode === 'up' ? 'Only sends files up, never downloads' : 'Files download when you open them', `<select class="dd" data-x2="cmode" data-arg="${c.id}"><option value="ondemand" ${c.mode === 'ondemand' ? 'selected' : ''}>When opened</option><option value="mirror" ${c.mode === 'mirror' ? 'selected' : ''}>Always on this computer</option><option value="up" ${c.mode === 'up' ? 'selected' : ''}>Upload only</option></select>`)}${setRow('Folders to sync', 'Pick which cloud folders come to this computer', `<button class="btn" data-x="csel" data-arg="${c.id}">Choose…</button>`)}</div>
    <button class="adv" data-x="cadv" data-arg="${c.id}" aria-expanded="${!!S.cAdv[c.id]}">${ic(S.cAdv[c.id] ? 'expand_less' : 'expand_more')} Advanced</button>
    ${S.cAdv[c.id] ? `<div class="card set">${setRow('Upload limit', '', `<select class="dd"><option>No limit</option><option>5 MB/s</option><option>1 MB/s</option><option>Only at night</option></select>`)}${setRow('Download limit', '', `<select class="dd"><option>No limit</option><option>10 MB/s</option></select>`)}${setRow('Skip files matching', 'One pattern per line', `<textarea class="inp mono" rows="2">node_modules/\n*.tmp\n~$*</textarea>`)}${setRow('When both sides changed', '', `<select class="dd"><option>Keep both copies</option><option>Newest wins</option><option>This computer wins</option><option>Cloud wins</option><option>Ask me</option></select>`)}${setRow('Encrypt before upload', 'Only FluidFiles can read the files in the cloud', sw('cenc.' + c.id, false))}${setRow('On metered networks', '', `<select class="dd"><option>Pause</option><option>Small files only</option><option>Keep going</option></select>`)}${setRow('Keep old versions', '', `<select class="dd"><option>Use the service’s setting</option><option>30 days</option><option>Forever</option></select>`)}${setRow('Command line', 'Use this account in scripts', `<code class="cli">fluidfiles cloud sync ${c.id}</code>`)}</div>` : ''}
    <div class="row2" style="justify-content:flex-start;margin-top:12px"><button class="btn" data-x="cverify" data-arg="${c.id}">${ic('fact_check')} Check all files</button><button class="btn" data-x="csignout" data-arg="${c.id}">${ic('logout')} Sign out</button></div>`;
}
function cloudSet() {
  return `<div class="card set">${setRow('Show cloud accounts in the sidebar', '', sw('set.cside', S.set.cside ?? true))}${setRow('Upload at most', 'Files at the same time', `<select class="dd"><option>3</option><option>1</option><option>6</option><option>12</option></select>`)}${setRow('Speed limit', S.upLimit ? `${S.upLimit} MB/s` : 'No limit', `<select class="dd" data-x2="uplimit"><option value="0">No limit</option><option value="5" ${S.upLimit === 5 ? 'selected' : ''}>5 MB/s</option><option value="1" ${S.upLimit === 1 ? 'selected' : ''}>1 MB/s</option></select>`)}${setRow('Pause uploads on battery', '', sw('set.cbatt', S.set.cbatt ?? false))}${setRow('Free up space', 'Make files you haven’t opened in 30 days online-only', sw('set.cfree', S.set.cfree ?? false))}</div>`;
}
cloudHtml = function () {
  const v = S.cView, back = `<button class="setback" data-x="cview" data-arg="">${ic('arrow_back')} Cloud and backup</button>`;
  if (v && v.acct) { const c = CLOUD.find(q => q.id === v.acct); if (c) return `<div class="apw cloudp">${back}<h2 class="ch2">${esc(PROV[c.prov][0].split(' (')[0])}${c.label ? ' · ' + esc(c.label) : ''}</h2>${cloudAcct(c)}</div>`; }
  if (v === 'set') return `<div class="apw cloudp">${back}<h2 class="ch2">Upload settings</h2>${cloudSet()}</div>`;
  if (v === 'plan') return `<div class="apw cloudp">${back}<div class="cbk">${backupHtml()}</div></div>`;
  return `<div class="apw cloudp"><div class="aph"><h2>Cloud and backup</h2></div>${cloudHub()}</div>`;
};
x = (x146 => function (action, arg, el, e) {
  switch (action) {
    case 'copen': S.cView = {acct: arg}; return;
    case 'cview': S.cView = arg || null; return;
    case 'cplan': S.bk.sel = arg; S.bk.restore = null; S.cView = 'plan'; return;
    case 'cdone': S.cShowDone = !S.cShowDone; return;
    case 'cgo': S.menu = null; S.cView = arg === 'accts' ? 'set' : null; go({app: 'cloud'}); return;
    case 'csignout': { const r = x146(action, arg, el, e); S.cView = null; return r; }
  }
  return x146(action, arg, el, e);
})(x);
desk.addEventListener('change', e => { const t = e.target; if (t.dataset?.x2 === 'cnick') { CLOUD.find(c => c.id === t.dataset.arg).label = t.value.trim(); render(); } });
const go146 = go;
go = function (loc, pi) { if (loc && loc.app === 'cloud' && !sameLoc(P(pi ?? T().active).loc, loc)) S.cView = S.cView && S.cView.keep ? S.cView : null; return go146(loc, pi); };

/* ---- Draft 14.7: updates from inside the app, like Fluid Music and Fluid Library ---- */
let updTimer;
function updDlg() {
  const d = S.dlg, bar = `<div style="height:6px;border-radius:4px;background:var(--line, #8884);overflow:hidden;margin:12px 0"><div style="height:100%;width:${d.pct || 0}%;background:var(--acc, #0a84ff)"></div></div>`;
  const [title, body, foot] = {
    found: ['Update available', `<p>FluidFiles 0.4.0 is out. You have 0.3.0.</p><b>What’s new</b><ul><li>Updates install from inside the app</li><li>Faster copies between drives</li></ul><p>It’s downloaded and checked first. Then FluidFiles closes and opens again by itself.</p>`,
      `<button class="btn" data-x="updclose">Later</button><button class="btn primary" data-x="upd" data-arg="busy">Update</button>`],
    busy: ['Updating to 0.4.0', `<p>Downloading… ${d.pct || 0}%</p>${bar}`, `<button class="btn" data-x="updclose">Cancel</button>`],
    install: ['Installing 0.4.0', `<p>FluidFiles closes and opens again by itself.</p>${bar}`, ''],
  }[d.step];
  return `<div class="scrim dim" data-x="updclose"><div class="dlg" data-stop><h3>${title}</h3>${body}<div class="row2">${foot}</div></div></div>`;
}
const dlgHtml147 = dlgHtml;
dlgHtml = function () { return S.dlg?.kind === 'upd' ? updDlg() : dlgHtml147(); };
x = (x147 => function (action, arg, el, e) {
  if (action === 'updclose') { clearInterval(updTimer); S.dlg = null; render(); return; }
  if (action !== 'upd') return x147(action, arg, el, e);
  clearInterval(updTimer);
  S.dlg = {kind: 'upd', step: arg, pct: 0};
  if (arg === 'busy') updTimer = setInterval(() => {
    if (S.dlg?.kind !== 'upd') return clearInterval(updTimer);
    S.dlg.pct = Math.min(100, S.dlg.pct + 10);
    if (S.dlg.pct === 100) {
      if (S.dlg.step === 'install') { clearInterval(updTimer); S.dlg = null; toast('Updated to 0.4.0'); render(); return; }
      S.dlg.step = 'install'; S.dlg.pct = 40;
    }
    render();
  }, 250);
  render();
})(x);

/* ================================================================ draft 15: what Rusty Files has and FluidFiles hasn't */
Object.assign(S, {shelf: [], shelfOpen: false, vtabs: false, cards: '', branch: 'main', gitDone: false, qsearch: null, spaces: {'Taxes': 3, 'Holiday video': 2}, verify: true, speed: 'Full speed', order: 'Same time'});
const GITC = {M: ['Changed', '#ff9f0a'], A: ['New', '#30d158'], C: ['Conflict', '#ff453a']};
const gitOf = n => S.gitDone ? null : ({'Quarterly report.docx': 'M', 'api-spec.yaml': 'A', 'Sales 2026.csv': 'M'})[n.name];
const isRepo = loc => loc.dir && node(loc.dir)?.name === 'Work';
const btn15 = (a, g, l, c = '') => `<button class="btn ${c}" data-x="${a}" data-arg="${esc(g)}">${l}</button>`;
const box15 = (i, t, body, foot) => `<div class="scrim dim" data-act="closedlg"><div class="dlg wide" data-stop><h3>${ic(i)} ${t}</h3>${body}<div class="row2">${foot}</div></div></div>`;
const close15 = '<button class="btn" data-act="closedlg">Close</button>', cancel15 = '<button class="btn" data-act="closedlg">Cancel</button>';
const chips15 = (k, l) => `<div class="opts">${l.map(v => `<button class="chip" data-x="pick15" data-arg="${k}:${v}" aria-pressed="${S.dlg[k] === v}">${v}</button>`).join('')}</div>`;

const DLG15 = {
  git: () => box15('account_tree', 'Changes in Work', S.gitDone ? `<p>Everything is saved on <b>${S.branch}</b>.</p>` : `<p>3 files changed on <b>${S.branch}</b>. Tick what belongs in this commit.</p>
    <div class="card">${[['Quarterly report.docx', 'M'], ['Sales 2026.csv', 'M'], ['api-spec.yaml', 'A']].map(([n, k]) => `<label class="xrow"><input type="checkbox" checked><span class="t"><b>${n}</b></span><small style="color:${GITC[k][1]}">${GITC[k][0]}</small></label>`).join('')}</div>
    <label class="rl"><span>What changed</span><input class="inp" id="gmsg" value="Update the December numbers"></label>`,
    `${close15}${btn15('git15', 'Pulled. 2 new commits', 'Pull')}${btn15('git15', 'Pushed to origin', 'Push')}${S.gitDone ? '' : btn15('git15', 'commit', 'Commit', 'primary')}`),
  branch: () => box15('fork_right', 'Switch branch', `<div class="card">${['main', 'december-report', 'new-logo'].map(b => `<button class="lrow" data-x="branch15" data-arg="${b}">${ic(b === S.branch ? 'radio_button_checked' : 'radio_button_unchecked')}<span class="t"><b>${b}</b></span></button>`).join('')}</div>`, `${close15}${btn15('git15', 'Name the new branch', 'New branch…')}`),
  spaces: () => box15('workspaces', 'Workspaces', `<p>A workspace is a set of tabs you open together. This window has ${S.tabs.length} tab${S.tabs.length > 1 ? 's' : ''}.</p>
    <div class="card">${Object.entries(S.spaces).map(([n, c]) => `<div class="xrow"><span class="t"><b>${esc(n)}</b><small>${c} tabs</small></span>${btn15('space15', n, 'Open')}<button class="tb" data-x="spacedel" data-arg="${esc(n)}" title="Remove">${ic('close')}</button></div>`).join('')}</div>
    <label class="rl"><span>Name</span><input class="inp" id="spname" placeholder="Name for the tabs that are open"></label>`, `${close15}${btn15('spacesave', '', 'Save these tabs', 'primary')}`),
  busy: () => box15('lock_clock', '“Budget.xlsx” is in use', `<p>It can’t be moved while a program has it open.</p><div class="card">${[['LibreOffice Calc', 'Opened it 40 minutes ago'], ['Dropbox', 'Uploading it']].map(([a, d]) => `<div class="xrow">${ic('apps')}<span class="t"><b>${a}</b><small>${d}</small></span>${btn15('done15', 'Asked ' + a + ' to close', 'Ask it to close')}</div>`).join('')}</div>`, `${cancel15}${btn15('done15', 'Skipped', 'Skip')}${btn15('done15', 'Moved', 'Try again', 'primary')}`),
  arcedit: () => box15('folder_zip', 'Change “Trip photos.zip”?', `<p>You added 2 files and removed 1. The archive is written again and the old one goes to the Trash.</p><div class="card">${[['add', 'IMG_2201.jpg'], ['add', 'IMG_2202.jpg'], ['remove', 'blurry.jpg']].map(([i, n]) => `<div class="xrow">${ic(i)}<span class="t"><b>${n}</b></span></div>`).join('')}</div>`, `${btn15('done15', 'Left as it was', 'Throw changes away')}${btn15('done15', 'Archive saved', 'Save archive', 'primary')}`),
  many: () => box15('create_new_folder', 'New folders from a list', `<p>One name on each line. A slash makes a folder inside.</p><textarea class="inp ta" id="many15" rows="6">2027/January
2027/February
2027/March
Receipts</textarea>`, `${cancel15}${btn15('done15', 'Made 5 folders', 'Make folders', 'primary')}`),
  conv15: () => box15('sync_alt', 'Convert ' + (P().sel.size || 3) + ' files', `<p>To</p>${chips15('to', ['JPG', 'PNG', 'WebP', 'PDF, one file'])}<p>Size</p>${chips15('size', ['As it is', 'Up to 2048 px', 'Up to 1080 px'])}<p>Quality</p>${chips15('q', ['Best', 'Good', 'Small files'])}<div class="opts"><label class="chip lab"><input type="checkbox" checked> Keep the originals</label><label class="chip lab"><input type="checkbox"> Remove location</label></div><p class="mut">Pictures and PDFs are converted by FluidFiles. Video and sound need FFmpeg, which it finds or offers to download.</p>`, `${cancel15}${btn15('done15', 'Converted. The new files are beside the old ones', 'Convert', 'primary')}`),
};
const dlgHtml15 = dlgHtml;
dlgHtml = function () { return DLG15[S.dlg?.kind] ? DLG15[S.dlg.kind]() : dlgHtml15(); };

// Alt+Space from any program: a small search window over everything
function qsHtml() {
  const q = S.qsearch.toLowerCase(), l = q ? allNodes([home.id, pixel.id, nas.id]).filter(n => n.name.toLowerCase().includes(q)).slice(0, 7) : [];
  const sum = /^[\d\s.+*/()-]+$/.test(q) && /\d\s*[-+*/]\s*\d/.test(q) ? (() => { try { return Function('return ' + q)(); } catch { return null; } })() : null;
  return `<div class="scrim dim" data-x="qsclose"><div class="qs15" data-stop><label>${ic('search')}<input id="qs15" value="${esc(S.qsearch)}" placeholder="Find any file, folder or command, or type a sum" aria-label="Quick search"></label>
    ${sum != null ? `<div class="lrow">${ic('calculate')}<span class="t"><b>${sum}</b><small>Enter copies it</small></span></div>` : ''}${l.map(n => `<button class="lrow" data-x="qsopen" data-arg="${n.id}">${icon(n)}<span class="t"><b>${esc(n.name)}</b><small>${esc(pathTo(n.id).slice(0, -1).map(i => node(i).name).join(' › '))}</small></span></button>`).join('')}
    ${q ? '' : `<small class="mut">Last searches: ${['lease', 'IMG_22', '12*49'].map(t => `<button class="lnk" data-x="qsset" data-arg="${t}">${t}</button>`).join(' ')}</small>`}</div></div>`;
}
function shelfHtml() {
  if (!S.shelfOpen) return '';
  return `<div class="shelf15"><div class="sh15"><b>Shelf</b><small>${S.shelf.length ? S.shelf.length + ' item' + (S.shelf.length > 1 ? 's' : '') : 'Collect files from any folder, then put them all in one place'}</small><span class="grow"></span>${S.shelf.length ? `${btn15('shelfput', 'copy', 'Copy here')}${btn15('shelfput', 'move', 'Move here', 'primary')}${btn15('shelfclear', '', 'Clear')}` : ''}<button class="tb" data-x="shelf15" title="Close the shelf">${ic('close')}</button></div>
    <div class="si15">${S.shelf.map(id => { const n = node(id); return n ? `<span class="chip15">${icon(n)}<span>${esc(n.name)}</span><button data-x="shelfdrop" data-arg="${id}" title="Take off the shelf">${ic('close')}</button></span>` : ''; }).join('')}</div></div>`;
}
const listHtml15 = listHtml;
listHtml = function (pi) {
  const loc = P(pi).loc;
  if (!S.cards || !loc.dir) return listHtml15(pi);
  const items = itemsAt(loc), sel = P(pi).sel, at = n => `data-id="${n.id}" draggable="true" class="${sel.has(n.id) ? 'sel' : ''}"`;
  if (S.cards === 'photos') {
    const l = items.filter(n => ['image', 'video'].includes(kindOf(n.name)) && !n.dir), by = new Map();
    l.sort((a, b) => b.mtime - a.mtime).forEach(n => { const k = new Date(n.mtime).toLocaleString('en-US', {month: 'long', year: 'numeric'}); by.set(k, [...by.get(k) || [], n]); });
    return `<div class="list ph15">${[...by].map(([k, l]) => `<h5>${k}</h5><div>${l.map(n => `<div ${at(n)} style="--h:${hue(n.name)};flex-grow:${1 + n.id % 3}" title="${esc(n.name)}"></div>`).join('')}</div>`).join('') || '<div class="empty1">No photos or videos in this folder</div>'}</div>`;
  }
  return `<div class="list ca15">${items.map(n => `<div ${at(n)}>${icon(n, 'lg')}<span class="t"><b>${esc(n.name)}</b><small>${n.dir ? n.kids.length + ' items' : KNAME[kindOf(n.name)] + ' · ' + sizeTxt(n.mb)}</small><small>${dateTxt(n.mtime)}</small></span></div>`).join('')}</div>`;
};
const qlHtml15 = qlHtml;
qlHtml = function () {
  const n = node(S.ql.id), k = n && !n.dir ? kindOf(n.name) : ''; let h = qlHtml15();
  const pg = S.ql.pg || 1, tool = (...b) => `<div class="qt15">${b.join('')}</div>`, b = (a, i, t) => `<button class="tb" data-x="${a}" title="${t}">${ic(i)}</button>`;
  const t = k === 'pdf' ? tool(b('pgup', 'chevron_left', 'Page before'), `<span>Page ${pg} of 6</span>`, b('pgdn', 'chevron_right', 'Next page'), b('qz', 'zoom_in', 'Bigger'), b('qz', 'search', 'Find in the document'))
    : k === 'video' || k === 'audio' ? tool(b('qplay', S.ql.play ? 'pause' : 'play_arrow', 'Play or pause'), `<span class="meter"><i style="width:${S.ql.play ? 46 : 34}%"></i></span>`, `<span>${S.ql.play ? '2:04' : '1:32'} / 4:31</span>`, b('qz', 'volume_up', 'Sound'), b('qz', 'fullscreen', 'Fill the screen')) : '';
  return t ? h.replace('<small class="mut" style="text-align:center">', t + '<small class="mut" style="text-align:center">') : h;
};
const settingsHtml15 = settingsHtml;
settingsHtml = function () {
  let h = settingsHtml15(); const sec = S.setSec || 'features';
  h = h.replace(/(<button aria-current="[^"]*" data-x="setsec" data-arg="integr">)/, `<button aria-current="${sec === 'copy'}" data-x="setsec" data-arg="copy">${ic('file_copy')}Copying</button>$1`);
  if (sec !== 'copy') return h;
  const pick = (k, l) => `<select class="dd" data-s15="${k}">${l.map(v => `<option ${S[k] === v ? 'selected' : ''}>${v}</option>`).join('')}</select>`;
  return h.replace(/<div class="apw"><div class="aph"><h2>[^]*$/, `<div class="apw"><div class="aph"><h2>Copying</h2></div><div class="card set">
    ${setRow('Check every copy', 'Reads it back and compares it with the original. Takes about twice as long.', sw('verify', S.verify))}
    ${setRow('Speed limit', 'Leaves room for other programs', pick('speed', ['Full speed', '100 MB a second', '20 MB a second', '5 MB a second']))}
    ${setRow('Several copies', 'One after another is faster on hard disks', pick('order', ['Same time', 'One after another']))}
    ${setRow('Go on after a restart', 'A copy that was cut off starts again where it stopped', sw('set.resume', S.set.resume ?? true))}
    ${setRow('Ask before moving to the Trash', '', sw('set.askTrash', S.set.askTrash ?? false))}</div></div></div>`);
};
desk.addEventListener('change', e => { const k = e.target.dataset?.s15; if (k) { S[k] = e.target.value; toast('Saved'); render(); } });

const menuHtml15 = menuHtml;
menuHtml = function () {
  let h = menuHtml15(); const m = S.menu; if (!h || !m) return h;
  const add = (after, s) => { const at = h.lastIndexOf('</div>'); h = after ? h.replace(after, s + after) : h.slice(0, at) + s + h.slice(at); };
  if (m.kind === 'view') add('', '<hr>' + mi('v15-cards', S.cards === 'cards' ? 'check' : 'blank', 'Cards') + mi('v15-photos', S.cards === 'photos' ? 'check' : 'blank', 'Photos by month') + mi('vtabs', S.vtabs ? 'check' : 'blank', 'Tabs at the side') + mi('shelf', S.shelfOpen ? 'check' : 'blank', 'Shelf'));
  if (m.kind === 'new') add('', mi('many', 'format_list_bulleted_add', 'Folders from a list…'));
  if (m.kind === 'tab') add('', '<hr>' + mi('spaces', 'workspaces', 'Workspaces…'));
  if (m.kind === 'more') add('', '<hr>' + mi('spaces', 'workspaces', 'Workspaces…') + mi('qs', 'manage_search', 'Quick search', 'Alt+Space'));
  if (m.kind === 'item') add('<button class="mi " data-act="copypath"', mi('toshelf', 'shelves', 'Add to the shelf') + (isRepo(P().loc) ? mi('git', 'account_tree', 'Commit…') : ''));
  return h;
};
const act15 = act;
act = function (a, e) {
  const show = {many: 'many', spaces: 'spaces', git: 'git'};
  if (show[a]) { S.menu = null; S.dlg = {kind: show[a]}; return; }
  if (a.startsWith('v15-')) { const v = a.slice(4); S.cards = S.cards === v ? '' : v; S.menu = null; return; }
  if (a.startsWith('mode-')) S.cards = '';
  if (a === 'vtabs') { S.vtabs = !S.vtabs; S.menu = null; return; }
  if (a === 'shelf') { S.shelfOpen = !S.shelfOpen; S.menu = null; return; }
  if (a === 'toshelf') { S.shelf = [...new Set([...S.shelf, ...P().sel])]; S.shelfOpen = true; S.menu = null; return; }
  if (a === 'qs') { S.qsearch = ''; S.menu = null; return; }
  return act15(a, e);
};
const work15 = () => findIn(docs, 'Work').id;
const SHOW15 = {
  Shelf: () => { go({dir: downloads}); S.cards = ''; S.shelf = [findIn(pics, 'IMG_2201.jpg').id, findIn(docs, 'Budget.xlsx').id]; S.shelfOpen = true; },
  Cards: () => { go({dir: docs}); S.cards = 'cards'; }, Photos: () => { go({dir: pics}); S.cards = 'photos'; },
  Git: () => { go({dir: work15()}); S.cards = ''; S.gitDone = false; }, 'Quick search': () => { S.qsearch = 'img'; },
  Workspaces: () => { S.dlg = {kind: 'spaces'}; }, 'Tabs at the side': () => { S.vtabs = !S.vtabs; if (S.tabs.length < 3) S.tabs.push({panes: [pane({dir: pics})], active: 0}, {panes: [pane({dir: downloads})], active: 0}); },
  Copying: () => { S.setSec = 'copy'; go({app: 'settings'}); }, 'Preview a PDF': () => { go({dir: docs}); S.cards = ''; S.ql = {id: findIn(docs, 'Lease agreement.pdf').id}; },
  'Play in Quick Look': () => { const v = kids(home.id).find(k => k.name === 'Videos'); go({dir: v.id}); S.cards = ''; S.ql = {id: v.kids[0].id}; },
  Convert: () => { S.dlg = {kind: 'conv15', to: 'JPG', size: 'As it is', q: 'Good'}; }, 'Change an archive': () => { S.dlg = {kind: 'arcedit'}; }, 'File in use': () => { S.dlg = {kind: 'busy'}; }, 'Folders from a list': () => { S.dlg = {kind: 'many'}; },
};
x = (x15 => function (action, arg, el, e) {
  const say = t => { S.dlg = null; toast(t); };
  switch (action) {
    case 'pick15': { const [k, v] = arg.split(':'); S.dlg[k] = v; break; }
    case 'git15': if (arg === 'commit') { S.gitDone = true; say('Committed 3 files to ' + S.branch); } else say(arg); break;
    case 'gitdlg': S.dlg = {kind: arg}; break;
    case 'branch15': S.branch = arg; say('Switched to ' + arg); break;
    case 'done15': say(arg); break;
    case 'space15': S.tabs = [docs, pics, downloads].slice(0, S.spaces[arg] || 1).map(d => ({panes: [pane({dir: d})], active: 0})); S.tab = 0; say(`Opened “${arg}”`); break;
    case 'spacedel': delete S.spaces[arg]; break;
    case 'spacesave': { const n = $('#spname', desk).value.trim(); if (n) { S.spaces[n] = S.tabs.length; toast(`Saved “${n}”`); } else toast('Type a name first'); break; }
    case 'shelf15': S.shelfOpen = false; break;
    case 'shelfclear': S.shelf = []; break;
    case 'shelfdrop': S.shelf = S.shelf.filter(i => i !== +arg); break;
    case 'shelfput': if (P().loc.dir) { const l = S.shelf; S.shelf = []; moveItems(l, P().loc.dir, arg === 'copy'); } break;
    case 'qsclose': S.qsearch = null; break;
    case 'qsset': S.qsearch = arg; break;
    case 'qsopen': S.qsearch = null; go({dir: parentOf.get(+arg)}); P().sel = new Set([+arg]); break;
    case 'pgup': case 'pgdn': S.ql.pg = Math.max(1, Math.min(6, (S.ql.pg || 1) + (action === 'pgdn' ? 1 : -1))); break;
    case 'qplay': S.ql.play = !S.ql.play; break;
    case 'qz': break;
    default: return x15(action, arg, el, e);
  }
  render();
})(x);
desk.addEventListener('input', e => { if (e.target.id !== 'qs15') return; e.stopImmediatePropagation(); S.qsearch = e.target.value; S.focusInput = 'qs15'; render(); }, true);
desk.addEventListener('keydown', e => {
  if (e.altKey && e.key === ' ') { S.qsearch = ''; S.focusInput = 'qs15'; } else if (S.qsearch != null && e.key === 'Escape') S.qsearch = null; else if (e.target.closest?.('.qs15, #spname, #gmsg, #many15')) { e.stopImmediatePropagation(); return; } else return;
  e.preventDefault(); e.stopImmediatePropagation(); render();
}, true);
const render15 = render;
render = function () {
  render15();
  if (S.view === 'phone') return;
  desk.classList.toggle('vt15', S.vtabs && desk.dataset.w !== 'compact');
  if (isRepo(P().loc)) {
    desk.querySelectorAll('.row[data-id]').forEach(r => { const k = gitOf(node(+r.dataset.id)); if (k) r.querySelector('.nm')?.insertAdjacentHTML('beforeend', `<span class="g15" style="color:${GITC[k][1]}" title="${GITC[k][0]} since the last commit">${k}</span>`); });
    desk.querySelector('.status .grow')?.insertAdjacentHTML('beforebegin', `<button class="lnk" data-x="gitdlg" data-arg="branch">${ic('fork_right')} ${S.branch}</button><button class="lnk" data-x="gitdlg" data-arg="git">${S.gitDone ? 'No changes' : '3 changes'}</button>`);
  }
  desk.querySelector('.status')?.insertAdjacentHTML('beforebegin', shelfHtml());
  if (S.qsearch != null) { desk.insertAdjacentHTML('beforeend', qsHtml()); const i = $('#qs15', desk); i.focus(); i.setSelectionRange(i.value.length, i.value.length); }
};
const bar15 = document.querySelector('#new15');
bar15.insertAdjacentHTML('beforeend', Object.keys(SHOW15).map(k => `<button data-show15="${k}">${k}</button>`).join(''));
bar15.addEventListener('click', e => { const k = e.target.dataset.show15; if (!k) return; Object.assign(S, {dlg: null, ql: null, menu: null, qsearch: null}); if (k !== 'Shelf') S.shelfOpen = false; SHOW15[k](); render(); });

/* ================================================================ draft 16: the macOS look, and everything bigger.
   Screens and commands stay as they were. This redraws the icons and puts the same parts in new places. */
Object.assign(S, {sideOff: false, winBtn: 'left', iconSize: 132});
S.tabs = [S.tabs[0]];
P().sel = new Set([kids(docs).find(n => !n.dir && !n.enc).id]);

/* ---- icons: a folder with a flap, and a page with its kind on it ---- */
const FOLD16 = '<svg viewBox="0 0 64 54" aria-hidden="true"><path d="M3 10a6 6 0 0 1 6-6h13.5a6 6 0 0 1 4.3 1.8L30 9h25a6 6 0 0 1 6 6v10H3z" style="fill:color-mix(in srgb,currentColor 76%,#0a3050)"/><path d="M3 20a5 5 0 0 1 5-5h48a5 5 0 0 1 5 5v25a6 6 0 0 1-6 6H9a6 6 0 0 1-6-6z" style="fill:currentColor"/><path d="M3 20a5 5 0 0 1 5-5h48a5 5 0 0 1 5 5v1.6a5 5 0 0 0-5-5H8a5 5 0 0 0-5 5z" fill="#fff" opacity=".45"/><path d="M3 38h58v7a6 6 0 0 1-6 6H9a6 6 0 0 1-6-6z" fill="#04233d" opacity=".09"/></svg>';
const PAGE16 = '<svg viewBox="0 0 46 58" aria-hidden="true"><path d="M5 1h24l12 12v40a4 4 0 0 1-4 4H5a4 4 0 0 1-4-4V5a4 4 0 0 1 4-4z" fill="#fbfbfd" stroke="#000" stroke-opacity=".16"/><path d="M29 1l12 12H32a3 3 0 0 1-3-3z" fill="#d5d8de"/></svg>';
const MARK16 = {Documents: 'description', Downloads: 'download', Pictures: 'image', Music: 'music_note', Videos: 'movie', Desktop: 'desktop_windows', FluidFiles: 'cell_tower'};
const icon16 = icon;
icon = function (n, size = 'sm') {
  const h = icon16(n, size);
  if (n.dir) return h.replace(/<span class="i f" aria-hidden="true">folder<\/span>/, `<span class="fo">${FOLD16}${MARK16[n.name] ? ic(MARK16[n.name], 'f') : ''}</span>`);
  if (/class="(dling )?(ico|big) th"/.test(h)) return h;
  const ext = extOf(n.name);
  return h.replace(/(<span class="i f" aria-hidden="true">[a-z0-9_]+<\/span>)/, `<span class="pg">${PAGE16}$1${size === 'sm' || !ext ? '' : `<em>${esc(ext.toUpperCase())}</em>`}</span>`);
};
const detailsBody16 = detailsBody;
detailsBody = (pi, items) => detailsBody16(pi, items).replaceAll('124px 72px 116px', '176px 100px 150px').replaceAll('minmax(0,1fr) 116px ', 'minmax(0,1fr) 140px ');

/* ---- the same buttons, in round groups beside the title ---- */
const VIEWS16 = [['icons', 'grid_view', 'Icons (Ctrl+2)'], ['details', 'table_rows', 'Details (Ctrl+1)'], ['list', 'format_list_bulleted', 'List (Ctrl+3)'], ['columns', 'view_column', 'Columns (Ctrl+4)'], ['gallery', 'view_carousel', 'Gallery (Ctrl+5)']];
const el16 = h => { const t = document.createElement('template'); t.innerHTML = h.trim(); return t.content.firstChild; };
function head16() {
  const bar = desk.querySelector('.toolbar'), cb = desk.querySelector('.cmdbar'), search = bar.querySelector('.search'), loc = P().loc, app = !!(loc.app || loc.nearby);
  const take = (...names) => names.map(n => cb.querySelector(`[data-act=${n}]`)).filter(Boolean);
  const group = (cls, l) => { if (!l.length) return; const g = el16(`<span class="grp ${cls}"></span>`); g.append(...l); search.before(g); };
  const nav = ['back', 'fwd', ...(S.tbShow.up ? ['up'] : [])].map(a => bar.querySelector(`[data-act=${a}]`));
  bar.querySelectorAll('[data-act=back] .i').forEach(i => i.textContent = 'chevron_left'); bar.querySelectorAll('[data-act=fwd] .i').forEach(i => i.textContent = 'chevron_right');
  const g = el16('<span class="grp nav16"></span>'); g.append(...nav); if (!S.tbShow.up) bar.querySelector(':scope>[data-act=up]')?.remove();
  bar.prepend(g);
  if (S.sideOff) bar.prepend(el16(`<span class="grp" data-act="side16" style="background:none;box-shadow:none"><button class="tb" data-act="side16" title="Show the sidebar">${ic('dock_to_right')}</button></span>`));
  g.after(el16(`<button class="mtitle" data-act="pathedit" title="Click to type a path">${esc(locName(loc))}</button>`), el16('<span class="gap16"></span>'));
  if (!app) {
    const vm = take('viewmenu'); vm.forEach(b => b.querySelector('.i').textContent = desk.offsetWidth > (S.vtabs ? 1560 : 1080) ? 'expand_more' : (VIEWS16.find(v => v[0] === S.mode) || VIEWS16[1])[1]);
    group('views16', [...(S.tbShow.viewmenu ? VIEWS16.map(([m, i, t]) => el16(`<button class="tb" data-act="mode-${m}" title="${t}" aria-pressed="${!S.cards && S.mode === m}">${ic(i)}</button>`)) : []), ...vm]);
    group('sort16', take('sortmenu'));
    group('do16', [...take('newmenu', 'share', 'cut', 'copy', 'paste', 'rename', 'delete', 'organize', 'split', 'encrypt', 'convert', 'more')]);
    bar.querySelectorAll('[data-act=newmenu] .i').forEach(i => i.textContent = 'add');
  }
  if (desk.dataset.w !== 'compact') group('jobs16', [...take('xfpop', 'cloudpop'), ...(app ? [] : take('info'))]);
  cb.remove();
}
function side16() {
  const sd = desk.querySelector('.side'); if (!sd) return;
  const all = [...sd.childNodes], hs = [...sd.querySelectorAll(':scope>.sh')], last = hs.reverse().find(h => !h.textContent.trim());
  const body = el16('<div class="sbody"></div>'), foot = el16('<div class="sfoot"></div>'); let to = body;
  all.forEach(n => { if (n === last) { to = foot; n.remove(); return; } to.append(n); });
  if (!foot.children.length) foot.innerHTML = sideItem({dir: trash.id}, 'Trash', ic('delete'), '', 'trash') + sideItem({app: 'settings'}, 'Settings', ic('settings'));
  sd.append(el16(`<div class="shead"><button class="tb" data-x="tree" data-arg="${S.tree ? 0 : 1}" aria-pressed="${!!S.tree}" title="${S.tree ? 'Show places' : 'Show folders as a tree'} (F9)">${ic('account_tree')}</button><button class="tb" data-act="side16" title="Hide the sidebar">${ic('dock_to_right')}</button></div>`), body, foot);
}
function path16() {
  const st = desk.querySelector('.status'), loc = P().loc; if (!st) return;
  const all = loc.dir ? pathTo(loc.dir) : [];
  const h = loc.dir ? all.map((id, i) => `${i ? `<span class="csep">${ic('chevron_right')}</span>` : ''}<button class="crumb" data-go='${JSON.stringify({dir: id})}' data-drop="dir:${id}">${id === home.id ? ic('home', 'f') : icon({...node(id), id})}<span>${esc(node(id).name)}</span></button>`).join('') : `<span class="crumb">${ic(locIcon(loc), 'f')}<span>${esc(locName(loc))}</span></span>`;
  st.prepend(el16(`<span class="pbar16">${h}</span>`), el16('<span class="grow"></span>'));
  const gs = st.querySelectorAll(':scope>.grow'); if (gs[1]) gs[1].style.flex = '0 0 0';
}
/* menus stay inside the window, whatever its size */
function fit16() {
  if (desk.dataset.w === 'compact') return;
  const W = desk.clientWidth, H = desk.clientHeight;
  desk.querySelectorAll(':scope>.menu').forEach(m => {
    const w = m.offsetWidth, h = m.offsetHeight;
    if (h > H - 16) { m.style.maxHeight = H - 16 + 'px'; m.style.overflowY = 'auto'; }
    m.style.left = Math.max(8, Math.min(parseFloat(m.style.left), W - w - 10)) + 'px'; m.style.top = Math.max(8, Math.min(parseFloat(m.style.top), H - Math.min(h, H - 16) - 8)) + 'px';
    m.querySelectorAll('.mi>.sub').forEach(s => {
      s.classList.toggle('left', m.offsetLeft + w + 250 > W);
      const at = m.offsetTop + s.parentElement.offsetTop, sh = s.children.length * 32 + 12, over = at + sh - (H - 10); if (over > 0) s.style.top = -5 - over + 'px';
    });
  });
  desk.querySelectorAll(':scope>.share').forEach(m => { m.style.left = Math.max(8, Math.min(parseFloat(m.style.left), W - m.offsetWidth - 10)) + 'px'; m.style.top = Math.max(8, Math.min(parseFloat(m.style.top), H - m.offsetHeight - 10)) + 'px'; });
}
const render16 = render;
let sideTop16 = 0;
render = function () {
  const old = desk.querySelector('.sbody'); if (old) sideTop16 = old.scrollTop;
  const k = desk.getBoundingClientRect().width / desk.offsetWidth || 1;
  for (const m of [S.menu, S.share, S.osm]) if (m && !m.k16) { m.k16 = 1; if (Math.abs(k - 1) > .01 && m.kind !== 'cloud') { m.x /= k; m.y /= k; } }
  render16();
  desk.style.setProperty('--z', S.uiScale / 100);
  const c = desk.classList;
  c.toggle('sideoff', S.sideOff && desk.dataset.w !== 'compact'); c.toggle('hastabs', S.tabs.length > 1); c.add('wb-' + S.winBtn);
  head16(); side16(); path16(); fit16();
  const g = desk.querySelector('.gbig:not(.th)'); if (g) { const p = P(), n = node(p.focus && p.sel.has(p.focus) ? p.focus : [...p.sel][0]) || itemsAt(p.loc)[0]; const t = el16(icon(n, 'lg')); const pic = t.querySelector('.fo,.pg'); if (pic) { g.replaceChildren(pic); if (n.dir) g.style.color = n.color || 'var(--fold)'; } }
  const h2 = desk.querySelector('.cloudp .ch2'); if (h2 && h2.textContent.trim() === desk.querySelector('.mtitle').textContent.trim()) h2.remove();
  const b = desk.querySelector('.sbody'); if (b) b.scrollTop = sideTop16;
  document.querySelectorAll('[data-theme]').forEach(t => t.setAttribute('aria-pressed', t.dataset.theme === S.theme));
  document.querySelectorAll('[data-ui16]').forEach(t => t.setAttribute('aria-pressed', +t.dataset.ui16 === S.uiScale));
};
const act16 = act;
act = function (a, e) {
  if (a === 'side16') { S.sideOff = !S.sideOff; return; }
  return act16(a, e);
};
const menuHtml16 = menuHtml;
menuHtml = function () {
  const h = menuHtml16(); if (S.menu?.kind !== 'new' || !h) return h;
  return h.replace(/(<div class="menu"[^>]*>)/, `$1${mi('newtab', 'tab', 'New tab', 'Ctrl+T')}<hr>`);
};
const settingsHtml16 = settingsHtml;
settingsHtml = function () {
  const h = settingsHtml16(); if (S.setSec !== 'layout') return h;
  return h.replace('<h5>Sidebar sections</h5>', `<h5>Window</h5><div class="card set">${setRow('Window buttons', 'Your desktop can also draw its own title bar', `<select class="dd" data-wb16>${[['left', 'On the left'], ['right', 'On the right'], ['system', 'From my desktop']].map(([v, l]) => `<option value="${v}" ${S.winBtn === v ? 'selected' : ''}>${l}</option>`).join('')}</select>`)}</div><h5>Sidebar sections</h5>`);
};
desk.addEventListener('change', e => { if (e.target.matches('[data-wb16]')) { S.winBtn = e.target.value; render(); } });
document.addEventListener('click', e => {
  const th = e.target.closest('.tools [data-theme]'); if (th) { S.preset = 'ff-' + th.dataset.theme; S.custom = {}; render(); }
  const z = e.target.closest('[data-ui16]'); if (z) { S.uiScale = +z.dataset.ui16; render(); }
});
const SHOW16 = {
  Files: () => { S.tabs = [{panes: [pane({dir: docs})], active: 0}]; S.tab = 0; S.mode = 'details'; S.cards = ''; P().sel = new Set([kids(docs).find(n => !n.dir).id]); },
  Icons: () => { go({dir: home.id}); S.mode = 'icons'; S.cards = ''; P().sel = new Set([pics]); }, Columns: () => { go({dir: docs}); S.mode = 'columns'; S.cards = ''; },
  Gallery: () => { go({dir: pics}); S.mode = 'gallery'; S.cards = ''; P().sel = new Set(); },
  'Right-click menu': () => { go({dir: docs}); S.mode = 'details'; S.cards = ''; const n = kids(docs).find(q => !q.dir); P().sel = new Set([n.id]); S.menu = {kind: 'item', x: Math.min(430, desk.clientWidth - 300), y: 150, k16: 1}; },
  'Two tabs': () => { S.tabs = [{panes: [pane({dir: docs})], active: 0}, {panes: [pane({dir: downloads})], active: 0}]; S.tab = 0; },
  Nearby: () => go({nearby: true}), 'Cloud and backup': () => go({app: 'cloud'}), Settings: () => { S.setSec = 'look'; go({app: 'settings'}); },
};
bar15.innerHTML = `<b>Open a screen</b>${Object.keys(SHOW16).map(k => `<button data-show16="${k}">${k}</button>`).join('')}<i></i><b>From draft 15</b>${Object.keys(SHOW15).map(k => `<button data-show15="${k}">${k}</button>`).join('')}`;
bar15.addEventListener('click', e => { const k = e.target.dataset.show16; if (!k) return; Object.assign(S, {dlg: null, ql: null, menu: null, qsearch: null, shelfOpen: false, vtabs: false}); SHOW16[k](); render(); });

render();
window.ftDebug = {S, render};
}
