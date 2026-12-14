// Zero-dependency static server for the NOI desktop WebVM page (port 8082).
// Serves webvm/build (alpine.html) plus /images -> desktop/images, with the
// cross-origin-isolation headers CheerpX requires, plus ETag/Last-Modified
// and HTTP Range support (HttpBytesDevice refuses to start without validators).
import http from 'node:http';
import { createReadStream, promises as fs } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const WEBVM = path.join(HERE, '..');
const BUILD = path.join(WEBVM, 'build');
const IMAGES = path.join(HERE, 'images');
const PORT = 8082;
const HOST = '127.0.0.1';

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.htm': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.mjs': 'application/javascript; charset=utf-8',
  '.wasm': 'application/wasm',
  '.json': 'application/json; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.gif': 'image/gif',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.ttf': 'font/ttf',
  '.map': 'application/json; charset=utf-8',
  '.txt': 'text/plain; charset=utf-8',
  '.ext2': 'application/octet-stream',
};

function safeJoin(root, urlPath) {
  let decoded;
  try {
    decoded = decodeURIComponent(urlPath.split('?')[0]);
  } catch {
    return null;
  }
  let rel = decoded;
  if (root === IMAGES) rel = rel.replace(/^\/images(?=\/|$)/, '');
  rel = path.normalize(rel).replace(/^(\.\.[/\\])+/, '').replace(/^[/\\]+/, '');
  const abs = path.resolve(root, rel);
  if (abs !== root && !abs.startsWith(root + path.sep)) return null;
  return abs;
}

async function handle(req, res) {
  const method = req.method;
  if (method !== 'GET' && method !== 'HEAD') {
    res.writeHead(405, { 'Content-Type': 'text/plain; charset=utf-8', Allow: 'GET, HEAD' });
    res.end('Method Not Allowed');
    return;
  }

  let urlPath = req.url || '/';
  if (urlPath === '/' || urlPath.endsWith('/')) urlPath += 'index.html';

  const root = urlPath === '/images' || urlPath.startsWith('/images/') ? IMAGES : BUILD;
  const abs = safeJoin(root, urlPath);
  if (!abs) {
    res.writeHead(403, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('Forbidden');
    return;
  }

  let stat;
  try {
    stat = await fs.stat(abs);
    if (stat.isDirectory()) stat = await fs.stat(path.join(abs, 'index.html'));
  } catch {
    res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('Not Found');
    return;
  }

  const type = MIME[path.extname(abs).toLowerCase()] || 'application/octet-stream';
  const etag = `W/"${stat.size}-${Math.floor(stat.mtimeMs)}"`;
  const headers = {
    'Content-Type': type,
    'Accept-Ranges': 'bytes',
    'Cache-Control': 'no-cache',
    'Last-Modified': stat.mtime.toUTCString(),
    ETag: etag,
    'Cross-Origin-Opener-Policy': 'same-origin',
    'Cross-Origin-Embedder-Policy': 'require-corp',
    'Cross-Origin-Resource-Policy': 'cross-origin',
  };

  const inm = req.headers['if-none-match'];
  const ims = req.headers['if-modified-since'];
  const etagHit = inm && inm.split(',').some((t) => t.trim() === etag);
  const imsHit = ims && Date.parse(ims) >= Math.floor(stat.mtimeMs / 1000) * 1000;
  if (etagHit || imsHit) {
    const h = { ...headers };
    delete h['Content-Type'];
    res.writeHead(304, h);
    res.end();
    return;
  }

  const range = req.headers.range;
  let start = 0;
  let end = stat.size - 1;
  let partial = false;
  if (range) {
    const m = /^bytes=(\d*)-(\d*)$/.exec(range.trim());
    if (m && (m[1] !== '' || m[2] !== '')) {
      if (m[1] === '') {
        start = Math.max(0, stat.size - Number(m[2]));
      } else {
        start = Number(m[1]);
        end = m[2] === '' ? stat.size - 1 : Math.min(Number(m[2]), stat.size - 1);
      }
      if (start > end || start >= stat.size) {
        res.writeHead(416, { 'Content-Range': `bytes */${stat.size}`, ...headers });
        res.end();
        return;
      }
      partial = true;
      headers['Content-Range'] = `bytes ${start}-${end}/${stat.size}`;
      headers['Content-Length'] = end - start + 1;
    }
  }
  if (!partial) headers['Content-Length'] = stat.size;

  res.writeHead(partial ? 206 : 200, headers);
  if (method === 'HEAD') {
    res.end();
    return;
  }
  createReadStream(abs, { start, end })
    .on('error', () => { if (!res.headersSent) res.writeHead(500); res.end(); })
    .pipe(res);
}

const server = http.createServer((req, res) => {
  handle(req, res).catch(() => {
    if (!res.headersSent) res.writeHead(500, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('Internal error');
  });
});

server.listen(PORT, HOST, () => {
  console.log(`[serve-desktop] listening on http://${HOST}:${PORT}/alpine.html`);
});
