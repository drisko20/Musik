// Hentning i baggrunden fra den ondsindede server: kun den lovlige fil må komme ind
const w = n => new Promise(r => setTimeout(r, n)), ud = []; tellApp = () => {}; await w(1500);
for (const [v, vil] of [['ok', 1], ['lovlig', 1], ['hjem', 0], ['hjem2', 0]]) { const u = 'https://omvej.proeve.dk/' + v; let s;
  try { s = await appDl('start', u); for (let i = 0; i < 40 && s.s !== 'done' && !s.err && s.s !== 'err'; i++) { await w(500); s = await appDl('status', u); }
    const f = await fetch(PX('hent', u) + '&a=fil', { headers: APPH }), t = f.ok ? await f.text() : ''; ud.push((t.startsWith('HEJHEJ') === !!vil && !t.includes('APP_VERSION') && (vil || !t) ? 'OK   ' : 'FEJL ') + 'baggrund ' + v + ': ' + JSON.stringify(s).slice(0, 120) + ' ' + t.length); await appDl('drop', u); } catch (e) { ud.push('FEJL baggrund ' + v + ' ' + e.message); } }
return ud.join('\n');
