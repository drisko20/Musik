// Kører inde i appen på den simulerede iPhone: henter et langt afsnit ned og prøver at spole
const wait = ms => new Promise(r => setTimeout(r, ms)), out = [], t0 = Date.now(), sec = () => ((Date.now() - t0) / 1000).toFixed(1) + 's';
try {
  await wait(2500); setDlAll(0);
  const res = (await (await fetch(PX('search', PODCAST))).json()).results, x = res[0];
  pods.shows = [{ url: x.feedUrl, title: x.collectionName, image: '' }]; await refreshShow(pods.shows[0]);
  const s = pods.shows[0], e = s.eps[0]; out.push('afsnit: ' + s.eps.length + ', ' + e.title);
  audio.muted = true;
  await playEpisode(s, s.eps[1]); for (let i = 0; i < 60 && !(audio.currentTime > 0.5); i++) await wait(250);
  out.push(sec() + ' stream spiller: ' + audio.currentTime.toFixed(1) + ' af ' + Math.round(dur()) + ' fejl ' + (audio.error && audio.error.code));
  let a = Date.now(), m = dur() / 2; seekTo(m, 'prøve'); for (let i = 0; i < 80 && !(audio.currentTime > m + 0.5); i++) await wait(100);
  out.push('spolet til midten: ' + (audio.currentTime > m + 0.5) + ' efter ' + (Date.now() - a) + ' ms');
  audio.pause(); a = Date.now(); const ok = await download(s, e, true);
  const rec = await req(tx('readonly', 'episodes').get(e.guid));
  out.push('hentet ned: ' + ok + ' ' + (rec && (rec.data.size || rec.data.byteLength)) + ' bytes på ' + ((Date.now() - a) / 1000).toFixed(1) + ' s ' + lastDlErr);
  await playEpisode(s, e); for (let i = 0; i < 40 && !(audio.currentTime > 0.5); i++) await wait(250);
  a = Date.now(); m = dur() * 0.7; seekTo(m, 'prøve'); for (let i = 0; i < 80 && !(audio.currentTime > m + 0.5); i++) await wait(100);
  out.push('hentet afsnit spiller fra filen: ' + audio.src.startsWith('blob:') + ', spolet: ' + (audio.currentTime > m + 0.5) + ' efter ' + (Date.now() - a) + ' ms');
  audio.pause(); openPod = null; tab = 'pod'; render(TOP); await wait(1500);
} catch (x) { out.push('STOP ' + x); }
return out.join('\n');
