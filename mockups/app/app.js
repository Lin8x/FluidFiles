// FluidTransfer clickable mockup, draft 3. Simulation only: no networking, made-up data.
// One set of screens renders on both the phone and the computer, so both apps look and work the same.
{
const $ = (s, r = document) => r.querySelector(s);
const esc = s => String(s).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const ic = (n, c = '') => `<span class="i ${c}" aria-hidden="true">${n}</span>`;
const size = gb => gb >= 1 ? (gb >= 100 ? Math.round(gb) : gb.toFixed(1)) + ' GB' : gb * 1024 >= 1 ? Math.round(gb * 1024) + ' MB' : 'under 1 MB';
const dur = s => s < 60 ? 'under a minute' : s < 3600 ? Math.round(s / 60) + ' min' : (s / 3600).toFixed(1) + ' hours';

/* ---------- logo ---------- */
let lid = 0;
let LOGO = 'arrows';
const GLYPH = {
  arrows: ['Swap', '<path d="M32 46h52m-13-13 13 13-13 13"/><path d="M88 75H36m13-13-13 13 13 13"/>', 10],
  devices: ['Devices', '<rect x="22" y="38" width="28" height="48" rx="7"/><rect x="58" y="46" width="42" height="30" rx="5"/><path d="M52 86h56"/><path d="M38 28c14-10 32-10 44 2m-9 1 9-1-1-9"/>', 7],
  bridge: ['Bridge', '<path d="M32 78C32 38 88 38 88 78"/><circle cx="32" cy="80" r="9" fill="#fff"/><circle cx="88" cy="80" r="9" fill="#fff"/><circle cx="60" cy="49" r="5" fill="#fff"/>', 9],
  monogram: ['F monogram', '<path d="M40 28v64"/><path d="M40 32h44m-12-12 12 12-12 12"/><path d="M82 62H52m11-11-11 11 11 11"/>', 10],
};
function logo(sz = 40, mono = false, style = LOGO) {
  const id = 'lg' + (++lid), [, g, w] = GLYPH[style];
  if (mono) return `<svg viewBox="0 0 120 120" width="${sz}" height="${sz}" aria-hidden="true"><g fill="none" stroke="currentColor" stroke-width="${w + 2}" stroke-linecap="round" stroke-linejoin="round">${g.replaceAll('#fff', 'currentColor')}</g></svg>`;
  return `<svg viewBox="0 0 120 120" width="${sz}" height="${sz}" aria-hidden="true"><defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#5AC8FA"/><stop offset="1" stop-color="#0A5CFF"/></linearGradient></defs><rect width="120" height="120" rx="27" fill="url(#${id})"/><path d="M0 27A27 27 0 0 1 27 0h66a27 27 0 0 1 27 27v20C80 38 40 38 0 47Z" fill="#fff" opacity=".1"/><g fill="none" stroke="#002a80" stroke-opacity=".25" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round" transform="translate(0 3)">${g.replaceAll('fill="#fff"', 'fill="#002a80" fill-opacity=".25"')}</g><g fill="none" stroke="#fff" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round">${g}</g></svg>`;
}

/* ---------- data ---------- */
const DEV = {
  phone: {id:'phone', name:'Alex’s Pixel 8', kind:'phone', os:'Android 16', icon:'smartphone', free:38},
  pc: {id:'pc', name:'Alex-Desktop', kind:'computer', os:'Windows 11', icon:'desktop_windows', free:612},
  s25: {id:'s25', name:'Galaxy S25', kind:'phone', os:'New phone · Android 16', icon:'smartphone', free:211},
  mac: {id:'mac', name:'Alex’s MacBook Air', kind:'computer', os:'macOS 15', icon:'laptop_mac', free:140, away:'Last seen 3 days ago'},
  nas: {id:'nas', name:'Living-room NAS', kind:'server', os:'FluidTransfer Server', icon:'dns', free:2900},
};
const mk = (id, name, icon, n, x) => Array.isArray(x) ? {id, name, icon, n, subs:x} : {id, name, icon, n, gb:x};
const CATS = {
  phone: [
    mk('photos','Photos','photo_library','12,840',[['Camera',14.2],['Screenshots',1.1],['WhatsApp Images',2.3],['Downloads',0.8]]),
    mk('videos','Videos','movie','312',[['Camera',19.1],['WhatsApp Video',1.2],['Screen recordings',2.4]]),
    mk('messages','Messages','sms','18,302',0.21), mk('contacts','Contacts','contacts','412',0.002),
    mk('calendar','Calendar','calendar_month','1,880 events',0.004), mk('calls','Call history','call','1,204',0.001),
    mk('music','Music','library_music','1,026 songs',[['Music',3.6],['Podcasts',0.5]]),
    mk('files','Files','folder','486',[['Download',0.9],['Documents',0.4]]),
    mk('voice','Voice recordings','mic','64',0.3), mk('apps','Apps','apps','86 to reinstall',0.001),
    mk('wifi','Wi-Fi networks','wifi_password','14',0.001), mk('home','Home screen and settings','dashboard','Layout, alarms',0.03),
  ],
  computer: [
    mk('pictures','Pictures','photo_library','9,412',[['Camera Roll',11.4],['Screenshots',0.7],['Saved Pictures',2.1]]),
    mk('videos','Videos','movie','140',16.8),
    mk('documents','Documents','description','3,210',[['Projects',4.2],['Taxes 2025',0.3],['Notes',0.1]]),
    mk('desktop','Desktop','desktop_windows','58 items',1.2), mk('downloads','Downloads','download','722',6.4),
    mk('music','Music','library_music','2,300 songs',9.8), mk('bookmarks','Browser bookmarks','bookmarks','Firefox, Edge',0.002),
    mk('wifi','Wi-Fi networks','wifi_password','9',0.001), mk('apps','App list','apps','62 to reinstall',0.001),
    mk('fonts','Fonts','font_download','31',0.05), mk('theme','Wallpaper and theme','wallpaper','Desktop look',0.02),
  ],
};
const TREE = {
  phone: {name:'This phone', kids:[
    {name:'Internal storage', kids:[
      {name:'DCIM', gb:15.3, kids:[{name:'Camera', gb:14.2},{name:'Screenshots', gb:1.1}]},
      {name:'Pictures', gb:3.1, kids:[{name:'WhatsApp Images', gb:2.3},{name:'Instagram', gb:0.8}]},
      {name:'Download', gb:0.9},{name:'Documents', gb:0.4},{name:'Recordings', gb:0.3},{name:'Movies', gb:2.4},{name:'Music', gb:3.6},{name:'Telegram', gb:1.7},
      {name:'Android/data', gb:0, locked:'Android keeps app folders private'}]},
    {name:'SD card', kids:[{name:'Travel 2024', gb:8.2},{name:'Old backups', gb:2.0}]}]},
  computer: {name:'This computer', kids:[
    {name:'Alex (C:)', kids:[{name:'Desktop', gb:1.2},{name:'Documents', gb:4.6, kids:[{name:'Projects', gb:4.2},{name:'Taxes 2025', gb:0.3},{name:'Notes', gb:0.1}]},{name:'Pictures', gb:14.2, kids:[{name:'Camera Roll', gb:11.4},{name:'Screenshots', gb:0.7},{name:'Saved Pictures', gb:2.1}]},{name:'Videos', gb:16.8},{name:'Music', gb:9.8},{name:'Downloads', gb:6.4}]},
    {name:'Data (D:)', kids:[{name:'Photo archive', gb:84.0},{name:'Scans', gb:2.2},{name:'Games', gb:120}]},
    {name:'USB drive (E:)', kids:[{name:'Wedding video', gb:22.5}]}]},
};
const METHODS = [
  ['ask','Ask each time','You pick Wi-Fi, cable or tethering when you send','help'],
  ['auto','Automatic','Uses a cable when plugged in, otherwise the fastest Wi-Fi','auto_awesome'],
  ['wifi','Same network','Both devices on the same Wi-Fi or wired network','wifi'],
  ['direct','Wi-Fi Direct','Device to device, no router needed','wifi_tethering'],
  ['hotspot','Phone hotspot','The computer joins this phone’s hotspot','wifi_tethering'],
  ['usb','USB cable','Fastest. Plug in and allow file access','usb'],
  ['tether','USB tethering','A network over the cable. Turn on in Settings › Hotspot and tethering','settings_ethernet'],
  ['manual','Type an address','Any IP and port, including a VPN like Tailscale','edit_note'],
];
const VIA = [['wifi','Wi-Fi','Same network · about 36 MB/s','wifi'],['usb','USB cable','Fastest · about 84 MB/s · plug in first','usb'],['tether','USB tethering','A network over the cable · turn on in the phone’s settings','settings_ethernet'],['direct','Wi-Fi Direct','No router needed · about 50 MB/s','wifi_tethering']];
const PERMS = {
  phone: [['nearby','devices_other','Nearby devices','Find your computer and other phones'],['media','photo_library','Photos and videos','Copy and back up your gallery'],['files','folder_open','All files','Pick any folder by hand'],['notif','notifications','Notifications','Show progress while sending']],
  mac: [['lan','lan','Local network','Find your phone and other computers'],['notif','notifications','Notifications','Show progress and when it’s done'],['disk','hard_drive','Full Disk Access (optional)','Back up every folder, including Mail and Messages']],
  win: [['fw','shield','Private networks','Windows Firewall asks once so your devices can connect'],['notif','notifications','Notifications','Show progress and when it’s done']],
  linux: [['fw','shield','Firewall (only if you use one)','Allow port 47821 and UDP 5353'],['portal','folder_open','Folders','Asked through the system file picker when you pick a folder']],
};
const SYS = {
  nearby:['devices_other','Allow FluidTransfer to find, connect to and work out the position of nearby devices?','',['Allow','Don’t allow']],
  media:['photo_library','Allow FluidTransfer to access photos and videos on this device?','',['Allow all','Select photos and videos','Don’t allow']],
  files:['folder_open','Allow FluidTransfer to manage all files?','Lets it read folders you pick, like WhatsApp or Telegram.',['Allow','Not now']],
  notif:['notifications','Allow FluidTransfer to send you notifications?','',['Allow','Don’t allow']],
  lan:['','“FluidTransfer” would like to find and connect to devices on your local network.','This lets FluidTransfer find your phone and other computers.',['Don’t Allow','Allow']],
  disk:['','Turn on Full Disk Access for FluidTransfer','System Settings › Privacy & Security › Full Disk Access.',['Cancel','Open System Settings']],
  fw:['','Allow FluidTransfer to communicate on private networks?','Windows Defender Firewall blocked some features of this app.',['Cancel','Allow']],
  portal:['','Folders are picked with your system’s file picker','Nothing to allow now.',['OK']],
};
const WALLS = {
  black: {bg:'#000000', s1:'#111216', s2:'#1c1e24', ink:'#f2f3f8', mut:'#9a9dab', line:'#24262d', wbar:'#0a0b0e', warn:'#ffb547', err:'#ff8a80'},
  dark: {bg:'#16171c', s1:'#202229', s2:'#2b2e36', ink:'#eceef4', mut:'#a3a6b4', line:'#33363f', wbar:'#101115', warn:'#ffb547', err:'#ff8a80'},
  light: {bg:'#fbfbfe', s1:'#f0f1f7', s2:'#e4e6ef', ink:'#16171c', mut:'#5b5e6c', line:'#dcdee8', wbar:'#eceef3', warn:'#9a5a00', err:'#b3261e'},
};
const PRESETS = {fluid:['Fluid','#0a84ff','#64d2ff'], aurora:['Aurora','#8fa8ff','#3ee6c1'], ocean:['Ocean','#4fc3ff','#5ef0e0'], ember:['Ember','#ff8a5c','#ffcf5c'], rose:['Rose','#ff7eb6','#c7a2ff'], forest:['Forest','#7ddc8a','#d4f06b'], mono:['Mono','#e6e7ee','#9da3b4'], dynamic:['From wallpaper','#c3b1ff','#ffb1c8']};
const SWATCH = ['#0a84ff','#64d2ff','#8fa8ff','#4fc3ff','#3ee6c1','#7ddc8a','#d4f06b','#ffcf5c','#ff8a5c','#ff6b6b','#ff7eb6','#c7a2ff','#e6e7ee'];

const mkC = id => ({id, kind: DEV[id].kind, stack:['home'], sheet:null, snack:null, dest:null,
  on: new Set(CATS[DEV[id].kind].map(c => c.id)), off:{}, custom:[], bpath:[], picks:new Map(),
  devSel:null, test:-1, otherTab:'qr', cam:false, codeErr:'', shade:false, heads:null, toast:null,
  restoreSel:0, restoring:false, update:'idle', upPct:0, role:null, os:'mac', perm:new Set(), denied:new Set(), sys:null});
const fresh = () => ({
  paired:true, extra:true, method:'ask', link:'wifi', near:'ok', searching:false,
  C:{phone:mkC('phone'), pc:mkC('pc')}, tx:null, last:null, pairing:null, drag:false,
  theme:{wall:'black', preset:'fluid', p:'#0a84ff', aq:'#64d2ff', corners:2, text:100, calm:false, sync:true}, themePc:null,
  opts:{dup:'ask', verify:true, keep:true, heic:false, move:false},
  autoBackup:true, covered:98, viaRemember:false, dupRemember:false, save:'sort', usbFlash:false, bfail:false, clip:true, shareMenu:true, lock:false, discover:true, autoAccept:true, nProgress:true, nDone:true,
  done:new Set(['connect','photos']),
  history:[
    {title:'Backup', from:'phone', to:'pc', when:'Mon 8 Dec', gb:41.2, st:'done'},
    {title:'Taxes 2025 folder', from:'pc', to:'mac', when:'Sun 7 Dec', gb:0.3, st:'done'},
    {title:'38 photos', from:'phone', to:'mac', when:'Fri 5 Dec', gb:0.15, st:'failed'},
    {title:'Photos + 4 more', from:'s25', to:'phone', when:'Wed 3 Dec', gb:22.8, st:'done'},
  ],
});
let S = fresh();
S.view = innerWidth >= 1100 ? 'both' : 'phone';

/* ---------- helpers ---------- */
const cur = c => c.stack[c.stack.length - 1];
const go = (c, v) => c.stack.push(v);
const home = c => { c.stack = ['home']; };
const otherC = c => c.id === 'phone' ? S.C.pc : S.C.phone;
const visible = id => id === 'phone' ? S.view !== 'desk' && S.view !== 'shape' : S.view !== 'phone';
const devName = id => DEV[id].name;
const word = c => c.kind === 'phone' ? 'phone' : 'computer';
const linkedFor = c => [...(S.paired ? [otherC(c).id] : []), ...(S.extra ? ['s25', 'mac', 'nas'] : [])].map(id => DEV[id]);
const cats = c => CATS[c.kind];
const catSize = (c, k) => k.subs ? k.subs.filter(([n]) => !c.off[k.id]?.has(n)).reduce((a, [, g]) => a + g, 0) : k.gb;
const picked = c => cats(c).filter(k => c.on.has(k.id) && catSize(c, k) > 0);
const total = c => picked(c).reduce((a, k) => a + catSize(c, k), 0) + c.custom.reduce((a, f) => a + f.gb, 0);
const rate = () => S.link === 'usb' || S.link === 'tether' ? 0.084 : S.link === 'direct' ? 0.05 : 0.036;
const linkLabel = () => ({wifi:'Wi-Fi', usb:'USB cable', tether:'USB tethering', direct:'Wi-Fi Direct', hotspot:'Phone hotspot', manual:'Typed address'})[S.link];
const linkIcon = () => ({wifi:'wifi', usb:'usb', tether:'settings_ethernet', direct:'wifi_tethering', hotspot:'wifi_tethering', manual:'lan'})[S.link];
const timers = {};
function snack(c, msg, icon = 'check_circle') { c.snack = {msg, icon}; clearTimeout(timers['s' + c.id]); timers['s' + c.id] = setTimeout(() => { c.snack = null; renderC(c); }, 3000); }
function notify(c, kind, ms = 4500) {
  if (c.id === 'phone') { c.heads = kind; clearTimeout(timers.hp); timers.hp = setTimeout(() => { c.heads = null; renderC(c); }, ms); }
  else { c.toast = kind; clearTimeout(timers.tp); timers.tp = setTimeout(() => { c.toast = null; renderC(c); }, ms); }
}
const sw = (k, on, label) => `<label class="sw"><input type="checkbox" data-t="${k}" ${on ? 'checked' : ''} aria-label="${label}"><span></span></label>`;
const top = (title, act = '') => `<div class="top"><button class="ib" data-a="back" aria-label="Back">${ic('arrow_back')}</button><h2>${title}</h2>${act}</div>`;
const scr = (topH, bodyH, footH = '') => topH + `<div class="body">${bodyH}</div>` + (footH ? `<div class="foot2">${footH}</div>` : '');

/* ---------- theme ---------- */
const hex = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16));
const lum = h => { const [r, g, b] = hex(h).map(v => { v /= 255; return v <= .03928 ? v / 12.92 : ((v + .055) / 1.055) ** 2.4; }); return .2126 * r + .7152 * g + .0722 * b; };
const darken = (h, t) => '#' + hex(h).map(v => Math.round(v * (1 - t)).toString(16).padStart(2, '0')).join('');
const themeOf = c => (S.theme.sync || c.id === 'phone') ? S.theme : S.themePc;
function applyTheme(el, t) {
  let wall = t.wall === 'system' ? (matchMedia('(prefers-color-scheme: light)').matches ? 'light' : 'black') : t.wall;
  const w = WALLS[wall];
  let p = t.p, aq = t.aq;
  if (wall === 'light') { while (lum(p) > .28) p = darken(p, .12); while (lum(aq) > .3) aq = darken(aq, .12); }
  const r = [[8, 6], [18, 14], [28, 20]][t.corners];
  const v = {...w, p, aq, 'on-p': lum(p) > .4 ? '#0a0b10' : '#ffffff', r1: r[0] + 'px', r2: r[1] + 'px', z: t.text / 100};
  for (const [k, val] of Object.entries(v)) el.style.setProperty('--' + k, val);
  el.style.colorScheme = wall === 'light' ? 'light' : 'dark';
  el.classList.toggle('calm', t.calm);
}

