// Lig Masası videoları: R2'den sunar, yol Supabase'inkiyle aynı
// (/storage/v1/object/public/clips/<anahtar>). R2'de yoksa Supabase'e
// yönlendirir. Ücret koruması: IP başına hız sınırı + Workers Free günlük
// 100 bin istek sınırı (aylık okuma ücretsiz kotanın altında kalır).
const PREFIX = '/storage/v1/object/public/clips/';
const CORS = {
  'access-control-allow-origin': '*',
  'access-control-allow-methods': 'GET, HEAD, OPTIONS',
  'access-control-allow-headers': 'range, if-none-match, if-modified-since',
  'access-control-expose-headers': 'content-length, content-range, accept-ranges, etag',
};

export default {
  async fetch(req, env) {
    if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS });
    if (req.method !== 'GET' && req.method !== 'HEAD') return new Response('Yöntem yok', { status: 405, headers: CORS });
    const url = new URL(req.url);
    if (!url.pathname.startsWith(PREFIX)) return new Response('Bulunamadı', { status: 404, headers: CORS });

    const ip = req.headers.get('cf-connecting-ip') || 'yok';
    const { success } = await env.RL.limit({ key: ip });
    if (!success) return new Response('Çok fazla istek', { status: 429, headers: { ...CORS, 'retry-after': '60' } });

    const key = decodeURIComponent(url.pathname.slice(PREFIX.length));
    const supa = () => Response.redirect(env.SUPABASE + url.pathname + url.search, 302);
    if (!key || key.includes('..')) return new Response('Bulunamadı', { status: 404, headers: CORS });

    let obj;
    try {
      obj = req.method === 'HEAD'
        ? await env.BUCKET.head(key)
        : await env.BUCKET.get(key, { range: req.headers, onlyIf: req.headers });
    } catch (e) {
      return supa();
    }
    if (obj === null) return supa();

    const h = new Headers(CORS);
    obj.writeHttpMetadata(h);
    h.set('etag', obj.httpEtag);
    h.set('accept-ranges', 'bytes');
    if (!h.has('cache-control')) h.set('cache-control', 'public, max-age=31536000');

    if (req.method === 'HEAD') {
      h.set('content-length', String(obj.size));
      return new Response(null, { status: 200, headers: h });
    }
    if (!('body' in obj)) return new Response(null, { status: 304, headers: h }); // onlyIf
    const r = obj.range;
    if (r && req.headers.has('range')) {
      const off = r.offset ?? (r.suffix !== undefined ? obj.size - r.suffix : 0);
      const len = r.length ?? (r.suffix ?? obj.size - off);
      h.set('content-range', `bytes ${off}-${off + len - 1}/${obj.size}`);
      h.set('content-length', String(len));
      return new Response(obj.body, { status: 206, headers: h });
    }
    h.set('content-length', String(obj.size));
    return new Response(obj.body, { status: 200, headers: h });
  },
};
