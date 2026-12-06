import * as THREE from 'three';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { OBJLoader } from 'three/addons/loaders/OBJLoader.js';
import { STLLoader } from 'three/addons/loaders/STLLoader.js';
import { PLYLoader } from 'three/addons/loaders/PLYLoader.js';
import { USDLoader } from 'three/addons/loaders/USDLoader.js';
import { STLExporter } from 'three/addons/exporters/STLExporter.js';
import { GLTFExporter } from 'three/addons/exporters/GLTFExporter.js';
import { USDZExporter } from 'three/addons/exporters/USDZExporter.js';

const $ = (sel) => document.querySelector(sel);
const isIOS = /iP(hone|ad|od)/.test(navigator.userAgent) ||
  (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
const supportsQuickLook = document.createElement('a').relList.supports?.('ar') ?? false;

// ======================================================================
// Archivio locale (IndexedDB): i modelli restano sul dispositivo
// ======================================================================

const dbPromise = new Promise((resolve, reject) => {
  const req = indexedDB.open('lidar-3d', 1);
  req.onupgradeneeded = () => req.result.createObjectStore('models', { keyPath: 'id' });
  req.onsuccess = () => resolve(req.result);
  req.onerror = () => reject(req.error);
});

async function dbRun(mode, fn) {
  const db = await dbPromise;
  return new Promise((resolve, reject) => {
    const tx = db.transaction('models', mode);
    const req = fn(tx.objectStore('models'));
    tx.oncomplete = () => resolve(req?.result);
    tx.onerror = () => reject(tx.error);
    tx.onabort = () => reject(tx.error);
  });
}
const dbAll = () => dbRun('readonly', (s) => s.getAll());
const dbPut = (rec) => dbRun('readwrite', (s) => s.put(rec));
const dbDelete = (id) => dbRun('readwrite', (s) => s.delete(id));

// ======================================================================
// Utilità
// ======================================================================

function formatLength(m) {
  const a = Math.abs(m);
  if (a >= 1) return `${m.toFixed(2)} m`;
  if (a >= 0.01) return `${(m * 100).toFixed(1)} cm`;
  return `${(m * 1000).toFixed(1)} mm`;
}

let toastTimer;
function toast(msg, ms = 2800) {
  const el = $('#toast');
  el.textContent = msg;
  el.classList.remove('hidden');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => el.classList.add('hidden'), ms);
}

function openSheet(el) {
  $('#sheet-backdrop').classList.remove('hidden');
  el.classList.remove('hidden');
}
function closeSheets() {
  $('#sheet-backdrop').classList.add('hidden');
  document.querySelectorAll('.sheet').forEach((s) => s.classList.add('hidden'));
}
$('#sheet-backdrop').addEventListener('click', closeSheets);
document.querySelectorAll('[data-close]').forEach((b) => b.addEventListener('click', closeSheets));

function setLoading(on, text = 'Caricamento…') {
  $('#loading').classList.toggle('hidden', !on);
  $('#loading span').textContent = text;
}

const uid = () => (crypto.randomUUID ? crypto.randomUUID() : `${Date.now()}-${Math.random()}`);
const extOf = (name) => (name.split('.').pop() || '').toLowerCase();
const nextFrame = () => new Promise((r) => requestAnimationFrame(() => setTimeout(r, 0)));

// ======================================================================
// Libreria
// ======================================================================

const icons = { glb: '🧊', gltf: '🧊', obj: '🧊', usdz: '🍎', usdc: '🍎', usda: '🍎', usd: '🍎', stl: '🖨️', ply: '☁️' };