/* ---------- pictures ---------- */
function hero(state, c) {
  const linked = state === 'linked', meK = c.kind, otK = meK === 'phone' ? 'computer' : 'phone';
  const half = k => k === 'phone' ? 29 : 51, L = meK === 'phone' ? 78 : 92, R = otK === 'phone' ? 252 : 236;
  const dev = (k, cx, me) => k === 'phone'
    ? `<rect x="${cx - 29}" y="24" width="58" height="112" rx="14" fill="var(--s2)"/><rect x="${cx - 24}" y="31" width="48" height="98" rx="9" fill="${linked ? 'var(--pc)' : 'var(--bg)'}"/>`
    : `<g><rect x="${cx - 51}" y="40" width="102" height="70" rx="9" fill="var(--s2)"/><rect x="${cx - 44}" y="47" width="88" height="56" rx="4" fill="${linked ? 'var(--pc)' : 'var(--bg)'}"/><path d="M${cx - 63} 114h126l-9 14H${cx - 54}z" fill="var(--s2)"/></g>`;
  const x1 = L + half(meK) + 10, x2 = R - half(otK) - 10, a = x1 + (x2 - x1) * .33, b = x1 + (x2 - x1) * .66;
  const w1 = `M${x1} 66 C${a} 46 ${b} 86 ${x2} 62`, w2 = `M${x1} 92 C${a} 72 ${b} 112 ${x2} 88`;
  const pulse = state === 'search' ? [0, .7, 1.4].map(d => `<circle cx="${L}" cy="80" r="40" fill="none" stroke="var(--p)" stroke-width="2" opacity="0"><animate attributeName="r" from="34" to="76" dur="2.1s" begin="${d}s" repeatCount="indefinite"/><animate attributeName="opacity" values=".55;0" dur="2.1s" begin="${d}s" repeatCount="indefinite"/></circle>`).join('') : '';
  const dash = linked ? '' : 'stroke-dasharray="2 10"';
  return `<svg class="hero" viewBox="0 0 330 156" role="img" aria-label="${linked ? 'Devices connected' : 'Looking for your other device'}">${pulse}
    <ellipse cx="${L}" cy="146" rx="${half(meK) + 6}" ry="5" fill="var(--ink)" opacity=".07"/><ellipse cx="${R}" cy="146" rx="${half(otK) + 12}" ry="5" fill="var(--ink)" opacity=".07"/>
    ${dev(meK, L)}<g opacity="${state === 'search' ? .4 : 1}">${dev(otK, R)}</g>
    <path d="${w1}" stroke="${linked ? 'var(--p)' : 'var(--line)'}" stroke-width="5" fill="none" stroke-linecap="round" ${dash}/><path d="${w2}" stroke="${linked ? 'var(--aq)' : 'var(--line)'}" stroke-width="5" fill="none" stroke-linecap="round" ${dash}/>
    ${linked ? `<circle r="5" fill="var(--aq)"><animateMotion dur="1.8s" repeatCount="indefinite" path="${w2}"/></circle><circle r="5" fill="var(--p)"><animateMotion dur="1.8s" begin="-.9s" repeatCount="indefinite" path="${w1}"/></circle><circle cx="${L}" cy="${meK === 'phone' ? 80 : 75}" r="14" fill="var(--p)"/><path d="M${L - 6} ${meK === 'phone' ? 80 : 75}l4 4 8-8" stroke="var(--on-p)" stroke-width="3" fill="none" stroke-linecap="round" stroke-linejoin="round"/>` : ''}</svg>`;
}
function water(pct, id, still, left) {
  const y = 200 * (1 - pct / 100) - 6;
  return `<div class="water ${still ? 'still' : ''}"><svg viewBox="0 0 200 200" aria-hidden="true"><defs><clipPath id="clip-${id}"><circle cx="100" cy="100" r="94"/></clipPath></defs>
    <circle cx="100" cy="100" r="94" fill="var(--s1)"/><g clip-path="url(#clip-${id})"><g class="lvl" id="lvl-${id}" style="transform:translateY(${y}px)"><g class="wave"><path d="M0 8q25-12 50 0t50 0t50 0t50 0t50 0t50 0V240H0Z" fill="var(--water)"/></g></g></g>
    <circle cx="100" cy="100" r="94" fill="none" stroke="var(--p)" stroke-width="4"/></svg>
    <div class="pct"><b id="pct-${id}">${Math.floor(pct)}%</b><small id="left-${id}">${left}</small></div></div>`;
}
function qr() {
  let s = 11, d = '';
  const N = 29, fin = (x, y) => `<rect x="${x}" y="${y}" width="7" height="7" fill="#111"/><rect x="${x+1}" y="${y+1}" width="5" height="5" fill="#fff"/><rect x="${x+2}" y="${y+2}" width="3" height="3" fill="#111"/>`;
  for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) { s = s * 16807 % 2147483647; if (!((x < 8 && y < 8) || (x > N - 9 && y < 8) || (x < 8 && y > N - 9)) && s % 100 < 46) d += `M${x} ${y}h1v1h-1z`; }
  return `<svg viewBox="0 0 ${N} ${N}" shape-rendering="crispEdges" role="img" aria-label="Sample pairing code" style="width:220px;height:220px;background:#fff;padding:12px;border-radius:18px;display:block;margin:0 auto 14px"><path d="${d}" fill="#111"/>${fin(0,0)}${fin(N-7,0)}${fin(0,N-7)}</svg>`;
}
const txLeft = () => !S.tx ? '' : S.tx.dropped ? 'Reconnecting…' : S.tx.paused ? 'Paused' : 'About ' + dur((S.tx.total - S.tx.done) / rate()) + ' left';

