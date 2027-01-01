// Stands in for the Rust side of Media Viewer, so that its own screen code can be measured unchanged.
// Reads the media folder and the data of Media Dev. Writes only converted HEIC files, into CONVERTED.
const http = require('http'), fs = require('fs'), path = require('path'), crypto = require('crypto');
const { execFile } = require('child_process');
const { PUBLIC, DATA, CONVERTED } = process.env;
const types = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.png': 'image/png' };
const read = (name) => JSON.parse(fs.readFileSync(path.join(DATA, name)));
const base = read('settings.json').mediaBasePath;
const library = 'libraries/' + crypto.createHash('md5').update(base).digest('hex') + '/';

const server = http.createServer((req, res) => {
  const url = decodeURIComponent(req.url.split('?')[0]);
  const send = (body, type) => { res.writeHead(200, { 'Content-Type': type, 'Access-Control-Allow-Origin': '*' }); res.end(body); };
  const sendFile = (file, type) => fs.readFile(file, (err, body) => (err ? res.writeHead(404).end() : send(body, type)));
  if (url.startsWith('/invoke/')) {
    const answers = {
      get_stored_path: () => base,
      get_thumbnail_cache_dir: () => path.join(DATA, library, 'thumbnails'),
      get_video_server_port: () => server.address().port,
      get_covers: () => read('covers.json')[base] || {},
      scan_media: () => read(library + 'index.json').items,
      get_tags: () => read(library + 'tags.json').tags,
    };
    const answer = answers[url.slice(8)];
    return answer ? send(JSON.stringify(answer()), 'application/json') : res.writeHead(501).end();
  }
  if (url === '/') {
    const page = fs.readFileSync(path.join(PUBLIC, 'index.html'), 'utf8');
    const bridge = `<script>window.__TAURI__ = { core: { invoke: (name) => fetch('/invoke/' + name).then((r) => r.json()) }, event: { listen() {} } };</script>`;
    return send(page.replace('<script src="/js/tauri-app.js">', bridge + '$&')
      .replace('<script src="/js/lightbox.js"></script>', '$&<script>' + fs.readFileSync(path.join(__dirname, 'measure.js'), 'utf8') + '</script>'), 'text/html');
  }
  if (url.startsWith('/js/') || url.startsWith('/css/')) return sendFile(path.join(PUBLIC, url), types[path.extname(url)]);
  if (!url.startsWith(base + '/') && !url.startsWith(DATA + '/')) return res.writeHead(404).end();
  if (!/\.hei[cf]$/i.test(url)) return sendFile(url, 'image/jpeg');
  const converted = path.join(CONVERTED, crypto.createHash('md5').update(url).digest('hex') + '.jpg');
  if (fs.existsSync(converted)) return sendFile(converted, 'image/jpeg');
  execFile('sips', ['-s', 'format', 'jpeg', url, '--out', converted], () => sendFile(converted, 'image/jpeg'));
});
server.listen(0, '127.0.0.1', () => console.log(server.address().port));
