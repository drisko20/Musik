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
  audio.pause();
  { // en kæmpe fil på 1,5 GB, hvor nettet ryger to gange undervejs
    const real = window.fetch, N = 1.5e9, cut = [4e8, 1.1e9]; let calls = 0;
    window.fetch = (u, o) => { if (!String(u).includes('kaempe')) return real(u, o); if (String(u).includes('p/hent')) return Promise.reject(new Error('prøve: kun siden'));
      const from = +(/bytes=(\d+)/.exec(o?.headers?.Range || '')?.[1] || 0), stop = cut[calls++] || N; let p = from;
      const st = new ReadableStream({ pull(c) { if (p >= stop) return stop < N ? c.error(new TypeError('net væk')) : c.close(); const n = Math.min(1048576, stop - p), a = new Uint8Array(n); for (let i = (4096 - p % 4096) % 4096; i < n; i += 4096) a[i] = ((p + i) / 4096) % 251; p += n; c.enqueue(a); } });
      return Promise.resolve(new Response(st, { status: from ? 206 : 200, headers: { 'content-length': N - from, 'content-range': `bytes ${from}-${N - 1}/${N}` } })); };
    const k = { guid: 'kaempe', url: 'https://kaempe.test/a.mp3', type: 'audio/mpeg', title: 'kæmpe' }; a = Date.now(); const ok = await download(s, k, true); window.fetch = real;
    const f = (await req(tx('readonly', 'episodes').get('kaempe')))?.data; let bad = 0;
    if (f) for (let j = 0; j < 400; j++) { const o = Math.floor(j / 400 * (N / 4096 - 1)) * 4096; if (new Uint8Array(await f.slice(o, o + 1).arrayBuffer())[0] !== (o / 4096) % 251) bad++; }
    const left = await req((await openBits()).transaction('b').objectStore('b').count());
    out.push('kæmpe fil: ' + ok + ' ' + f?.size + ' bytes, forsøg ' + calls + ', forkerte prøver ' + bad + ', rester ' + left + ', ' + ((Date.now() - a) / 1000).toFixed(1) + ' s ' + (ok ? '' : lastDlErr));
    await deleteDownload(k);
  }
  // fire afsnit sættes i gang, og så lukkes appen ned i baggrunden (se start.sh)
  const w = await fetch(PX('hent', e.url) + '&a=start'); out.push('uden appens egen header afvises: ' + (w.status === 403));
  openPod = null; tab = 'pod'; render(TOP); await wait(1500);
} catch (x) { out.push('STOP ' + x); }
return out.join('\n');
