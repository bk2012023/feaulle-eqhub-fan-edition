const { app, BrowserWindow, ipcMain, Menu, Tray, nativeImage, protocol, screen, session, shell } = require('electron');
const path = require('node:path');
const { createIdentityReader } = require('./usb-identity.cjs');
const { readFile, readdir } = require('node:fs/promises');
const { api, site, validatePath, readAccount, authenticatedFetch } = require('./service.cjs');

const appName = require('./package.json').productName;
const profileName = 'Feaulle EQ Inform';
const previousProductNames = [profileName, 'Feaulle EQhub inform'];
// Keep existing Windows drafts, favourites, settings and website sessions after the rename.
if (process.platform === 'win32' && !app.commandLine.hasSwitch('user-data-dir')) {
  const profilePath = path.join(app.getPath('appData'), profileName);
  require('node:fs').mkdirSync(profilePath, {recursive:true});
  app.setPath('userData', profilePath);
  app.setPath('sessionData', profilePath);
}
app.setName(appName);
const appId = 'Feaulle.EQInform';
app.setAppUserModelId(appId);
protocol.registerSchemesAsPrivileged([{ scheme: 'studio', privileges: {
  standard: true, secure: true, supportFetchAPI: true, corsEnabled: false
} }]);

const uiURL = 'studio://app/index.html';
const uiRoot = path.join(__dirname, 'renderer');
const assetRoot = app.isPackaged ? path.join(__dirname, 'assets') : path.resolve(__dirname, '../Sources/PhantomStudio/Resources');
const types = { '.html':'text/html; charset=utf-8', '.css':'text/css', '.mjs':'text/javascript', '.jpg':'image/jpeg', '.png':'image/png', '.svg':'image/svg+xml', '.json':'application/json' };
let main, vendor, tray, loginResolve, interval, accountId = null;
let quitting = false, closingLogin = false, polling = false;
const uiFiles = new Set();
const assets = new Set();

function titleBarColors(dark) {
  return dark ? {color:'#0e0e0f', symbolColor:'#eeeef0'} : {color:'#f7f6f3', symbolColor:'#201f1d'};
}

