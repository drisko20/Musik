// Min Musik på sin egen adresse (Cloudflare). Henter appens filer fra GitHub Pages (drisko20.github.io/Musik),
// så den altid er den nyeste version. Samme kode bruges af musik.drikad.workers.dev og min-musik-d.pages.dev.
//
// v81: podcasts. Siden må kun tale med sin egen adresse (CSP), så podcast-feeds, søgning, billeder og lyd
// hentes her via /p/feed, /p/search, /p/img og /p/audio. Intet gemmes, ingen logning, ingen cookies.
// Listen over podcasts ligger kun på telefonen – den sendes aldrig samlet hertil.
const UA = 'MinMusik/1.0 (podcast-afspiller)';
function target(u) {
  try { const t = new URL(u); return /^https?:$/.test(t.protocol) ? t : null; } catch { return null; }
}
function clean(r, extra = {}) {
  const h = new Headers();
  for (const k of ['content-type', 'content-length', 'content-range', 'accept-ranges', 'last-modified', 'etag']) { const v = r.headers.get(k); if (v) h.set(k, v); }
  h.set('X-Content-Type-Options', 'nosniff'); h.set('Referrer-Policy', 'no-referrer');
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
  const type = (r.headers.get('content-type') || '').toLowerCase();
  if (kind === 'img' && r.ok && !type.startsWith('image/')) return new Response('Ikke et billede', { status: 415 });
  if (kind === 'feed') return new Response(r.body, { status: r.status, headers: clean(r, { 'Content-Type': 'text/xml; charset=utf-8', 'Cache-Control': 'no-store' }) });
  return new Response(r.body, { status: r.status, headers: clean(r, { 'Cache-Control': kind === 'img' ? 'max-age=86400' : 'no-store' }) });
}
export default {
  async fetch(req) {
    if (req.method !== 'GET' && req.method !== 'HEAD') return new Response('Ikke tilladt', { status: 405 });
    const u = new URL(req.url);
    const m = u.pathname.match(/\/p\/(feed|search|img|audio|yt)$/);
    if (m) { try { return await pod(m[1], u.searchParams.get('u'), req, u.searchParams.get('f') === '1'); } catch { return new Response('Kunne ikke hentes', { status: 502 }); } }
    const r = await fetch('https://drisko20.github.io/Musik' + u.pathname + u.search, { method: req.method, cf: { cacheTtl: 0 } });
    const h = new Headers(r.headers);
    h.delete('set-cookie'); h.set('Cache-Control', 'no-cache'); h.set('X-Content-Type-Options', 'nosniff'); h.set('Referrer-Policy', 'no-referrer');
    return new Response(r.body, { status: r.status, headers: h });
  }
};
