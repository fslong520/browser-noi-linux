// Zero-dependency static server for the local WebVM page.
// Runs from the repo root (the directory that contains webvm/ and images/):
//   /                     -> webvm/build/   (vite output)
//   /images/*             -> images/        (noi-linux.ext2 built by build-ext2.sh)
//   /custom-disk-images/* -> webvm/custom-disk-images
// Always sends the three cross-origin isolation headers required by CheerpX.
import http from 'node:http';
import { createReadStream, promises as fs } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url)); // <repo>/webvm
const REPO = path.resolve(HERE, '..');                     // <repo>
const WEBVM = HERE;
const BUILD = path.join(WEBVM, 'build');
const IMAGES = path.join(REPO, 'images');
const CUSTOM_IMAGES = path.join(WEBVM, 'custom-disk-images');
const PORT = Number(process.env.NOI_WEBVM_PORT || 8081);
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
    // malformed percent-encoding (GET /%zz, /%E0%A4): never let it throw,
    // an exception in an async handler becomes an unhandled rejection and
    // Node 24 exits the whole process.
    return null;
  }
  // strip the mount prefix so "/images/x.ext2" -> root/x.ext2 (never doubled)
  let rel = decoded;
  if (root === IMAGES) rel = rel.replace(/^\/images(?=\/|$)/, '');
  else if (root === CUSTOM_IMAGES) rel = rel.replace(/^\/custom-disk-images(?=\/|$)/, '');
  // path.normalize keeps a leading "/", which would make path.resolve absolute
  rel = path.normalize(rel).replace(/^(\.\.[/\\])+/, '').replace(/^[/\\]+/, '');
  const abs = path.resolve(root, rel);
  if (abs !== root && !abs.startsWith(root + path.sep)) return null;
  return abs;
}

function pickRoot(urlPath) {
  if (urlPath === '/images' || urlPath.startsWith('/images/')) return IMAGES;
  if (urlPath === '/custom-disk-images' || urlPath.startsWith('/custom-disk-images/')) return CUSTOM_IMAGES;
  return BUILD;
}

const server = http.createServer((req, res) => {
  handle(req, res).catch((err) => {
    console.error('request handler error:', err);
    try {
      if (!res.headersSent) {
        res.writeHead(500, { 'Content-Type': 'text/plain; charset=utf-8' });
      }
      res.end('Internal Server Error');
    } catch {
      /* headers already sent / socket gone: nothing left to do */
    }
  });
});

async function handle(req, res) {
  const method = req.method;
  if (method !== 'GET' && method !== 'HEAD') {
    res.writeHead(405, { 'Content-Type': 'text/plain; charset=utf-8', Allow: 'GET, HEAD' });
    res.end('Method Not Allowed');
    return;
  }

  let urlPath = req.url || '/';
  if (urlPath === '/' || urlPath.endsWith('/')) urlPath += 'index.html';

  const abs = safeJoin(pickRoot(urlPath), urlPath);
  if (!abs) {
    res.writeHead(403, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('Forbidden');
    return;
  }

  let stat;
  try {
    stat = await fs.stat(abs);
    if (stat.isDirectory()) {
      stat = await fs.stat(path.join(abs, 'index.html'));
    }
  } catch {
    res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('Not Found');
    return;
  }

  const type = MIME[path.extname(abs).toLowerCase()] || 'application/octet-stream';
  // CheerpX HttpBytesDevice refuses to init without Last-Modified / ETag
  const etag = `W/"${stat.size}-${Math.floor(stat.mtimeMs)}"`;
  const lastMod = stat.mtime.toUTCString();
  const headers = {
    'Content-Type': type,
    'Accept-Ranges': 'bytes',
    'Cache-Control': 'no-cache',
    'Last-Modified': lastMod,
    ETag: etag,
    'Cross-Origin-Opener-Policy': 'same-origin',
    'Cross-Origin-Embedder-Policy': 'require-corp',
    'Cross-Origin-Resource-Policy': 'cross-origin',
  };

  // Conditional requests -> 304 (validator must not be sent with a body)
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

  // Single-range support (bytes=START-END / bytes=START- / bytes=-SUFFIX)
  // If-Range: a validator that no longer matches means the client's copy is
  // stale -> ignore Range and send the whole current representation (200),
  // otherwise a resumed download could splice old and new bytes together.
  const range = req.headers.range;
  let start = 0;
  let end = stat.size - 1;
  let partial = false;
  if (range) {
    const ifRange = req.headers['if-range'];
    if (ifRange) {
      const v = ifRange.trim();
      // entity-tag form: "..." or W/"..."  (weak ETags start with W/, not ")
      const isEntityTag = v.startsWith('"') || v.startsWith('W/"');
      const stillValid = isEntityTag
        ? v === etag
        // HTTP-date form: valid only if the client's copy is NOT older
        // than the current representation (If-Range date >= Last-Modified)
        : Date.parse(v) >= Math.floor(stat.mtimeMs / 1000) * 1000;
      if (!stillValid) {
        headers['Content-Length'] = stat.size;
        res.writeHead(200, headers);
        if (method === 'HEAD') { res.end(); return; }
        createReadStream(abs).on('error', () => res.end()).pipe(res);
        return;
      }
    }
    const m = /^bytes=(\d*)-(\d*)$/.exec(range.trim());
    if (m && (m[1] !== '' || m[2] !== '')) {
      if (m[1] === '') {
        const suffix = Number(m[2]);
        start = Math.max(0, stat.size - suffix);
        end = stat.size - 1;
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

server.listen(PORT, HOST, () => {
  console.log(`webvm serve listening on http://${HOST}:${PORT}`);
});
