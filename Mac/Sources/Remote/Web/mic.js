'use strict';
const talk = $('#talk');
const voiceLabel = $('#talk span');
const voiceHelp = $('#voiceHelp');
let currentVoice;

// A warm socket is authenticated but cannot start audio until the explicit
// start message. No microphone permission or audio capture during preparation.
let standby;
let retryWarm;

function audioPipeline() {
  const ctx = new AudioContext({latencyHint: 'interactive'});
  const loaded = ctx.audioWorklet.addModule('/pcm.js');
  loaded.catch(() => ctx.close().catch(() => {}));
  return {ctx, loaded};
}

function makeLink() {
  const link = {abort: new AbortController()};
  link.opened = request('voice-standby', {}, link.abort.signal).then(ticket => {
    if (link.abort.signal.aborted) throw Error('Cancelled');
    if (!ticket.startsWith('ptt.idle.')) throw Error('Update Skydive Remote on the Mac.');
    const socket = link.socket = new WebSocket(
      (location.protocol === 'https:' ? 'wss://' : 'ws://') + location.host + '/voice', ticket);
    return new Promise((resolve, reject) => {
      socket.onopen = () => resolve(socket);
      socket.onerror = socket.onclose = () => {
        reject(Error('Couldn’t connect to the Mac. Tap again.'));
        if (standby === link) {
          clearStandby();
          retryWarm = setTimeout(warmVoice, 1500);
        }
      };
    });
  });
  return link;
}

function clearStandby() {
  clearTimeout(retryWarm);
  const link = standby;
  standby = null;
  link?.abort.abort();
  link?.socket?.close();
  link?.audio?.ctx.close().catch(() => {});
}

function warmVoice() {
  if (standby || currentVoice || !key || document.hidden || $('#console').hidden ||
      !navigator.mediaDevices?.getUserMedia || !window.AudioWorkletNode) return;
  const link = standby = makeLink();
  link.opened.then(() => {
    if (standby !== link) return;
    // Preload the worklet. iOS still gets resume() directly in the tap handler.
    link.audio = audioPipeline();
    link.audio.ctx.suspend().catch(() => {});
  }).catch(() => {
    if (standby === link) clearStandby();
  });
}

function micOff(call) {
  clearTimeout(call.timer);
  call.ended = true;
  call.link.abort.abort();
  call.stream?.getTracks().forEach(track => track.stop());
  call.node?.disconnect();
  call.ctx?.close().catch(() => {});
  talk.classList.remove('live', 'pending');
  talk.style.removeProperty('--peak');
  talk.setAttribute('aria-pressed', 'false');
  $('#meter').value = 0;
}

function closeVoice(message = '', error = false) {
  const call = currentVoice;
  if (!call) return;
  currentVoice = null;
  if (!call.ended) micOff(call);
  clearTimeout(call.timer);
  call.link.socket?.close();
  talk.disabled = false;
  voiceLabel.textContent = 'Tap to talk';
  voiceHelp.textContent = message;
  voiceHelp.classList.toggle('bad', error);
}

function muteVoice() {
  const call = currentVoice;
  if (!call || call.ended) return;
  micOff(call);
  if (call.socket?.readyState === WebSocket.OPEN && call.frames) {
    talk.disabled = true;
    voiceLabel.textContent = 'Finishing…';
    voiceHelp.textContent = 'Mic off · Waiting for the Mac.';
    call.socket.send('end');
    call.timer = setTimeout(() => closeVoice('Mic off · Delivery unconfirmed.', true), 3000);
  } else {
    closeVoice('Mic off. Tap to talk when you’re ready.');
  }
}

async function beginVoice() {
  if (!key || currentVoice || document.hidden) return;
  if (!navigator.mediaDevices?.getUserMedia || !window.AudioWorkletNode) {
    voiceHelp.textContent = 'Open this HTTPS link in Safari to use the microphone.';
    voiceHelp.classList.add('bad');
    return;
  }
  const link = standby || makeLink();
  standby = null;
  const call = currentVoice = {frames: 0, link};
  voiceHelp.classList.remove('bad');
  voiceHelp.textContent = 'Starting… Allow microphone access if asked.';
  voiceLabel.textContent = 'Cancel';
  talk.classList.add('pending');
  call.timer = setTimeout(() => closeVoice('Couldn’t start the mic. Tap again.', true), 15000);
  try {
    const audio = link.audio && link.audio.ctx.state !== 'closed' ? link.audio : audioPipeline();
    const ctx = call.ctx = audio.ctx;
    const capture = navigator.mediaDevices.getUserMedia({
      audio: {channelCount: 1, echoCancellation: true, noiseSuppression: true}
    }).then(stream => {
      if (call.ended) stream.getTracks().forEach(t => t.stop());
      else call.stream = stream;
    });
    const [socket] = await Promise.all([link.opened, capture, ctx.resume(), audio.loaded]);
    if (call.ended) return;
    if (socket.readyState !== WebSocket.OPEN) throw Error('Voice connection lost. Tap again.');
    if (ctx.sampleRate < 16000) throw Error('Microphone sample rate is too low.');
    voiceHelp.textContent = 'Waiting for Skydive’s microphone…';
    call.socket = socket;
    const fail = () => {
      if (currentVoice === call) closeVoice('Mic off · Voice connection lost.', true);
    };
    socket.onerror = socket.onclose = fail;
    socket.onmessage = ({data}) => {
      if (currentVoice !== call) return;
      if (data === 'ready' && !call.ended) {
        clearTimeout(call.timer);
        call.timer = setTimeout(muteVoice, 60000);
        try {
          activate(call);
        } catch { closeVoice('Mic off · Could not start audio. Tap again.', true); }
      } else if (data === 'streaming') {
        if (!call.ended) voiceHelp.textContent = 'Mac receiving audio · Auto-mute after 60 seconds';
      } else if (data.startsWith('ended ')) {
        const received = Number(data.slice(6));
        const ok = received === call.frames && received >= 2;
        closeVoice(ok ? 'Mic off · Mac received ' + (received / 50).toFixed(1) + ' s of audio.' :
          'Mic off · Couldn’t confirm all the audio.', !ok);
        warmVoice();
      } else if (data !== 'ready') closeVoice(data, true);
    };
    socket.send('start');
  } catch (e) {
    if (currentVoice === call) closeVoice(e.name === 'NotAllowedError' ?
      'Allow microphone access in Safari and tap again.' : e.message, true);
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
    const level = Math.min(1, Math.sqrt(peak / 18000));
    $('#meter').value = level;
    talk.style.setProperty('--peak', level.toFixed(2));
  };
  source.connect(filter).connect(node).connect(ctx.destination);
  talk.classList.remove('pending');
  talk.classList.add('live');
  talk.setAttribute('aria-pressed', 'true');
  voiceLabel.textContent = 'Tap to mute';
  voiceHelp.textContent = 'Speak now · Auto-mute after 60 seconds';
}

// Native clicks cover taps, mouse clicks, keyboard activation and VoiceOver.
// A second tap cancels even if permission or Skydive startup is still pending.
talk.onclick = () => {
  if (currentVoice) muteVoice();
  else beginVoice();
};
talk.onkeydown = event => {
  if (event.repeat && (event.key === 'Enter' || event.key === ' ')) event.preventDefault();
};
window.addEventListener('blur', muteVoice);
function suspendVoice() {
  clearStandby();
  closeVoice('Mic off');
}
window.addEventListener('pagehide', suspendVoice);
window.addEventListener('pageshow', warmVoice);
document.addEventListener('visibilitychange', () => {
  if (document.hidden) suspendVoice();
  else warmVoice();
});
