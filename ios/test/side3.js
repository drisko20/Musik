// Appen er åbnet igen: er de hentet, og kan de spilles?
const t0 = Date.now(); let n = 0; for (let i = 0; i < 120; i++) { await new Promise(r => setTimeout(r, 1000)); if (!dlq.all().length && !Object.keys(dlProgress).length) break; }
const s = pods.shows[0], ks = [...downloaded], out = []; audio.muted = true; tellApp = () => {};
for (const g of ks) { const e = s.eps.find(x => x.guid === g), r = await req(tx('readonly', 'episodes').get(g)); if (!e) continue; await Promise.race([playEpisode(s, e), new Promise(r => setTimeout(r, 5000))]);
  for (let i = 0; i < 40 && !(audio.currentTime > 0.3); i++) await new Promise(r => setTimeout(r, 200)); out.push(Math.round(r.data.size / 1e6) + ' MB spiller:' + (audio.currentTime > 0.3 && audio.src.startsWith('blob:'))); }
audio.pause(); return 'hentet i alt: ' + ks.length + ' (' + out.join(', ') + ') klar efter ' + Math.round((Date.now() - t0) / 1000) + ' s, mangler: ' + dlq.all().length + ' ' + lastDlErr;