async function renderLibrary() {
  const list = $('#library');
  const models = (await dbAll()).sort((a, b) => b.date - a.date);
  list.innerHTML = '';
  for (const rec of models) {
    const li = document.createElement('li');
    const sizeMB = (rec.blob.size / 1048576).toFixed(1);
    li.innerHTML = `
      <span class="ico">${icons[rec.ext] || '🧊'}</span>
      <span class="info"><div class="name"></div>
        <div class="meta">${rec.ext.toUpperCase()} · ${sizeMB} MB · ${new Date(rec.date).toLocaleDateString('it-IT')}</div></span>
      <span class="muted">›</span>`;
    li.querySelector('.name').textContent = rec.name;
    li.addEventListener('click', () => openModel(rec));
    list.appendChild(li);
  }
  $('#empty').classList.toggle('hidden', models.length > 0);
  // Mostra le istruzioni anche dopo la lista quando ci sono pochi modelli
  if (models.length > 0 && models.length < 3) {
    $('#empty').classList.remove('hidden');
  }
}

$('#file-input').addEventListener('change', async (e) => {
  const file = e.target.files[0];
  e.target.value = '';
  if (!file) return;
  const ext = extOf(file.name);
  if (!['glb', 'gltf', 'obj', 'stl', 'ply', 'usdz', 'usdc', 'usda', 'usd'].includes(ext)) {
    toast('Formato non supportato. Usa GLB, OBJ, USDZ, STL o PLY.');
    return;
  }
  const rec = {
    id: uid(),
    name: file.name.replace(/\.[^.]+$/, ''),
    ext,
    date: Date.now(),
    blob: file,
    // STL di solito è in millimetri e con Z verso l'alto
    unit: ext === 'stl' ? 0.001 : 1,
    upright: ext === 'stl' ? 1 : 0,
    calib: 1,
    unitChecked: false,
  };
  try {
    await dbPut(rec);
  } catch {
    toast('Spazio insufficiente per salvare il modello: verrà solo visualizzato.');
  }
  openModel(rec);
});

// ======================================================================
// Scena 3D
// ======================================================================

const host = $('#canvas-host');
const renderer = new THREE.WebGLRenderer({ antialias: true, preserveDrawingBuffer: false });
renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
renderer.outputColorSpace = THREE.SRGBColorSpace;
renderer.toneMapping = THREE.ACESFilmicToneMapping;
host.appendChild(renderer.domElement);

const scene = new THREE.Scene();
scene.background = new THREE.Color(0x15181e);
const camera = new THREE.PerspectiveCamera(45, 1, 0.01, 1000);
const controls = new OrbitControls(camera, renderer.domElement);
controls.enableDamping = true;
controls.dampingFactor = 0.12;

scene.add(new THREE.HemisphereLight(0xffffff, 0x445566, 2.2));
const sun = new THREE.DirectionalLight(0xffffff, 1.6);
sun.position.set(3, 5, 4);
scene.add(sun);
const fill = new THREE.DirectionalLight(0xffffff, 0.6);
fill.position.set(-4, 2, -3);
scene.add(fill);

const grid = new THREE.GridHelper(1, 10, 0x3a4150, 0x262b35);
scene.add(grid);

/** Contenitore del modello: scala (unità × calibrazione), rotazione, appoggio a terra. */
const modelRoot = new THREE.Group();
scene.add(modelRoot);
/** Elementi grafici sovrapposti (misure, ingombro). */
const overlay = new THREE.Group();
overlay.renderOrder = 10;
scene.add(overlay);

const state = {
  rec: null,
  measuring: false,
  showBox: true,
  measurements: [], // { a: Vector3 (locale), b: Vector3 (locale) }
  pending: null, // Vector3 locale del primo punto
  diag: 1,
  usdzCache: null,
};

function resize() {
  const w = host.clientWidth || window.innerWidth;
  const h = host.clientHeight || window.innerHeight;
  renderer.setSize(w, h, false);
  camera.aspect = w / h;
  camera.updateProjectionMatrix();
}
window.addEventListener('resize', resize);

function clearObject(obj) {
  obj.traverse((o) => {
    o.geometry?.dispose?.();
    const mats = Array.isArray(o.material) ? o.material : o.material ? [o.material] : [];
    mats.forEach((m) => {
      Object.values(m).forEach((v) => v?.isTexture && v.dispose());
      m.dispose();
    });
  });
}

// ----------------------------------------------------------------------
// Caricamento file
// ----------------------------------------------------------------------

