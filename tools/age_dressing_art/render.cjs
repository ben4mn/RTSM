'use strict';
/* node render.cjs   writes assets/buildings/age_dressing.png and prints the
   piece table for scripts/buildings/age_dressing.gd. Needs playwright-core (NODE_PATH) and Chrome. */
const fs = require('fs'), path = require('path'), { chromium } = require('playwright-core');
(async () => {
  const browser = await chromium.launch({ headless: true, executablePath: process.env.CHROME || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', args: ['--allow-file-access-from-files'] });
  const page = await browser.newPage(); page.on('console', m => console.log(m.text())); page.on('pageerror', e => { console.error(e); process.exit(1); });
  await page.goto('file://' + path.join(__dirname, 'render.html')); await page.waitForFunction('window.atlas');
  fs.writeFileSync(path.join(__dirname, '../../assets/buildings/age_dressing.png'), Buffer.from((await page.evaluate('window.atlas')).split(',')[1], 'base64'));
  await browser.close();
})();
