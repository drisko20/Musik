// Beder kun iPhone hente fire afsnit; siden rører dem ikke, mens appen er i baggrunden
await new Promise(r => setTimeout(r, 1500)); setDlAll(0); tellApp = () => {};
for (let i = 0; i < 40 && !pods.shows[0]?.eps?.length; i++) await new Promise(r => setTimeout(r, 500));
const s = pods.shows[0], l = s.eps.filter(e => !downloaded.has(e.guid)).slice(5, 9); await Promise.all(l.map(e => appDl('start', e.url))); l.forEach(e => dlq.add(e.guid));
return 'sat i gang: ' + l.length + ', husket: ' + dlq.all().length + ', i appen nu: ' + downloaded.size;