function defaultMaterial(geometry) {
  return new THREE.MeshStandardMaterial({
    color: geometry.hasAttribute('color') ? 0xffffff : 0xb9c3ce,
    vertexColors: geometry.hasAttribute('color'),
    roughness: 0.65,
    metalness: 0.05,
    side: THREE.DoubleSide,
  });
}

async function parseModel(rec) {
  const buffer = await rec.blob.arrayBuffer();
  switch (rec.ext) {
    case 'glb':
    case 'gltf': {
      const gltf = await new GLTFLoader().parseAsync(buffer, '');
      return gltf.scene;
    }
    case 'obj':
      return new OBJLoader().parse(new TextDecoder().decode(buffer));
    case 'stl': {
      const geometry = new STLLoader().parse(buffer);
      // Molti STL hanno normali nulle o sbagliate: le ricalcoliamo sempre.
      geometry.deleteAttribute('normal');
      geometry.computeVertexNormals();
      return new THREE.Mesh(geometry, defaultMaterial(geometry));
    }
    case 'ply': {
      const geometry = new PLYLoader().parse(buffer);
      if (geometry.index) {
        if (!geometry.hasAttribute('normal')) geometry.computeVertexNormals();
        return new THREE.Mesh(geometry, defaultMaterial(geometry));
      }
      // Nuvola di punti
      const material = new THREE.PointsMaterial({
        size: 2, sizeAttenuation: false,
        vertexColors: geometry.hasAttribute('color'),
        color: geometry.hasAttribute('color') ? 0xffffff : 0xb9c3ce,
      });
      return new THREE.Points(geometry, material);
    }
    default: {
      // USDZ / USDC / USDA
      const loader = new USDLoader();
      return new Promise((resolve, reject) => {
        let done = false;
        const group = loader.parse(buffer, '', (g) => { done = true; resolve(g); }, reject);
        setTimeout(() => { if (!done && group) resolve(group); }, 8000);
      });
    }
  }
}

async function openModel(rec) {
  state.rec = rec;
  state.measurements = [];
  state.pending = null;
  state.usdzCache = null;
  setMeasuring(false);
  $('#model-name').textContent = rec.name;
  $('#home').classList.add('hidden');
  $('#viewer').classList.remove('hidden');
  resize();
  setLoading(true);
  await nextFrame();

  clearObject(modelRoot);
  modelRoot.clear();
  try {
    const obj = await parseModel(rec);
    obj.traverse((o) => {
      const mats = Array.isArray(o.material) ? o.material : o.material ? [o.material] : [];
      mats.forEach((m) => { m.side = THREE.DoubleSide; });
    });
    modelRoot.add(obj);
  } catch (err) {
    console.error(err);
    setLoading(false);
    toast(`Impossibile aprire il file: ${err.message || err}`, 5000);
    showHome();
    return;
  }

  applyTransform();

  // Prima apertura: se il modello risulta enorme, probabilmente è in millimetri.
  if (!rec.unitChecked) {
    rec.unitChecked = true;
    const size = worldBox().getSize(new THREE.Vector3());
    if (rec.unit === 1 && Math.max(size.x, size.y, size.z) > 20) {
      rec.unit = 0.001;
      applyTransform();
      toast('Unità impostata su millimetri (modificabile da ⋯).', 4000);
    }
    saveRec();
  }

  frameCamera();
  setLoading(false);
  scheduleUsdz();
}

function showHome() {
  $('#viewer').classList.add('hidden');
  $('#home').classList.remove('hidden');
  state.rec = null;
  clearObject(modelRoot);
  modelRoot.clear();
  overlay.clear();
  $('#labels').innerHTML = '';
  renderLibrary();
}
$('#back').addEventListener('click', showHome);

function saveRec() {
  if (!state.rec) return;
  dbPut(state.rec).catch(() => {});
}

// ----------------------------------------------------------------------
// Trasformazioni, ingombro, inquadratura
// ----------------------------------------------------------------------

function worldBox() {
  modelRoot.updateMatrixWorld(true);
  return new THREE.Box3().setFromObject(modelRoot, true);
}

