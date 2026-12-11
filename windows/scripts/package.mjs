import { createHash } from 'node:crypto';
import { createReadStream } from 'node:fs';
import { access, copyFile, mkdir, mkdtemp, open, readFile, readdir, rename, rm, writeFile } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { packager } from '@electron/packager';

const windowsDir = fileURLToPath(new URL('../', import.meta.url));
const project = path.resolve(windowsDir, '..');
const dist = path.join(project, 'dist');
const pkg = JSON.parse(await readFile(path.join(windowsDir, 'package.json'), 'utf8'));
const version = pkg.devDependencies.electron;
const runtimeName = 'electron-v' + version + '-win32-x64.zip';
const checksums = JSON.parse(await readFile(path.join(windowsDir, 'node_modules/electron/checksums.json'), 'utf8'));
const product = pkg.productName;
const archiveName = pkg.releaseName + '-' + pkg.version + '-windows-x64.zip';

async function checksum(filename) {
    const digest = createHash('sha256');
    for await (const bytes of createReadStream(filename)) digest.update(bytes);
    return digest.digest('hex');
}

// Fail before distribution if the binary has the wrong architecture or isn't a Windows executable.
async function verifyExecutable(filename) {
    const executable = await open(filename);
    try {
        const dos = Buffer.alloc(64);
        await executable.read(dos, 0, dos.length, 0);
        const pe = Buffer.alloc(6);
        await executable.read(pe, 0, pe.length, dos.readUInt32LE(0x3c));
        if (dos.toString('ascii', 0, 2) !== 'MZ' || pe.readUInt32LE(0) !== 0x4550 || pe.readUInt16LE(4) !== 0x8664) {
            throw new Error('打包生成的文件不是 Windows x64 可执行程序。');
        }
    } finally { await executable.close(); }
}

await mkdir(dist, {recursive: true});
const work = await mkdtemp(path.join(os.tmpdir(), 'feaulle-windows-'));
const pending = await mkdtemp(path.join(dist, '.windows-release-'));
try {
    const input = path.join(work, 'input');
    const output = path.join(work, 'packaged');
    await mkdir(input);
    for (const name of ['main.cjs', 'preload.cjs', 'service.cjs', 'usb-identity.cjs', 'app.ico']) {
        await copyFile(path.join(windowsDir, name), path.join(input, name));
    }
    for (const name of ['LICENSE', 'THIRD_PARTY_NOTICES.md']) {
        await copyFile(path.join(project, name), path.join(input, name));
    }
    const rendererFiles = ['index.html', 'app.mjs', 'style.css', 'library.mjs', 'device.mjs', 'offline.mjs', 'eq-settings.mjs', 'editor.mjs', 'editor.css'];
    await mkdir(path.join(input, 'renderer'));
    for (const name of rendererFiles) {
        await copyFile(path.join(windowsDir, 'renderer', name), path.join(input, 'renderer', name));
    }
    const resourceDir = path.join(project, 'Sources/PhantomStudio/Resources');
    const assets = (await readdir(resourceDir, {withFileTypes: true}))
        .filter(file => file.isFile() && !file.name.startsWith('.')).map(file => file.name);
    await mkdir(path.join(input, 'assets'));
    for (const name of assets) {
        await copyFile(path.join(resourceDir, name), path.join(input, 'assets', name));
    }
    await writeFile(path.join(input, 'package.json'), JSON.stringify({
        name:pkg.name, productName:product, version:pkg.version, description:pkg.description, main:pkg.main, private:true
    }, null, 2));
    const electronZipDir = process.env.FEAULLE_ELECTRON_ZIP_DIR;
    if (electronZipDir && await checksum(path.join(electronZipDir, runtimeName)) !== checksums[runtimeName]) {
        throw new Error('Windows 运行时 SHA-256 与锁定的 Electron 版本不一致。');
    }
    const [bundle] = await packager({
        dir:input, out:output, name:product, executableName:product, electronVersion:version,
        electronZipDir, download:{checksums}, icon:path.join(input,'app.ico'), appVersion:pkg.version,
        platform:'win32', arch:'x64', asar:false, prune:false, tmpdir:path.join(work, 'staging'),
        win32metadata:{CompanyName:'Independent project', ProductName:product, FileDescription:pkg.description}
    });
    await verifyExecutable(path.join(bundle, product + '.exe'));
    const app = path.join(bundle,'resources','app');
    await Promise.all([
        access(path.join(app,pkg.main)), access(path.join(app,'preload.cjs')), access(path.join(app,'service.cjs')), access(path.join(app,'usb-identity.cjs')),
        ...rendererFiles.map(name=>access(path.join(app,'renderer',name))),
        ...assets.map(name=>access(path.join(app,'assets',name)))
    ]);

    const appFolder = path.join(output, product);
    await rename(bundle, appFolder);
    const archive = path.join(pending, archiveName);
    if (process.platform === 'win32') {
        execFileSync('tar.exe', ['-a', '-cf', archive, '-C', output, product], {stdio:'inherit'});
        execFileSync('tar.exe', ['-tf', archive], {stdio:'ignore'});
    } else {
        execFileSync('zip', ['-q', '-r', '-X', archive, product], {cwd:output, stdio:'inherit'});
        execFileSync('unzip', ['-tq', archive], {stdio:'inherit'});
    }
    await rename(archive, path.join(dist, archiveName));
    console.log(path.join(dist, archiveName));
} finally {
    await Promise.all([rm(work,{recursive:true,force:true}), rm(pending,{recursive:true,force:true})]);
}
