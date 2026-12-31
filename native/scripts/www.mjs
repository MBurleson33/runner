// Copies the web app into www/ for the iPhone build. The app and the website share one index.html.
import { cpSync, mkdirSync, rmSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

const here = dirname(fileURLToPath(import.meta.url));
const native = join(here, '..');
const www = join(native, 'www');
rmSync(www, { recursive: true, force: true });
mkdirSync(www, { recursive: true });
cpSync(join(native, '..', 'index.html'), join(www, 'index.html'));
cpSync(join(native, '..', 'images'), join(www, 'images'), { recursive: true });
cpSync(join(native, 'sounds'), join(www, 'sounds'), { recursive: true });
