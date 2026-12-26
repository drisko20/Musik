// v94: opdigtede sange og podcasts lægges ind, og det prøves, om widgets får det rigtige
const wait = ms => new Promise(r => setTimeout(r, ms)), out = [], by = async f => (await fetch(f)).arrayBuffer();
for (let k = 0; k < 40 && !widReady; k++) await wait(200); out.push('klar: ' + widReady);
const n = 8000 * 200, wav = new ArrayBuffer(44 + n), v = new DataView(wav), w = (o, t) => [...t].forEach((c, i) => v.setUint8(o + i, c.charCodeAt(0)));
w(0, 'RIFF'); v.setUint32(4, 36 + n, true); w(8, 'WAVEfmt '); v.setUint32(16, 16, true); v.setUint16(20, 1, true); v.setUint16(22, 1, true); v.setUint32(24, 8000, true); v.setUint32(28, 8000, true); v.setUint16(32, 1, true); v.setUint16(34, 8, true); w(36, 'data'); v.setUint32(40, n, true); new Uint8Array(wav, 44).fill(128);
const N = ['Nattog', 'Neonregn', 'Havet kalder', 'Guldtimen', 'Efter midnat', 'Tagterrasse', 'Stjernestøv', 'Fuld fart', 'Hjemad'], I = [12, 13, 14, 15, 16, 17, 18, 19, 20];
if (songs.length < 9) for (let i = 0; i < 9; i++) { const cov = await by('icons/ikon-' + I[i] + '.png'), id = await req(tx('readwrite').add({ name: N[i], type: 'audio/wav', data: wav })); await req(tx('readwrite', 'info').put({ id, name: N[i], artist: 'Kunstner ' + (i % 4 + 1), album: N[i], cover: cov, al: 1 })); }
await loadSongs();
const S = ['Bold & Kaffe', 'Mørke Sager', 'Fremtiden Nu', 'Køkkenbordet'], T = ['Gæsten fra Aarhus', 'Det store juleafsnit', 'Lytternes spørgsmål', 'Tilbage til start, med en meget lang titel'];
pods.shows = []; for (let k = 0; k < 4; k++) pods.shows.push({ url: 'https://f.invalid/' + k, title: S[k], cover: 'data:image/png;base64,' + b64(await by('icons/ikon-' + (k + 2) + '.png')), since: 1, ok: Date.now(), eps: [{ guid: 'g' + k, title: T[k], date: Date.now() - k * 6e7, url: 'https://c.invalid/' + k, type: 'audio/mpeg', dur: 2400 }] });
tellApp = () => {}; pods.pos = { g0: 1080 }; pods.lastAt = { g0: Date.now() }; savePods();
queue = songs.map(s => s.id); qpos = songs.findIndex(s => s.name === 'Nattog'); await playCurrent(true, 70); await wait(800); saveNow(true);
const t = Date.now(); await widPush(); out.push('sendt på ' + (Date.now() - t) + ' ms: ' + JSON.stringify(widState().d).slice(0, 300)); await wait(1500);
const l = await appDl('log', 'https://log.invalid/'); out.push('status: ' + l.widgets);
out.push('nyt: ' + await widgetDo('aabn:nyt1') + ' åben=' + (showByUrl(openPod) || {}).title); openPod = null;
return out.join('\n');
