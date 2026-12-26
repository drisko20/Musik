// v94: på pause i baggrunden: bliver siden ved med at være vågen, og står sangen stadig som på pause?
const wait = ms => new Promise(r => setTimeout(r, ms)), T = x => webkit.messageHandlers.app.postMessage({ t: 'trin', x: new Date().toTimeString().slice(0, 8) + ' ' + x });
for (let k = 0; k < 40 && !widReady; k++) await wait(200);
const n = 8000 * 200, wav = new ArrayBuffer(44 + n), v = new DataView(wav), w = (o, t) => [...t].forEach((c, i) => v.setUint8(o + i, c.charCodeAt(0)));
w(0, 'RIFF'); v.setUint32(4, 36 + n, true); w(8, 'WAVEfmt '); v.setUint32(16, 16, true); v.setUint16(20, 1, true); v.setUint16(22, 1, true); v.setUint32(24, 8000, true); v.setUint32(28, 8000, true); v.setUint16(32, 1, true); v.setUint16(34, 8, true); w(36, 'data'); v.setUint32(40, n, true); new Uint8Array(wav, 44).fill(128);
nowItem = { kind: 'song', id: 1, name: 'Prøvesang', artist: 'Prøve' }; setMeta('Prøvesang', 'Prøve', '', ''); audio.src = URL.createObjectURL(new Blob([wav], { type: 'audio/wav' }));
await Promise.race([audio.play().catch(e => T('play ' + e.name)), wait(4000)]); T('spiller: ' + !audio.paused + ' tid ' + audio.currentTime.toFixed(1));
if (HOLD) audio.pause(); else { HTMLMediaElement.prototype.pause.call(audio); } await wait(1500);
T((HOLD ? 'MED' : 'UDEN') + ' hold: ' + (holdCtx ? holdCtx.state + ' ' + holdCtx.currentTime.toFixed(2) : 'ingen'));
for (let i = 1; i <= 13; i++) { await wait(4000); T('vågen ' + i * 4 + ' s, skjult ' + document.hidden + (holdCtx ? ', hold ' + holdCtx.state + ' ' + holdCtx.currentTime.toFixed(1) : '')); }
return 'færdig ' + JSON.stringify((await appDl('log', 'https://log.invalid/')).vaag);
