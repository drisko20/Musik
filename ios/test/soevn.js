// Efter en nat i dvale: serveren er lukket, men appen tror, den kører. Kan siden selv få den i gang igen?
const wait = ms => new Promise(r => setTimeout(r, ms)), post = t => webkit.messageHandlers.app.postMessage({ t }), out = [];
const plain = async () => { const x = new XMLHttpRequest(); return new Promise(r => { x.onload = () => r(x.status); x.onerror = () => r('Load failed'); x.open('GET', 'manifest.webmanifest?' + Math.random()); x.send(); }); };
const url = 'https://feeds.npr.org/510289/podcast.xml';
out.push('før: ' + await plain());
for (let n = 1; n <= 3; n++) {
  post('fakeSleep'); await wait(700); out.push(n + ' i dvale: ' + await plain());
  const t = Date.now(); try { const r = await fetch(PX('feed', url)); const s = await r.text(); out.push(n + ' opdater: HTTP ' + r.status + ' ' + s.length + ' tegn på ' + (Date.now() - t) + ' ms'); } catch (e) { out.push('FEJL ' + e.message); }
  out.push(n + ' efter: ' + await plain());
}
post('fakeSleep'); await wait(700); post('wake'); await wait(1500); out.push('vækket ved åbning: ' + await plain());
// notifikationer: en podcast med et gammelt nyeste afsnit, og iPhones egen hentning skal opdage det nye
const pods2 = last => webkit.messageHandlers.app.postMessage({ t: 'pods', shows: [{ url, title: 'Prøve', last }] });
const vaek = async antal => { post('fakeAlarm'); let l; for (let i = 0; i < 25; i++) { await wait(1000); l = await appDl('log', 'https://log.invalid/'); if (l.log.filter(x => /hentning/.test(x)).length >= antal) break; } return JSON.stringify(l.log.filter(x => /hentning/.test(x))); };
tellApp = () => {}; pods2('gammelt-afsnit'); await wait(1500);
out.push('vækket 1 gang (skal finde 1 ny): ' + await vaek(1));
out.push('vækket 2 gange (skal finde 0 nye): ' + await vaek(2));
{ const f = new File(['{}'], 'Min-Musik-backup.json', { type: 'application/json' }); out.push('del backup-fil: ' + (navigator.canShare ? navigator.canShare({ files: [f] }) : 'findes ikke, bruger Gem i Arkiver')); }
return out.join('\n');