function showMain() {
  if (!main || main.isDestroyed()) return;
  if (main.isMinimized()) main.restore();
  main.show();
  main.focus();
}
let accountResolved = false;
function publishAccount(id) {
  const first = !accountResolved;
  accountResolved = true;
  if (!first && accountId === id) return;
  accountId = id;
  if (main && !main.isDestroyed()) main.webContents.send('studio:accountChanged', id);
}
async function account() {
  const web = vendor?.webContents;
  if (!web || web.isDestroyed() || new URL(web.getURL() || 'about:blank').origin !== site) return accountId;
  const id = await web.executeJavaScript('location.origin === '+JSON.stringify(site)+' ? (' + readAccount.toString() + ')() : undefined').catch(() => undefined);
  if (id === undefined) return accountId;
  publishAccount(typeof id === 'string' ? id : null);
  return accountId;
}
function endLogin() {
  closingLogin = true;
  clearInterval(interval);
  vendor?.hide();
  if (loginResolve) { loginResolve(accountId); loginResolve = null; showMain(); }
  closingLogin = false;
}
async function checkLogin() {
  if (polling) return;
  polling = true;
  try { if (await account() && loginResolve) endLogin(); }
  finally { polling = false; }
}
function createVendor() {
  vendor = new BrowserWindow({ width: 920, height: 720, show: false, title: '绯乐账号',
    webPreferences: { partition: 'persist:feaulle-account', sandbox: true, nodeIntegration: false, contextIsolation: true }
  });
  vendor.setMenu(null);
  const web = vendor.webContents;
  web.session.setPermissionRequestHandler((_wc,_perm,reply) => reply(false));
  web.session.setPermissionCheckHandler(() => false);
  web.session.setDevicePermissionHandler(() => false);
  const allowSite = (event, url) => { if (new URL(url).origin !== site) event.preventDefault(); };
  web.on('will-navigate', allowSite);
  web.on('will-redirect', allowSite);
  web.setWindowOpenHandler(() => ({ action: 'deny' }));
  web.on('did-finish-load', () => { void checkLogin(); });
  web.on('render-process-gone', () => { publishAccount(null); endLogin(); });
  vendor.on('close', event => { if (!quitting) { event.preventDefault(); if (!closingLogin) endLogin(); } });
  vendor.loadURL(site).catch(() => {});
}
async function login() {
  if (loginResolve) {vendor.show();vendor.focus(); throw new Error('请在已打开的绯乐窗口完成登录。');}
  vendor.show(); vendor.focus();
  if (await account()) {
    clearInterval(interval);
    interval = setInterval(checkLogin, 1000);
    return accountId;
  }
  if (!vendor.webContents.getURL()?.startsWith(site + '/')) vendor.loadURL(site).catch(() => {});
  const prompt = () => vendor.webContents.executeJavaScript(
    "location.origin === 'https://eqhub.feaulle.com' && !document.querySelector('[role=dialog]') && [...document.querySelectorAll('button')].find(b=>b.textContent.trim()==='登录')?.click()"
  ).catch(() => {});
  if (vendor.webContents.isLoading()) vendor.webContents.once('did-finish-load', prompt); else void prompt();
  return new Promise(resolve => { loginResolve = resolve; interval = setInterval(checkLogin, 750); });
}
async function fetchPrivate(input) {
  if (!input || typeof input.account !== 'string' || !input.account || input.account !== await account()) throw new Error('请先登录绯乐账号。');
  const method = input.method ?? 'GET';
  if (!['GET','POST','DELETE'].includes(method)) throw new Error('未知的官网请求。');
  const request = { account:input.account, path:validatePath(input.path,method), method,
    body:method === 'POST' ? input.body ?? {} : null, context:input.context || '' };
  if (typeof request.context !== 'string' || request.context.length > 8192 || JSON.stringify(request.body).length > 65536) throw new Error('请求参数无效。');
  const web = vendor.webContents;
  if (new URL(web.getURL()).origin !== site) throw new Error('请重新打开绯乐账号窗口。');
  try {
    return await web.executeJavaScript('(' + authenticatedFetch.toString() + ')(' + JSON.stringify(request) + ',' + readAccount.toString() + ')');
  } catch (error) {
    void account();
    if (method === 'DELETE') throw new Error('删除未获官网确认，请先同步后核对。');
    throw error;
  }
}
function ownsUI(event) {
  return event.sender === main?.webContents && event.senderFrame === main.webContents.mainFrame && event.senderFrame.url === uiURL;
}
function handle(name, callback) {
  ipcMain.handle('studio:' + name, (event, ...args) => {
    if (!ownsUI(event)) throw new Error('请求来源无效。');
    return callback(...args);
  });
}
function isStudioOrigin(origin) { return origin === 'studio://app' || origin === 'studio://app/'; }
function configureDevices(ses, products) {
  const pairs = new Set(products.filter(p => p.product_type === 'headphone').map(p => Number(p.vendor_id) + '/' + Number(p.device_product_id)));
  const supportsEQ = d => {
    if (!pairs.has(d.vendorId + '/' + d.productId)) return false;
    const collections = (d.collections ?? []).flatMap(function flatten(c) { return [c,...(c.children ?? []).flatMap(flatten)]; });
    return collections.some(c => c.outputReports?.some(r => r.reportId === 0x54)) && collections.some(c => c.inputReports?.length);
  };
  ses.setPermissionCheckHandler((wc, type, origin) => wc === main?.webContents && type === 'hid' && isStudioOrigin(origin));
  ses.setPermissionRequestHandler((wc,type,reply) => reply(wc === main?.webContents && type === 'hid' && wc.getURL() === uiURL));
  ses.setDevicePermissionHandler(({ deviceType,origin,device }) => deviceType === 'hid' && isStudioOrigin(origin) && supportsEQ(device));
  ses.on('select-hid-device', (event, details, reply) => {
    event.preventDefault();
    if (details.frame !== main?.webContents.mainFrame || details.frame?.url !== uiURL) return reply('');
    const matches = details.deviceList.filter(supportsEQ);
    reply(matches.length === 1 ? matches[0].deviceId : '');
  });
}
function updatePortableStartupPath() {
  // An old portable copy may have been replaced in place or extracted beside the new one.
  const directory = path.dirname(process.execPath);
  const previousDirectories = [directory];
  if (path.basename(directory).toLowerCase() === appName.toLowerCase()) {
    previousDirectories.push(...previousProductNames.map(name => path.join(path.dirname(directory), name)));
  }
  for (const oldPath of previousDirectories.flatMap(folder =>
    previousProductNames.map(name => path.join(folder, name + '.exe')))) {
    const {launchItems} = app.getLoginItemSettings({path:oldPath});
    const item = launchItems.find(entry => entry.scope === 'user' && entry.name === appId && entry.args.length === 0);
    if (item) {
      app.setLoginItemSettings({openAtLogin:true, path:process.execPath, enabled:item.enabled});
      break;
    }
  }
}

