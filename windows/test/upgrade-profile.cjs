// Seed the historical profile, then read it through the upgraded application's default paths.
const assert = require('node:assert/strict');
const path = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');
const { _electron } = require('playwright-core');

async function main() {
  const [mode, executablePath, profile, version] = process.argv.slice(2);
  assert.ok(['seed','verify'].includes(mode));
  const app = await _electron.launch({executablePath});
  try {
    const deadline = Date.now()+30000;
    let page;
    while (!page && Date.now() < deadline) {
      page = app.windows().find(candidate => candidate.url() === 'studio://app/index.html');
      if (!page) await delay(100);
    }
    assert.ok(page, 'Preset library did not open');
    const result = await page.evaluate(async ({mode, version}) => {
      const {createLibrary} = await import('studio://app/library.mjs');
      const library = await createLibrary();
      const source = library.presets(6).find(item => item.settings);
      const title = 'Upgrade fixture '+version;
      if (mode === 'seed') {
        library.saveDraft({productID:6,title,settings:source.settings});
        if (!library.isFavorite(source)) library.toggleFavorite(source);
        localStorage.setItem('feaulle.ui.theme','light');
      }
      return {
        draft:library.drafts(6).some(draft => draft.title === title &&
          JSON.stringify(draft.settings) === JSON.stringify(source.settings)),
        favorite:library.isFavorite(source),
        theme:localStorage.getItem('feaulle.ui.theme')
      };
    }, {mode, version});
    assert.deepEqual(result,{draft:true,favorite:true,theme:'light'});
    const status = await app.evaluate(async ({app, session}, {mode, version}) => {
      const {cookies} = session.fromPartition('persist:feaulle-account');
      const filter = {url:'https://migration.invalid/',name:'profile-test'};
      if (mode === 'seed') {
        app.setLoginItemSettings({openAtLogin:true,path:process.execPath});
        await cookies.set({...filter,value:version,expirationDate:Math.floor(Date.now()/1000)+86400});
      }
      await cookies.flushStore();
      session.defaultSession.flushStorageData();
      return {version:app.getVersion(),cookie:(await cookies.get(filter))[0]?.value,
        userData:app.getPath('userData'),sessionData:app.getPath('sessionData')};
    }, {mode, version});
    assert.equal(status.version,mode === 'seed' ? version : require('../package.json').version);
    assert.equal(status.cookie,version);
    for (const dir of [status.userData, status.sessionData]) {
      assert.equal(path.resolve(dir).toLowerCase(),path.resolve(profile).toLowerCase());
    }
  } finally { await app.close(); }
}
main().catch(error => {console.error(error);process.exitCode=1});
