'use strict';

const player = $('#console');
const landscape = matchMedia('(orientation: landscape) and (max-height: 600px)');
let autoExpanded = false;
let fadeTimer;

function revealControls() {
  player.classList.remove('quiet');
  clearTimeout(fadeTimer);
  if (player.classList.contains('expanded')) {
    fadeTimer = setTimeout(() => player.classList.add('quiet'), 3200);
  }
}

function playerLayout(full, rotated = false) {
  document.body.classList.toggle('watching', full);
  player.classList.toggle('expanded', full);
  player.classList.toggle('rotated', rotated);
  $('#rotate').setAttribute('aria-pressed', String(rotated));
  const label = full ? 'Exit full screen' : 'Full screen';
  $('#expand').setAttribute('aria-label', label);
  $('#expand').title = label;
  $('#expand path').setAttribute('d', full ?
    'M3 9h6V3m6 0v6h6M3 15h6v6m6 0v-6h6' :
    'M9 3H3v6m12-6h6v6M9 21H3v-6m12 6h6v-6');
  revealControls();
}

function enterPlayer(rotated) {
  autoExpanded = false;
  playerLayout(true, rotated);
  // On iPhone the document fullscreen API can be missing or reject. The
  // viewport-sized layout stays usable, including the mic and Stop.
  if (!document.fullscreenElement && document.documentElement.requestFullscreen && document.fullscreenEnabled) {
    document.documentElement.requestFullscreen().catch(() => {});
  }
}

function exitPlayer() {
  autoExpanded = false;
  playerLayout(false);
  if (document.fullscreenElement === document.documentElement) document.exitFullscreen().catch(() => {});
}

function showPlayer() {
  if (landscape.matches) {
    autoExpanded = true;
    playerLayout(true);
  } else revealControls();
}

landscape.addEventListener('change', () => {
  if (canvas.hidden) return;
  if (player.classList.contains('rotated')) {
    // Let the physical rotation take over once the device turns.
    autoExpanded = landscape.matches;
    playerLayout(true);
  } else if (landscape.matches && !player.classList.contains('expanded')) showPlayer();
  else if (!landscape.matches && autoExpanded) exitPlayer();
});
document.addEventListener('fullscreenchange', () => {
  // WebKit may deliver the previous full-screen exit after a landscape resize.
  // The new automatic layout fills the viewport independently of native fullscreen.
  if (!autoExpanded && !document.fullscreenElement && player.classList.contains('expanded')) exitPlayer();
});
document.addEventListener('keydown', e => {
  if (e.key === 'Escape' && player.classList.contains('expanded')) exitPlayer();
});
$('#expand').onclick = () => player.classList.contains('expanded') ? exitPlayer() : enterPlayer(false);
$('#rotate').onclick = () => enterPlayer(!player.classList.contains('rotated'));
canvas.onclick = () => {
  if (player.classList.contains('quiet')) revealControls();
  else if (player.classList.contains('expanded')) player.classList.add('quiet');
};
player.addEventListener('focusin', revealControls);
player.addEventListener('pointermove', e => { if (e.pointerType === 'mouse') revealControls(); });