/* ---------- screens (shared by phone and computer) ---------- */
const P = {
  welcome(c) {
    return `<div class="top"></div><div class="body"><div class="fill" style="display:grid;place-items:center"><div style="display:grid;justify-items:center;gap:16px;padding:10px 0">${logo(112)}<h1 class="title center" style="margin:4px 0 0">Move anything between your devices</h1></div></div>
      <div class="list">${[['swap_horiz','Phones and computers, in any direction'],['cloud_done','Automatic backups, encrypted'],['lock','No account. Your files never leave your devices.']].map(([i, t]) => `<div class="li">${ic(i, 'f')}<span class="t"><b>${t}</b></span></div>`).join('')}</div></div>
      <div class="foot2"><button class="btn fill big" data-a="go" data-v="perms">Get started</button></div>`;
  },
  perms(c) {
    const os = c.kind === 'phone' ? 'phone' : c.os, list = PERMS[os];
    const tabs = c.kind === 'phone' ? '' : `<div class="seg2">${[['mac','macOS'],['win','Windows'],['linux','Linux']].map(([v, l]) => `<button aria-pressed="${c.os === v}" data-a="os" data-v="${v}">${l}</button>`).join('')}</div>`;
    const rows = list.map(([k, i, t, why]) => `<div class="li">${ic(i)}<span class="t"><b>${t}</b><small>${c.denied.has(k) ? '<span style="color:var(--warn)">Not allowed. Turn it on later in Settings.</span>' : why}</small></span>${c.perm.has(k) ? `<span class="ok-t">${ic('check_circle','f')}</span>` : `<button class="btn sm tonal" data-a="ask" data-v="${k}">Allow</button>`}</div>`).join('');
    return scr(top('A few permissions'), `${tabs}<p class="lede">So FluidTransfer can find your devices and copy your files. You can change these anytime.</p><div class="list">${rows}</div>
      ${c.kind === 'phone' ? `<p class="sub">Contacts, messages and call history are asked for only when you choose to send them.</p>` : `<p class="sub">Shown here for each system so you can compare. The real app only shows its own.</p>`}`,
      `<button class="btn fill big" data-a="finishOnb">Continue</button>`);
  },
  home(c) {
    const o = otherC(c);
    if (false) {
      const usb = S.link === 'usb' || S.link === 'tether', off = S.near === 'wifioff' && !usb && c.id === 'phone';
      const searching = S.searching && !usb, none = S.near === 'none' && c.id === 'phone' && !usb;
      let mid;
      if (off) mid = `<div class="note warn">${ic('wifi_off')}<span><b>Wi-Fi is off</b>Turn it on in your phone’s settings, or plug in a USB cable.<button class="btn" data-a="wifiOn">Open Wi-Fi settings</button></span></div>`;
      else if (searching) mid = `<span class="pill live"><span class="dot"></span>Looking nearby…</span>`;
      else if (none) mid = `<div class="note">${ic('travel_explore')}<span><b>Nothing found yet</b>Is FluidTransfer open on the other device? Same Wi-Fi? A cable always works.<button class="btn" data-a="rescan">Look again</button></span></div>`;
      else mid = `<div class="found"><span class="av">${ic(usb ? 'usb' : DEV[o.id].icon, 'f')}</span><span class="grow"><b>${esc(devName(o.id))}</b><small>${S.link === 'usb' ? 'Plugged in by cable · fastest' : S.link === 'tether' ? 'Over USB tethering' : DEV[o.id].os + ' · on Wi-Fi'}</small></span><button class="btn fill" data-a="pick">Connect</button></div>`;
      const found = !off && !searching && !none;
      return `<div class="top"><span class="brandrow">${logo(30)}FluidTransfer</span><button class="ib" data-a="go" data-v="settings" aria-label="Settings">${ic('settings')}</button></div>`
        + `<div class="body">${hero(off ? 'idle' : searching ? 'search' : 'found', c)}
        <h1 class="title center">${off ? 'Turn on Wi-Fi to connect' : found ? 'Found your ' + (o.kind === 'phone' ? 'phone' : 'computer') : 'Open FluidTransfer on your other device'}</h1>
        <p class="lede center">Phones and computers find each other on the same Wi-Fi, or over a cable. No account needed.</p>
        ${off ? '' : `<p class="sub center" style="margin:4px 0 8px">Connect over</p><div class="chips" style="justify-content:center;margin-bottom:8px">${[['wifi','Wi-Fi','wifi'],['usb','USB cable','usb'],['tether','USB tethering','settings_ethernet']].map(([v, l, i]) => `<button class="chip" aria-pressed="${S.link === v}" data-a="setLink" data-v="${v}">${ic(i)}${l}</button>`).join('')}</div>`}${mid}<span class="grow"></span>
        <button class="link" data-a="go" data-v="other">${c.kind === 'phone' ? 'Scan a QR code or type a code' : 'Show a QR code or pairing code'}</button></div>`;
    }
    const t = S.tx, mine = t && (t.from === c.id || t.to === c.id);
    const send = mine ? `<button class="action primary" data-a="go" data-v="${t.from === c.id ? 'send' : 'recv'}"><span class="ic"><span class="spin" style="border-color:rgba(127,127,127,.35);border-top-color:currentColor"></span></span><span class="grow"><b>${t.from === c.id ? (t.backup ? 'Backing up' : 'Sending') : 'Receiving'}… <span id="mini-${c.id}">${Math.floor(t.done / t.total * 100)}%</span></b><small>Tap to see progress</small></span></button>`
      : `<button class="action primary" data-a="startSend"><span class="ic">${ic('arrow_upward','f')}</span><span class="grow"><b>Send</b><small>To a phone or computer</small></span>${ic('chevron_right')}</button>`;
    const bk = `<button class="action" data-a="go" data-v="backup"><span class="ic" style="color:${S.bfail && c.id === 'phone' ? 'var(--err)' : 'var(--aq)'}">${ic(S.bfail && c.id === 'phone' ? 'sync_problem' : 'cloud_done', 'f')}</span><span class="grow"><b>Back up</b><small style="${S.bfail && c.id === 'phone' ? 'color:var(--err);opacity:1' : ''}">${S.bfail && c.id === 'phone' ? 'Last night’s backup didn’t run' : c.id === 'phone' ? 'Last backup 2 days ago' : 'Last backup yesterday'}</small></span>${ic('chevron_right')}</button>`;
    return `<div class="top"><span class="brandrow">${logo(30)}FluidTransfer</span><button class="ib" data-a="go" data-v="settings" aria-label="Settings">${ic('settings')}</button></div>
      <div class="body"><div class="fill" style="display:grid;place-items:center">${hero(S.paired ? 'linked' : 'idle', c)}</div>
      ${!S.paired ? `<div class="conn" style="background:var(--s1)">${ic('radar')}<span class="grow">Ready when you are<span class="sub">Tap Send and it finds your devices nearby</span></span></div>` : ''}<div class="conn ${S.usbFlash ? 'flash' : ''}" ${S.paired ? '' : 'hidden'}>${ic(linkIcon())}<span class="grow">${S.usbFlash ? 'Now using the USB cable' : 'Connected to ' + esc(devName(o.id))}<span class="sub">${S.usbFlash ? 'About twice as fast as Wi-Fi' : 'Over ' + linkLabel()}</span></span></div>
      <div class="actions2">${send}${bk}</div>
      ${c.kind === 'computer' ? `<div class="drop" id="drop">${ic('upload')}<span class="grow">${S.paired ? 'Or drop files and folders here to send them to ' + esc(devName('phone')) : 'Or drop files and folders here, then pick where they go'}</span><button class="btn sm tonal" data-a="pickFiles">Choose</button></div>` : ''}</div>`;
  },
  other(c) {
    const tabs = c.kind === 'phone' ? [['qr','Scan QR'],['code','Code'],['addr','Address']] : [['qr','Show QR'],['code','Code'],['addr','Address']];
    let b = '';
    if (c.otherTab === 'qr' && c.kind === 'phone') b = c.cam ? `<div class="cam"><p>Point at the code on your computer</p></div><button class="btn fill big" data-a="pick">Simulate a scan</button>` : `<div class="cam">${ic('qr_code_scanner')}<p>Only used to read the code</p></div><button class="btn fill big" data-a="cam">Allow camera</button>`;
    else if (c.otherTab === 'qr') b = `${qr()}<p class="lede center">Scan this with FluidTransfer on your phone.</p><div class="list"><div class="kv"><span>Pairing code</span><span><b>7KQ-4MZ</b> · works once, 9 min</span></div><div class="kv"><span>Address</span><span>192.168.1.24:47821</span></div></div>`;
    else if (c.otherTab === 'code') b = `<p class="lede">Type the code shown on the other device.</p><input class="inp otp" id="otp-${c.id}" maxlength="7" placeholder="7KQ-4MZ" autocomplete="off" aria-label="Pairing code">${c.codeErr ? `<p class="err-t">${esc(c.codeErr)}</p>` : ''}<span class="grow"></span><button class="btn fill big" style="margin-top:16px" data-a="code">Connect</button>`;
    else b = `<p class="lede">For devices on another network, like over Tailscale or your own domain.</p><label class="sub">Address and port</label><input class="inp" value="100.84.12.7:47821" aria-label="Address"><label class="sub" style="margin-top:12px">Pairing code</label><input class="inp" placeholder="7KQ-4MZ" aria-label="Pairing code"><span class="grow"></span><button class="btn fill big" style="margin-top:16px" data-a="pick">Connect</button>`;
    return scr(top('Connect another way'), `<div class="seg2" role="tablist">${tabs.map(([v, l]) => `<button role="tab" aria-selected="${c.otherTab === v}" data-a="otherTab" data-v="${v}">${l}</button>`).join('')}</div>${b}`);
  },
  match(c) {
    const o = {id: S.pairing?.target || otherC(c).id, kind: DEV[S.pairing?.target || otherC(c).id].kind};
    if (S.pairing?.declined) return scr(top(''), `<div class="big-check" style="background:var(--errc);color:var(--err)">${ic('block')}</div><h1 class="title center">Not connected</h1><p class="lede center">${esc(devName(o.id))} said “Not this one”. Nothing was shared.</p>`, `<button class="btn fill big" data-a="back">Try again</button>`);
    return scr(top(''), `<h1 class="title">Check the code</h1><p class="lede">Make sure ${esc(devName(o.id))} shows the same number, then approve it there.</p>
      <div class="codebox"><div class="code">482 913</div><span class="pill live" style="background:var(--bg)"><span class="dot"></span>Waiting for ${esc(devName(o.id))}</span></div><p class="sub">If the numbers don’t match, don’t connect.</p>`,
      (visible(o.id) || !S.C[o.id]) ? '' : `<button class="btn tonal wide" data-a="approve">Approve on the ${o.kind === 'phone' ? 'phone' : 'computer'} (hidden in this view)</button>`);
  },
  dest(c) {
    const off = S.near === 'wifioff' && S.link !== 'usb' && S.link !== 'tether', none = S.near === 'none' && S.link !== 'usb';
    const o = otherC(c).id, known = id => id === o ? S.paired : S.extra;
    const near = off || none ? [] : [o, 's25', 'nas'].map(id => DEV[id]);
    const card = d => `<button class="devcard" data-a="dest" data-v="${d.id}"><span class="av">${ic(d.icon, 'f')}</span><span class="grow"><b>${esc(d.name)}</b><small>${known(d.id) ? esc(d.os) + ' · ' + size(d.free) + ' free' : 'New · you’ll check a code once'}</small></span>${known(d.id) ? ic('chevron_right') : '<span class="btn sm tonal" style="pointer-events:none">Connect</span>'}</button>`;
    let b = `<p class="lede">Open FluidTransfer on the other phone or computer and it shows up here.</p>`;
    if (off) b += `<div class="note warn">${ic('wifi_off')}<span><b>Wi-Fi is off</b>Turn it on in your phone’s settings, or plug in a USB cable.<button class="btn" data-a="wifiOn">Open Wi-Fi settings</button></span></div>`;
    else if (S.searching) b += `<div style="display:grid;place-items:center;margin:10px 0 18px">${hero('search', c)}</div><span class="pill live"><span class="dot"></span>Looking nearby…</span>`;
    else if (none) b += `<div style="display:grid;place-items:center;margin:6px 0 10px">${hero('idle', c)}</div><div class="note">${ic('travel_explore')}<span><b>Nothing found yet</b>Is FluidTransfer open on the other device, on the same Wi-Fi? A USB cable always works.<button class="btn" data-a="rescan">Look again</button></span></div>`;
    else b += `<h3>Nearby</h3>${near.map(card).join('')}<span class="pill live" style="margin:4px 0 10px"><span class="dot"></span>Still looking…</span>`;
    if (S.extra && !S.searching) b += `<h3>Not nearby</h3><div class="devcard" style="opacity:.55"><span class="av">${ic(DEV.mac.icon)}</span><span class="grow"><b>${esc(DEV.mac.name)}</b><small>${DEV.mac.away}</small></span></div>`;
    b += `<span class="grow"></span><button class="link" style="font-size:13px" data-a="go" data-v="other">Device on another network? Connect by address</button>`;
    return scr(top('Send to'), b);
  },
  choose(c) {
    const d = DEV[c.dest], t = total(c), all = c.on.size === cats(c).length, tooBig = t > d.free;
    const tiles = cats(c).map(k => { const on = c.on.has(k.id); return `<button class="tile" aria-pressed="${on}" data-a="tog" data-v="${k.id}">${ic(k.icon, on ? 'f' : '')}<b>${k.name}</b><small>${k.n} · ${size(catSize(c, k))}</small><span class="tick">${on ? ic('check') : ''}</span></button>`; }).join('')
      + c.custom.map((f, i) => `<button class="tile" aria-pressed="true" data-a="unpick" data-v="${i}" title="Tap to remove">${ic('folder','f')}<b>${esc(f.name)}</b><small>Your folder · ${size(f.gb)}</small><span class="tick">${ic('check')}</span></button>`).join('')
      + `<button class="tile add" data-a="browse">${ic('create_new_folder')}<b>Pick folders</b><small>Any folder on this ${word(c)}</small></button>`;
    return scr(top('What to send?', `<button class="ib" data-a="sheet" data-v="opts" aria-label="Transfer options">${ic('tune')}</button>`),
      `<p class="lede" style="margin-bottom:12px">To <b style="color:var(--ink)">${esc(d.name)}</b> · ${size(d.free)} free</p>
      <div class="selall"><b>Everything</b>${sw('all', all, 'Select everything')}</div><div class="tiles">${tiles}</div>
      <button class="link" style="margin-top:6px" data-a="sheet" data-v="albums">Choose albums and folders inside each</button>
      <p class="sub center" style="margin:0">Remembered for ${esc(d.name)} next time.</p>`,
      `${tooBig ? `<div class="note err" style="margin:0">${ic('sd_card_alert')}<span>Not enough space on ${esc(d.name)}. Leave a few things out.</span></div>` : ''}<div class="total"><b>${size(t)}</b><span>${S.method === 'ask' ? 'next: pick Wi-Fi or cable' : 'about ' + dur(t / rate()) + ' · ' + linkLabel()}</span></div><button class="btn fill big" data-a="send" ${t && !tooBig ? '' : 'disabled'}>${ic('arrow_upward','f')} Send</button>`);
  },
  browse(c) {
    let node = TREE[c.kind]; const crumbs = [[node.name, -1]];
    c.bpath.forEach((i, n) => { node = node.kids[i]; crumbs.push([node.name, n]); });
    const base = c.bpath.join('/');
    const rows = node.kids.map((k, i) => { const key = base + '/' + i; const on = c.picks.has(key); return `<div class="fold">${k.gb !== undefined ? `<input type="checkbox" data-t="pick:${key}" ${on ? 'checked' : ''} ${k.locked ? 'disabled' : ''} aria-label="Pick ${esc(k.name)}">` : '<span style="width:32px"></span>'}<button class="open" data-a="${k.kids ? 'into' : 'noop'}" data-v="${i}">${ic(k.locked ? 'lock' : k.kids ? 'folder' : 'folder_open', 'f')}<span class="grow">${esc(k.name)}<small>${k.locked ? k.locked : k.gb !== undefined ? size(k.gb) : 'Drive'}</small></span>${k.kids ? ic('chevron_right') : ''}</button></div>`; }).join('');
    const sum = [...c.picks.values()].reduce((a, f) => a + f.gb, 0);
    return scr(top('Pick folders'), `<div class="crumbs">${crumbs.map(([n, idx], i) => `${i ? ic('chevron_right') : ''}<button data-a="crumb" data-v="${idx}">${esc(n)}</button>`).join('')}</div><div class="list" style="padding:4px 8px">${rows}</div>
      <p class="sub">Tick folders to add them. Open a folder to go inside. Works for SD cards and USB drives too.</p>`,
      `<button class="btn fill big" data-a="addPicks" ${c.picks.size ? '' : 'disabled'}>Add ${c.picks.size || ''} folder${c.picks.size === 1 ? '' : 's'}${c.picks.size ? ' · ' + size(sum) : ''}</button>`);
  },
  send(c) {
    const t = S.tx; if (!t || t.from !== c.id) return P.done(c);
    const pct = t.done / t.total * 100;
    return scr(top(''), `${t.dropped ? `<div class="note warn">${ic('wifi_off')}<span><b>Connection lost</b>Nothing is lost. It carries on from ${Math.floor(pct)}% when ${esc(devName(t.to))} is back.</span></div>` : ''}
      <h1 class="title center" style="margin-top:0">${t.backup ? 'Backing up' : 'Sending to ' + esc(devName(t.to))}</h1>${water(pct, c.id, t.paused || t.dropped, txLeft())}
      <p class="meta"><span id="bytes-${c.id}">${size(t.done)} of ${size(t.total)}</span><span>·</span><span>${linkLabel()}</span><span>·</span><span>${S.opts.verify ? 'checking each file' : 'not verifying'}</span></p>
      <span class="grow"></span><p class="sub center">You can leave the app. Progress shows in your notifications.</p>`,
      `<button class="btn tonal big" data-a="pause">${ic(t.paused ? 'play_arrow' : 'pause', 'f')} ${t.paused ? 'Resume' : 'Pause'}</button><button class="btn" data-a="cancel">Cancel</button>`);
  },
  recv(c) {
    const t = S.tx; if (!t || t.to !== c.id) return P.done(c);
    const pct = t.done / t.total * 100;
    return scr(top(''), `<h1 class="title center" style="margin-top:0">Receiving from ${esc(devName(t.from))}</h1>${water(pct, c.id, t.paused || t.dropped, txLeft())}
      <p class="meta"><span id="bytes-${c.id}">${size(t.done)} of ${size(t.total)}</span><span>·</span><span>${t.items.slice(0, 3).map(i => i[0]).join(', ')}${t.items.length > 3 ? '…' : ''}</span></p>
      <span class="grow"></span><p class="sub center">Saving to ${c.kind === 'phone' ? 'the right apps (photos to Photos, texts to Messages)' : 'Downloads › FluidTransfer'}.</p>`,
      `<button class="btn" data-a="cancel">Stop</button>`);
  },
  done(c) {
    const l = S.last; if (!l) { home(c); return P.home(c); }
    const sender = l.from === c.id;
    const steps = l.items.some(i => /Apps|App list/.test(i[0])) ? [['chat','WhatsApp chats','Use WhatsApp’s own chat transfer'],['account_balance','Banking apps','Sign in again; they don’t allow copying'],['key','Authenticator codes','Export them inside each authenticator app']] : [];
    return scr(`<div class="top"></div>`, `<div class="big-check">${ic('check','f')}</div><h1 class="title center">${sender ? 'All done' : 'Received'}</h1>
      <p class="lede center">${size(l.total)} ${sender ? 'is on ' + esc(devName(l.to)) : 'from ' + esc(devName(l.from))}. ${S.opts.verify ? 'Every file was checked.' : ''}</p>
      <div class="list report">${l.items.slice(0, 5).map(i => `<div class="li">${ic('check_circle','f')}<span class="t"><b>${esc(i[0])}</b></span><span class="val">${size(i[1])}</span></div>`).join('')}${l.items.length > 5 ? `<div class="li"><span class="t"><small>and ${l.items.length - 5} more</small></span></div>` : ''}</div>
      ${steps.length ? `<h3>Needs one step from you</h3><div class="list report">${steps.map(([i, t, s]) => `<div class="li">${ic(i)}<span class="t"><b>${t}</b><small>${s}</small></span></div>`).join('')}</div>` : ''}
      ${DEV[l.to].kind === 'phone' && sender ? `<button class="link" data-a="go" data-v="checklist">Setting up a new phone? See what’s left</button>` : ''}`,
      `${!sender ? `<button class="btn tonal big" data-a="snackMsg" data-v="Opening the folder">${ic('folder_open')} Open folder</button>` : ''}<button class="btn fill big" data-a="home">Done</button>`);
  },
  checklist(c) {
    const items = [['connect','Connect both phones'],['photos','Move photos, messages and contacts'],['wifi','Move Wi-Fi passwords'],['apps','Reinstall your apps','Opens each one in its store'],['sms','Make this your messaging app','So your old texts show up'],['2fa','Move authenticator codes','Do this in each authenticator app'],['wipe','Wipe the old phone','Only after everything above']];
    return scr(top('New phone'), `<p class="lede">${S.done.size} of ${items.length} done</p><div class="list">${items.map(([k, t, s]) => `<label class="li"><input type="checkbox" data-t="chk:${k}" ${S.done.has(k) ? 'checked' : ''} style="width:22px;height:22px;accent-color:var(--aq)"><span class="t"><b>${t}</b>${s ? `<small>${s}</small>` : ''}</span></label>`).join('')}</div>`);
  },
  backup(c) {
    const r = 42, C = 2 * Math.PI * r, fail = S.bfail && c.id === 'phone', target = c.id === 'phone' ? devName('pc') : devName('nas');
    return scr(top('Back up this ' + word(c)), `${fail ? `<div class="note err">${ic('sync_problem')}<span><b>Last night’s backup didn’t run</b>${esc(target)} was asleep. It tries again tonight, or back up now.</span></div>` : ''}
      <div class="status"><div class="ring"><svg viewBox="0 0 100 100"><circle cx="50" cy="50" r="${r}" fill="none" stroke="var(--s2)" stroke-width="9"/><circle cx="50" cy="50" r="${r}" fill="none" stroke="var(--aq)" stroke-width="9" stroke-linecap="round" stroke-dasharray="${C}" stroke-dashoffset="${C * (1 - S.covered / 100)}"/></svg><b>${S.covered}%</b></div>
      <div><h4>${fail ? 'Backed up 3 days ago' : c.id === 'phone' ? 'Backed up 2 days ago' : 'Backed up yesterday'}</h4><p class="sub" style="margin:4px 0 0">${S.covered === 100 ? 'Everything is included.' : 'All but WhatsApp Video (1.2 GB).'}</p>${S.covered < 100 ? `<button class="link" style="padding:0;min-height:36px" data-a="cover">Include it</button>` : ''}</div></div>
      <button class="btn fill big" data-a="backupNow">${ic('backup','f')} Back up now</button>
      <div class="list" style="margin-top:16px">
        <div class="li">${ic('schedule')}<span class="t"><b>Back up automatically</b><small>${S.autoBackup ? (c.kind === 'phone' ? 'Every night, while charging on Wi-Fi' : 'Every day; missed runs catch up when the app opens') : 'Off'}</small></span>${sw('autoBackup', S.autoBackup, 'Automatic backup')}</div>
        <button class="li" data-a="sheet" data-v="places">${ic('save')}<span class="t"><b>Saved to ${esc(target)}</b><small>Encrypted · keeps 7 daily, 4 weekly, 6 monthly</small></span>${ic('chevron_right')}</button>
        <button class="li" data-a="go" data-v="restore">${ic('history')}<span class="t"><b>Restore</b><small>Everything or single items, from any date</small></span>${ic('chevron_right')}</button>
      </div>`);
  },
  restore(c) {
    const dates = [['Mon 8 Dec', 41.2],['Sun 7 Dec', 41.0],['Mon 1 Dec', 40.4],['Mon 24 Nov', 39.7],['Mon 17 Nov', 38.9]];
    return scr(top('Restore'), `<p class="lede">Pick a day. Newer files on the ${word(c)} are kept.</p>
      <div class="list">${dates.map(([d, g], i) => `<button class="li" aria-pressed="${i === c.restoreSel}" data-a="rsel" data-v="${i}">${ic(i === c.restoreSel ? 'radio_button_checked' : 'radio_button_unchecked')}<span class="t"><b>${d}${i === 0 ? ' · latest' : ''}</b><small>${size(g)}</small></span></button>`).join('')}</div>
      <div class="list"><button class="li" data-a="sheet" data-v="ritems">${ic('checklist')}<span class="t"><b>Pick items to restore</b><small>Just photos, just one folder…</small></span>${ic('chevron_right')}</button><button class="li" data-a="snackMsg" data-v="Choose a device: Galaxy S25, Alex-Desktop…">${ic('phonelink')}<span class="t"><b>Restore to another device</b><small>Put this backup on a new phone or PC</small></span>${ic('chevron_right')}</button></div>`,
      c.restoring ? `<div class="pill" style="justify-self:center"><span class="spin"></span>Checking the backup is intact…</div>` : `<button class="btn fill big" data-a="restore">Restore ${dates[c.restoreSel][0]}</button>`);
  },
  settings(c) {
    const t = themeOf(c), row = (col, icon, title, sub, a, right = ic('chevron_right')) => `<${a ? `button class="li" ${a}` : 'div class="li"'}><span class="bub" style="background:${col}">${ic(icon,'f')}</span><span class="t"><b>${title}</b>${sub ? `<small>${sub}</small>` : ''}</span>${right}</${a ? 'button' : 'div'}>`;
    const C1 = 'color-mix(in srgb,var(--p) 85%,#fff)', C2 = 'color-mix(in srgb,var(--aq) 85%,#fff)';
    return scr(top('Settings'), `
      <h3>Connection</h3><div class="list">${row(C1,'cable','Connection type', METHODS.find(m => m[0] === S.method)[1], 'data-a="connSheet"')}${row(C1,'devices','Your devices', linkedFor(c).length + ' connected before', 'data-a="go" data-v="devices"')}${row(C1,'radar','Visible to devices nearby','Only on private networks','',sw('discover', S.discover, 'Visible nearby'))}</div>
      <h3>Transfers</h3><div class="list">${row(C2,'tune','Transfer options', {ask:'Ask about duplicates', skip:'Skip duplicates', both:'Keep both copies', replace:'Replace older'}[S.opts.dup] + (S.opts.verify ? ' · verify files' : ''), 'data-a="sheet" data-v="opts"')}${row(C2,'download_done','Accept from my devices automatically','Others always ask first','',sw('autoAccept', S.autoAccept, 'Auto accept'))}${row(C2,'folder','Where received files are saved', S.save === 'sort' ? (c.kind === 'phone' ? 'Sorted: photos to Gallery, music to Music…' : 'Sorted: photos to Pictures, music to Music…') : 'All in one folder', 'data-a="sheet" data-v="saveto"')}${row(C2,'swap_vert','History','What you’ve sent and received','data-a="go" data-v="history"')}</div>
      <h3>Backup</h3><div class="list">${row(C1,'cloud_done','Backup', S.autoBackup ? 'Automatic · encrypted' : 'Manual · encrypted', 'data-a="go" data-v="backup"')}</div>
      <h3>Look and feel</h3><div class="list">${row(C2,'palette','Theme and colours', PRESETS[t.preset]?.[0] || 'Custom' , 'data-a="go" data-v="look"')}${row(C2,'wallpaper','Wallpaper', {black:'Black', dark:'Dark', light:'Light', system:'Match system'}[t.wall], 'data-a="go" data-v="look"')}</div>
      <h3>Notifications</h3><div class="list">${row(C1,'notifications','Notifications','Progress while sending, and when done','data-a="go" data-v="notif"')}</div>
      <h3>Privacy and security</h3><div class="list">${row(C2,'lock','Lock with PIN or password','Fingerprint and face unlock work too','',sw('lock', S.lock, 'App lock'))}${row(C2,'content_paste','Shared clipboard','Copy on one device, paste on another','',sw('clip', S.clip, 'Shared clipboard'))}${row(C2,'encrypted','Encryption','Always on for transfers and backups','', '')}</div>
      <h3>About</h3><div class="list">${row(C1,'info','About and updates', c.update === 'done' ? 'Version 1.0.1' : 'Version 1.0.0 · up to date', 'data-a="go" data-v="about"')}${row(C1,'help','Help and feedback','', 'data-a="snackMsg" data-v="Opens the help guide"')}</div>`);
  },
  look(c) {
    const t = themeOf(c);
    const walls = [['black','Black','#000','#f2f3f8'],['dark','Dark','#16171c','#eceef4'],['light','Light','#fbfbfe','#16171c'],['system','System','linear-gradient(135deg,#000 50%,#fbfbfe 50%)','#888']].map(([v, l, bg, fg]) => `<button class="wall" aria-pressed="${t.wall === v}" data-a="wall" data-v="${v}" style="background:${bg};color:${fg}">${l}</button>`).join('');
    const presets = Object.entries(PRESETS).map(([k, [l, p, aq]]) => `<button class="preset" aria-pressed="${t.preset === k}" data-a="preset" data-v="${k}"><span class="pv" style="background:#0d0e12"><i style="background:${p}"></i><i style="background:${aq}"></i></span>${l}</button>`).join('');
    const sws = (key) => SWATCH.map(h => `<button class="swatch" style="background:${h}" aria-pressed="${t[key] === h}" data-a="sw-${key}" data-v="${h}" aria-label="Colour ${h}"></button>`).join('') + `<label class="swatch custom" title="Any colour" aria-pressed="${!SWATCH.includes(t[key])}"><input type="color" data-t="color:${key}" value="${t[key]}" aria-label="Pick any colour"></label>`;
    return scr(top('Look and feel'), `
      <div class="preview"><div class="action primary" style="margin:0;padding:14px"><span class="ic">${ic('arrow_upward','f')}</span><span class="grow"><b style="font-size:17px">Send</b><small>Preview</small></span></div><div style="display:flex;gap:8px;margin-top:10px"><span class="pill" style="align-self:auto"><span class="dot"></span>Connected</span><span class="pill" style="align-self:auto;color:var(--p)">${ic('palette')}${PRESETS[t.preset]?.[0] || 'Custom'}</span></div></div>
      <h3>Wallpaper</h3><div class="walls">${walls}</div>
      <h3>Themes</h3><div class="presets">${presets}</div>
      <h3>Main colour</h3><div class="swatches">${sws('p')}</div>
      <h3>Second colour</h3><div class="swatches">${sws('aq')}</div>
      <h3>Corners</h3><div class="seg2">${['Square','Soft','Round'].map((l, i) => `<button aria-pressed="${t.corners === i}" data-a="corners" data-v="${i}">${l}</button>`).join('')}</div>
      <h3>Text size · ${t.text}%</h3><input type="range" class="range" min="85" max="130" step="5" value="${t.text}" data-t="text" aria-label="Text size">
      <div class="list" style="margin-top:12px"><div class="li"><span class="t"><b>Less motion</b><small>Turns off waves and animations</small></span>${sw('calm', t.calm, 'Less motion')}</div>
      <div class="li"><span class="t"><b>Same look on all my devices</b><small>Your phone and computers match</small></span>${sw('sync', S.theme.sync, 'Same look everywhere')}</div></div>
      <button class="btn wide" data-a="resetLook">Reset to default</button>`);
  },
  notif(c) {
    return scr(top('Notifications'), `<div class="list"><div class="li"><span class="t"><b>Show progress while sending</b><small>A live notification with Pause and Cancel</small></span>${sw('nProgress', S.nProgress, 'Progress')}</div><div class="li"><span class="t"><b>Tell me when it’s done</b><small>Or if something needs you</small></span>${sw('nDone', S.nDone, 'Done')}</div></div>
      <button class="btn tonal wide" data-a="previewNotif">${ic('visibility')} Show me what they look like</button>`);
  },
  devices(c) {
    const l = linkedFor(c);
    return scr(top('Your devices'), l.length ? `<div class="list">${l.map(d => `<button class="li" data-a="dev" data-v="${d.id}">${ic(d.icon)}<span class="t"><b>${esc(d.name)}</b><small>${d.away ? d.away : esc(d.os) + ' · online'}</small></span><span style="width:9px;height:9px;border-radius:50%;background:${d.away ? 'var(--line)' : 'var(--aq)'}"></span></button>`).join('')}</div>`
      : `<div class="big-check" style="background:var(--s1);color:var(--mut)">${ic('link_off')}</div><p class="lede center">None yet. Tap Send and nearby devices show up.</p>`, `<p class="sub center" style="margin:0">New devices show up by themselves when you tap Send and FluidTransfer is open on them.</p>`);
  },
  history(c) {
    const rows = S.history.filter(h => h.from === c.id || h.to === c.id);
    return scr(top('History'), rows.length ? `<div class="list">${rows.map(h => { const out = h.from === c.id, i = S.history.indexOf(h); return `<div class="li">${ic(h.st === 'failed' ? 'error' : out ? 'arrow_upward' : 'arrow_downward')}<span class="t"><b>${esc(h.title)}</b><small>${out ? 'To' : 'From'} ${esc(devName(out ? h.to : h.from))} · ${esc(h.when)} · ${h.st === 'failed' ? '<span style="color:var(--err)">Stopped at 64%</span>' : h.st === 'canceled' ? 'Canceled' : size(h.gb)}</small></span>${out && h.title !== 'Backup' ? `<button class="btn sm" data-a="resend" data-v="${i}">${h.st === 'failed' ? 'Resume' : 'Resend'}</button>` : ''}</div>`; }).join('')}</div>`
      : `<div class="big-check" style="background:var(--s1);color:var(--mut)">${ic('swap_vert')}</div><p class="lede center">Nothing sent yet.</p>`);
  },
  about(c) {
    const u = {idle:`<button class="btn tonal wide" data-a="check">Check for updates</button>`,
      checking:`<div class="pill"><span class="spin"></span>Checking…</div>`,
      found:`<div class="note">${ic('system_update')}<span><b>Version 1.0.1 is ready</b>Faster photo transfers on Wi-Fi.<button class="btn" data-a="upd">Update now</button></span></div>`,
      busy:`<div class="pill"><span class="spin"></span>Downloading and checking it’s genuine… ${c.upPct}%</div>`,
      done:`<div class="note ok">${ic('verified','f')}<span><b>Updated to 1.0.1</b>Checked against the official key before installing.</span></div>`}[c.update];
    return scr(top('About and updates'), `<div style="display:grid;justify-items:center;gap:8px;margin:8px 0 18px">${logo(84)}<b style="font-size:20px">FluidTransfer</b></div>
      <div class="list"><div class="kv"><span>Version</span><span>${c.update === 'done' ? '1.0.1' : '1.0.0'}</span></div><div class="kv"><span>Genuine copy</span><span class="ok-t">${ic('verified','f')} Yes</span></div><div class="kv"><span>Last checked</span><span>Today, 9:12 AM</span></div></div>
      ${u}<div class="list" style="margin-top:14px"><div class="li"><span class="t"><b>Check every day</b><small>Tells you when there’s an update. Sends nothing about you.</small></span>${sw('noop', true, 'Check daily')}</div><div class="li"><span class="t"><b>Try beta versions</b></span>${sw('noop', false, 'Beta')}</div></div>`);
  },
};

