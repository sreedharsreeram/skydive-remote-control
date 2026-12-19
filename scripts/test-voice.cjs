// Browser test using a synthetic oscillator, never the real microphone.
const {strict: assert} = require('node:assert');

module.exports = async function testVoice(page) {
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  await page.evaluate(() => {
    window.testStreams = [];
    Object.defineProperty(MediaDevices.prototype, 'getUserMedia', {value: async () => {
      const ctx = new AudioContext();
      const osc = ctx.createOscillator();
      osc.frequency.value = 480;
      const out = ctx.createMediaStreamDestination();
      osc.connect(out);
      osc.start();
      ctx.resume();
      window.testStreams.push({ctx, stream: out.stream});
      return out.stream;
    }});
    window.voiceSocket = protocol => new Promise(resolve => {
      const ws = new WebSocket((location.protocol === 'https:' ? 'wss://' : 'ws://') + location.host + '/voice', protocol);
      ws.onerror = () => resolve('denied');
      ws.onmessage = e => { ws.close(); resolve(e.data); };
    });
  });
  assert.equal(await page.evaluate(() => window.voiceSocket('ptt.invalid')), 'denied');
  const button = page.locator('#talk');
  const help = page.locator('#voiceHelp');
  const down = async () => {
    await button.scrollIntoViewIfNeeded();
    const box = await button.boundingBox();
    await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
    await page.mouse.down();
  };
  try {
    await down();
    await help.filter({hasText: 'Mac receiving'}).waitFor();
    await page.waitForFunction(() => document.querySelector('#meter').value > 0.1);
    assert.equal(await page.evaluate(async () => {
      try { await request('command', {instruction: 'Test'}); }
      catch (error) { return error.status; }
    }), 409);
    await page.waitForTimeout(400);
    const ticket = await page.evaluate(() => currentVoice.socket.protocol);
    await page.mouse.up();
    await help.filter({hasText: 'Mic off · Mac received'}).waitFor();
    assert.equal(await button.getAttribute('aria-pressed'), 'false');
    assert.equal(await page.evaluate(t => window.voiceSocket(t), ticket), 'denied');
    await down();
    await help.filter({hasText: 'Mac receiving'}).waitFor();
    await page.waitForTimeout(150);
    await page.evaluate(() => window.dispatchEvent(new Event('blur')));
    await page.mouse.up();
    await help.filter({hasText: 'Mic off · Mac received'}).waitFor();
    // An accepted socket is not proof that Skydive opened its input.
    await page.evaluate(() => {
      window.savedSocket = window.WebSocket;
      window.WebSocket = class {
        constructor() { window.pendingVoice = this; }
        close() { this.closed = true; }
      };
    });
    await down();
    await page.waitForFunction(() => window.pendingVoice?.onmessage !== undefined);
    assert.equal(await button.getAttribute('aria-pressed'), 'false');
    assert.equal(await page.evaluate(() => currentVoice.frames), 0);
    await page.evaluate(() => pendingVoice.onmessage({data: 'Skydive did not start listening.'}));
    await help.filter({hasText: 'did not start listening'}).waitFor();
    await page.mouse.up();
    assert(await page.evaluate(() => pendingVoice.closed));
    await page.evaluate(() => { window.WebSocket = window.savedSocket; });
    assert(await page.evaluate(() => testStreams.every(t => !t.stream.active)));
    assert.deepEqual(errors, []);
  } catch (e) {
    console.error(await help.innerText(), errors);
    throw e;
  } finally {
    await page.evaluate(() => testStreams.forEach(t => t.ctx.close()));
  }
  console.log('Voice handshake, audio levels, delivery, release, interruption and ticket replay checks passed.');
};
