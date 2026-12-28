// The numbers block of the mock-up: look A follows the page's own send scene, look B draws the site's head and turns it to each number.
import { short, NO_DATA } from '../assets/numbers/format.mjs';

const RAW = { sends: 214000, minutes: 52300, hours: 9200, sessions: 18600 };
const root = document.documentElement;
const sec = document.getElementById('numbers');
const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
const look = () => (root.dataset.look === 'b' ? 'b' : 'a');
const empty = () => root.dataset.state === 'empty';
const nums = [...sec.querySelectorAll('[data-n]')];
const big = sec.querySelector('[data-lead]');
const meter = sec.querySelector('.nx-hold i');
if (reduce) root.classList.add('nx-still');

function paint() {
  for (const el of nums) el.textContent = empty() ? (el.dataset.n === 'sends' ? NO_DATA : '') : short(RAW[el.dataset.n]);
}

// A count that starts a little under and lands on the true figure.
const running = new Map();
function countUp(el, ms = 900) {
  const n = RAW[el.dataset.n], t0 = performance.now();
  cancelAnimationFrame(running.get(el));
  const step = (t) => {
    const k = Math.min(1, (t - t0) / ms);
    el.textContent = short(k === 1 ? n : n * (0.82 + 0.18 * (1 - (1 - k) ** 3)));
    if (k < 1) running.set(el, requestAnimationFrame(step));
  };
  running.set(el, requestAnimationFrame(step));
}
const stopCounts = () => { running.forEach((id) => cancelAnimationFrame(id)); running.clear(); };

/* ---- look A: the number follows the thumb in the page's send scene ---- */
const sendEl = sec.querySelector('.nx-lead [data-scene="send"]');
let phase = 'idle', raf = 0, leadSeen = false, wasSent = false, since = 0, seenT = null, moving = false;
function follow(t) {
  raf = requestAnimationFrame(follow);
  const rec = (window.__scenes || []).find((r) => r.el === sendEl);
  const st = rec && rec.inst && rec.state;
  if (!since) since = t;
  if (!st) {   // no scene (no WebGL or data saver): the count is timed instead
    if (phase === 'armed' && t - since > 6000) { phase = 'done'; countUp(big, 1200); }
    return;
  }
  // a still frame (phones, narrow windows) is one moment that never moves on: the figure and the full meter stay as they are
  if (seenT !== null && st.t !== seenT) moving = true;
  seenT = st.t;
  if (!moving) return;
  meter.style.transform = `scaleX(${st.sent ? 1 : st.hold})`;
  if (phase === 'armed' && st.hold > 0 && st.hold < 0.6 && !st.sent) phase = 'holding';
  if (phase === 'holding') {
    if (st.sent || st.hold >= 1) { phase = 'done'; big.textContent = short(RAW.sends); tick(); }
    else if (st.hold > 0) big.textContent = short(RAW.sends * (0.86 + 0.14 * st.hold));
    else { phase = 'armed'; big.textContent = short(RAW.sends); }
  } else if (phase === 'done' && st.sent && !wasSent) tick();
  wasSent = st.sent;
}
function tick() { big.classList.remove('tick'); void big.offsetWidth; big.classList.add('tick'); }
const leadIO = new IntersectionObserver((es) => {
  leadSeen = es[es.length - 1].isIntersecting;
  cancelAnimationFrame(raf); raf = 0;
  if (leadSeen && !reduce && !empty()) { if (phase === 'idle') { phase = 'armed'; since = 0; } raf = requestAnimationFrame(follow); }
}, { threshold: 0.15 });

/* a hidden look holds no GL context; the page's loader rebuilds these when they are shown again */
function releaseA() {
  for (const rec of window.__scenes || []) {
    if (!rec.el.closest('.nx-a') || !rec.inst) continue;
    const c = rec.inst.canvas, gl = c.getContext('webgl2') || c.getContext('webgl');
    rec.inst.destroy();
    const x = gl && gl.getExtension('WEBGL_lose_context'); if (x) x.loseContext();
    rec.inst = null; clearInterval(rec.wait); rec.el.closest('.card3d').classList.remove('ready');
  }
}