/* ---------- sheets ---------- */
function sheet(c) {
  const wrap = (h) => `<div class="scrim" data-a="closeSheet"><div class="sheet" data-a="stay"><div class="hd"></div>${h}</div></div>`;
  const o = otherC(c);
  switch (c.sheet) {
    case 'albums': return wrap(`<h4>Albums and folders</h4><p class="sub">Leave out anything you don’t need.</p>${cats(c).filter(k => k.subs).map(k => `<h3>${k.name}</h3><div class="list" style="padding:0 14px">${k.subs.map(([n, g]) => `<label class="opt"><input type="checkbox" data-t="sub:${k.id}:${n}" ${c.off[k.id]?.has(n) ? '' : 'checked'}><span class="t">${n}</span><small class="sub">${size(g)}</small></label>`).join('')}</div>`).join('')}<button class="btn fill big" data-a="closeSheet">Done</button>`);
    case 'opts': {
      const r = (v, l, s) => `<label class="opt"><input type="radio" name="dup-${c.id}" data-t="dup:${v}" ${S.opts.dup === v ? 'checked' : ''}><span class="t">${l}<small>${s}</small></span></label>`;
      const ck = (k, l, s) => `<label class="opt"><span class="t">${l}<small>${s}</small></span>${sw('o:' + k, S.opts[k], l)}</label>`;
      return wrap(`<h4>Transfer options</h4><h3>If a file is already there</h3><div class="list" style="padding:0 14px">${r('ask','Ask me each time','Shows what’s already there, then you choose')}${r('skip','Skip it','Fastest; nothing is copied twice')}${r('both','Keep both','Adds “(1)” to the new copy')}${r('replace','Replace if newer','Keeps the most recent version')}</div>
        <h3>More</h3><div class="list" style="padding:0 14px">${ck('verify','Check every file after copying','Makes sure nothing got corrupted')}${ck('keep','Keep folders and dates','Photos stay in their albums with original dates')}${ck('heic','Convert HEIC photos to JPG','For computers and apps that can’t open HEIC')}${ck('move','Free up space afterwards','Deletes from this device only after the copy is checked')}</div>
        ${S.opts.move ? `<div class="note warn">${ic('warning')}<span>Files are removed from this ${word(c)} after they arrive safely.</span></div>` : ''}<button class="btn fill big" data-a="closeSheet">Done</button>`);
    }
    case 'conn': return wrap(`<h4>Connection type</h4><p class="sub">How FluidTransfer reaches your other devices. It doesn’t change your Wi-Fi; that stays in your phone or computer settings. Every way is encrypted.</p><div class="list" style="padding:0 14px;margin-top:10px">${METHODS.map(([v, l, s, i]) => `<label class="opt"><input type="radio" name="m-${c.id}" data-t="method:${v}" ${S.method === v ? 'checked' : ''}><span class="t">${l}${v === 'auto' ? ' (recommended)' : ''}<small>${s}</small></span>${ic(i)}</label>`).join('')}</div>${S.method === 'tether' ? `<div class="note">${ic('info')}<span>On the phone: Settings › Network › Hotspot and tethering › USB tethering. The computer then connects over the cable.</span></div>` : ''}<button class="btn fill big" data-a="closeSheet">Done</button>`);
    case 'via': { const best = S.link === 'usb' ? 'usb' : 'wifi'; return wrap(`<h4>How should it travel?</h4><p class="sub">To ${esc(devName(c.dest || 'pc'))}. Everything is encrypted either way.</p><div class="list" style="margin-top:10px">${VIA.map(([v, l, s, i]) => `<button class="li" data-a="via" data-v="${v}">${ic(i)}<span class="t"><b>${l}${v === best ? ' · recommended' : ''}</b><small>${s}</small></span>${ic('chevron_right')}</button>`).join('')}</div><label class="opt" style="padding:0 6px"><input type="checkbox" data-t="viaRemember" ${S.viaRemember ? 'checked' : ''}><span class="t">Always use my choice<small>Change it later in Settings › Connection type</small></span></label>`); }
    case 'dup': return wrap(`<h4>Some files are already there</h4><p class="sub">1,204 photos and 38 videos are already on ${esc(devName(S.tx ? S.tx.to : 'pc'))}. The transfer is paused until you choose.</p><div class="list" style="margin-top:10px">${[['skip','Skip them','Recommended · nothing is copied twice','fast_forward'],['both','Keep both','New copies get “(1)” added','content_copy'],['replace','Replace if newer','Keeps the most recent version','published_with_changes']].map(([v, l, s, i]) => `<button class="li" data-a="dupPick" data-v="${v}">${ic(i)}<span class="t"><b>${l}</b><small>${s}</small></span></button>`).join('')}</div><label class="opt" style="padding:0 6px"><input type="checkbox" data-t="dupRemember" ${S.dupRemember ? 'checked' : ''}><span class="t">Do this every time</span></label>`);
    case 'saveto': return wrap(`<h4>Where received files are saved</h4><p class="sub">When another device sends something to this ${word(c)}.</p><div class="list" style="padding:0 14px;margin-top:10px"><label class="opt"><input type="radio" name="sv-${c.id}" data-t="save:sort" ${S.save === 'sort' ? 'checked' : ''}><span class="t">Sort them for me<small>${c.kind === 'phone' ? 'Photos and videos go to your Gallery, music to Music, contacts and texts into their apps, everything else to Downloads' : 'Photos to Pictures, videos to Videos, music to Music, everything else to Documents'}</small></span></label><label class="opt"><input type="radio" name="sv-${c.id}" data-t="save:one" ${S.save === 'one' ? 'checked' : ''}><span class="t">Keep everything in one folder<small>${c.kind === 'phone' ? 'Downloads/FluidTransfer' : 'Downloads\\FluidTransfer'} · you can pick another</small></span></label></div><button class="btn fill big" data-a="closeSheet">Done</button>`);
    case 'approve': return wrap(`<h4>Connect ${esc(devName(S.pairing ? S.pairing.by : o.id))}?</h4><p class="sub">Check it shows the same number.</p><div class="code">482 913</div><p class="sub">It will be able to send files to this ${word(c)} and back up here.</p><div style="display:grid;gap:8px;margin-top:14px"><button class="btn fill big" data-a="approve">Connect</button><button class="btn" data-a="decline">Not this one</button></div>`);
    case 'incoming': return wrap(`<h4>${esc(devName('s25'))} wants to send</h4><p class="sub">Photos, Messages, Contacts and 3 more · 18.2 GB</p><div class="note">${ic('sd_card')}<span>This phone has ${size(DEV.phone.free)} free. Enough room.</span></div><div style="display:grid;gap:8px"><button class="btn fill big" data-a="acceptIn">Accept</button><button class="btn" data-a="closeSheet">Decline</button></div>`);
    case 'share': return wrap(`<h4>Share 3 photos</h4><div class="thumbs"><i style="background:linear-gradient(135deg,#f6a35c,#c4416b)"></i><i style="background:linear-gradient(135deg,#59b6e8,#2b4fb0)"></i><i style="background:linear-gradient(135deg,#7fd18b,#2a7d5c)"></i></div>
      <div class="targets"><button class="me" data-a="shareSend"><span class="av">${logo(56)}</span>Send to my PC</button><button data-a="stay"><span class="av">${ic('chat')}</span>Messages</button><button data-a="stay"><span class="av">${ic('mail')}</span>Email</button><button data-a="stay"><span class="av">${ic('nearby')}</span>Quick Share</button></div>`);
    case 'places': return wrap(`<h4>Where backups go</h4><p class="sub">Add as many as you like. Each gets its own schedule.</p><div class="list" style="margin-top:10px">${[['computer', c.id === 'phone' ? devName('pc') : devName('nas'), 'In use · 41.2 GB', true],['dns','Living-room NAS','FluidTransfer Server'],['usb','USB drive or SD card','Plug in to choose'],['cloud','S3, Backblaze B2, R2','Your own bucket'],['folder_shared','Nextcloud / WebDAV, SFTP, SMB','Your own server'],['add_to_drive','Google Drive, OneDrive, Dropbox','Encrypted before upload']].map(([i, t, s, on]) => `<button class="li" data-a="snackMsg" data-v="${on ? 'Already backing up here' : 'Set up ' + t.split(',')[0]}">${ic(i)}<span class="t"><b>${t}</b><small>${s}</small></span>${on ? ic('check_circle','f') : ic('add')}</button>`).join('')}</div>`);
    case 'ritems': return wrap(`<h4>Pick items to restore</h4><div class="list" style="padding:0 14px">${cats(c).slice(0, 8).map(k => `<label class="opt"><input type="checkbox" ${k.id === 'photos' || k.id === 'pictures' ? 'checked' : ''}><span class="t">${k.name}</span><small class="sub">${size(catSize(c, k))}</small></label>`).join('')}</div><button class="btn fill big" data-a="restoreItems">Restore selected</button>`);
    case 'dev': {
      const d = DEV[c.devSel]; if (!d) return '';
      const steps = ['Found it on the network', 'Secure connection', 'It’s the same device you linked', 'Speed: 91 MB/s'];
      return wrap(`<h4>${esc(d.name)}</h4><p class="sub">${esc(d.os)}</p>${c.test >= 0 ? `<div style="margin-top:10px">${steps.map((s, i) => `<div class="li" style="min-height:40px;padding:4px 0">${i < c.test ? ic('check_circle', 'f') : i === c.test ? '<span class="spin"></span>' : ic('radio_button_unchecked')}<span class="t">${s}</span></div>`).join('')}</div>` : ''}
        <div class="list" style="margin-top:12px"><button class="li" data-a="test">${ic('network_check')}<span class="t"><b>Test connection</b></span></button><button class="li" data-a="snackMsg" data-v="Rename (a text field in the real app)">${ic('edit')}<span class="t"><b>Rename</b></span></button><button class="li" data-a="unlink" style="color:var(--err)">${ic('link_off')}<span class="t"><b>Unlink</b><small>It can’t connect again until you re-link it</small></span></button></div>`);
    }
  }
  return '';
}

