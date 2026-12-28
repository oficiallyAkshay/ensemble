import { short } from './format.mjs';

// SAMPLE numbers for the draft looks only. None of them is real.
const SAMPLE = { installs: 12400, users: 8600, sends: 531000, hours: 3120, minutes: 1450000, sessions: 21500 };
for (const el of document.querySelectorAll('[data-n]')) el.textContent = short(SAMPLE[el.dataset.n]);
for (const el of document.querySelectorAll('[data-bar]')) el.style.setProperty('--w', Math.round(SAMPLE[el.dataset.bar] / SAMPLE.sessions * 100) + '%');

// The hand and head scenes are the ones the main site and the app tour draw (assets/3d is filled at publish, and by scripts/preview-site.sh).
const load = (src) => new Promise((ok, no) => { const s = document.createElement('script'); s.src = src; s.onload = ok; s.onerror = () => no(new Error(src)); document.head.appendChild(s); });
const still = matchMedia('(prefers-reduced-motion: reduce)').matches;

try {
  if (new URLSearchParams(location.search).has('poster')) throw new Error('posters only');
  await load('../assets/3d/three.min.js');
  await Promise.all([load('../assets/3d/GLTFLoader.js'), load('../assets/3d/CCDIKSolver.js'), load('../assets/3d/capture-default.js')]);
  await load('../assets/3d/scene3d.js');
  for (const el of document.querySelectorAll('[data-scene]')) {
    const inst = window.EnsembleScene.mount(el, { scene: el.dataset.scene, reducedMotion: still, theme: 'light', plainText: true, handUrl: '../assets/3d/hand.glb' });
    let tries = 0;
    const wait = setInterval(() => { tries++; if ((inst && inst._ready && inst._ready()) || tries > 60) { clearInterval(wait); if (inst && inst._ready && inst._ready()) el.closest('.stage')?.classList.add('ready'); } }, 120);
  }
} catch { /* no WebGL or no files: the posters stay */ }
