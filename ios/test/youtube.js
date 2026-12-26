// YouTube inde i appen: kanal-liste, søgning, billede og YouTubes egen afspiller
const t0 = Date.now(), wait = ms => new Promise(r => setTimeout(r, ms)), out = []; { const p = out.push.bind(out); out.push = x => p(Math.round((Date.now() - t0) / 1000) + ' s · ' + x); }
out.push('fanen er skjult uden kanaler: ' + $('ytTab').classList.contains('hidden'));
try { ytRestore({ ch: [{ id: 'UCBR8-60-B28hp2BmDPdntcQ', name: 'Prøve' }] }); const n = await (ytBusy || 0); out.push('kanal: ' + ytCh[0].name + ', ' + (ytVids[ytCh[0].id] || []).length + ' videoer (' + n + ')'); } catch (e) { out.push('FEJL kanal ' + e.message); }
for (const q of ['NASA', '@youtube']) try { const l = await ytSearch(q); out.push('søg ' + q + ': ' + l.length + ' fundet: ' + l.slice(0, 3).map(c => c.name + ' (' + c.sub + ')').join(', ')); if (l[0]) { const r = await fetch(pimg(l[0].pic, 120)); out.push('  billede: HTTP ' + r.status + ' ' + r.headers.get('content-type')); } }
  catch (e) { const r = await fetch(PX('feed', 'https://www.youtube.com/results?search_query=test')), t = await r.text(); out.push('FEJL søg ' + e.message + ' · HTTP ' + r.status + ' ' + t.length + ' tegn, titel: ' + (t.match(/<title>([^<]*)/) || [])[1] + ', data: ' + /ytInitialData/.test(t)); }
document.querySelector('#ytTab').click(); await wait(1500); out.push('på siden: ' + document.querySelectorAll('.ytv').length + ' videoer');
let msgs = [], states = []; addEventListener('message', e => { if (!/youtube/.test(e.origin)) return; try { const d = JSON.parse(e.data); msgs.push(d.event); if (d.info?.playerState != null) states.push(d.info.playerState); if (d.info?.videoData?.errorCode) states.push('fejl ' + d.info.videoData.errorCode); if (d.event === 'onError') states.push('fejl ' + d.info); } catch {} });
const v = (ytVids[ytCh[0]?.id] || [])[0]; if (v) { playVideo({ ...v, ch: ytCh[0] }); await wait(15000); }
out.push('afspiller: ' + msgs.length + ' beskeder (' + [...new Set(msgs)].join(',') + '), tilstande: ' + states.join(',') + ' (1 = spiller), stadig i appen: ' + (location.hostname === 'localhost'));
{ const f = new File(['{}'], 'Min-Musik-backup.json', { type: 'application/json' }); out.push('del backup-fil: ' + (navigator.canShare ? navigator.canShare({ files: [f] }) : 'findes ikke, bruger Gem i Arkiver')); }
return out.join('\n');