/* ---------- notifications ---------- */
function ntfBody(c, compact) {
  const t = S.tx, mine = t && (t.from === c.id || t.to === c.id), head = (txt) => `<div class="hd2">${logo(compact ? 16 : 20, true)}<span>FluidTransfer · ${txt} · now</span></div>`;
  if (mine) {
    const pct = t.done / t.total * 100, out = t.from === c.id;
    return `${head(out ? (t.backup ? 'Backup' : 'Sending') : 'Receiving')}<b>${out ? (t.backup ? 'Backing up to ' : 'Sending to ') + esc(devName(t.to)) : 'Receiving from ' + esc(devName(t.from))}</b><p id="ntxt-${c.id}">${Math.floor(pct)}% · ${size(t.done)} of ${size(t.total)} · ${txLeft().toLowerCase()}</p><div class="bar2"><i id="nbar-${c.id}" style="width:${pct}%"></i></div><div class="acts"><button data-a="pause">${t.paused ? 'Resume' : 'Pause'}</button><button data-a="cancel">Cancel</button></div>`;
  }
  if (S.last && (S.last.from === c.id || S.last.to === c.id)) return `${head('Done')}<b>${S.last.from === c.id ? 'All done · ' + size(S.last.total) + ' sent' : 'Received ' + size(S.last.total)}</b><p>${S.last.from === c.id ? 'Everything is on ' + esc(devName(S.last.to)) : 'From ' + esc(devName(S.last.from))}${S.opts.verify ? ', every file checked' : ''}.</p><div class="acts"><button data-a="openFromNtf">Open</button></div>`;
  return '';
}
function phoneOverlays(c) {
  let h = '';
  if (c.heads && ntfBody(c)) h += `<div class="ntf heads" data-a="openFromNtf">${ntfBody(c)}</div>`;
  if (c.shade) {
    const n = ntfBody(c);
    h += `<div class="shade" data-a="shade"><div class="qs">${['wifi','bluetooth','flashlight_on','do_not_disturb_on'].map((i, k) => `<span class="${k < 2 ? 'on' : ''}">${ic(i,'f')}</span>`).join('')}</div>${n ? `<div class="ntf" data-a="stay">${n}</div>` : `<p style="text-align:center;color:#a8abb9">No notifications</p>`}<p style="text-align:center;color:#a8abb9;font-size:13px;margin-top:auto">Tap anywhere to close</p></div>`;
  }
  return h;
}

function sysOverlay(c) {
  if (!c.sys) return '';
  const [icon, title, sub, btns] = SYS[c.sys], style = c.kind === 'phone' ? 'and' : c.os;
  const isAllow = b => /^(Allow|Open|Select|OK)/.test(b);
  const bs = btns.map(b => `<button class="${isAllow(b) ? 'yes' : ''}" data-a="${isAllow(b) ? 'sysAllow' : 'sysDeny'}">${b}</button>`).join('');
  if (style === 'and') return `<div class="sysd"><div class="sysc and">${ic(icon, 'f')}<b>${title}</b>${sub ? `<p>${sub}</p>` : ''}<div class="sb2">${bs}</div></div></div>`;
  if (style === 'win') return `<div class="sysd"><div class="sysc win"><small>Windows Security</small><b>${title}</b><p>${sub}</p><div class="sb2">${bs}</div></div></div>`;
  return `<div class="sysd"><div class="sysc mac">${logo(56)}<b>${title}</b>${sub ? `<p>${sub}</p>` : ''}<div class="sb2">${bs}</div></div></div>`;
}

