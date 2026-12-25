// Kører inde i appen på den simulerede iPhone: henter et langt afsnit ned og prøver at spole
const wait = ms => new Promise(r => setTimeout(r, ms)), out = [], t0 = Date.now(), sec = () => ((Date.now() - t0) / 1000).toFixed(1) + 's';
try {
  tellApp = () => {};   // ellers spørger iPhone om notifikationer og lægger en boks over appen
  await wait(2500); setDlAll(0);
  const meta1 = src => new Promise(res => { const a = new Audio(), t1 = Date.now(); a.preload = 'auto'; const done = w => { const d = a.duration, c = a.currentTime; a.removeAttribute('src'); a.load(); res(w + ' længde ' + Math.round(d) + ', stod ved ' + Math.round(c) + ', ' + (Date.now() - t1) + ' ms'); };
    a.onloadedmetadata = () => { a.currentTime = a.duration / 2; }; a.onseeked = () => done('spolet til midten:'); a.onerror = () => done('FEJL ' + a.error?.code + ' ' + a.error?.message); setTimeout(() => done('for langsom, klar ' + a.readyState), 25000); a.src = src; a.load(); });
  const res = (await (await fetch(PX('search', PODCAST))).json()).results, x = res[0];
  pods.shows = [{ url: x.feedUrl, title: x.collectionName, image: '' }]; await refreshShow(pods.shows[0]); savePods();
  const s = pods.shows[0], e = s.eps[0]; out.push('afsnit: ' + s.eps.length + ', ' + e.title);
  audio.muted = true;
  let a;
  out.push(sec() + ' stream: ' + await meta1(PX('audio', s.eps[1].url)));
  a = Date.now(); const ok = await download(s, e, true);
  const rec = await req(tx('readonly', 'episodes').get(e.guid));
  out.push('hentet ned: ' + ok + ' ' + (rec && (rec.data.size || rec.data.byteLength)) + ' bytes på ' + ((Date.now() - a) / 1000).toFixed(1) + ' s ' + lastDlErr);
  { const u = URL.createObjectURL(new Blob([rec.data], { type: rec.type })); out.push(sec() + ' hentet uden at spille: ' + await meta1(u)); URL.revokeObjectURL(u); }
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
