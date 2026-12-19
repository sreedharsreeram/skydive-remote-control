'use strict';
const $ = selector => document.querySelector(selector);
const canvas = $('canvas');
const video = $('video');
let key = sessionStorage.getItem('remoteKey');
let preview, session = 0, command = 0;
const screenError = document.createElement('small');
screenError.id = 'screenError';
screenError.setAttribute('role', 'alert');
$('#watch').append(screenError);

function notice(text, problem = false) {
  $('#message').textContent = text;
  $('#message').classList.toggle('bad', problem);
}
function connected(ok) {
  $('#refresh').classList.toggle('off', !ok);
  $('#linkState').textContent = ok ? 'Connected' : 'Check link';
}

async function request(path, body, signal) {
  const id = session;
  const controller = new AbortController();
  const cancel = () => controller.abort();
  signal?.addEventListener('abort', cancel);
  const timer = setTimeout(cancel, 8000);
  try {
    const result = await fetch('/' + path, {
      method: body ? 'POST' : 'GET', cache: 'no-store', redirect: 'error',
      headers: {Authorization: 'Bearer ' + key, 'Content-Type': 'application/json'},
      body: body ? JSON.stringify(body) : undefined, signal: controller.signal
    });
    if (id !== session) throw new Error('Session ended.');
    connected(true);
    if (result.status === 401) {
      unpair();
      notice('Check the pairing key.', true);
      throw new Error('Check the pairing key.');
    }
    if (path === 'frame' && result.ok) return await result.blob();
    const response = await result.json();
    if (!result.ok) {
      const error = new Error(response.message || 'Request failed.');
      error.status = result.status;
      throw error;
    }
    return response.message;
  } catch (error) {
    if (controller.signal.aborted || error instanceof TypeError) {
      connected(false);
      throw new Error('Connection lost. Check your Mac before retrying.');
    }
    throw error;
  } finally {
    signal?.removeEventListener('abort', cancel);
    clearTimeout(timer);
  }
}

function unpair() {
  clearStandby();
  closeVoice("Mic off");
  session++;
  command++;
  key = null;
  sessionStorage.removeItem('remoteKey');
  $('#demo').hidden = true;
  hideScreen();
  $('#instruction').value = '';
  $('#key').value = '';
  $('#console').hidden = $('#disconnect').hidden = true;
  $('#pair').hidden = false;
  notice('');
}

async function pair() {
  $('#connect').disabled = true;
  notice('Checking Mac…');
  try {
    const result = await request('status');
    if (!key) return;
    sessionStorage.setItem('remoteKey', key);
    $('#demo').hidden = key !== 'demo';
    $('#key').value = '';
    $('#pair').hidden = true;
    $('#console').hidden = $('#disconnect').hidden = false;
    notice(result);
    warmVoice();
  } catch (e) { notice(e.message, true); }
  finally { $('#connect').disabled = false; }
}

$('#pairForm').onsubmit = event => {
  event.preventDefault();
  key = $('#key').value.trim();
  pair();
};
$('#disconnect').onclick = unpair;
$('#refresh').onclick = pair;
$('#composer').onsubmit = async event => {
  event.preventDefault();
  const text = $('#instruction').value.trim();
  if (!text || $('#send').disabled) return;
  if (/[\r\n]/.test(text)) return notice('Send one line at a time.', true);
  const id = ++command;
  $('#send').disabled = true;
  notice('Sending…');
  try {
    const answer = await request('command', {instruction: text});
    if (id !== command) return;
    if ($('#instruction').value.trim() === text) $('#instruction').value = '';
    notice(answer);
  } catch (e) { if (id === command) notice(e.message, true); }
  finally { $('#send').disabled = false; }
};
$('#stop').onclick = async () => {
  closeVoice('Mic off');
  const id = ++command;
  $('#stop').disabled = $('#send').disabled = true;
  notice('Stopping…');
  try {
    const answer = await request('stop', {});
    if (id === command) notice(answer);
  } catch (e) { notice('Stop unconfirmed. ' + e.message, true); }
  finally { $('#stop').disabled = $('#send').disabled = false; }
};

