// v93: holdes siden vågen på pause? (Simulatoren har ingen lyd og ingen rigtig dvale, så her prøves kun, at det hele starter og slippes uden fejl)
const wait = ms => new Promise(r => setTimeout(r, ms)), out = [], log = async () => (await appDl('log', 'https://log.invalid/')).vaag || [];
const post = m => webkit.messageHandlers.app.postMessage(m);
post({ t: 'lyd', on: false, user: true, ready: true }); out.push('på pause, appen åben: ' + !window.__vaag);
post({ t: 'fakeLeave' }); await wait(1500); out.push('forladt: siden holdes ' + (typeof window.__vaag === 'function'));
await wait(22000); out.push('efter 22 s svarer siden stadig'); post({ t: 'lyd', on: true, user: true, ready: true }); await wait(6500); out.push('spiller igen: ' + JSON.stringify(await log()));
post({ t: 'lyd', on: false, user: true, ready: false }); post({ t: 'fakeLeave' }); await wait(800); const l = await log(); out.push('intet at spille: holdes ikke vågen ' + /slippes/.test(l[l.length - 1]));
return out.join('\n');
