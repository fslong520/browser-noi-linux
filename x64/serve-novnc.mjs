// Zero-dependency static server for the local NOI x64 noVNC page.
// Serves noVNC from novnc/noVNC-1.7.0/ on 127.0.0.1:6080.
import http from 'node:http';
import { createReadStream, promises as fs } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const NOVNC = path.join(HERE, 'novnc', 'noVNC-1.7.0');
const PORT = 6080;
const HOST = '127.0.0.1';

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.htm': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.mjs': 'application/javascript; charset=utf-8',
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
  '.json': 'application/json; charset=utf-8',
  '.map': 'application/json; charset=utf-8',
  '.txt': 'text/plain; charset=utf-8',
};

const server = http.createServer(async (req, res) => {
  try {
    let urlPath = decodeURIComponent(new URL(req.url, 'http://x').pathname);
    if (urlPath === '/') {
      // One-shot redirect to the noVNC entry with connection params.
      res.writeHead(302, { Location: '/vnc.html?host=127.0.0.1&port=6081&path=websockify&autoconnect=1&resize=scale' });
      res.end();
      return;
    }
    // Serve vnc.html directly (no redirect — a redirect to the same path loops).
    // The noVNC page reads its connection params from the query string, which
    // the browser already has from the user's URL.
    const safe = path.normalize(urlPath).replace(/^(\.\.[\/\\])+/, '');
    const filePath = path.join(NOVNC, safe);
    if (!filePath.startsWith(NOVNC)) { res.writeHead(403); res.end('Forbidden'); return; }
    const stat = await fs.stat(filePath);
    if (stat.isDirectory()) { res.writeHead(404); res.end('Not found'); return; }
    const ext = path.extname(filePath).toLowerCase();
    res.writeHead(200, {
      'Content-Type': MIME[ext] || 'application/octet-stream',
      'Content-Length': stat.size,
      'Cache-Control': 'no-cache',
    });
    createReadStream(filePath).pipe(res);
  } catch (e) {
    if (e.code === 'ENOENT') { res.writeHead(404); res.end('Not found'); }
    else { res.writeHead(500); res.end('Internal error'); }
  }
});

server.listen(PORT, HOST, () => {
  console.log(`[serve-x64] listening on http://${HOST}:${PORT}/`);
});