function expanded(active) {
  document.body.classList.toggle('expanded', active);
  $('#expand').textContent = active ? 'Shrink' : 'Expand';
}
function hideScreen() {
  preview?.abort();
  preview = null;
  expanded(false);
  if (document.pictureInPictureElement) document.exitPictureInPicture().catch(() => {});
  video.srcObject?.getTracks().forEach(track => track.stop());
  video.srcObject = null;
  canvas.width = 0;
  canvas.hidden = $('.controls').hidden = $('#pip').hidden = true;
  $('#watch').hidden = false;
  $('#watch span').textContent = 'Show screen';
  screenError.textContent = '';
}
// Picture in Picture is optional. Safari can wait for the next canvas draw
// before resolving play(), so the frame loop must never await playback.
function preparePiP(signal) {
  if (!canvas.captureStream || !document.pictureInPictureEnabled ||
      !video.requestPictureInPicture) return;
  try {
    video.srcObject = canvas.captureStream(5);
    video.play().then(() => {
      if (!signal.aborted) $('#pip').hidden = false;
    }).catch(() => {});
  } catch { /* Inline viewing remains available. */ }
}

async function drawFrame(blob, signal) {
  let image, url;
  try {
    if (window.createImageBitmap) {
      try { image = await createImageBitmap(blob); } catch { /* Try the image decoder. */ }
    }
    if (!image) {
      image = new Image();
      image.src = url = URL.createObjectURL(blob);
      await image.decode();
    }
    if (signal.aborted) return;
    if (canvas.width !== image.width || canvas.height !== image.height) {
      canvas.width = image.width;
      canvas.height = image.height;
    }
    canvas.getContext('2d').drawImage(image, 0, 0);
  } finally {
    image?.close?.();
    if (url) URL.revokeObjectURL(url);
  }
}

async function watch() {
  if (preview) return;
  preview = new AbortController();
  const signal = preview.signal;
  $('#watch span').textContent = 'Connecting…';
  screenError.textContent = '';
  notice('');
  let first = true;
  let retries = 0;
  try {
    while (!signal.aborted) {
      let blob;
      try {
        blob = await request('frame', null, signal);
      } catch (error) {
        if (!signal.aborted && error.status === 429 && retries++ < 4) {
          await new Promise(resolve => setTimeout(resolve, 250));
          continue;
        }
        throw error;
      }
      retries = 0;
      if (signal.aborted) break;
      await drawFrame(blob, signal);
      if (signal.aborted) break;
      if (first) {
        first = false;
        $('#watch').hidden = true;
        canvas.hidden = $('.controls').hidden = false;
        preparePiP(signal);
      }
      await new Promise(resolve => setTimeout(resolve, 250));
    }
  } catch (e) {
    if (signal.aborted) return;
    hideScreen();
    $('#watch span').textContent = 'Retry preview';
    screenError.textContent = e.status === 403 ?
      'On the Mac, open Remote next to the clock and choose Share Main Display. Look for Remote • Screen.' :
      e.message || 'Preview unavailable. Check the Mac and retry.';
  }
}
$('#watch').onclick = watch;
$('#hide').onclick = hideScreen;
$('#expand').onclick = () => {
  expanded(!document.body.classList.contains('expanded'));
  notice('');
};
$('#pip').onclick = async () => {
  try {
    if (document.pictureInPictureElement) await document.exitPictureInPicture();
    else await video.requestPictureInPicture();
  } catch { notice('Floating video unavailable. Use Expand instead.', true); }
};
function background() {
  if (document.hidden && !document.pictureInPictureElement) hideScreen();
}
document.addEventListener('visibilitychange', background);
video.addEventListener('leavepictureinpicture', background);
window.addEventListener('pagehide', hideScreen);
if ('serviceWorker' in navigator) navigator.serviceWorker.register('/sw.js').catch(() => {});
window.addEventListener('DOMContentLoaded', () => { if (key) pair(); }, {once: true});