/* ---- look B: the site's head, built as scene3d.js builds it, seen from behind ---- */
const stage = sec.querySelector('.nx-stage'), host = sec.querySelector('.nx-gl');
const wins = [...sec.querySelectorAll('.nx-win')];
const winOf = (k) => wins.find((w) => w.dataset.win === k);
const ORDER = ['sends', 'minutes', 'hours', 'sessions'];
let three = null;
function loadThree() {
  if (window.THREE) return Promise.resolve(window.THREE);
  if (three) return three;
  three = new Promise((res, rej) => {
    if (!document.querySelector('script[src$="three.min.js"]')) {
      const s = document.createElement('script'); s.src = 'assets/3d/three.min.js'; s.onerror = rej; document.head.appendChild(s);
    }
    let n = 0;
    const id = setInterval(() => { if (window.THREE) { clearInterval(id); res(window.THREE); } else if (++n > 200) { clearInterval(id); rej(); } }, 50);
  });
  return three;
}

function makeHead(T) {
  const renderer = new T.WebGLRenderer({ antialias: true, alpha: true, powerPreference: 'low-power' });
  renderer.setClearColor(0xffffff, 0);
  host.appendChild(renderer.domElement);
  const scene = new T.Scene(), trash = [], keep = (o) => { trash.push(o); return o; };
  scene.add(new T.HemisphereLight(0xffffff, 0x8590a6, 0.52));
  for (const [c, i, x, y, z] of [[0xfff3e4, 0.55, 2.5, 6, 6], [0xcfdcff, 0.22, -6, 2, 3], [0xffffff, 0.3, 0, 3, -6]]) {
    const l = new T.DirectionalLight(c, i); l.position.set(x, y, z); scene.add(l);
  }
  try {
    const room = new T.Scene(); room.background = new T.Color(0x8a93a3);
    for (const [c, w, h, x, y, z] of [[new T.Color(3, 3, 3), 6, 6, 0, 5, 1], [new T.Color(1.6, 1.4, 1.2), 4, 4, 5, 1, 2], [new T.Color(0.25, 0.27, 0.32), 12, 12, 0, -4, 0]]) {
      const m = new T.Mesh(keep(new T.PlaneGeometry(w, h)), keep(new T.MeshBasicMaterial({ color: c, side: T.DoubleSide })));
      m.position.set(x, y, z); m.lookAt(0, 0, 0); room.add(m);
    }
    const pm = new T.PMREMGenerator(renderer), env = keep(pm.fromScene(room, 0.04)); pm.dispose(); scene.environment = env.texture;
  } catch (e) { /* the lamps above still light it */ }

  const camera = new T.PerspectiveCamera(40, 1.6, 0.1, 500);
  const HEAD = new T.Vector3(0, 1.6, 0.7);
  camera.position.set(0, 3.2, 4.6); camera.lookAt(HEAD);

  // the scene floor: the same fading grid
  const gridMat = keep(new T.ShaderMaterial({
    transparent: true, depthWrite: false, extensions: { derivatives: true },
    uniforms: { uCam: { value: camera.position.clone() }, uCol: { value: new T.Color(0xb4c0d4) }, uMajor: { value: new T.Color(0x6f84a6) } },
    vertexShader: 'varying vec3 vW; void main(){ vec4 w = modelMatrix * vec4(position,1.0); vW = w.xyz; gl_Position = projectionMatrix * viewMatrix * w; }',
    fragmentShader: 'uniform vec3 uCam; uniform vec3 uCol; uniform vec3 uMajor; varying vec3 vW;\n' +
      'float grid(vec2 p, float s){ vec2 q = p / s; vec2 g = abs(fract(q - 0.5) - 0.5) / max(fwidth(q), vec2(1e-4)); return 1.0 - min(min(g.x, g.y), 1.0); }\n' +
      'void main(){ float fade = 1.0 - smoothstep(4.0, 22.0, length(vW.xz - uCam.xz)); float mi = grid(vW.xz, 1.0); float ma = grid(vW.xz, 5.0); gl_FragColor = vec4(mix(uCol, uMajor, ma), (mi * 0.3 + ma * 0.5) * fade); }'
  }));
  const floor = new T.Mesh(keep(new T.PlaneGeometry(600, 600)), gridMat);
  floor.rotation.x = -Math.PI / 2; floor.position.y = 0.4; scene.add(floor);

  const skin = keep(new T.MeshPhysicalMaterial({ color: 0xb97650, roughness: 0.58, metalness: 0, clearcoat: 0.25, clearcoatRoughness: 0.45, envMapIntensity: 0.5 }));
  const neck = new T.Group(); neck.position.copy(HEAD); scene.add(neck);
  const rig = new T.Group(); rig.rotation.order = 'YXZ'; rig.scale.setScalar(1.22); neck.add(rig);
  const skull = new T.Mesh(keep(new T.SphereGeometry(0.42, 40, 28)), skin); skull.scale.set(0.9, 1.1, 1); rig.add(skull);
  const nose = new T.Mesh(keep(new T.ConeGeometry(0.1, 0.28, 4)), skin); nose.rotation.x = -Math.PI / 2 - 0.12; nose.position.set(0, -0.03, -0.52); rig.add(nose);
  const earGeo = keep(new T.SphereGeometry(0.1, 14, 10));
  for (const sx of [-1, 1]) { const ear = new T.Mesh(earGeo, skin); ear.scale.set(0.35, 1, 0.7); ear.position.set(sx * 0.4, -0.02, 0.03); rig.add(ear); }
  rig.add(new T.Line(keep(new T.BufferGeometry().setFromPoints([new T.Vector3(0, 0, -0.62), new T.Vector3(0, 0, -3.4)])), keep(new T.LineBasicMaterial({ color: 0x5294ff, transparent: true, opacity: 0.8 }))));
  const lineM = keep(new T.LineBasicMaterial({ color: 0x7a4515, transparent: true, opacity: 0.9 }));
  const neckPts = [];
  for (const sx of [-1, 1]) neckPts.push(new T.Vector3(sx * 0.17, -0.42, 0.03), new T.Vector3(sx * 0.2, -0.78, 0.05));
  neck.add(new T.LineSegments(keep(new T.BufferGeometry().setFromPoints(neckPts)), lineM));
  const ring = [];
  for (let i = 0; i <= 48; i++) { const a = (i / 48) * Math.PI * 2; ring.push(new T.Vector3(Math.cos(a) * 0.62, 0, Math.sin(a) * 0.62)); }
  const sh = new T.Line(keep(new T.BufferGeometry().setFromPoints(ring)), lineM); sh.scale.set(1, 1, 0.55); sh.position.set(0, -0.78, 0.05); neck.add(sh);

  let w = 0, h = 0, cx = 0, cy = 0, f = 1;
  function size() {
    w = stage.clientWidth; h = stage.clientHeight;
    if (!w || !h) return false;
    const headPx = w < 790 ? 100 : 148, dist = camera.position.distanceTo(HEAD);
    f = (headPx / 1.13) * dist;                       // pixels per unit at the head, times its distance
    cx = w / 2; cy = h - headPx * 1.12;               // the head sits at the bottom centre, shoulders inside the card
    camera.fov = 2 * Math.atan(h / 2 / f) * 180 / Math.PI;
    camera.aspect = w / h;
    camera.setViewOffset(w, h, 0, h / 2 - cy, w, h);
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    renderer.setSize(w, h, false);
    return true;
  }
  return {
    size,
    // the head angles that face a point of the stage
    aim(el) {
      const s = stage.getBoundingClientRect(), r = el.getBoundingClientRect();
      const dx = r.left + r.width / 2 - s.left - cx, dy = cy - (r.top + r.height / 2 - s.top);
      return { yaw: -Math.atan2(dx, w < 600 ? f / 3 : f / 3.6) * 0.8, pitch: Math.atan2(dy, f / 2) * 0.28 };
    },
    draw(p) { rig.rotation.y = p.yaw; rig.rotation.x = p.pitch; renderer.render(scene, camera); },
    destroy() { trash.forEach((o) => o.dispose()); renderer.dispose(); renderer.forceContextLoss(); renderer.domElement.remove(); },
  };
}

