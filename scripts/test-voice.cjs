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
  const label = button.locator('span');
  try {
    assert.equal(await label.innerText(), 'Tap to talk');
    await page.waitForFunction(() => standby?.audio && standby.socket?.readyState === WebSocket.OPEN);
    // An idle connection must not activate a microphone or take over the Mac.
    assert.equal(await page.evaluate(() => testStreams.length), 0);
    const before = await page.evaluate(() => {
      document.querySelector('#talk').addEventListener('click', () => {
        window.tappedAt = performance.now();
        new MutationObserver((_, observer) => {
          if (document.querySelector('#talk').getAttribute('aria-pressed') === 'true') {
            window.liveAfter = performance.now() - window.tappedAt;
            observer.disconnect();
          }
        }).observe(document.querySelector('#talk'), {attributes: true});
      }, {once: true});
      return standby.socket.protocol;
    });
    assert(before.startsWith('ptt.idle.'));
    await button.tap();
    await help.filter({hasText: 'Mac receiving'}).waitFor();
    assert.equal(await label.innerText(), 'Tap to mute');
    assert.equal(await button.getAttribute('aria-pressed'), 'true');
    await page.waitForFunction(() => currentVoice.frames >= 8 && document.querySelector('#meter').value > 0.1);
    assert.equal(await page.evaluate(async () => {
      try { await request('command', {instruction: 'Test'}); }
      catch (error) { return error.status; }
    }), 409);
    await page.waitForTimeout(400);
    const ticket = await page.evaluate(() => currentVoice.socket.protocol);
    assert.equal(ticket, before, 'tap did not use the preconnected socket');
    console.log('Local demo tap to ready (ms)', await page.evaluate(() => liveAfter));
    await button.tap();
    await help.filter({hasText: 'Mic off · Mac received'}).waitFor();
    assert.equal(await button.getAttribute('aria-pressed'), 'false');
    assert.equal(await label.innerText(), 'Tap to talk');
    assert(await page.evaluate(() => testStreams.every(t => !t.stream.active)));
    assert.equal(await page.evaluate(t => window.voiceSocket(t), ticket), 'denied');
    await page.waitForFunction(() => standby?.socket?.readyState === WebSocket.OPEN);
    const next = await page.evaluate(() => standby.socket.protocol);
    assert.notEqual(next, ticket);
    await button.press('Space');
    await help.filter({hasText: 'Mac receiving'}).waitFor();
    assert.equal(await page.evaluate(() => currentVoice.socket.protocol), next);
    await page.waitForTimeout(150);
    await page.evaluate(() => window.dispatchEvent(new Event('blur')));
    await help.filter({hasText: 'Mic off · Mac received'}).waitFor();
    // An accepted socket is not proof that Skydive opened its input.
    await page.evaluate(() => {
      clearStandby();
      window.savedSocket = window.WebSocket;
      window.WebSocket = class {
        static OPEN = 1;
        constructor() {
          window.pendingVoice = this;
          this.readyState = 1;
          queueMicrotask(() => this.onopen());
        }
        send(message) { this.started = message === 'start'; }
        close() { this.closed = true; }
      };
    });
    await button.tap();
    await page.waitForFunction(() => window.pendingVoice?.started);
    assert.equal(await label.innerText(), 'Cancel');
    await button.tap();
    assert(await page.evaluate(() => pendingVoice.closed && testStreams.every(t => !t.stream.active)));
    await page.evaluate(() => { pendingVoice.onmessage({data: 'ready'}); window.pendingVoice = null; });
    assert.equal(await label.innerText(), 'Tap to talk');
    await button.tap();
    await page.waitForFunction(() => window.pendingVoice?.started);
    assert.equal(await button.getAttribute('aria-pressed'), 'false');
    assert.equal(await page.evaluate(() => currentVoice.frames), 0);
    await page.evaluate(() => pendingVoice.onmessage({data: 'Skydive did not start listening.'}));
    await help.filter({hasText: 'did not start listening'}).waitFor();
    assert(await page.evaluate(() => pendingVoice.closed));
    await page.evaluate(() => { window.WebSocket = window.savedSocket; });
    assert(await page.evaluate(() => testStreams.every(t => !t.stream.active)));
    await page.click('#expand');
    await button.tap();
    await help.filter({hasText: 'Mac receiving'}).waitFor({state: 'attached'});
    await page.waitForFunction(() => currentVoice.frames >= 5);
    assert.equal(await label.innerText(), 'Tap to mute');
    await button.tap();
    await page.click('#expand');
    await help.filter({hasText: 'Mic off · Mac received'}).waitFor();
    assert(await page.evaluate(() => testStreams.every(t => !t.stream.active)));
    assert.deepEqual(errors, []);
  } catch (e) {
    console.error(await help.innerText(), errors);
    throw e;
  } finally {
    await page.evaluate(() => testStreams.forEach(t => t.ctx.close()));
  }
  console.log('Tap, mute, startup cancellation, expanded controls, keyboard, audio delivery and replay checks passed.');
};
