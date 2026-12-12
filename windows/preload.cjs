const { contextBridge, ipcRenderer } = require('electron');

ipcRenderer.on('studio:fullscreen', (_, active) => {
  document.documentElement?.toggleAttribute('data-fullscreen', active === true);
});

function invoke(name) {
  return (...args) => ipcRenderer.invoke('studio:' + name, ...args);
}

contextBridge.exposeInMainWorld('studio', {
  windowOverlay: process.platform === 'win32',
  setWindowTone: invoke('setWindowTone'),
  getVersion: invoke('getVersion'),
  resources: invoke('resources'),
  deviceIdentity: invoke('deviceIdentity'),
  publicRequest: invoke('publicRequest'),
  accountRequest: invoke('accountRequest'),
  account: invoke('account'),
  accountKnown: invoke('accountKnown'),
  login: invoke('login'),
  openExternal: invoke('openExternal'),
  getLaunchAtLogin: invoke('getLaunchAtLogin'),
  setLaunchAtLogin: invoke('setLaunchAtLogin'),
  onAccountChanged(callback) {
    const notify = (_, account) => callback(account);
    ipcRenderer.on('studio:accountChanged', notify);
    return () => ipcRenderer.removeListener('studio:accountChanged', notify);
  }
});
