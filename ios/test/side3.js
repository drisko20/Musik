// Appen er åbnet igen: overtages de fire af sig selv, og kan lyden læses og spoles?
const t0 = Date.now(), wait = ms => new Promise(r => setTimeout(r, ms)); tellApp = () => {};
for (let i = 0; i < 120; i++) { await wait(500); if (!dlq.all().length && !Object.keys(dlProgress).length) break; }
const klar = ((Date.now() - t0) / 1000).toFixed(1), out = [];
for (const g of [...downloaded]) { const r = await req(tx('readonly', 'episodes').get(g)), a = new Audio(); a.preload = 'auto'; a.src = URL.createObjectURL(new Blob([r.data], { type: r.type }));
  const ok = await Promise.race([new Promise(res => { a.onloadedmetadata = () => { a.currentTime = a.duration / 2; }; a.onseeked = () => res(Math.round(a.duration / 60) + ' min, spoler'); a.onerror = () => res('FEJL ' + a.error.code); }), wait(10000).then(() => 'for langsom ' + a.readyState)]);
  out.push(Math.round(r.data.size / 1e6) + ' MB: ' + ok); a.removeAttribute('src'); a.load(); }
return 'i appen: ' + downloaded.size + ' (' + out.join(' | ') + ') overtaget på ' + klar + ' s, mangler: ' + dlq.all().length + ' ' + lastDlErr;
