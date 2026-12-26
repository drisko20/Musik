// YouTube inde i appen: kanal-liste, søgning, billede og YouTubes egen afspiller
const t0 = Date.now(), wait = ms => new Promise(r => setTimeout(r, ms)), out = []; { const p = out.push.bind(out); out.push = x => { x = ((Date.now() - t0) / 1000).toFixed(1) + ' s · ' + x; try { webkit.messageHandlers.app.postMessage({ t: 'trin', x }); } catch {} return p(x); }; }
out.push('fanen er skjult uden kanaler: ' + $('ytTab').classList.contains('hidden'));
try { ytRestore({ ch: [{ id: 'UCBR8-60-B28hp2BmDPdntcQ', name: 'Prøve' }] }); const n = await (ytBusy || 0); out.push('kanal: ' + ytCh[0].name + ', ' + (ytVids[ytCh[0].id] || []).length + ' videoer (' + n + ')'); } catch (e) { out.push('FEJL kanal ' + e.message); }
for (const id of ['UCBR8-60-B28hp2BmDPdntcQ', 'UCLA_DiR1FfKNvjuUpBHmylQ', 'UCBJycsmduvYEL83R_U4JriQ', 'UCsooa4yRKGN_zEE8iknghZA', 'UC_x5XG1OV2P6uZZ5FSM9Ttw']) { const c = { id, name: '?' };
  const f = await fetch(PX('feed', 'https://www.youtube.com/feeds/videos.xml?channel_id=' + id)); let a = 'liste HTTP ' + f.status, b;
  try { a += ' ' + (await ytList(c)).length + ' videoer'; } catch (e) { a += ' ' + e.message; }
  try { const l = await ytPage(c); b = l.length + ' videoer, nyeste: ' + l[0].t.slice(0, 40) + ' (' + ago(l[0].d) + '), uden dato: ' + l.filter(v => !v.d).length; } catch (e) { b = 'FEJL ' + e.message; } out.push(c.name + ' · ' + a + ' · side: ' + b); }
for (const q of ['NASA', '@youtube']) try { const l = await ytSearch(q); out.push('søg ' + q + ': ' + l.length + ' fundet: ' + l.slice(0, 3).map(c => c.name + ' (' + c.sub + ')').join(', ')); if (l[0]) { const r = await fetch(pimg(l[0].pic, 120)); out.push('  billede: HTTP ' + r.status + ' ' + r.headers.get('content-type')); } }
  catch (e) { const r = await fetch(PX('feed', 'https://www.youtube.com/results?search_query=test')), t = await r.text(); out.push('FEJL søg ' + e.message + ' · HTTP ' + r.status + ' ' + t.length + ' tegn, titel: ' + (t.match(/<title>([^<]*)/) || [])[1] + ', data: ' + /ytInitialData/.test(t)); }
document.querySelector('#ytTab').click(); await wait(1500); out.push('på siden: ' + document.querySelectorAll('.ytv').length + ' videoer');
let msgs = [], states = []; addEventListener('message', e => { if (!/youtube/.test(e.origin)) return; try { const d = JSON.parse(e.data); msgs.push(d.event); if (d.info?.playerState != null) states.push(d.info.playerState); if (d.info?.videoData?.errorCode) states.push('fejl ' + d.info.videoData.errorCode); if (d.event === 'onError') states.push('fejl ' + d.info); } catch {} });
const v = (ytVids[ytCh[0]?.id] || [])[0]; let last = Date.now(), gap = 0; const puls = setInterval(() => { const n = Date.now(); gap = Math.max(gap, n - last); last = n; }, 100);   // går appen i stå, mens videoen åbner?
if (v) { out.push('åbner ' + v.t); playVideo({ ...v, ch: ytCh[0] }); out.push('playVideo færdig'); for (let i = 1; i <= 10; i++) { gap = 0; last = Date.now(); await wait(2000); out.push('  video ' + i * 2 + ' s: længste stop ' + gap + ' ms, ' + msgs.length + ' beskeder, tilstande ' + states.join(',')); } }
clearInterval(puls);
out.push('afspiller: ' + msgs.length + ' beskeder (' + [...new Set(msgs)].join(',') + '), tilstande: ' + states.join(',') + ' (1 = spiller), stadig i appen: ' + (location.hostname === 'localhost'));
{ const f = new File(['{}'], 'Min-Musik-backup.json', { type: 'application/json' }); out.push('del backup-fil: ' + (navigator.canShare ? navigator.canShare({ files: [f] }) : 'findes ikke, bruger Gem i Arkiver')); }
if (v) { closeVideo(); await wait(900); out.push('lukket: ' + !$('yv').classList.contains('open') + ', rammen væk: ' + !$('yvFrame').querySelector('iframe')); }
return out.join('\n');