function applyTransform() {
  const rec = state.rec;
  modelRoot.position.set(0, 0, 0);
  modelRoot.rotation.set(-(Math.PI / 2) * (rec.upright % 4), 0, 0);
  modelRoot.scale.setScalar(rec.unit * rec.calib);
  const box = worldBox();
  if (box.isEmpty()) return;
  const center = box.getCenter(new THREE.Vector3());
  // Appoggia il modello sulla griglia, centrato
  modelRoot.position.set(-center.x, -box.min.y, -center.z);
  modelRoot.updateMatrixWorld(true);

  const size = box.getSize(new THREE.Vector3());
  state.diag = size.length() || 1;
  const gridSize = Math.max(size.x, size.z) * 1.6 || 1;
  grid.scale.setScalar(gridSize);

  updateDims(size);
  rebuildOverlay();
  state.usdzCache = null;
}

function updateDims(size) {
  $('#dims').innerHTML = `
    <div><b>${formatLength(size.x)}</b><span>Larghezza</span></div>
    <div><b>${formatLength(size.y)}</b><span>Altezza</span></div>
    <div><b>${formatLength(size.z)}</b><span>Profondità</span></div>`;
}

function frameCamera() {
  const box = worldBox();
  const size = box.getSize(new THREE.Vector3());
  const center = box.getCenter(new THREE.Vector3());
  const radius = Math.max(size.length() / 2, 0.01);
  // Usa il campo visivo più stretto (orizzontale su schermo verticale)
  const vHalf = THREE.MathUtils.degToRad(camera.fov / 2);
  const hHalf = Math.atan(Math.tan(vHalf) * camera.aspect);
  const dist = radius / Math.sin(Math.min(vHalf, hHalf)) * 1.15;
  camera.position.copy(center).add(new THREE.Vector3(0.9, 0.6, 1).normalize().multiplyScalar(dist));
  camera.near = dist / 200;
  camera.far = dist * 200;
  camera.updateProjectionMatrix();
  controls.target.copy(center);
  controls.update();
}

// ----------------------------------------------------------------------
// Sovrapposizioni: ingombro e misure
// ----------------------------------------------------------------------

const lineMaterial = (color) => new THREE.LineBasicMaterial({ color, depthTest: false, transparent: true });
const markerMaterial = new THREE.MeshBasicMaterial({ color: 0xffd43b, depthTest: false, transparent: true });

function rebuildOverlay() {
  overlay.traverse((o) => { if (o !== overlay) o.geometry?.dispose?.(); });
  overlay.clear();
  $('#labels').innerHTML = '';
  if (!state.rec) return;

  if (state.showBox) {
    const box = worldBox();
    const helper = new THREE.Box3Helper(box, 0x2fb8c6);
    helper.material.depthTest = false;
    helper.material.transparent = true;
    helper.renderOrder = 10;
    overlay.add(helper);
  }

  const r = state.diag * 0.008;
  const sphere = new THREE.SphereGeometry(r, 16, 12);
  const addMarker = (p) => {
    const m = new THREE.Mesh(sphere, markerMaterial);
    m.position.copy(p);
    m.renderOrder = 11;
    overlay.add(m);
  };

  state.measurements.forEach((m, i) => {
    const a = toWorld(m.a);
    const b = toWorld(m.b);
    addMarker(a);
    addMarker(b);
    const line = new THREE.Line(new THREE.BufferGeometry().setFromPoints([a, b]), lineMaterial(0xffd43b));
    line.renderOrder = 11;
    overlay.add(line);
    const label = document.createElement('div');
    label.className = 'label';
    label.textContent = formatLength(a.distanceTo(b));
    label.dataset.mid = JSON.stringify(a.clone().add(b).multiplyScalar(0.5).toArray());
    label.dataset.index = i;
    $('#labels').appendChild(label);
  });
  if (state.pending) addMarker(toWorld(state.pending));

  updateMeasurePanel();
}

const toWorld = (local) => modelRoot.localToWorld(local.clone());

