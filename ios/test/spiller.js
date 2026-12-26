// v98: iPhones egen afspiller, prøvet med rigtige lydfiler: spil, pause, spol, næste af sig selv, udefra, afbrydelse, i baggrunden
const wait = ms => new Promise(r => setTimeout(r, ms)), T0 = Date.now(), app = webkit.messageHandlers.app, trin = x => app.postMessage({ t: 'trin', x: ((Date.now() - T0) / 1000).toFixed(1) + ' ' + x });
const ok = (n, v) => trin((v ? 'OK   ' : 'FEJL ') + n + ' | ' + JSON.stringify({ p: audio.paused, t: +audio.currentTime.toFixed(2), d: audio.duration, r: audio.run, q: qpos, navn: nowItem?.name, key: audio.key }));
const nat = () => natAsk('stand', 'x'), fjern = c => app.postMessage({ t: 'fjern', c });
trin('start'); for (let k = 0; k < 40 && !widReady; k++) await wait(200); trin('klar ' + widReady);
const wav = sek => { const n = 8000 * sek, b = new ArrayBuffer(44 + n), v = new DataView(b), w = (o, t) => [...t].forEach((c, i) => v.setUint8(o + i, c.charCodeAt(0))); w(0, 'RIFF'); v.setUint32(4, 36 + n, true); w(8, 'WAVEfmt '); v.setUint32(16, 16, true); v.setUint16(20, 1, true); v.setUint16(22, 1, true); v.setUint32(24, 8000, true); v.setUint32(28, 8000, true); v.setUint16(32, 1, true); v.setUint16(34, 8, true); w(36, 'data'); v.setUint32(40, n, true); const u = new Uint8Array(b, 44); for (let i = 0; i < n; i++) u[i] = 128 + 40 * Math.sin(i / 3); return b; };
const cov = await (await fetch('icons/ikon-12.png')).arrayBuffer(), ids = [];
for (const [i, s] of [60, 7, 7, 7, 60].entries()) { const id = await req(tx('readwrite').add({ name: 'Prøve ' + i, type: 'audio/wav', data: wav(s) })); await req(tx('readwrite', 'info').put({ id, name: 'Prøve ' + i, artist: 'Test', album: '', cover: cov })); ids.push(id); }
trin('sange lagt ind'); await loadSongs(); shuffle = false; repeat = false; queue = ids; qpos = 0; const a = Date.now(); await playCurrent();
for (let i = 0; i < 50 && !(audio.run && audio.currentTime > .2); i++) await wait(100); trin('lyd efter ' + (Date.now() - a) + ' ms'); await wait(2000); let s = await nat();
ok('spiller, tiden går: ' + s.pos, s.koerer && s.pos > 1); audio.pause(); await wait(500); s = await nat(); ok('pause', !s.vil && !s.koerer);
seekTo(30); await wait(900); s = await nat(); ok('spol på pause: ' + s.pos, Math.abs(s.pos - 30) < .6); await audio.play(); await wait(1500); s = await nat(); ok('spiller fra 30: ' + s.pos, s.koerer && s.pos > 30.5 && s.pos < 33);
fjern('pause'); await wait(500); ok('pause udefra ses på siden', audio.paused); fjern('play'); await wait(900); ok('play udefra', !audio.paused && audio.run);
fjern('afbryd'); await wait(700); ok('afbrudt af en anden app', audio.paused); fjern('fri'); await wait(1200); ok('spiller videre bagefter', !audio.paused && audio.run);
fjern('afbryd'); await wait(500); fjern('friuden'); await wait(2500); ok('uden besked og uden høretelefoner: bliver på pause', audio.paused); await audio.play(); await wait(600);
fjern('frem'); await wait(1500); s = await nat(); ok('næste udefra', qpos === 1 && s.koerer && s.key === audio.key);
trin('LÅSESKÆRM ' + JSON.stringify(s.laas));
for (const e of ['playing', 'ended', 'pause']) audio.addEventListener(e, () => trin('  ' + e + ' q=' + qpos + ' skjult=' + document.hidden)); trin('BAGGRUND');
await wait(29000); s = await nat(); ok('gik selv videre i baggrunden til sang 4', qpos === 4 && s.koerer && s.key === audio.key);
const l = await appDl('log', 'https://log.invalid/'); trin('dagbog: ' + JSON.stringify(l.vaag.slice(-30))); return 'færdig';