let head = null, building = false, loopId = 0, seenB = false, cur = 'sends', held = null, heldUntil = 0, dwell = 0, last = 0;
const pose = { yaw: 0, pitch: 0 };
const counted = new Set();
function face(k) {
  cur = k;
  wins.forEach((w) => w.classList.toggle('on', w.dataset.win === k));
  if (!reduce && !empty() && !counted.has(k)) { counted.add(k); countUp(winOf(k).querySelector('[data-n]')); }
}
function frame(t) {
  loopId = requestAnimationFrame(frame);
  const dt = Math.min(0.1, (t - (last || t)) / 1000); last = t;
  if (!held && t > heldUntil && !empty()) {
    dwell += dt;
    if (dwell > 2.4) { dwell = 0; face(ORDER[(ORDER.indexOf(cur) + 1) % ORDER.length]); }
  }
  const to = head.aim(winOf(cur)), k = 1 - Math.exp(-dt / 0.16);
  pose.yaw += (to.yaw - pose.yaw) * k; pose.pitch += (to.pitch - pose.pitch) * k;
  head.draw(pose);
}
const stillDraw = () => { if (head && head.size()) { Object.assign(pose, head.aim(winOf(cur))); head.draw(pose); } };
function runB() {
  cancelAnimationFrame(loopId); loopId = 0; last = 0;
  if (!head || !seenB) return;
  if (reduce) stillDraw(); else loopId = requestAnimationFrame(frame);
}
async function showB() {
  if (head || building || look() !== 'b') return;
  building = true;
  try {
    const T = await loadThree();
    if (look() === 'b' && !head) { head = makeHead(T); if (head.size()) Object.assign(pose, head.aim(winOf(cur))), head.draw(pose); }
  } catch (e) { console.warn('[numbers] no 3D head', e); }
  building = false; runB();
}
const stageIO = new IntersectionObserver((es) => {
  seenB = es[es.length - 1].isIntersecting;
  if (seenB) { showB(); face(cur); runB(); } else { cancelAnimationFrame(loopId); loopId = 0; }
}, { threshold: 0.2 });
new ResizeObserver(() => { if (head && head.size()) head.draw(pose); }).observe(stage);

