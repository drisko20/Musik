// Sætter fire hentninger i gang og svarer med det samme; appen sendes så i baggrunden
await new Promise(r => setTimeout(r, 1500)); setDlAll(0);
const s = pods.shows[0], l = s.eps.filter(e => !downloaded.has(e.guid) && !isHeard(e.guid)).slice(1, 5);
l.forEach(e => download(s, e)); await new Promise(r => setTimeout(r, 400));
return 'sat i gang: ' + l.length + ', husket: ' + dlq.all().length + ', hentet nu: ' + downloaded.size;
