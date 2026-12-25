// Kører inde i appen på den simulerede iPhone: henter et langt afsnit ned og prøver at spole
const wait = ms => new Promise(r => setTimeout(r, ms)), out = [], t0 = Date.now(), sec = () => ((Date.now() - t0) / 1000).toFixed(1) + 's';
try {
  tellApp = () => {};   // ellers spørger iPhone om notifikationer og lægger en boks over appen
  await wait(2500); setDlAll(0);
  { // kontrol: kan simulatoren overhovedet spille? (lille lydklip lavet her)
    const n = 8000 * 20, w = new DataView(new ArrayBuffer(44 + n)), t = (o, x) => [...x].forEach((c, i) => w.setUint8(o + i, c.charCodeAt(0)));
    t(0, 'RIFF'); w.setUint32(4, 36 + n, true); t(8, 'WAVEfmt '); w.setUint32(16, 16, true); w.setUint16(20, 1, true); w.setUint16(22, 1, true); w.setUint32(24, 8000, true); w.setUint32(28, 8000, true); w.setUint16(32, 1, true); w.setUint16(34, 8, true); t(36, 'data'); w.setUint32(40, n, true); for (let i = 0; i < n; i++) w.setUint8(44 + i, 128 + 20 * Math.sin(i / 5));
    for (const mut of [true, false]) { const a = new Audio(URL.createObjectURL(new Blob([w.buffer], { type: 'audio/wav' }))); a.muted = mut; let pe = ''; a.play().catch(x => pe = x.name); await wait(6000);
      out.push(sec() + ' kontrolklip lydløs=' + mut + ': tid ' + a.currentTime.toFixed(1) + ', længde ' + a.duration + ', klar ' + a.readyState + ', synlig ' + !document.hidden + ' ' + pe); a.pause(); }
  }
  const meta1 = src => new Promise(res => { const a = new Audio(), t1 = Date.now(); a.preload = 'auto'; const done = w => { const d = a.duration, c = a.currentTime; a.removeAttribute('src'); a.load(); res(w + ' længde ' + Math.round(d) + ', stod ved ' + Math.round(c) + ', ' + (Date.now() - t1) + ' ms'); };
    a.onloadedmetadata = () => { a.currentTime = a.duration / 2; }; a.onseeked = () => done('spolet til midten:'); a.onerror = () => done('FEJL ' + a.error?.code + ' ' + a.error?.message); setTimeout(() => done('for langsom, klar ' + a.readyState), 25000); a.src = src; a.load(); });
  const start = p => Promise.race([p, wait(8000)]);
  const res = (await (await fetch(PX('search', PODCAST))).json()).results, x = res[0];
  pods.shows = [{ url: x.feedUrl, title: x.collectionName, image: '' }]; await refreshShow(pods.shows[0]);
  const s = pods.shows[0], e = s.eps[0]; out.push('afsnit: ' + s.eps.length + ', ' + e.title);
  audio.muted = true;
  out.push(sec() + ' stream uden at spille: ' + await meta1(PX('audio', s.eps[1].url)));
  await start(playEpisode(s, s.eps[1])); for (let i = 0; i < 60 && !(audio.currentTime > 0.5); i++) await wait(250);
  out.push(sec() + ' stream spiller: ' + audio.currentTime.toFixed(1) + ' af ' + Math.round(dur()) + ' fejl ' + (audio.error && audio.error.code));
  let a = Date.now(), m = dur() / 2; seekTo(m, 'prøve'); for (let i = 0; i < 80 && !(audio.currentTime > m + 0.5); i++) await wait(100);
  out.push('spolet til midten: ' + (audio.currentTime > m + 0.5) + ' efter ' + (Date.now() - a) + ' ms');
  audio.pause(); a = Date.now(); const ok = await download(s, e, true);
  const rec = await req(tx('readonly', 'episodes').get(e.guid));
  out.push('hentet ned: ' + ok + ' ' + (rec && (rec.data.size || rec.data.byteLength)) + ' bytes på ' + ((Date.now() - a) / 1000).toFixed(1) + ' s ' + lastDlErr);
  { const u = URL.createObjectURL(new Blob([rec.data], { type: rec.type })); out.push(sec() + ' hentet uden at spille: ' + await meta1(u)); URL.revokeObjectURL(u); }
  await start(playEpisode(s, e)); out.push('kilde: ' + audio.src.slice(0, 30) + ' fejl ' + (audio.error && audio.error.code + ' ' + audio.error.message)); for (let i = 0; i < 40 && !(audio.currentTime > 0.5); i++) await wait(250);
  a = Date.now(); m = dur() * 0.7; seekTo(m, 'prøve'); for (let i = 0; i < 80 && !(audio.currentTime > m + 0.5); i++) await wait(100);
  out.push('hentet afsnit spiller fra filen: ' + audio.src.startsWith('blob:') + ', spolet: ' + (audio.currentTime > m + 0.5) + ' efter ' + (Date.now() - a) + ' ms');
  audio.pause();
  out.push(sec() + ' kæmpe fil begynder');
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