const _v = new THREE.Vector3();
function positionLabels() {
  const w = host.clientWidth;
  const h = host.clientHeight;
  for (const el of $('#labels').children) {
    _v.fromArray(JSON.parse(el.dataset.mid)).project(camera);
    const visible = _v.z < 1;
    el.style.display = visible ? '' : 'none';
    el.style.left = `${(_v.x * 0.5 + 0.5) * w}px`;
    el.style.top = `${(-_v.y * 0.5 + 0.5) * h}px`;
  }
}

function updateMeasurePanel() {
  const hint = $('#measure-hint');
  if (!state.measuring) return;
  hint.textContent = state.pending
    ? 'Tocca il secondo punto'
    : state.measurements.length
      ? 'Tocca un altro punto per una nuova misura'
      : 'Tocca il primo punto sul modello';
  const list = $('#measure-list');
  list.innerHTML = '';
  state.measurements.forEach((m, i) => {
    const a = toWorld(m.a);
    const b = toWorld(m.b);
    const d = b.clone().sub(a);
    const li = document.createElement('li');
    li.innerHTML = `<span class="d">${formatLength(a.distanceTo(b))}
      <span class="xyz">Δx ${formatLength(Math.abs(d.x))} · Δy ${formatLength(Math.abs(d.y))} · Δz ${formatLength(Math.abs(d.z))}</span></span>
      <button aria-label="Elimina misura">✕</button>`;
    li.querySelector('button').addEventListener('click', () => {
      state.measurements.splice(i, 1);
      rebuildOverlay();
    });
    list.appendChild(li);
  });
}

function setMeasuring(on) {
  state.measuring = on;
  state.pending = null;
  $('#measure-btn').classList.toggle('active', on);
  $('#measure-btn').textContent = on ? '✓ Fine' : '📏 Misura';
  $('#measure-panel').classList.toggle('hidden', !on);
  if (state.rec) rebuildOverlay();
}

$('#measure-btn').addEventListener('click', () => setMeasuring(!state.measuring));
$('#box-btn').addEventListener('click', () => {
  state.showBox = !state.showBox;
  $('#box-btn').classList.toggle('active', state.showBox);
  $('#dims').classList.toggle('hidden', !state.showBox);
  rebuildOverlay();
});
$('#box-btn').classList.add('active');

// Tocco sul modello (distinto dal trascinamento per ruotare)
const raycaster = new THREE.Raycaster();
let down = null;
renderer.domElement.addEventListener('pointerdown', (e) => {
  down = e.isPrimary ? { x: e.clientX, y: e.clientY, t: performance.now() } : null;
});
renderer.domElement.addEventListener('pointerup', (e) => {
  if (!down || !state.measuring || !e.isPrimary) return;
  const moved = Math.hypot(e.clientX - down.x, e.clientY - down.y);
  const quick = performance.now() - down.t < 500;
  down = null;
  if (moved > 8 || !quick) return;

  const rect = renderer.domElement.getBoundingClientRect();
  const ndc = new THREE.Vector2(
    ((e.clientX - rect.left) / rect.width) * 2 - 1,
    -((e.clientY - rect.top) / rect.height) * 2 + 1,
  );
  raycaster.setFromCamera(ndc, camera);
  raycaster.params.Points.threshold = state.diag * 0.01;
  const hit = raycaster.intersectObject(modelRoot, true)[0];
  if (!hit) return;
  const local = modelRoot.worldToLocal(hit.point.clone());
  if (state.pending) {
    state.measurements.push({ a: state.pending, b: local });
    state.pending = null;
  } else {
    state.pending = local;
  }
  rebuildOverlay();
});

// ----------------------------------------------------------------------
// Menu impostazioni: unità, raddrizza, calibrazione
// ----------------------------------------------------------------------

$('#menu-btn').addEventListener('click', () => {
  $('#unit-select').value = String(state.rec.unit);
  $('#calibrate-btn').disabled = state.measurements.length === 0;
  $('#reset-scale-btn').disabled = state.rec.calib === 1;
  openSheet($('#menu-sheet'));
});

