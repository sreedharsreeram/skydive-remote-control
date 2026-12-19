// Run after swift build --package-path Mac. Requires Playwright and Chromium or WebKit.
const { spawn } = require('node:child_process');
const { once } = require('node:events');
const { strict: assert } = require('node:assert');
const { createInterface } = require('node:readline');
const { chromium, webkit } = require('playwright');

async function main() {
  const server = spawn(process.env.REMOTE_BIN || 'Mac/.build/debug/Remote', ['--demo']);
  let browser;
  try {
    const line = await Promise.race([
      once(createInterface({input: server.stdout}), 'line'),
      once(server, 'exit').then(() => { throw Error('Server exited'); })
    ]);
    const [port, token] = line[0].split(' ');
    const engine = process.env.WEBKIT ? webkit : chromium;
    browser = await engine.launch({executablePath: process.env.BROWSER_BIN});
    const page = await browser.newPage({ viewport: {width: 390, height: 844}, hasTouch: true, serviceWorkers: 'block' });
    page.setDefaultTimeout(6500);
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    const status = text => page.locator('#message').filter({hasText: text}).waitFor();
    const fits = async () => assert(await page.evaluate(() => document.body.scrollWidth <= innerWidth));
    await page.goto('http://127.0.0.1:' + port);
    await fits();
    if (process.env.CAPTURE) await page.screenshot({path: '.build/pair.png'});
    await page.fill('#key', 'incorrect');
    await page.click('#connect');
    await status('Check the pairing key');
    await page.fill('#key', token);
    await page.click('#connect');
    await status('Demo ready');
    await page.reload();
    await status('Demo ready');
    await page.route('**/frame', route => route.fulfill({
      status: 403, json: {message: 'Sharing disabled'}
    }), {times: 1});
    await page.click('#watch');
    await page.locator('#screenError').filter({hasText: 'Share Main Display'}).waitFor();
    // Reproduce Safari waiting for a second draw to start playing the stream.
    await page.evaluate(() => { document.querySelector('video').play = () => new Promise(() => {}); });
    let frames = 0;
    page.on('response', r => {
      if (r.url().endsWith('/frame') && r.status() === 200) frames++;
    });
    await page.click('#watch');
    await page.locator('canvas').waitFor();
    const deadline = Date.now() + 4500;
    while (frames < 3 && Date.now() < deadline) await page.waitForTimeout(100);
    assert(frames >= 3, 'Display froze after its first frame');
    assert(await page.evaluate(() => document.querySelector('canvas')
      .getContext('2d').getImageData(320,180,1,1).data[3] === 255));
    await fits();
    if (process.env.CAPTURE) await page.screenshot({path: '.build/remote.png'});
    await require('./test-voice.cjs')(page);
    await page.fill('#instruction', 'Open Notes');
    await page.click('#send');
    await status('Demo command received');
    assert.equal(await page.inputValue('#instruction'), '');
    await page.click('#expand');
    await page.setViewportSize({width: 844, height: 390});
    await fits();
    await page.click('#stop');
    await status('Demo stopped');
    await page.click('#expand');
    await page.setViewportSize({width: 320, height: 568});
    await fits();
    await page.click('#disconnect');
    assert.equal(await page.evaluate(() => sessionStorage.length), 0);
    assert.equal(await page.evaluate(() => document.querySelector('canvas').width), 0);
    assert.deepEqual(errors, []);
    console.log('Mobile layout, pairing, reload, preview, send, stop and unpair passed.');
  } finally {
    server.kill();
    await browser?.close();
  }
}
main().catch(e => { console.error(e); process.exitCode = 1; });
