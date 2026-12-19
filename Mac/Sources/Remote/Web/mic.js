'use strict';
const talk = $('#talk');
const voiceLabel = $('#talk span');
const voiceHelp = $('#voiceHelp');
let currentVoice;

function micOff(call) {
  clearTimeout(call.timer);
  call.ended = true;
  call.abort.abort();
  call.stream?.getTracks().forEach(track => track.stop());
  call.node?.disconnect();
  call.ctx?.close().catch(() => {});
  talk.classList.remove('live');
  talk.setAttribute('aria-pressed', 'false');
  voiceLabel.textContent = 'Hold to talk';
  $('#meter').value = 0;
}

function closeVoice(message = '', error = false) {
  const call = currentVoice;
  if (!call) return;
  currentVoice = null;
  if (!call.ended) micOff(call);
  clearTimeout(call.timer);
  call.socket?.close();
  voiceHelp.textContent = message;
  voiceHelp.classList.toggle('bad', error);
}

function releaseVoice() {
  const call = currentVoice;
  if (!call || call.ended) return;
  micOff(call);
  if (call.socket?.readyState === WebSocket.OPEN && call.frames) {
    voiceHelp.textContent = 'Mic off · Finishing…';
    call.socket.send('end');
    call.timer = setTimeout(() => closeVoice('Mic off · Delivery unconfirmed.', true), 3000);
  } else {
    closeVoice('Mic off · Hold until you see “Speak now”.');
  }
}

async function beginVoice(pointerId) {
  if (currentVoice?.ended) closeVoice();
  if (!key || currentVoice || document.hidden) return;
  const call = {pointerId, frames: 0, abort: new AbortController()};
  currentVoice = call;
  voiceHelp.classList.remove('bad');
  voiceHelp.textContent = 'Allow microphone access if asked.';
  voiceLabel.textContent = 'Connecting…';
  call.timer = setTimeout(() => closeVoice('Couldn’t start the mic. Hold again.', true), 15000);
  try {
    if (!navigator.mediaDevices?.getUserMedia || !window.AudioWorkletNode) {
      throw Error('Open this HTTPS link in Safari to use the microphone.');
    }
    // Start these on the user gesture so iOS can resume the audio graph.
    const ctx = call.ctx = new AudioContext({latencyHint: 'interactive'});
    const capture = navigator.mediaDevices.getUserMedia({
      audio: {channelCount: 1, echoCancellation: true, noiseSuppression: true}
    }).then(stream => {
      if (call.ended) stream.getTracks().forEach(t => t.stop());
      else call.stream = stream;
    });
    const [ticket] = await Promise.all([
      request('voice-ticket', {}, call.abort.signal), capture, ctx.resume(), ctx.audioWorklet.addModule('/pcm.js')
    ]);
    if (call.ended) return;
    if (ctx.sampleRate < 16000) throw Error('Microphone sample rate is too low.');
    voiceHelp.textContent = 'Waiting for Skydive’s microphone…';
    const socket = call.socket = new WebSocket((location.protocol === 'https:' ? 'wss://' : 'ws://') +
                                              location.host + '/voice', ticket);
    const fail = () => {
      if (currentVoice === call) closeVoice('Mic off · Voice connection lost.', true);
    };
    socket.onerror = socket.onclose = fail;
    socket.onmessage = ({data}) => {
      if (currentVoice !== call) return;
      if (data === 'ready' && !call.ended) {
        clearTimeout(call.timer);
        call.timer = setTimeout(releaseVoice, 60000);
        try {
          activate(call);
        } catch { closeVoice('Mic off · Could not start audio. Hold again.', true); }
      } else if (data === 'streaming') {
        if (!call.ended) voiceHelp.textContent = 'Mac receiving audio · Release to mute';
      } else if (data.startsWith('ended ')) {
        const received = Number(data.slice(6));
        const ok = received === call.frames && received >= 2;
        closeVoice(ok ? 'Mic off · Mac received ' + (received / 50).toFixed(1) + ' s of audio.' :
          'Mic off · Hold longer to send audio.', !ok);
      } else if (data !== 'ready') closeVoice(data, true);
    };
  } catch (e) {
    if (currentVoice === call) closeVoice(e.name === 'NotAllowedError' ?
      'Allow microphone access in Safari and hold again.' : e.message, true);
  }
}

function activate(call) {
  const {ctx, socket} = call;
  const source = ctx.createMediaStreamSource(call.stream);
  const fail = () => {
    if (currentVoice === call) closeVoice('Mic off · Audio interrupted.', true);
  };
  const filter = ctx.createBiquadFilter();
  filter.type = 'lowpass';
  filter.frequency.value = 7000;
  const node = call.node = new AudioWorkletNode(ctx, 'voice-pcm');
  call.stream.getAudioTracks()[0].onended = fail;
  node.onprocessorerror = fail;
  node.port.onmessage = ({data: packet}) => {
    if (call.ended || socket.readyState !== WebSocket.OPEN) return;
    if (socket.bufferedAmount > 640 * 12) return closeVoice('Mic off · Connection too slow.', true);
    socket.send(packet);
    call.frames++;
    const samples = new Int16Array(packet);
    let peak = 0;
    for (const v of samples) peak = Math.max(peak, Math.abs(v));
    $('#meter').value = Math.min(1, Math.sqrt(peak / 18000));
  };
  source.connect(filter).connect(node).connect(ctx.destination);
  talk.classList.add('live');
  talk.setAttribute('aria-pressed', 'true');
  voiceLabel.textContent = 'Speak now';
  voiceHelp.textContent = 'Release to mute · 60 seconds maximum';
}

talk.onpointerdown = e => {
  if (!e.isPrimary || e.button !== 0 || currentVoice) return;
  e.preventDefault();
  talk.setPointerCapture(e.pointerId);
  beginVoice(e.pointerId);
};
talk.onpointerup = talk.onpointercancel = talk.onlostpointercapture = e => {
  if (e.pointerId === currentVoice?.pointerId) releaseVoice();
};
talk.oncontextmenu = e => e.preventDefault();
talk.onkeydown = e => {
  if (e.key === ' ' || e.key === 'Enter') {
    e.preventDefault();
    if (!e.repeat) beginVoice('keyboard');
  }
};
talk.onkeyup = talk.onblur = () => {
  if (currentVoice?.pointerId === 'keyboard') releaseVoice();
};
window.addEventListener('blur', releaseVoice);
window.addEventListener('pagehide', () => closeVoice('Mic off'));
document.addEventListener('visibilitychange', () => { if (document.hidden) closeVoice('Mic off'); });