$('#unit-select').addEventListener('change', (e) => {
  state.rec.unit = Number(e.target.value);
  applyTransform();
  frameCamera();
  saveRec();
});

$('#upright-btn').addEventListener('click', () => {
  state.rec.upright = (state.rec.upright + 1) % 4;
  applyTransform();
  frameCamera();
  saveRec();
});

$('#calibrate-btn').addEventListener('click', () => {
  const m = state.measurements[state.measurements.length - 1];
  if (!m) return;
  const current = toWorld(m.a).distanceTo(toWorld(m.b));
  const input = prompt(
    `L'ultima misura è ${formatLength(current)}.\nQuanto misura davvero? (in cm)`,
    (current * 100).toFixed(1),
  );
  const real = parseFloat(String(input ?? '').replace(',', '.')) / 100;
  if (!(real > 0)) return;
  state.rec.calib *= real / current;
  applyTransform();
  frameCamera();
  saveRec();
  closeSheets();
  toast('Modello calibrato: tutte le misure sono state aggiornate.');
});

$('#reset-scale-btn').addEventListener('click', () => {
  state.rec.calib = 1;
  applyTransform();
  frameCamera();
  saveRec();
  closeSheets();
});

$('#rename-btn').addEventListener('click', () => {
  const name = prompt('Nuovo nome', state.rec.name);
  if (!name) return;
  state.rec.name = name.trim();
  $('#model-name').textContent = state.rec.name;
  saveRec();
  closeSheets();
});

$('#delete-btn').addEventListener('click', async () => {
  if (!confirm(`Eliminare "${state.rec.name}"?`)) return;
  await dbDelete(state.rec.id);
  closeSheets();
  showHome();
});

// ======================================================================
// Esportazione
// ======================================================================

/** Copia del modello in metri, Y in alto (come appare nel visualizzatore). */
function exportCopy({ standardMaterials = false } = {}) {
  modelRoot.updateMatrixWorld(true);
  const root = new THREE.Group();
  const copy = modelRoot.clone(true);
  root.add(copy);
  if (standardMaterials) {
    copy.traverse((o) => {
      if (!o.isMesh) return;
      const convert = (m) => {
        if (m.isMeshStandardMaterial) return m;
        return new THREE.MeshStandardMaterial({
          color: m.color ?? 0xb9c3ce,
          map: m.map ?? null,
          vertexColors: m.vertexColors ?? false,
          roughness: 0.7,
          metalness: 0,
        });
      };
      o.material = Array.isArray(o.material) ? o.material.map(convert) : convert(o.material);
    });
  }
  root.updateMatrixWorld(true);
  return root;
}

function exportSTL() {
  // metri → millimetri, Y-up → Z-up, appoggiato sul piano (z = 0) e centrato
  const root = new THREE.Group();
  const copy = exportCopy();
  root.add(copy);
  root.rotation.x = Math.PI / 2;
  root.scale.setScalar(1000);
  root.updateMatrixWorld(true);
  const box = new THREE.Box3().setFromObject(root, true);
  const c = box.getCenter(new THREE.Vector3());
  root.position.set(-c.x, -c.y, -box.min.z);
  root.updateMatrixWorld(true);

  let triangles = 0;
  root.traverse((o) => {
    if (o.isMesh) triangles += (o.geometry.index ? o.geometry.index.count : o.geometry.attributes.position.count) / 3;
  });
  if (!triangles) throw new Error('Il modello non ha superfici (es. nuvola di punti): impossibile creare un STL.');

  const data = new STLExporter().parse(root, { binary: true });
  return new Blob([data], { type: 'model/stl' });
}

async function exportGLB() {
  const data = await new GLTFExporter().parseAsync(exportCopy(), { binary: true });
  return new Blob([data], { type: 'model/gltf-binary' });
}

async function exportUSDZ() {
  const data = await new USDZExporter().parseAsync(exportCopy({ standardMaterials: true }), {
    quickLookCompatible: true,
  });
  return new Blob([data], { type: 'model/vnd.usdz+zip' });
}

$('#export-btn').addEventListener('click', () => openSheet($('#export-sheet')));