/* ---------- window shapes: the same names and sizes as lib/ui/layout.dart ---------- */
const BP = {medium: 600, wide: 840, veryWide: 1600, short: 480, veryShort: 360, tallAspect: 9 / 16};
const SHAPES = {narrowTall: [390, 844], medium: [720, 900], wide: [1280, 800], veryWide: [2560, 1080], shortWide: [844, 390], veryShort: [1280, 340]};
const SHAPE_NAME = {narrowTall: 'Narrow tall', medium: 'Medium', wide: 'Wide', veryWide: 'Very wide', shortWide: 'Short wide', veryShort: 'Very short'};
const shapeOf = (w, h) => h < BP.veryShort ? 'veryShort' : w < BP.medium ? 'narrowTall' : h < BP.short ? 'shortWide'
  : w < BP.wide && w / h <= BP.tallAspect ? 'narrowTall' : w < BP.wide ? 'medium' : w < BP.veryWide ? 'wide' : 'veryWide';
let FRAME = 'free';
const TABS = [['home', 'swap_horiz', 'Home'], ['files', 'folder', 'Files'], ['backup', 'cloud_done', 'Backup'], ['settings', 'settings', 'Settings']];
const tabOf = c => c.stack.includes('files') ? 'files' : c.stack.some(v => ['settings', 'look', 'notif', 'devices', 'history', 'about'].includes(v)) ? 'settings' : c.stack.some(v => ['backup', 'restore'].includes(v)) ? 'backup' : 'home';
// The app's navigation: a bottom bar, a rail or a sidebar, picked by CSS container queries on the window.
const shell = (c, body) => {
  const bare = c.stack[0] === 'welcome';
  const t = tabOf(c);
  const nav = TABS.map(([v, i, l]) => `<button data-a="tab" data-v="${v}" ${t === v ? 'aria-current="page"' : ''}><span class="pill">${ic(i, t === v ? 'f' : '')}</span><span class="lbl">${l}</span></button>`).join('');
  return `<div class="shell${bare ? ' bare' : ''}"><div class="main">${body}</div><nav class="anav" aria-label="FluidTransfer">${nav}</nav></div>`;
};
function frameDesk() {
  const shaped = S.view === 'shape', wrap = $('#deskWrap'), fit = $('#deskFit'), win = $('#desk');
  wrap.classList.toggle('shaped', shaped);
  $('#shapeBar').hidden = !shaped;
  $('#deskCap').textContent = shaped ? 'One app, one set of screens: only the arrangement follows the window' : 'Windows, macOS and Linux computer';
  document.querySelectorAll('[data-shape]').forEach(b => b.setAttribute('aria-pressed', b.dataset.shape === FRAME));
  win.classList.toggle('free', shaped && FRAME === 'free');
  // Only these properties: the theme's colours live in the same inline style.
  const set = (el, props) => { for (const [k, v] of Object.entries(props)) v === '' ? el.style.removeProperty(k) : el.style.setProperty(k, v); };
  const sized = shaped && FRAME !== 'free';
  const [w, h] = SHAPES[FRAME] || [0, 0], H = h + 40; // + the window's title bar
  const s = sized ? Math.min(1, (wrap.clientWidth || innerWidth - 32) / w, Math.max(240, innerHeight - 200) / H) : 1;
  set(win, sized ? {width: w + 'px', height: H + 'px', 'min-height': '0', 'max-height': 'none', transform: `scale(${s})`, 'transform-origin': '0 0'}
    : {width: '', height: '', 'min-height': '', 'max-height': '', transform: '', 'transform-origin': ''});
  set(fit, sized ? {width: Math.round(w * s) + 'px', height: Math.round(H * s) + 'px'} : {width: '', height: ''});
}
new ResizeObserver(() => {
  const a = $('#desk .app'); if (!a) return;
  const w = Math.round(a.clientWidth), h = Math.round(a.clientHeight), sh = shapeOf(w, h);
  $('#shapeOut').textContent = `${SHAPE_NAME[sh]} · ${w} × ${h}`;
}).observe($('#desk'));
addEventListener('resize', () => { if (S.view === 'shape') frameDesk(); });
document.addEventListener('click', e => { const b = e.target.closest('[data-shape]'); if (b) { FRAME = b.dataset.shape; render(); } });

/* ---------- render ---------- */
function renderC(c) {
  if (!visible(c.id)) return;
  const el = c.id === 'phone' ? $('#phone') : $('#desk'), v = cur(c);
  applyTheme(el, themeOf(c));
  const body = shell(c, (P[v] || P.home)(c) + sheet(c)) + (c.snack && !c.sheet ? `<div class="snack" role="status">${ic(c.snack.icon)}<span>${esc(c.snack.msg)}</span></div>` : '');
  const keep = el.dataset.v === v ? $('.body', el)?.scrollTop : 0;
  if (c.id === 'phone') {
    const t = S.tx, live = t && (t.from === 'phone' || t.to === 'phone');
    const sysH = sysOverlay(c);
    el.innerHTML = `<div class="sb" data-a="shade" title="Pull down notifications"><span>9:41${live ? `<span class="live">${logo(16, true)}<span id="live-phone">${Math.floor(t.done / t.total * 100)}%</span></span>` : ''}</span><span>${S.near === 'wifioff' ? ic('wifi_off') : ic('wifi')}${S.link === 'usb' || S.link === 'tether' ? ic('usb') : ''}${ic('battery_5_bar')}</span></div>`
      + body + `<div class="gest"></div>` + phoneOverlays(c) + sysH;
  } else {
    const n = c.toast && ntfBody(c, true);
    el.innerHTML = `<div class="wt">${logo(18)}<span class="grow">FluidTransfer</span><span class="ctl"><span>—</span><span>▢</span><span>✕</span></span></div><div class="app" data-ctx="pc">${body}${sysOverlay(c)}</div>${n ? `<div class="dtoast" role="status">${n}</div>` : ''}`;
    const drop = $('#drop', el);
    if (drop) {
      drop.addEventListener('dragover', e => { e.preventDefault(); drop.classList.add('over'); });
      drop.addEventListener('dragleave', () => drop.classList.remove('over'));
      drop.addEventListener('drop', e => { e.preventDefault(); sendFiles([...e.dataTransfer.files]); });
    }
  }
  el.dataset.v = v;
  if (keep) { const b = $('.body', el); if (b) b.scrollTop = keep; }
}
function render() {
  frameDesk();
  $('#phoneWrap').hidden = !visible('phone');
  $('#deskWrap').hidden = !visible('pc');
  document.querySelectorAll('[data-g=view]').forEach(b => b.setAttribute('aria-pressed', b.dataset.v === S.view));
  renderC(S.C.phone); renderC(S.C.pc);
}

/* ---------- transfers ---------- */
let txT;
function startTx(from, to, items, backup = false) {
  S.tx = {from, to, items, total: items.reduce((a, [, g]) => a + g, 0), done: 0, paused: false, dropped: false, backup};
  const rc = S.C[to];
  if (rc) { rc.stack = ['home', 'recv']; rc.sheet = null; }
  for (const id of [from, to]) if (S.C[id] && S.nProgress) notify(S.C[id], 'tx');
  clearInterval(txT); txT = setInterval(tick, 200);
}
function tick() {
  const t = S.tx; if (!t) return clearInterval(txT);
  if (t.paused || t.dropped || document.hidden) return;
  if (S.opts.dup === 'ask' && !t.asked && !t.backup && t.done / t.total > .15 && S.C[t.from] && t.total > 1) { t.asked = true; t.paused = true; S.C[t.from].sheet = 'dup'; return render(); }
  t.done = Math.min(t.total, t.done + t.total / (rate() > .06 ? 40 : 75));
  if (t.done >= t.total) return finish();
  const pct = t.done / t.total * 100, set = (id, v) => { const e = document.getElementById(id); if (e) e.textContent = v; };
  for (const k of ['phone', 'pc']) {
    set('pct-' + k, Math.floor(pct) + '%'); set('left-' + k, txLeft()); set('bytes-' + k, `${size(t.done)} of ${size(t.total)}`); set('mini-' + k, Math.floor(pct) + '%');
    set('ntxt-' + k, `${Math.floor(pct)}% · ${size(t.done)} of ${size(t.total)} · ${txLeft().toLowerCase()}`);
    const l = document.getElementById('lvl-' + k); if (l) l.style.transform = `translateY(${200 * (1 - pct / 100) - 6}px)`;
    const nb = document.getElementById('nbar-' + k); if (nb) nb.style.width = pct + '%';
  }
  set('live-phone', Math.floor(pct) + '%');
}
function finish() {
  const t = S.tx; clearInterval(txT);
  S.history.unshift({title: t.backup ? 'Backup' : t.items.length === 1 ? t.items[0][0] : `${t.items[0][0]} + ${t.items.length - 1} more`, from: t.from, to: t.to, when: 'Today', gb: t.total, st: 'done'});
  S.last = {from: t.from, to: t.to, total: t.total, items: t.items, backup: t.backup};
  S.tx = null;
  for (const id of [t.from, t.to]) {
    const c = S.C[id]; if (!c) continue;
    if (t.backup && id === t.from) { S.bfail = false; if (cur(c) === 'send') c.stack.pop(); snack(c, 'Backed up. Everything is safe.'); }
    else if (cur(c) === 'send' || cur(c) === 'recv') c.stack[c.stack.length - 1] = 'done';
    if (S.nDone) notify(c, 'done');
  }
  render();
}
function sendFiles(files) {
  if (!files.length) return;
  const pc = S.C.pc;
  if (!S.paired) { go(pc, 'dest'); scan(1500); return render(); }
  const gb = Math.max(files.reduce((a, f) => a + f.size, 0) / 1073741824, 0.002);
  startTx('pc', 'phone', [[files.length === 1 ? files[0].name : `${files[0].name} + ${files.length - 1} more`, gb]]);
  go(pc, 'send'); render();
}

