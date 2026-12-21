// Lists every file the app needs offline and stamps the service worker, so phones pick up each new version.
import fs from 'node:fs'; import path from 'node:path'; import { createHash } from 'node:crypto';
const files = ['index.html', 'styles.css', 'manifest.json', ...['js', 'fonts', 'icons'].flatMap(d => fs.readdirSync(d).map(f => path.posix.join(d, f)))].filter(f => !f.endsWith('.txt')), hash = createHash('sha256'), tpl = fs.readFileSync('tools/sw.template.js', 'utf8');
hash.update(tpl); for (const f of files) hash.update(f).update(fs.readFileSync(f)); const v = hash.digest('hex').slice(0, 10);
fs.writeFileSync('sw.js', tpl.replace('__VERSION__', v).replace('__FILES__', JSON.stringify(['./', ...files.filter(f => f !== 'index.html')]))); console.log(`Cadence ${v}: ${files.length} files`);