document.querySelectorAll('[data-export]').forEach((btn) => {
  btn.addEventListener('click', async () => {
    const kind = btn.dataset.export;
    closeSheets();
    setLoading(true, 'Esportazione…');
    await nextFrame();
    try {
      const blob = kind === 'stl' ? exportSTL() : kind === 'glb' ? await exportGLB() : await exportUSDZ();
      setLoading(false);
      offerFile(blob, `${state.rec.name}.${kind}`);
    } catch (err) {
      console.error(err);
      setLoading(false);
      toast(`Esportazione non riuscita: ${err.message || err}`, 5000);
    }
  });
});

/**
 * Mostra un foglio con il pulsante per salvare/condividere: il tocco dell'utente
 * è necessario perché Safari permetta la condivisione del file.
 */
function offerFile(blob, filename) {
  const file = new File([blob], filename, { type: blob.type || 'application/octet-stream' });
  const sheet = document.createElement('div');
  sheet.className = 'sheet';
  sheet.innerHTML = `<h3>File pronto</h3>
    <p class="muted" style="text-align:center;margin:4px 0"></p>
    <button class="btn wide primary" data-act="share">Salva / Condividi</button>
    <button class="btn wide ghost" data-act="close">Chiudi</button>`;
  sheet.querySelector('p').textContent = `${filename} · ${(blob.size / 1048576).toFixed(1)} MB`;
  const close = () => { sheet.remove(); $('#sheet-backdrop').classList.add('hidden'); };
  sheet.querySelector('[data-act=close]').addEventListener('click', close);
  sheet.querySelector('[data-act=share]').addEventListener('click', async () => {
    if (navigator.canShare?.({ files: [file] })) {
      try {
        await navigator.share({ files: [file], title: filename });
        close();
        return;
      } catch (err) {
        if (err.name === 'AbortError') return;
      }
    }
    const url = URL.createObjectURL(file);
    const a = document.createElement('a');
    a.href = url;
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 60000);
    close();
  });
  $('#sheet-backdrop').classList.remove('hidden');
  document.body.appendChild(sheet);
}

// ======================================================================
// Realtà aumentata (AR Quick Look su iPhone/iPad)
// ======================================================================

let usdzTimer;
function scheduleUsdz() {
  // Prepara il file in anticipo: Safari apre Quick Look solo se il tocco è immediato.
  if (!supportsQuickLook) return;
  clearTimeout(usdzTimer);
  usdzTimer = setTimeout(async () => {
    const rec = state.rec;
    if (!rec) return;
    try {
      const blob = await exportUSDZ();
      if (state.rec === rec) state.usdzCache = blob;
    } catch (err) {
      console.warn('USDZ non disponibile', err);
    }
  }, 600);
}

$('#ar-btn').addEventListener('click', async () => {
  if (!supportsQuickLook) {
    toast(isIOS ? 'Apri la pagina in Safari per la vista AR.' : 'La vista AR è disponibile su iPhone e iPad con Safari.', 4000);
    return;
  }
  if (!state.usdzCache) {
    setLoading(true, 'Preparazione AR…');
    try {
      state.usdzCache = await exportUSDZ();
    } catch (err) {
      setLoading(false);
      toast(`AR non disponibile: ${err.message || err}`, 4000);
      return;
    }
    setLoading(false);
    toast('Pronto: tocca di nuovo AR.');
    return;
  }
  const link = $('#ar-link');
  if (link.href) URL.revokeObjectURL(link.href);
  link.href = URL.createObjectURL(state.usdzCache);
  link.click();
});

// ======================================================================
// Ciclo di rendering
// ======================================================================

renderer.setAnimationLoop(() => {
  if (!state.rec) return;
  controls.update();
  renderer.render(scene, camera);
  positionLabels();
});

// Avvio
renderLibrary();

if ('serviceWorker' in navigator && location.protocol === 'https:') {
  navigator.serviceWorker.register('sw.js').catch(() => {});
}

// Per i test automatici
window.__app = { state, openModel, exportSTL, exportGLB, modelRoot, camera };