/* ---------- actions ---------- */
let scanT, testT, upT;
function scan(ms = 1800) { S.searching = true; clearTimeout(scanT); scanT = setTimeout(() => { S.searching = false; render(); }, ms); }
const A = {
  back: c => { if (c.shade) { c.shade = false; return; } if (c.sheet) { if (c.sheet === 'approve') return A.decline(c); c.sheet = null; return; } if (c.stack.length > 1) { if (cur(c) === 'match') { S.pairing = null; otherC(c).sheet = null; } c.stack.pop(); } },
  home: c => home(c),
  tab: (c, v) => { c.sheet = null; c.stack = v === 'home' ? ['home'] : ['home', v]; },  // draft 7: 'files' is one more place
  go: (c, v) => { if (v === 'other') c.otherTab = c.kind === 'phone' ? 'qr' : 'qr'; go(c, v); },
  sheet: (c, v) => { c.sheet = v; },
  closeSheet: c => { if (c.sheet === 'dup' && S.tx) S.tx.paused = false; c.sheet = null; },
  stay: () => {}, noop: () => {},
  connSheet: c => { c.sheet = 'conn'; },
  pick: c => { const o = otherC(c); S.pairing = {by: c.id}; c.stack = ['home', 'match']; if (visible(o.id)) o.sheet = 'approve'; },
  approve: c => {
    const pr = S.pairing || {by: otherC(c).id, target: c.id}; S.pairing = null;
    const by = S.C[pr.by], target = pr.target || otherC(by).id;
    if (target === otherC(by).id) S.paired = true; else S.extra = true;
    for (const x of [S.C.phone, S.C.pc]) x.sheet = null;
    by.dest = target; by.stack = ['home', 'dest', 'choose']; snack(by, 'Connected to ' + devName(target) + '. Next time it’s one tap.', 'link');
    if (S.C[target]) { snack(S.C[target], 'Connected to ' + devName(by.id), 'link'); }
  },
  decline: c => { c.sheet = null; if (S.pairing) S.pairing.declined = true; },
  rescan: () => { S.near = 'ok'; scan(); },
  wifiOn: () => { S.near = 'ok'; scan(); },
  otherTab: (c, v) => { c.otherTab = v; c.codeErr = ''; },
  cam: c => { c.cam = true; },
  code: c => { const v = ($('#otp-' + c.id)?.value || '').replace(/[\s-]/g, '').toUpperCase(); if (v === '7KQ4MZ') { c.codeErr = ''; A.pick(c); } else c.codeErr = v ? 'That code isn’t right or has expired. Get a new one on the other device.' : 'Type the code from the other device. Try 7KQ-4MZ.'; },
  startSend: c => { go(c, 'dest'); if (S.near !== 'wifioff') scan(1500); },
  dest: (c, v) => {
    const o = otherC(c).id, known = v === o ? S.paired : S.extra;
    c.dest = v;
    if (known) return go(c, 'choose');
    S.pairing = {by: c.id, target: v}; go(c, 'match');
    if (v === o && visible(o)) S.C[o].sheet = 'approve';
    else setTimeout(() => { if (S.pairing && !S.pairing.declined) { A.approve(S.C[o]); render(); } }, 2200);
  },
  tog: (c, v) => { c.on.has(v) ? c.on.delete(v) : c.on.add(v); },
  unpick: (c, v) => { c.custom.splice(+v, 1); },
  browse: c => { c.bpath = []; c.picks = new Map(c.custom.map(f => [f.key, f])); go(c, 'browse'); },
  into: (c, v) => { c.bpath.push(+v); },
  crumb: (c, v) => { c.bpath = c.bpath.slice(0, +v + 1); },
  addPicks: c => { c.custom = [...c.picks.values()]; c.stack.pop(); snack(c, `${c.custom.length} folder${c.custom.length === 1 ? '' : 's'} added`); },
  send: c => { if (S.method === 'ask') { c.sheet = 'via'; return; } A.doSend(c); },
  via: (c, v) => { S.link = v; if (S.viaRemember) S.method = v; c.sheet = null; A.doSend(c); },
  setLink: (c, v) => { S.link = v; if (v === 'tether') snack(c, 'Turn on USB tethering in the phone’s settings › Hotspot and tethering', 'info'); },
  dupPick: (c, v) => { if (S.dupRemember) S.opts.dup = v; c.sheet = null; if (S.tx) S.tx.paused = false; snack(c, {skip:'Skipping files that are already there', both:'Keeping both copies', replace:'Replacing older copies'}[v], 'info'); },
  ask: (c, v) => { c.sys = v; },
  sysAllow: c => { c.perm.add(c.sys); c.denied.delete(c.sys); c.sys = null; },
  sysDeny: c => { c.denied.add(c.sys); c.sys = null; },
  os: (c, v) => { c.os = v; },
  finishOnb: c => { home(c); if (!S.paired) scan(); },
  doSend: c => { const items = picked(c).map(k => [k.name, catSize(c, k)]).concat(c.custom.map(f => [f.name, f.gb])); startTx(c.id, c.dest, items); go(c, 'send'); },
  backupNow: c => { if (!S.paired && c.id === 'phone') { c.sheet = 'places'; return; } startTx(c.id, c.id === 'phone' ? 'pc' : 'nas', cats(c).filter(k => k.id !== 'music').map(k => [k.name, catSize(c, k)]), true); go(c, 'send'); },
  pause: () => { if (S.tx) S.tx.paused = !S.tx.paused; },
  cancel: () => { if (!S.tx) return; const t = S.tx; clearInterval(txT); S.history.unshift({title: t.backup ? 'Backup' : t.items[0][0], from: t.from, to: t.to, when: 'Today', gb: t.done, st: 'canceled'}); S.tx = null; for (const id of [t.from, t.to]) if (S.C[id]) { home(S.C[id]); S.C[id].shade = false; snack(S.C[id], 'Stopped. What already arrived is kept.', 'info'); } },
  resend: (c, v) => { const h = S.history[+v]; const to = DEV[h.to].away ? (c.id === 'phone' ? 'pc' : 'phone') : h.to; startTx(c.id, to, [[h.title, Math.max(h.gb, 0.05)]]); go(c, 'send'); },
  cover: c => { S.covered = 100; snack(c, 'WhatsApp Video will be backed up'); },
  rsel: (c, v) => { c.restoreSel = +v; },
  restore: c => { c.restoring = true; setTimeout(() => { c.restoring = false; home(c); snack(c, 'Restored. Newer files were kept.'); render(); }, 1800); },
  restoreItems: c => { c.sheet = null; snack(c, 'Restoring Photos from that day'); },
  wall: (c, v) => { themeOf(c).wall = v; },
  preset: (c, v) => { const t = themeOf(c); t.preset = v; t.p = PRESETS[v][1]; t.aq = PRESETS[v][2]; },
  'sw-p': (c, v) => { const t = themeOf(c); t.p = v; t.preset = 'custom'; },
  'sw-aq': (c, v) => { const t = themeOf(c); t.aq = v; t.preset = 'custom'; },
  corners: (c, v) => { themeOf(c).corners = +v; },
  resetLook: c => { Object.assign(themeOf(c), {wall:'black', preset:'fluid', p:'#0a84ff', aq:'#64d2ff', corners:2, text:100, calm:false}); },
  previewNotif: c => { if (!S.tx) { S.last = S.last || {from: c.id, to: c.id === 'phone' ? 'pc' : 'phone', total: 41.4, items: [['Photos', 18.4], ['Videos', 22.7], ['Messages', 0.21]]}; } if (c.id === 'phone') c.shade = true; else notify(c, 'done', 6000); },
  dev: (c, v) => { c.devSel = v; c.test = -1; c.sheet = 'dev'; },
  test: c => { c.test = 0; clearInterval(testT); testT = setInterval(() => { c.test++; if (c.test >= 4) clearInterval(testT); renderC(c); }, 550); },
  unlink: c => { const id = c.devSel; c.sheet = null; if (id === 'phone' || id === 'pc') { S.paired = false; S.tx = null; clearInterval(txT); home(S.C.phone); home(S.C.pc); scan(); } else S.extra = false; snack(c, 'Unlinked', 'link_off'); },
  check: c => { c.update = 'checking'; setTimeout(() => { c.update = 'found'; renderC(c); }, 1200); },
  upd: c => { c.update = 'busy'; c.upPct = 0; clearInterval(upT); upT = setInterval(() => { c.upPct += 20; if (c.upPct >= 100) { clearInterval(upT); c.update = 'done'; } renderC(c); }, 300); },
  shareSend: c => { c.sheet = null; startTx('phone', 'pc', [['3 photos', 0.012]]); snack(c, 'Sending 3 photos to ' + devName('pc')); },
  acceptIn: c => { c.sheet = null; startTx('s25', 'phone', [['Photos', 9.6], ['Messages', 0.3], ['Contacts', 0.002], ['Videos', 8.1], ['Wi-Fi networks', 0.001], ['Apps', 0.001]]); },
  shade: c => { c.shade = !c.shade; c.heads = null; },
  openFromNtf: c => { c.shade = false; c.heads = null; const t = S.tx; if (t && (t.from === c.id || t.to === c.id)) c.stack = ['home', t.from === c.id ? 'send' : 'recv']; else if (S.last) c.stack = ['home', 'done']; },
  snackMsg: (c, v) => snack(c, v, 'info'),
  pickFiles: () => $('#files').click(),
};
function sim(v) {
  const view = S.view, P_ = S.C.phone;
  const reset = () => { clearInterval(txT); S = fresh(); S.view = view; };
  if (v === 'reset') reset();
  if (v === 'first') { reset(); S.paired = false; S.extra = false; S.history = []; for (const c of [S.C.phone, S.C.pc]) c.stack = ['welcome']; }
  if (v === 'none' || v === 'wifioff') { reset(); S.paired = false; S.extra = false; S.near = v; S.link = 'wifi'; S.searching = false; S.C.phone.stack = ['home', 'dest']; }
  if (v === 'usb') { S.link = 'usb'; if (S.paired) { S.usbFlash = true; clearTimeout(timers.usb); timers.usb = setTimeout(() => { S.usbFlash = false; render(); }, 4500); } }
  if (v === 'notif') { if (!S.paired) reset(); if (!S.tx) { home(S.C.phone); A.doSend(Object.assign(S.C.phone, {dest: 'pc'})); S.tx.asked = true; } S.C.phone.shade = true; notify(S.C.pc, 'tx', 8000); }
  if (v === 'drop') { if (!S.paired) reset(); const c = S.C.phone; if (!S.tx) { home(c); c.dest = 'pc'; A.doSend(c); S.tx.asked = true; } S.tx.dropped = true; setTimeout(() => { if (S.tx) { S.tx.dropped = false; for (const x of [S.C.phone, S.C.pc]) snack(x, 'Reconnected. Carrying on.', 'wifi'); render(); } }, 3500); }
  if (v === 'incoming') { if (!S.paired) reset(); home(S.C.phone); S.C.phone.sheet = 'incoming'; if (S.view === 'desk') S.view = 'both'; }
  if (v === 'bfail') { if (!S.paired) reset(); S.bfail = true; home(S.C.phone); }
  if (v === 'share') { if (!S.paired) reset(); home(S.C.phone); S.C.phone.sheet = 'share'; if (S.view === 'desk') S.view = 'both'; }
  if (v === 'look') { for (const c of [S.C.phone, S.C.pc]) c.stack = ['home', 'settings', 'look']; }
}

/* ---------- events ---------- */
const ctxOf = el => { const h = el.closest('[data-ctx]'); return h ? S.C[h.dataset.ctx] : null; };
document.addEventListener('click', e => {
  const g = e.target.closest('[data-g]');
  if (g) { S.view = g.dataset.v; return render(); }
  const t = e.target.closest('[data-a]'); if (!t) return;
  if (e.target.closest('label.sw, label.opt, label.li, label.swatch, input')) return;
  const c = ctxOf(t), f = A[t.dataset.a]; if (!c || !f) return;
  f(c, t.dataset.v); render();
});
document.addEventListener('change', e => {
  const t = e.target;
  if (t.id === 'sim') { if (t.value) sim(t.value); t.value = ''; return render(); }
  const k = t.dataset.t, c = ctxOf(t); if (!k || !c) return;
  const th = themeOf(c);
  if (k === 'all') c.on = t.checked ? new Set(cats(c).map(x => x.id)) : new Set();
  else if (k.startsWith('sub:')) { const [, id, n] = k.split(':'); c.off[id] = c.off[id] || new Set(); t.checked ? c.off[id].delete(n) : c.off[id].add(n); }
  else if (k.startsWith('chk:')) { const id = k.slice(4); t.checked ? S.done.add(id) : S.done.delete(id); }
  else if (k.startsWith('pick:')) { const key = k.slice(5); let node = TREE[c.kind]; key.split('/').filter(Boolean).forEach(i => node = node.kids[+i]); t.checked ? c.picks.set(key, {key, name: node.name, gb: node.gb}) : c.picks.delete(key); }
  else if (k.startsWith('dup:')) S.opts.dup = k.slice(4);
  else if (k.startsWith('save:')) S.save = k.slice(5);
  else if (k.startsWith('o:')) S.opts[k.slice(2)] = t.checked;
  else if (k.startsWith('method:')) { S.method = k.slice(7); S.link = S.method === 'auto' ? (S.link === 'usb' ? 'usb' : 'wifi') : S.method; if (S.method === 'manual') { c.sheet = null; c.otherTab = 'addr'; go(c, 'other'); } }
  else if (k.startsWith('color:')) { th[k.slice(6)] = t.value; th.preset = 'custom'; }
  else if (k === 'text') th.text = +t.value;
  else if (k === 'calm') th.calm = t.checked;
  else if (k === 'sync') { S.theme.sync = t.checked; if (!t.checked) S.themePc = {...S.theme, sync: false}; }
  else if (k in S) S[k] = t.checked;
  render();
});
$('#files').addEventListener('change', e => { sendFiles([...e.target.files]); e.target.value = ''; });
document.addEventListener('keydown', e => { if (e.key === 'Escape') { for (const c of [S.C.phone, S.C.pc]) if (visible(c.id)) A.back(c); render(); } });

$('#phone').dataset.ctx = 'phone';
$('#desk').dataset.ctx = 'pc';
function renderBrand() {
  $('#brandLogo').innerHTML = logo(36);
  $('#icons').innerHTML = Object.entries(GLYPH).map(([k, [name]]) => `<button class="logopick" aria-pressed="${LOGO === k}" data-logo="${k}"><span class="tilebg" style="background:#000">${logo(84, false, k)}</span><span class="row2"><span class="tilebg sm" style="background:#f3f4f8">${logo(40, false, k)}</span><span class="tilebg sm" style="background:#1d1f26;color:#fff">${logo(30, true, k)}</span></span><b>${name}</b><small>${LOGO === k ? 'In use' : 'Tap to try it'}</small></button>`).join('');
}
document.addEventListener('click', e => { const b = e.target.closest('[data-logo]'); if (b) { LOGO = b.dataset.logo; renderBrand(); render(); } });
// #shape=wide (or narrowTall, medium, veryWide, shortWide, veryShort, free) opens the window-shapes view.
const hashShape = (location.hash.match(/shape=(\w+)/) || [])[1];
if (hashShape && (hashShape in SHAPES || hashShape === 'free')) { S.view = 'shape'; FRAME = hashShape; }
/* FluidTransfer mockup, draft 7: Files is one more place in the same app.
   Same navigation, same colours, same screens in every window shape; only the arrangement changes.
   Loaded after app.js and uses its helpers (S, P, A, ic, esc, size, go, snack, sheet, TABS). */

/* ---------- made-up files ---------- */
const F = (name, mb, when) => ({name, mb, when});
const D = (name, kids, when = 'Dec 12') => ({name, dir: true, kids, when});
const FILES = {
  computer: D('Home', [
    D('Desktop', [F('Screenshot 2026-12-14.png', 1.2, 'Yesterday'), F('todo.txt', 0.004, 'Today')]),
    D('Documents', [D('Taxes 2025', [F('Return.pdf', 2.4, 'Apr 2'), F('Receipts.xlsx', 0.3, 'Mar 28')], 'Apr 2'), F('Budget 2026.xlsx', 0.14, 'Dec 10'), F('Holiday plan.docx', 0.15, 'Dec 9'), F('Lease.pdf', 1.1, 'Nov 2')]),
    D('Downloads', [D('FluidTransfer', [F('IMG_4410.jpg', 3.1, 'Today'), F('IMG_4411.jpg', 2.9, 'Today')], 'Today'), F('installer.deb', 88, 'Dec 1')]),
    D('Music', [F('Podcast 142.mp3', 64, 'Dec 3')]),
    D('Pictures', [D('Lisbon', [F('Tram.jpg', 4.1, 'Oct 9'), F('Alfama.jpg', 3.8, 'Oct 9'), F('Sunset.jpg', 3.2, 'Oct 10')], 'Oct 10'), F('Beach.png', 2.2, 'Aug 20')]),
    D('Videos', [F('Talk.mp4', 420, 'Nov 30')]),
    F('Notes.txt', 0.01, 'Today'),
  ], 'Today'),
  phone: D('Internal storage', [
    D('DCIM', [D('Camera', [F('PXL_20261213_181204.jpg', 4.1, 'Yesterday'), F('PXL_20261213_181155.jpg', 3.8, 'Yesterday'), F('PXL_20261212_093010.mp4', 120, 'Dec 12')], 'Yesterday')], 'Yesterday'),
    D('Download', [D('FluidTransfer', [F('Budget 2026.xlsx', 0.14, 'Today')], 'Today'), F('Boarding pass.pdf', 0.4, 'Dec 11')]),
    D('Documents', [F('Lease.pdf', 1.1, 'Nov 2')]),
    D('Music', [F('Running mix.m4a', 48, 'Nov 20')]),
    D('Pictures', [D('Screenshots', [F('Screenshot_20261214.png', 0.9, 'Yesterday')], 'Yesterday')]),
  ], 'Today'),
};
const PLACES = {
  computer: [['recent', 'schedule', 'Recent'], ['', 'home', 'Home'], ['Desktop', 'desktop_windows', 'Desktop'], ['Documents', 'description', 'Documents'], ['Downloads', 'download', 'Downloads'], ['Pictures', 'image', 'Pictures'], ['Music', 'music_note', 'Music'], ['Videos', 'movie', 'Videos'], ['Downloads/FluidTransfer', 'download_done', 'Received'], ['trash', 'delete', 'Trash']],
  phone: [['recent', 'schedule', 'Recent'], ['', 'smartphone', 'Internal storage'], ['DCIM/Camera', 'photo_camera', 'Camera'], ['Download', 'download', 'Downloads'], ['Documents', 'description', 'Documents'], ['Pictures', 'image', 'Pictures'], ['Download/FluidTransfer', 'download_done', 'Received'], ['trash', 'delete', 'Trash']],
};
const KINDS = {image: ['image', '#30b0c7', 'jpg png'], video: ['movie', '#bf5af2', 'mp4'], audio: ['music_note', '#ff375f', 'mp3 m4a'], pdf: ['picture_as_pdf', '#ff453a', 'pdf'],
  doc: ['description', '#0a84ff', 'docx txt'], sheet: ['table_chart', '#30d158', 'xlsx'], app: ['deployed_code', '#8e8e93', 'deb apk']};
