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
    const idleTitle = await page.title();
    if (process.env.CAPTURE) await page.screenshot({path: '.build/pair.png'});
    const html = '<!doctype html><title>Cloudflare Tunnel error</title>';
    await page.route('**/status', route => route.fulfill({
      status: 530, contentType: 'text/html; charset=UTF-8', body: html
    }), {times: 1});
    await page.fill('#key', token);
    await page.click('#connect');
    await status('Tunnel unavailable');
    assert.equal(await page.inputValue('#key'), token);
    assert.equal(await page.locator('#linkState').textContent(), 'Check link');
    await page.fill('#key', 'incorrect');
    await page.click('#connect');
    await status('Check the pairing key');
    await page.fill('#key', token);
    await page.click('#connect');
    await status('Demo ready');
    await page.reload();
    await status('Demo ready');
    // HTML from a proxy must not sign the phone out, even on a 401.
    for (const [code, type] of [[401, 'text/html'], [200, 'application/json']]) {
      await page.route('**/status', route => route.fulfill({
        status: code, contentType: type, body: html
      }), {times: 1});
      await page.click('#refresh');
      await status('Cannot reach Remote');
      assert.equal(await page.evaluate(() => sessionStorage.getItem('remoteKey')), token);
      await page.click('#refresh');
      await status('Demo ready');
      assert.equal(await page.locator('#linkState').textContent(), 'Connected');
    }
    await page.route('**/frame', route => route.fulfill({
      status: 200, contentType: 'text/html', body: html
    }), {times: 1});
    await page.click('#watch');
    await page.locator('#screenError').filter({hasText: 'Cannot reach Remote'}).waitFor();
    assert.equal(await page.locator('#linkState').textContent(), 'Check link');
    await page.route('**/frame', route => route.fulfill({
      status: 403, json: {message: 'Sharing disabled'}
    }), {times: 1});
    await page.click('#watch');
    await page.locator('#screenError').filter({hasText: 'Share Main Display'}).waitFor();
    assert.equal(await page.title(), idleTitle, 'Failed preview left the tab hidden');
    // Reproduce Safari waiting for a second draw to start playing the stream.
    await page.evaluate(() => { document.querySelector('video').play = () => new Promise(() => {}); });
    let frames = 0;
    page.on('response', r => {
      if (r.url().endsWith('/frame') && r.status() === 200) frames++;
    });
    await page.click('#watch');
    await page.locator('canvas').waitFor();
    const liveTitle = await page.title();
    assert.match(liveTitle, /^Skydive Remote - Live [A-F0-9]{8}$/);
    const deadline = Date.now() + 4500;
    while (frames < 3 && Date.now() < deadline) await page.waitForTimeout(100);
    assert(frames >= 3, 'Display froze after its first frame');
    assert(await page.evaluate(() => document.querySelector('canvas')
      .getContext('2d').getImageData(320,180,1,1).data[3] === 255));
    await fits();
    if (process.env.CAPTURE) await page.screenshot({path: '.build/remote.png'});
    await require('./test-voice.cjs')(page);
    assert.equal(await page.locator('#instruction').count(), 0);
    await page.click('#rotate');
    await page.waitForFunction(() => document.querySelector('#console').classList.contains('rotated'));
    const rotated = await page.locator('#screen').boundingBox();
    assert(Math.abs(rotated.height - 844) < 3 && Math.abs(rotated.width - 390) < 3);
    await page.click('#expand');
    await page.waitForFunction(() => !document.fullscreenElement);
    await page.setViewportSize({width: 844, height: 390});
    await page.waitForFunction(() => document.querySelector('#console').classList.contains('expanded'));
    await page.evaluate(() => document.dispatchEvent(new Event('fullscreenchange')));
    assert(await page.locator('#console.expanded').isVisible(), 'Late exit collapsed landscape preview');
    await page.click('canvas', {position:{x:250, y:155}});
    await page.click('canvas', {position:{x:250, y:155}});
    await fits();
    await page.click('#stop');
    await status('Demo stopped');
    await page.click('#expand');
    assert.equal(await page.title(), liveTitle);
    await page.click('#hide');
    assert.equal(await page.title(), idleTitle);
    assert(await page.locator('#watch').isVisible());
    await page.setViewportSize({width: 320, height: 568});
    await fits();
    await page.click('#disconnect');
    assert.equal(await page.evaluate(() => sessionStorage.length), 0);
    assert.equal(await page.evaluate(() => document.querySelector('canvas').width), 0);
    assert.deepEqual(errors, []);
    console.log('Mobile pairing, preview, manual rotation, landscape, fullscreen exit, Stop and unpair passed.');
  } finally {
    server.kill();
    await browser?.close();
  }
}
main().catch(e => { console.error(e); process.exitCode = 1; });