for (const w of wins) {
  const hold = () => { held = w; face(w.dataset.win); if (reduce) stillDraw(); };
  const free = () => { if (held !== w) return; held = null; heldUntil = performance.now() + 1500; dwell = 0; };
  w.addEventListener('pointerenter', hold); w.addEventListener('focus', hold); w.addEventListener('click', hold);
  w.addEventListener('pointerleave', () => { if (document.activeElement !== w) free(); });
  w.addEventListener('blur', free);
}

/* ---- switching look or state replays the entrance ---- */
function reset() {
  stopCounts(); paint();
  phase = 'idle'; since = 0; seenT = null; moving = false; counted.clear(); cur = 'sends'; dwell = 0; held = null; heldUntil = 0;
  meter.style.transform = '';
  wins.forEach((w) => w.classList.toggle('on', w.dataset.win === cur));
  if (look() === 'b') releaseA();
  else if (head) { cancelAnimationFrame(loopId); head.destroy(); head = null; }
  leadIO.disconnect(); stageIO.disconnect(); leadSeen = seenB = false;
  if (look() === 'a') leadIO.observe(sec.querySelector('.nx-lead .card3d'));
  else stageIO.observe(stage);
}
addEventListener('mock:change', reset);
const start = () => setTimeout(reset, 0);
if (document.readyState === 'complete') start(); else addEventListener('DOMContentLoaded', start);