const kindOf = n => Object.keys(KINDS).find(k => KINDS[k][2].split(' ').includes((n.match(/\.(\w+)$/) || [])[1]?.toLowerCase())) || 'other';
const KNAME = {image: 'Image', video: 'Video', audio: 'Audio', pdf: 'PDF', doc: 'Document', sheet: 'Spreadsheet', app: 'App', other: 'File'};
const mb = m => m >= 1024 ? (m / 1024).toFixed(1) + ' GB' : m >= 1 ? (m >= 100 ? Math.round(m) : m.toFixed(1)) + ' MB' : Math.max(1, Math.round(m * 1024)) + ' KB';
const fIcon = (n, big) => n.dir ? `<span class="fic dir">${ic('folder', 'f')}</span>`
  : kindOf(n.name) === 'image' || kindOf(n.name) === 'video' ? `<span class="fic th" style="--h:${[205, 28, 150, 195, 15][n.name.length % 5]}">${kindOf(n.name) === 'video' ? ic('play_arrow', 'f') : ''}</span>`
  : `<span class="fic" style="color:${(KINDS[kindOf(n.name)] || ['', '#9a9dab'])[1]}">${ic((KINDS[kindOf(n.name)] || ['draft'])[0], 'f')}</span>`;
const dirMb = n => n.dir ? n.kids.reduce((a, k) => a + dirMb(k), 0) : n.mb;

/* ---------- state per screen (phone and computer each have their own) ---------- */
const fs = c => c.fs || (c.fs = {path: '', sel: new Set(), info: false, view: 'list', trash: [], q: ''});
const nodeAt = (c, path) => { let n = FILES[c.kind]; for (const part of path.split('/').filter(Boolean)) n = n.kids.find(k => k.name === part && k.dir) || n; return n; };
function itemsOf(c) {
  const f = fs(c);
  if (f.path === 'trash') return f.trash;
  if (f.path === 'recent') { const out = []; const walk = n => n.kids.forEach(k => k.dir ? walk(k) : (['Today', 'Yesterday'].includes(k.when) && out.push(k))); walk(FILES[c.kind]); return out; }
  let l = [...nodeAt(c, f.path).kids].sort((a, b) => (b.dir - a.dir) || a.name.localeCompare(b.name));
  if (f.q) l = l.filter(k => k.name.toLowerCase().includes(f.q.toLowerCase()));
  return l;
}
const placeName = (c, path) => (PLACES[c.kind].find(p => p[0] === path) || [0, 0, path.split('/').pop()])[2];

/* ---------- the Files screen ---------- */
P.files = function (c) {
  const f = fs(c), items = itemsOf(c), sel = items.filter(i => f.sel.has(i.name)), virt = f.path === 'recent' || f.path === 'trash';
  const crumbs = virt ? [[f.path, placeName(c, f.path)]] : [['', placeName(c, '')], ...f.path.split('/').filter(Boolean).map((p, i, a) => [a.slice(0, i + 1).join('/'), p])];
  const places = PLACES[c.kind].map(([p, i, l]) => `<button class="fpl" data-a="fPlace" data-v="${p}" ${f.path === p ? 'aria-current="true"' : ''}>${ic(i)}<span>${l}</span></button>`).join('');
  const row = n => `<div class="frow" ${f.sel.has(n.name) ? 'aria-selected="true"' : ''}>
      <button class="ftick" data-a="fTick" data-v="${esc(n.name)}" aria-label="Select ${esc(n.name)}" aria-pressed="${f.sel.has(n.name)}">${ic('check')}</button>
      <button class="fname" data-a="fOpen" data-v="${esc(n.name)}">${fIcon(n)}<span class="t"><b>${esc(n.name)}</b><small>${n.dir ? n.kids.length + ' items' : mb(n.mb)} · ${n.when}</small></span></button>
      <span class="fc date">${n.when}</span><span class="fc size">${n.dir ? n.kids.length + ' items' : mb(n.mb)}</span><span class="fc kind">${n.dir ? 'Folder' : KNAME[kindOf(n.name)]}</span></div>`;
  const cell = n => `<div class="fcell" ${f.sel.has(n.name) ? 'aria-selected="true"' : ''}><button class="ftick" data-a="fTick" data-v="${esc(n.name)}" aria-label="Select ${esc(n.name)}" aria-pressed="${f.sel.has(n.name)}">${ic('check')}</button><button class="fname" data-a="fOpen" data-v="${esc(n.name)}">${fIcon(n, true)}<b>${esc(n.name)}</b><small>${n.dir ? n.kids.length + ' items' : mb(n.mb)}</small></button></div>`;
  const empty = `<div class="fempty">${ic(f.path === 'trash' ? 'delete' : f.q ? 'search_off' : 'folder_open')}<b>${f.path === 'trash' ? 'The Trash is empty' : f.q ? 'No matches' : 'Nothing here yet'}</b></div>`;
  const list = !items.length ? empty : f.view === 'grid' ? `<div class="fgrid">${items.map(cell).join('')}</div>`
    : `<div class="fhead"><span class="h1">Name</span><span class="fc date">Modified</span><span class="fc size">Size</span><span class="fc kind">Kind</span></div><div class="flist">${items.map(row).join('')}</div>`;
  const trash = f.path === 'trash';
  // The same actions everywhere; they sit in one bar that moves (top on wide windows, bottom on phones).
  const acts = trash
    ? `<button class="fa" data-a="fRestore">${ic('restore_from_trash')}<span>Put back</span></button><button class="fa" data-a="fEmpty">${ic('delete_forever')}<span>Delete for good</span></button>`
    : `<button class="fa primary" data-a="fSend">${ic('arrow_upward')}<span>Send</span></button><button class="fa" data-a="fCopy">${ic('content_copy')}<span>Copy</span></button><button class="fa" data-a="fMove">${ic('drive_file_move')}<span>Move</span></button><button class="fa" data-a="fRename" ${sel.length === 1 ? '' : 'disabled'}>${ic('edit')}<span>Rename</span></button><button class="fa" data-a="fDelete">${ic('delete')}<span>Delete</span></button><button class="fa" data-a="fInfo">${ic('info')}<span>Info</span></button>`;
  const selbar = sel.length ? `<div class="fsel"><button class="ib sm" data-a="fClear" aria-label="Clear selection">${ic('close')}</button><b>${sel.length} selected</b><span class="grow"></span><div class="facts">${acts}</div></div>` : '';
  const one = sel.length === 1 ? sel[0] : null;
  const info = `<aside class="fdet">${one ? `<div class="fbig">${fIcon(one, true)}</div><h4>${esc(one.name)}</h4><p class="sub center">${one.dir ? 'Folder · ' + mb(dirMb(one)) : KNAME[kindOf(one.name)] + ' · ' + mb(one.mb)}</p>
      <div class="kv"><span>Modified</span><span>${one.when}</span><span>Where</span><span>${esc(crumbs.map(x => x[1]).join(' › '))}</span><span>Backup</span><span>${ic('cloud_done')} Backed up</span></div>
      <div class="fqa"><button data-a="fSend">${ic('arrow_upward')}<span>Send</span></button><button data-a="fOpen" data-v="${esc(one.name)}">${ic('open_in_new')}<span>Open</span></button><button data-a="fRename">${ic('edit')}<span>Rename</span></button><button data-a="fDelete">${ic('delete')}<span>Delete</span></button></div>`
    : sel.length ? `<div class="fbig">${ic('select_all')}</div><h4>${sel.length} items</h4><p class="sub center">${mb(sel.reduce((a, n) => a + dirMb(n), 0))}</p><div class="fqa"><button data-a="fSend">${ic('arrow_upward')}<span>Send</span></button><button data-a="fDelete">${ic('delete')}<span>Delete</span></button></div>`
      : `<div class="fbig">${ic(trash ? 'delete' : 'folder', 'f')}</div><h4>${esc(crumbs[crumbs.length - 1][1])}</h4><p class="sub center">${items.length} items</p>${trash ? '' : `<div class="kv"><span>Backup</span><span>${ic('cloud_done')} Backed up yesterday</span></div><div class="fqa"><button data-a="fBackup">${ic('backup')}<span>Back up now</span></button><button data-a="fNew">${ic('create_new_folder')}<span>New folder</span></button></div>`}`}</aside>`;
  const head = `<div class="top ftop">${f.path && !virt ? `<button class="ib" data-a="fUp" aria-label="Up one folder">${ic('arrow_upward')}</button>` : ''}
      <h2>${esc(crumbs[crumbs.length - 1][1])}</h2>
      <label class="fsearch">${ic('search')}<input id="fq-${c.id}" placeholder="Search" value="${esc(f.q)}" aria-label="Search this folder"></label>
      <button class="ib" data-a="fView" aria-label="${f.view === 'grid' ? 'Show as a list' : 'Show as icons'}">${ic(f.view === 'grid' ? 'view_list' : 'grid_view')}</button>
      <button class="ib finfo" data-a="fInfo" aria-label="Details" aria-pressed="${f.info}">${ic('info')}</button>
      ${trash ? '' : `<button class="ib" data-a="fNew" aria-label="New folder">${ic('create_new_folder')}</button>`}</div>`;
  const bread = `<div class="fcrumbs">${crumbs.map(([p, n], i) => `${i ? ic('chevron_right') : ''}<button data-a="fPlace" data-v="${p}">${esc(n)}</button>`).join('')}</div>`;
  return `<div class="files"><div class="fwrap ${f.info ? 'info' : ''}">
      <nav class="fplaces" aria-label="Places">${places}</nav>
      <section class="fmain">${head}<div class="fchips">${places}</div>${bread}${selbar}<div class="body fbody">${list}</div></section>${info}</div></div>`;
};

/* ---------- actions (the same on the phone and the computer) ---------- */
const findIn = (c, name) => itemsOf(c).find(i => i.name === name);
Object.assign(A, {
  fPlace: (c, v) => { const f = fs(c); f.path = v; f.sel.clear(); f.q = ''; },
  fOpen: (c, v) => { const f = fs(c), n = findIn(c, v); if (!n) return; if (f.path === 'trash') return snack(c, 'Put it back to open it'); if (n.dir) { f.path = f.path && f.path !== 'recent' ? f.path + '/' + n.name : n.name; f.sel.clear(); } else snack(c, `Opening ${n.name} in its app`, 'open_in_new'); },
  fUp: c => { const f = fs(c); f.path = f.path.split('/').slice(0, -1).join('/'); f.sel.clear(); },
  fTick: (c, v) => { const s = fs(c).sel; s.has(v) ? s.delete(v) : s.add(v); },
  fClear: c => fs(c).sel.clear(),
  fView: c => { const f = fs(c); f.view = f.view === 'grid' ? 'list' : 'grid'; },
  fInfo: c => { const f = fs(c); f.info = !f.info; if (f.info && narrowFiles(c)) c.sheet = 'finfo'; },
  fSend: c => {
    const f = fs(c), sel = itemsOf(c).filter(i => f.sel.has(i.name));
    if (!sel.length) return;
    // Straight into the app's own send flow, with these files already picked.
    c.custom = sel.map(n => ({key: 'files:' + n.name, name: n.name, gb: dirMb(n) / 1024}));
    c.on = new Set(); c.sheet = null; f.sel.clear();
    go(c, 'dest'); if (S.near !== 'wifioff') scan(1500);
  },
  fCopy: c => { const n = fs(c).sel.size; fs(c).sel.clear(); snack(c, `Copied ${n} item${n === 1 ? '' : 's'}. Open a folder and choose Paste.`, 'content_copy'); },
  fMove: c => { c.sheet = 'fmove'; },
  fMoveTo: (c, v) => { const n = fs(c).sel.size; fs(c).sel.clear(); c.sheet = null; snack(c, `Moved ${n} item${n === 1 ? '' : 's'} to ${placeName(c, v)}`, 'drive_file_move'); },
  fRename: c => snack(c, 'Rename: the name becomes a text field in the real app', 'edit'),
  fDelete: c => {
    const f = fs(c), parent = f.path === 'recent' ? null : nodeAt(c, f.path);
    const gone = itemsOf(c).filter(i => f.sel.has(i.name)); if (!gone.length) return;
    if (parent) parent.kids = parent.kids.filter(k => !f.sel.has(k.name));
    f.trash.push(...gone); f.sel.clear(); c.sheet = null;
    snack(c, `Moved ${gone.length} item${gone.length === 1 ? '' : 's'} to the Trash`, 'delete');
  },
  fRestore: c => { const f = fs(c); const back = f.trash.filter(i => f.sel.has(i.name)); f.trash = f.trash.filter(i => !f.sel.has(i.name)); FILES[c.kind].kids.push(...back); f.sel.clear(); snack(c, `Put back ${back.length} item${back.length === 1 ? '' : 's'}`, 'restore_from_trash'); },
  fEmpty: c => { const f = fs(c); f.trash = f.trash.filter(i => !f.sel.has(i.name)); f.sel.clear(); snack(c, 'Deleted for good'); },
  fNew: c => { const n = nodeAt(c, fs(c).path); if (n.kids.some(k => k.name === 'New folder')) return snack(c, 'There’s already a New folder here'); n.kids.push(D('New folder', [], 'Today')); snack(c, 'Made “New folder”', 'create_new_folder'); },
  fBackup: c => { go(c, 'backup'); },
});
const narrowFiles = c => { const el = $(c.id === 'phone' ? '#phone .files' : '#desk .files'); return !el || el.clientWidth < 760 || el.clientHeight < 440; };

/* the move picker and the details sheet, for windows without room for the Details pane */
const sheetBase = sheet;
sheet = function (c) {
  const wrap = h => `<div class="scrim" data-a="closeSheet"><div class="sheet" data-a="stay"><div class="hd"></div>${h}</div></div>`;
  if (c.sheet === 'fmove') return wrap(`<h4>Move to</h4><div class="list" style="margin-top:10px">${PLACES[c.kind].filter(p => !['recent', 'trash', fs(c).path].includes(p[0])).map(([p, i, l]) => `<button class="li" data-a="fMoveTo" data-v="${p}">${ic(i)}<span class="t"><b>${l}</b></span></button>`).join('')}</div>`);
  if (c.sheet === 'finfo') { const h = P.files(c).match(/<aside class="fdet">([\s\S]*?)<\/aside>/); return wrap(`<div class="fdet insheet">${h ? h[1] : ''}</div><button class="btn fill big" data-a="closeSheet">Done</button>`); }
  return sheetBase(c);
};
const closeBase = A.closeSheet;
A.closeSheet = c => { if (c.sheet === 'finfo') fs(c).info = false; closeBase(c); };

/* Files is in the navigation (TABS in app.js): Home, Files, Backup, Settings, as a bar, rail or sidebar. */

/* search as you type */
document.addEventListener('input', e => {
  const m = e.target.id?.match(/^fq-(phone|pc)$/); if (!m) return;
  const c = S.C[m[1]]; fs(c).q = e.target.value; const pos = e.target.selectionStart; render();
  const el = document.getElementById(e.target.id); if (el) { el.focus(); el.setSelectionRange(pos, pos); }
});

renderBrand();
render();
}
