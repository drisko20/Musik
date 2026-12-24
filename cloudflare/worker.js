// Min Musik på sin egen adresse: https://musik.drikad.workers.dev (Cloudflare Worker "musik").
// Henter appens filer fra GitHub Pages (drisko20.github.io/Musik), så den altid er den nyeste version,
// men på en adresse for sig selv, adskilt fra de andre apps. Lagt op 24.12.2026.
export default {
  async fetch(req) {
    if (req.method !== 'GET' && req.method !== 'HEAD') return new Response('Ikke tilladt', { status: 405 });
    const u = new URL(req.url);
    const r = await fetch('https://drisko20.github.io/Musik' + u.pathname + u.search, { method: req.method, cf: { cacheTtl: 0 } });
    const h = new Headers(r.headers);
    h.delete('set-cookie'); h.set('Cache-Control', 'no-cache'); h.set('X-Content-Type-Options', 'nosniff'); h.set('Referrer-Policy', 'no-referrer');
    return new Response(r.body, { status: r.status, headers: h });
  }
};
