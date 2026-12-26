// Min Musik på sin egen adresse (Cloudflare). Henter appens filer fra GitHub Pages (drisko20.github.io/Musik),
// så den altid er den nyeste version. Samme kode bruges af musik.drikad.workers.dev og min-musik-d.pages.dev.
//
// v81: podcasts. Siden må kun tale med sin egen adresse (CSP), så podcast-feeds, søgning, billeder og lyd
// hentes her via /p/feed, /p/search, /p/img og /p/audio. Intet gemmes, ingen logning, ingen cookies.
// Listen over podcasts ligger kun på telefonen – den sendes aldrig samlet hertil.
const UA = 'MinMusik/1.0 (podcast-afspiller)';
// Sikkerhed (26/12): alle på nettet kan kalde denne adresse, så den må ikke kunne bruges til andet end podcasts:
// 1) kun lyd, billeder og podcast-lister sendes videre, aldrig hjemmesider, og intet kan vises som en side
// 2) andre hjemmesider kan ikke bruge den, og den kan ikke åbnes direkte i en browser
function target(u) {
  try {
    const t = new URL(u), n = t.hostname.toLowerCase();
    if (!/^https?:$/.test(t.protocol) || t.username || t.password) return null;
    if (!/\.[a-z][a-z0-9-]*\.?$/.test(n) || /(^|\.)(localhost|local|internal|drikad\.workers\.dev|min-musik-d\.pages\.dev)\.?$/.test(n)) return null;   // ingen ip-adresser og ikke os selv
    return t;
  } catch { return null; }
}
function fremmed(req) {
  const h = n => req.headers.get(n) || '';
  return /^(cross-site|same-site)$/.test(h('Sec-Fetch-Site')) || h('Sec-Fetch-Mode') === 'navigate' || /^(document|iframe|frame|object|embed)$/.test(h('Sec-Fetch-Dest'));
}
const nej = t => new Response(t, { status: 415, headers: { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store' } });
// Læser begyndelsen, til ok(bytes) svarer true (videre) eller false (afvist), og sender så det hele videre
async function kig(r, ok, max) {
  const rd = r.body?.getReader(); if (!rd) return null;
  let b = new Uint8Array(0), slut = false, svar;
  while ((svar = ok(b, slut)) === undefined && !slut && b.length < max) { const x = await rd.read(); if (x.done) slut = true; else { const n = new Uint8Array(b.length + x.value.length); n.set(b); n.set(x.value, b.length); b = n; } }
  if (!svar) { rd.cancel().catch(() => {}); return null; }
  return new ReadableStream({ start(c) { if (b.length) c.enqueue(b); if (slut) c.close(); }, async pull(c) { const x = await rd.read(); if (x.done) c.close(); else c.enqueue(x.value); }, cancel(e) { return rd.cancel(e); } });
}
function liste(b, slut) {   // er det en podcast-liste? Det første rigtige mærke skal være rss, feed eller rdf
  const x = new TextDecoder(b[0] === 255 && b[1] === 254 ? 'utf-16le' : b[0] === 254 && b[1] === 255 ? 'utf-16be' : 'utf-8').decode(b).replace(/^[\uFEFF\s]+/, '').replace(/<!--[\s\S]*?-->|<\?[\s\S]*?\?>|<!DOCTYPE[^>[]*(\[[\s\S]*?\])?[^>]*>/gi, '').trim();
  const m = x.match(/^<([A-Za-z][\w:.-]*)[\s/>]/); if (m) return /^(rss|feed|rdf:rdf)$/i.test(m[1]);
  return (x && x[0] !== '<') || slut ? false : undefined;
}
function lyd(b, slut) {   // ligner begyndelsen lyd eller video? Til filer, som udbyderen har mærket forkert
  if (b.length < 12) return slut ? false : undefined;
  const t = String.fromCharCode(...b.slice(0, 12));
  return /^(ID3|OggS|RIFF|fLaC|\x1aE\xdf\xa3)/.test(t) || t.slice(4, 8) === 'ftyp' || (b[0] === 255 && (b[1] & 224) === 224);
}
const lydtype = u => { const e = (new URL(u).pathname.match(/\.(\w{2,4})$/) || [])[1]?.toLowerCase(); return { m4a: 'audio/mp4', m4b: 'audio/mp4', mp4: 'video/mp4', m4v: 'video/mp4', aac: 'audio/aac', ogg: 'audio/ogg', oga: 'audio/ogg', opus: 'audio/ogg', wav: 'audio/wav', flac: 'audio/flac' }[e] || 'audio/mpeg'; };
function clean(r, extra = {}) {
  const h = new Headers();
  for (const k of ['content-type', 'content-length', 'content-range', 'accept-ranges', 'last-modified', 'etag']) { const v = r.headers.get(k); if (v) h.set(k, v); }
  h.set('X-Content-Type-Options', 'nosniff'); h.set('Referrer-Policy', 'no-referrer');
  h.set('Content-Security-Policy', "default-src 'none'; sandbox"); h.set('Cross-Origin-Resource-Policy', 'same-origin');
  for (const [k, v] of Object.entries(extra)) h.set(k, v);
  return h;
}
async function pod(kind, u, req, fresh) {
  if (kind === 'search') {
    const q = String(u || '').slice(0, 100);
    if (!q) return new Response('[]', { status: 400 });
    const r = await fetch('https://itunes.apple.com/search?media=podcast&limit=25&term=' + encodeURIComponent(q), { headers: { 'User-Agent': UA } });
    return new Response(r.body, { status: r.status, headers: clean(r, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' }) });
  }
  if (kind === 'yt') {   // v98: kommentarer på YouTube. Kun denne ene adresse, og kun koden fra videoens side sendes med
    if (!/^[\w%=-]{20,4000}$/.test(u || '')) return new Response('Ugyldig', { status: 400 });
    const r = await fetch('https://www.youtube.com/youtubei/v1/next?prettyPrint=false', { method: 'POST', headers: { 'Content-Type': 'application/json', 'User-Agent': UA },
      body: JSON.stringify({ context: { client: { clientName: 'WEB', clientVersion: '2.20261222.00.00', hl: 'da', gl: 'DK' } }, continuation: u }) });
    return new Response(r.body, { status: r.status, headers: clean(r, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' }) });
  }
  const t = target(u);
  if (!t) return new Response('Ugyldig adresse', { status: 400 });
  const h = { 'User-Agent': UA };
  if (kind === 'audio' && req.headers.get('Range')) h.Range = req.headers.get('Range');
  const r = await fetch(t.href, { headers: h, redirect: 'follow', cf: kind === 'feed' ? { cacheTtl: fresh ? 0 : 600 } : { cacheTtl: 86400 } });
  const type = (r.headers.get('content-type') || '').toLowerCase().split(';')[0].trim();
  if (!r.ok) { r.body?.cancel().catch(() => {}); return new Response(null, { status: r.status, headers: { 'Cache-Control': 'no-store' } }); }
  if (kind === 'img') {
    if (!type.startsWith('image/') || type.includes('svg')) return nej('Ikke et billede');
    return new Response(r.body, { status: r.status, headers: clean(r, { 'Cache-Control': 'max-age=86400' }) });
  }
  if (kind === 'feed') {   // sendes som ren tekst, så den aldrig kan vises som en side. YouTubes egne sider læses af YouTube-delen
    const yt = t.hostname === 'www.youtube.com' && new URL(r.url || t.href).hostname === 'www.youtube.com', b = yt ? r.body : await kig(r, liste, 262144);
    if (!b) return nej('Ikke en podcast-liste');
    const h = clean(r, { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store' }); h.delete('Content-Length'); return new Response(b, { status: r.status, headers: h });
  }
  if (/^(audio|video)\//.test(type)) return new Response(r.body, { status: r.status, headers: clean(r, { 'Cache-Control': 'no-store' }) });
  const som = { 'Content-Type': lydtype(r.url || t.href), 'Cache-Control': 'no-store' };
  if (!type || /^(application|binary)\/(octet-stream|ogg|mp4|x-mpegurl|force-download|x-download|download)$/.test(type)) return new Response(r.body, { status: r.status, headers: clean(r, som) });
  if (r.status === 206 && !/^bytes 0-/.test(r.headers.get('content-range') || '')) return nej('Ikke lyd');
  const b = await kig(r, lyd, 4096); if (!b) return nej('Ikke lyd');
  return new Response(b, { status: r.status, headers: clean(r, som) });
}
export default {
  async fetch(req) {
    if (req.method !== 'GET' && req.method !== 'HEAD') return new Response('Ikke tilladt', { status: 405 });
    const u = new URL(req.url);
    const m = u.pathname.match(/\/p\/(feed|search|img|audio|yt)$/);
    if (m && fremmed(req)) return new Response('Ikke tilladt', { status: 403 });
    if (m) { try { return await pod(m[1], u.searchParams.get('u'), req, u.searchParams.get('f') === '1'); } catch { return new Response('Kunne ikke hentes', { status: 502 }); } }
    const r = await fetch('https://drisko20.github.io/Musik' + u.pathname + u.search, { method: req.method, cf: { cacheTtl: 0 } });
    const h = new Headers(r.headers);
    h.delete('set-cookie'); h.set('Cache-Control', 'no-cache'); h.set('X-Content-Type-Options', 'nosniff'); h.set('Referrer-Policy', 'no-referrer');
    h.set('X-Frame-Options', 'DENY'); h.set('Permissions-Policy', 'camera=(), microphone=(), geolocation=()'); h.set('Strict-Transport-Security', 'max-age=31536000');
    return new Response(r.body, { status: r.status, headers: h });
  }
};
