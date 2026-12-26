// YouTube inde i appen: kanal-liste, søgning, billede og YouTubes egen afspiller
const t0 = Date.now(), wait = ms => new Promise(r => setTimeout(r, ms)), out = []; { const p = out.push.bind(out); out.push = x => { x = ((Date.now() - t0) / 1000).toFixed(1) + ' s · ' + x; try { webkit.messageHandlers.app.postMessage({ t: 'trin', x }); } catch {} return p(x); }; }
out.push('fanen er skjult uden kanaler: ' + $('ytTab').classList.contains('hidden'));
try { ytRestore({ ch: [{ id: 'UCBR8-60-B28hp2BmDPdntcQ', name: 'Prøve' }] }); const n = await (ytBusy || 0); out.push('kanal: ' + ytCh[0].name + ', ' + (ytVids[ytCh[0].id] || []).length + ' videoer (' + n + ')'); } catch (e) { out.push('FEJL kanal ' + e.message); }
if (HVAD === 'yt') for (const id of ['UCBR8-60-B28hp2BmDPdntcQ', 'UCLA_DiR1FfKNvjuUpBHmylQ', 'UCsooa4yRKGN_zEE8iknghZA', 'UC_x5XG1OV2P6uZZ5FSM9Ttw']) { const c = { id, name: '?' };
  const f = await fetch(PX('feed', 'https://www.youtube.com/feeds/videos.xml?channel_id=' + id)); let a = 'liste HTTP ' + f.status, b;
  try { a += ' ' + (await ytList(c)).length + ' videoer'; } catch (e) { a += ' ' + e.message; }
  try { const l = await ytPage(c); b = l.length + ' videoer, nyeste: ' + l[0].t.slice(0, 40) + ' (' + ago(l[0].d) + '), uden dato: ' + l.filter(v => !v.d).length; } catch (e) { b = 'FEJL ' + e.message; } out.push(c.name + ' · ' + a + ' · side: ' + b); }
if (HVAD === 'yt') for (const q of ['NASA', '@youtube']) try { const l = await ytSearch(q); out.push('søg ' + q + ': ' + l.length + ' fundet: ' + l.slice(0, 3).map(c => c.name + ' (' + c.sub + ')').join(', ')); if (l[0]) { const r = await fetch(pimg(l[0].pic, 120)); out.push('  billede: HTTP ' + r.status + ' ' + r.headers.get('content-type')); } }
  catch (e) { const r = await fetch(PX('feed', 'https://www.youtube.com/results?search_query=test')), t = await r.text(); out.push('FEJL søg ' + e.message + ' · HTTP ' + r.status + ' ' + t.length + ' tegn, titel: ' + (t.match(/<title>([^<]*)/) || [])[1] + ', data: ' + /ytInitialData/.test(t)); }
document.querySelector('#ytTab').click(); await wait(1500); out.push('på siden: ' + document.querySelectorAll('.ytv').length + ' videoer');
let msgs = [], states = []; addEventListener('message', e => { if (!/youtube/.test(e.origin)) return; try { const d = JSON.parse(e.data); msgs.push(d.event); if (d.info?.playerState != null) states.push(d.info.playerState); if (d.info?.videoData?.errorCode) states.push('fejl ' + d.info.videoData.errorCode); if (d.event === 'onError') states.push('fejl ' + d.info); } catch {} });
const v = HVAD === 'lyd' ? null : { id: 'aqz-KE-bpKQ', t: 'Big Buck Bunny (10 min)', d: Date.now() };   // fri prøvefilm, så videoen ikke slutter undervejs
let last = Date.now(), gap = 0; const puls = setInterval(() => { const n = Date.now(); gap = Math.max(gap, n - last); last = n; }, 100);   // går appen i stå, mens videoen spiller?
if (v) { playVideo({ ...v, ch: ytCh[0] }); if (HVAD === 'stum') $('yvFrame').querySelector('iframe').src += '&mute=1'; }
else { const n = 8000 * 90, buf = new ArrayBuffer(44 + n), w = new DataView(buf), tx = (o, t) => [...t].forEach((x, i) => w.setUint8(o + i, x.charCodeAt(0))); tx(0, 'RIFF'); w.setUint32(4, 36 + n, true); tx(8, 'WAVEfmt '); w.setUint32(16, 16, true); w.setUint16(20, 1, true); w.setUint16(22, 1, true); w.setUint32(24, 8000, true); w.setUint32(28, 8000, true); w.setUint16(32, 1, true); w.setUint16(34, 8, true); tx(36, 'data'); w.setUint32(40, n, true); for (let i = 0; i < n; i++) w.setUint8(44 + i, 128 + 40 * Math.sin(i / 4));
  audio.src = URL.createObjectURL(new Blob([buf], { type: 'audio/wav' })); audio.play().then(() => out.push('almindelig lyd spiller'), e => out.push('lyd: ' + e.message)); }
for (let i = 1; i <= 15; i++) { gap = 0; last = Date.now(); await wait(2000); out.push('  ' + i * 2 + ' s: længste stop ' + gap + ' ms, ' + (v ? msgs.length + ' beskeder, tilstande ' + states.join(',') : 'lyden er ved ' + audio.currentTime.toFixed(1) + ' s')); }
clearInterval(puls);
out.push('afspiller: ' + msgs.length + ' beskeder (' + [...new Set(msgs)].join(',') + '), tilstande: ' + states.join(',') + ' (1 = spiller), stadig i appen: ' + (location.hostname === 'localhost'));
{ const f = new File(['{}'], 'Min-Musik-backup.json', { type: 'application/json' }); out.push('del backup-fil: ' + (navigator.canShare ? navigator.canShare({ files: [f] }) : 'findes ikke, bruger Gem i Arkiver')); }
if (v) { closeVideo(); await wait(900); out.push('lukket: ' + !$('yv').classList.contains('open') + ', rammen væk: ' + !$('yvFrame').querySelector('iframe')); }
return out.join('\n');
