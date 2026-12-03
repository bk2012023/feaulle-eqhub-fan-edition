// Exercise the installed Electron app with a fresh, isolated user profile.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');
const { _electron } = require('playwright-core');

async function checkAppearance() {
  const [executablePath, ...appArgs] = process.argv.slice(2);
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'feaulle-theme-'));
  const app = await _electron.launch({ executablePath, args: [`--user-data-dir=${profile}`, ...appArgs] });
  try {
    const deadline = Date.now() + 30000;
    let page;
    while (!page && Date.now() < deadline) {
      page = app.windows().find(window => window.url() === 'studio://app/index.html');
      if (!page) await delay(100);
    }
    assert.ok(page, 'The preset library window did not open');
    const setSystem = colorScheme => page.emulateMedia({ colorScheme });
    async function expectTheme(choice, tone) {
      await page.waitForFunction(([choice, tone]) =>
        document.querySelector('#theme')?.value === choice &&
        document.documentElement.dataset.tone === tone &&
        getComputedStyle(document.body).backgroundColor ===
          (tone === 'dark' ? 'rgb(14, 14, 15)' : 'rgb(247, 246, 243)'), [choice, tone]);
      const background = await app.evaluate(({ BrowserWindow }) =>
        BrowserWindow.getAllWindows().find(w => w.webContents.getURL() === 'studio://app/index.html').getBackgroundColor());
      assert.equal(background.slice(0, 7).toLowerCase(), tone === 'dark' ? '#0e0e0f' : '#f7f6f3');
    }
    async function choose(theme) {
      await page.locator('#settings').click();
      await page.locator('#theme').selectOption(theme);
      await page.keyboard.press('Escape');
    }
    await setSystem('light');
    await page.reload();
    await expectTheme('dark', 'dark');
    await choose('light');
    await setSystem('dark');
    await page.reload();
    await expectTheme('light', 'light');
    await choose('system');
    await page.reload();
    await expectTheme('system', 'dark');
    await setSystem('light');
    await expectTheme('system', 'light');
    console.log('Dark default, saved light and live system appearance passed.');
  } finally {
    await app.close();
    fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
  }
}

checkAppearance().catch(error => { console.error(error); process.exitCode = 1; });
