import { execFileSync } from 'node:child_process';
import { copyFileSync, existsSync, mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const siteRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const repoRoot = resolve(siteRoot, '..');
const publicRoot = join(siteRoot, 'public');
mkdirSync(publicRoot, { recursive: true });
const venvPython = join(repoRoot, '.venv', 'bin', 'python');
const python = existsSync(venvPython) ? venvPython : 'python3';

function copyAsset(source, target) {
  mkdirSync(dirname(target), { recursive: true });
  copyFileSync(source, target);
}

execFileSync(python, ['bundle.py'], { cwd: repoRoot, stdio: 'inherit' });
const minified = execFileSync(process.execPath, ['tools/minify.js', 'build/index.lua'], {
  cwd: repoRoot,
  maxBuffer: 8 << 20,
});
writeFileSync(join(publicRoot, 'opdsbrowser.lua'), minified);

copyAsset(join(repoRoot, 'icon.png'), join(publicRoot, 'icon.png'));
copyAsset(join(siteRoot, 'og-banner.png'), join(publicRoot, 'og-banner.png'));

const shots = join(publicRoot, 'screenshots');
rmSync(shots, { recursive: true, force: true });
mkdirSync(shots, { recursive: true });
for (const name of [
  '01-home.png',
  '03-shelf.png',
  '05-book-detail.png',
  '10-list-covers.png',
  '11-dark-mode.png',
  '12-turkish.png',
  '15-arabic.png',
]) {
  copyAsset(join(repoRoot, 'screenshots', name), join(shots, name));
}
copyAsset(join(repoRoot, 'screenshots', 'flows', '00-demo.gif'), join(shots, 'demo.gif'));

console.log('prepared site assets (opdsbrowser.lua, screenshots, og-banner)');