async function launch() {
  if (app.isPackaged && process.platform === 'win32' && !app.commandLine.hasSwitch('user-data-dir')) {
    updatePortableStartupPath();
  }
  for (const name of await readdir(uiRoot)) uiFiles.add(name);
  for (const name of await readdir(assetRoot)) assets.add(name);
  protocol.handle('studio', async request => {
    const url = new URL(request.url);
    if (request.method !== 'GET' || url.host !== 'app' || url.search) return new Response(null,{status:404});
    const isAsset = url.pathname.startsWith('/assets/');
    const name = url.pathname.slice(isAsset ? 8 : 1);
    if (!(isAsset ? assets : uiFiles).has(name)) return new Response(null,{status:404});
    const data = await readFile(path.join(isAsset ? assetRoot : uiRoot,name));
    return new Response(data,{ headers:{ 'Content-Type':types[path.extname(name)] ?? 'application/octet-stream','X-Content-Type-Options':'nosniff' } });
  });
  const products = JSON.parse(await readFile(path.join(assetRoot,'feaulle-products.json'),'utf8'));
  configureDevices(session.defaultSession, products);
  handle('accountKnown', () => accountResolved);
  handle('getVersion', () => app.getVersion());
  handle('deviceIdentity', createIdentityReader(products));
  handle('resources', async name => {
    if (typeof name !== 'string' || !name.endsWith('.json') || !assets.has(name)) throw new Error('无此内置资料。');
    return JSON.parse(await readFile(path.join(assetRoot,name),'utf8'));
  });
  handle('publicRequest', async raw => {
    const response = await session.defaultSession.fetch(api + validatePath(raw,'public'), {
      headers:{'X-User-Type':'frontend'}, credentials:'omit', redirect:'error', signal:AbortSignal.timeout(15000)
    });
    if (!response.ok) throw new Error('官网暂未响应。');
    const reply = await response.json();
    if (reply.code !== 200) throw new Error(reply.error || reply.msg || '官网暂未返回资料。');
    return reply.data;
  });
  handle('account', account); handle('login',login); handle('accountRequest',fetchPrivate);
  handle('openExternal', async raw => {
    const url = new URL(raw);
    if (![site,'https://www.feaulle.com'].includes(url.origin) || url.username || url.password) throw new Error('网址无效。');
    await shell.openExternal(url.href);
  });
  handle('getLaunchAtLogin', () => app.getLoginItemSettings().openAtLogin);
  handle('setLaunchAtLogin', on => {
    if (typeof on !== 'boolean') throw new Error('启动设置无效。');
    if (!app.isPackaged) throw new Error('请在打包版中设置登录启动。');
    app.setLoginItemSettings({openAtLogin:on,path:process.execPath});
    return app.getLoginItemSettings().openAtLogin;
  });
  Menu.setApplicationMenu(null);
  const colors = titleBarColors(true);
  const windowOverlay = process.platform === 'win32';
  const { workArea } = screen.getDisplayNearestPoint(screen.getCursorScreenPoint());
  const width = Math.min(1140, workArea.width), height = Math.min(730, workArea.height);
  main = new BrowserWindow({title:appName, width, height,
    x: workArea.x + Math.floor((workArea.width - width) / 2),
    y: workArea.y + Math.floor((workArea.height - height) / 2),
    minWidth:Math.min(720, width), minHeight:Math.min(480, height),
    backgroundColor:colors.color, show:false, icon:path.join(__dirname,'app.ico'),
    ...(windowOverlay ? {titleBarStyle:'hidden', roundedCorners:false, accentColor:colors.color, titleBarOverlay:{...colors,height:54}} : {}),
    webPreferences:{preload:path.join(__dirname,'preload.cjs'), sandbox:true, contextIsolation:true, nodeIntegration:false}
  });
  handle('setWindowTone', tone => {
    if (tone !== 'dark' && tone !== 'light') throw new Error('无效的窗口外观。');
    const next = titleBarColors(tone === 'dark');
    main.setBackgroundColor(next.color);
    if (windowOverlay) {
      main.setAccentColor(next.color);
      main.setTitleBarOverlay(next);
    }
  });
  main.webContents.on('will-navigate', (event,url) => { if (url !== uiURL) event.preventDefault(); });
  main.webContents.setWindowOpenHandler(()=>({action:'deny'}));
  main.once('ready-to-show', showMain);
  main.on('close', event => { if (!quitting && tray) { event.preventDefault();main.hide(); } });
  if (process.platform === 'win32') {
    const updateFullscreen = () => main.webContents.send('studio:fullscreen', main.isFullScreen());
    main.on('enter-full-screen', updateFullscreen);
    main.on('leave-full-screen', updateFullscreen);
    main.webContents.on('dom-ready', updateFullscreen);
    main.webContents.on('before-input-event', (event, key) => {
      if (key.type === 'keyDown' && key.key === 'F11' && !key.control && !key.alt && !key.shift && !key.meta) {
        event.preventDefault();
        if (!key.isAutoRepeat) main.setFullScreen(!main.isFullScreen());
      }
    });
    tray = new Tray(nativeImage.createFromPath(path.join(__dirname,'app.ico')));
    tray.setToolTip(appName);
    tray.setContextMenu(Menu.buildFromTemplate([{label:'打开 '+appName,click:showMain},{type:'separator'},{label:'退出',click:()=>app.quit()}]));
    tray.on('click',showMain);
  }
  createVendor();
  await main.loadURL(uiURL);
}
app.on('before-quit', () => { quitting = true; clearInterval(interval); });
app.on('second-instance', showMain);
app.on('activate', showMain);
if (!app.requestSingleInstanceLock()) app.quit();
else app.whenReady().then(launch).catch(error => { console.error(error.message); app.exit(1); });
