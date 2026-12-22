// مشهد أول الصفحة: 1,394 كرتونة بتتحول من عربية لأرقام وبعدين للوحة الإدارة
import * as T from "three";

export default function startScene(canvas, onFail) {
  let raf = 0;
  const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
  let r;
  try { r = new T.WebGLRenderer({ canvas, antialias: true, alpha: true }); } catch (e) { onFail(); return () => {}; }
  r.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
  r.outputEncoding = T.sRGBEncoding;
  r.shadowMap.enabled = true; r.shadowMap.type = T.PCFSoftShadowMap;
  const C = (hex) => new T.Color(hex).convertSRGBToLinear();
  const scene = new T.Scene();
  const cam = new T.PerspectiveCamera(28, 1, 1, 160);
  scene.add(new T.HemisphereLight(0xffffff, C(0xA9BDBA), 0.72));
  const sun = new T.DirectionalLight(0xffffff, 0.85); sun.position.set(-6, 13, 8); sun.castShadow = true;
  sun.shadow.mapSize.set(2048, 2048); sun.shadow.bias = -0.0006; sun.shadow.normalBias = 0.02; sun.shadow.radius = 5;
  Object.assign(sun.shadow.camera, { left: -9, right: 9, top: 9, bottom: -9, near: 1, far: 40 }); scene.add(sun);
  const rig = new T.Group(); scene.add(rig);
  const floor = new T.Mesh(new T.PlaneGeometry(80, 80), new T.ShadowMaterial({ color: C(0x0A2F2D), opacity: 0.2 }));
  floor.rotation.x = -Math.PI / 2; floor.receiveShadow = true; rig.add(floor);

  // ---- depth: a warehouse floor grid that fades out, and pale pallets far behind the data ----
  // both thin out under the text column (wide screens) or under the text block (phones)
  const D = { uRes: { value: new T.Vector2(1, 1) }, uWide: { value: 1 } }, clearText = 'uniform vec2 uRes; uniform float uWide; float veil(){ vec2 s = gl_FragCoord.xy / uRes; return mix(smoothstep(0.42, 0.56, s.y), 1.0 - smoothstep(0.5, 0.64, s.x), uWide); }';
  const gridM = new T.ShaderMaterial({ transparent: true, depthWrite: false, extensions: { derivatives: true }, uniforms: Object.assign({ c: { value: new T.Color(0x0B7A70) } }, D),
    vertexShader: 'varying vec2 p; void main(){ p = position.xy; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }',
    fragmentShader: clearText + 'uniform vec3 c; varying vec2 p; void main(){ vec2 g = p / 1.5, w = fwidth(g), l = 1.0 - smoothstep(w * 0.6, w * 1.6, abs(fract(g - 0.5) - 0.5)); float a = max(l.x, l.y) * 0.15 * (1.0 - smoothstep(4.0, 22.0, length(p))) * mix(0.22, 1.0, veil()); gl_FragColor = vec4(c, a); }' });
  const grid = new T.Mesh(new T.PlaneGeometry(60, 60), gridM); grid.rotation.x = -Math.PI / 2; grid.position.y = -0.01; grid.renderOrder = -1; rig.add(grid);
  const far = []; let fs = 41; const fr = () => { fs = (fs * 16807) % 2147483647; return fs / 2147483647; };
  for (let i = 0; i < 26; i++) { const row = i % 2, x = (Math.floor(i / 2) - 6) * 3.5 + row * 1.7, z = -9 - row * 6, u = 1.05, top = 1 + Math.floor(fr() * 4);
    for (let l = 0; l < top; l++) for (let k = 0; k < 4; k++) if (l < top - 1 || fr() > 0.35) far.push([x + (k % 2) * u, (l + 0.5) * u, z - Math.floor(k / 2) * u, row]); }
  far.sort((a, b) => a[3] - b[3]);
  const ghostM = new T.MeshLambertMaterial({ transparent: true });
  ghostM.onBeforeCompile = (s) => { Object.assign(s.uniforms, D); s.fragmentShader = s.fragmentShader.replace('#include <common>', '#include <common>\n' + clearText).replace('#include <encodings_fragment>', '#include <encodings_fragment>\ngl_FragColor.a = 0.55 * mix(0.1, 1.0, veil());'); };
  const ghosts = new T.InstancedMesh(new T.BoxGeometry(1.01, 1.01, 1.01), ghostM, far.length), gm = new T.Matrix4(), near = C(0xCFDFDB), away = C(0xDCE8E5);
  far.forEach(([x, y, z, row], i) => { ghosts.setMatrixAt(i, gm.makeTranslation(x, y, z)); ghosts.setColorAt(i, row ? away : near); }); ghosts.frustumCulled = false; rig.add(ghosts);

  // ---- 1,394 cartons: exactly what the demo company sold, one box per carton ----
  const N = 1394, P = 0.3, S = 0.285;
  const QTY = [294, 268, 238, 215, 199, 180];                    // sugar, tea, pasta, biscuits, oil, juice
  const REP = [509, 452, 433], TARGET = [365, 548, 456];         // sales share and monthly target, same unit
  const COST = 1087;                                             // 357,431 of 458,246
  let seed = 7; const rnd = () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647; };
  const shuffled = () => { const a = Array.from({ length: N }, (_, i) => i); for (let i = N - 1; i > 0; i--) { const j = Math.floor(rnd() * (i + 1)); [a[i], a[j]] = [a[j], a[i]]; } return a; };
  const stack = (out, ids, cx, cz, fx, fz, y0) => ids.forEach((id, k) => {
    const l = Math.floor(k / (fx * fz)), q = k % (fx * fz);
    out[id * 3] = cx + ((q % fx) - (fx - 1) / 2) * P; out[id * 3 + 1] = (y0 || 0) + (l + 0.5) * P; out[id * 3 + 2] = cz + (Math.floor(q / fx) - (fz - 1) / 2) * P;
  });
  const F = Array.from({ length: 5 }, () => new Float32Array(N * 3)), K = Array.from({ length: 5 }, () => new Float32Array(N * 3));
  const teal = [0x0B7A70, 0x0E8E82, 0x17998C, 0x0A6B62].map(C), ember = [0xEE4B23, 0xF25A33, 0xE2431C].map(C), soft = [0x7FCDC0, 0x8FD4C8, 0x74C4B6].map(C);
  const paint = (f, id, set) => { const c = set[Math.floor(rnd() * set.length)]; K[f][id * 3] = c.r; K[f][id * 3 + 1] = c.g; K[f][id * 3 + 2] = c.b; };
  // 0 truck
  const order = shuffled(); stack(F[0], order, 0.95, 0, 18, 8, 0.86);
  for (let i = 0; i < N; i++) paint(0, i, i % 9 === 0 ? soft : i % 83 === 0 ? ember : teal);
  // 1 products, largest on the right (RTL)
  const px = QTY.map((_, i) => (2.5 - i) * 1.42); let at = 0;
  QTY.forEach((n, i) => { const ids = Array.from({ length: n }, (_, k) => at + k); at += n; stack(F[1], ids, px[i], 0, 3, 6); ids.forEach((id) => paint(1, id, i === 0 ? ember : teal)); });
  // 2 reps against their target
  const rx = [2.75, 0, -2.75], o2 = shuffled(); at = 0;
  REP.forEach((n, i) => { const ids = o2.slice(at, at + n); at += n; stack(F[2], ids, rx[i], 0, 6, 6); ids.forEach((id) => paint(2, id, i === 0 ? ember : teal)); });
  // 3 cost and profit
  const o3 = shuffled(), gx = [2, -2];
  stack(F[3], o3.slice(0, COST), gx[0], 0, 9, 9); stack(F[3], o3.slice(COST), gx[1], 0, 9, 9);
  o3.forEach((id, k) => paint(3, id, k < COST ? teal : ember));
  // 4 the wall: 41 x 34 = 1,394 tiles of the real dashboard screenshot
  const WW = 8.4, WH = WW * 780 / 1200, cw = WW / 41, ch = WH / 34, WY = WH / 2 + 0.25, o4 = shuffled();
  const cell = new Float32Array(N * 2);
  o4.forEach((id, k) => { const c = k % 41, l = Math.floor(k / 41); F[4][id * 3] = (c + 0.5) * cw - WW / 2; F[4][id * 3 + 1] = WY - WH / 2 + (l + 0.5) * ch; F[4][id * 3 + 2] = 0; cell[id * 2] = c; cell[id * 2 + 1] = l; paint(4, id, teal); });

  const geo = new T.BoxGeometry(S, S, S); geo.setAttribute('aCell', new T.InstancedBufferAttribute(cell, 2));
  const U = { uDash: { value: null }, uMix: { value: 0 } };
  const mat = new T.MeshStandardMaterial({ roughness: 0.62, metalness: 0 });
  mat.onBeforeCompile = (s) => {
    Object.assign(s.uniforms, U);
    s.vertexShader = s.vertexShader.replace('#include <common>', '#include <common>\nattribute vec2 aCell; varying vec2 vDash; varying vec2 vQ; varying float vFront; varying float vSide;')
      .replace('#include <begin_vertex>', '#include <begin_vertex>\nvQ = uv; vDash = (aCell + uv) / vec2(41.0, 34.0); vFront = step(0.5, normal.z); vSide = abs(normal.x);');
    s.fragmentShader = s.fragmentShader.replace('#include <common>', '#include <common>\nuniform sampler2D uDash; uniform float uMix; varying vec2 vDash; varying vec2 vQ; varying float vFront; varying float vSide;')
      .replace('#include <color_fragment>', `#include <color_fragment>
        float edge = min(min(vQ.x, 1.0 - vQ.x), min(vQ.y, 1.0 - vQ.y));
        diffuseColor.rgb *= mix(0.62, 1.0, smoothstep(0.0, 0.07, edge));
        float tape = (1.0 - smoothstep(0.075, 0.095, abs(vQ.x - 0.5))) * (1.0 - vSide);
        diffuseColor.rgb = mix(diffuseColor.rgb, diffuseColor.rgb * 0.55 + 0.42, tape * 0.5);`)
      .replace('#include <encodings_fragment>', '#include <encodings_fragment>\nif (uMix > 0.0) gl_FragColor.rgb = mix(gl_FragColor.rgb, texture2D(uDash, vDash).rgb, uMix * vFront);');
  };
  const boxes = new T.InstancedMesh(geo, mat, N); boxes.castShadow = boxes.receiveShadow = true; boxes.frustumCulled = false;
  boxes.setColorAt(0, new T.Color()); rig.add(boxes);

  // ---- the truck itself ----
  const truck = new T.Group(); rig.add(truck);
  const M = (hex, o) => new T.MeshStandardMaterial(Object.assign({ color: C(hex), roughness: 0.45 }, o));
  const ink = M(0x11272A), cabM = M(0xF5F8F7, { roughness: 0.35 }), glass = M(0x0A2F2D, { roughness: 0.12, metalness: 0.3 }), red = M(0xEE4B23), hub = M(0xC2D1CE);
  const put = (g, m, x, y, z) => { const o = new T.Mesh(g, m); o.position.set(x, y, z); o.castShadow = o.receiveShadow = true; truck.add(o); return o; };
  put(new T.BoxGeometry(7.6, 0.16, 1.2), ink, 0.1, 0.56, 0);
  put(new T.BoxGeometry(5.62, 0.14, 2.56), ink, 0.95, 0.76, 0);
  [-1.27, 1.27].forEach((z) => put(new T.BoxGeometry(5.62, 0.34, 0.05), cabM, 0.95, 0.98, z));
  put(new T.BoxGeometry(0.06, 2.3, 2.5), cabM, -1.93, 1.95, 0);
  const side = new T.Shape(); [[-3.92, 0.5], [-3.92, 1.45], [-3.5, 2.55], [-3.3, 2.72], [-2.2, 2.72], [-2.1, 2.6], [-2.1, 0.5]].forEach(([x, y], i) => (i ? side.lineTo(x, y) : side.moveTo(x, y)));
  const cabG = new T.ExtrudeGeometry(side, { depth: 2.2, bevelEnabled: true, bevelSize: 0.07, bevelThickness: 0.07, bevelSegments: 4 }); cabG.translate(0, 0, -1.1);
  put(cabG, cabM, 0, 0, 0);
  const win = new T.Shape(); [[-3.62, 1.55], [-3.3, 2.42], [-2.5, 2.42], [-2.5, 1.55]].forEach(([x, y], i) => (i ? win.lineTo(x, y) : win.moveTo(x, y)));
  [1.175, -1.175].forEach((z) => { const w = put(new T.ShapeGeometry(win), glass, 0, 0, z); if (z < 0) w.material = Object.assign(glass.clone(), { side: T.DoubleSide }); w.castShadow = false; });
  const ws = put(new T.PlaneGeometry(1.95, 1.0), glass, -3.79, 2.02, 0); ws.rotation.set(0, -Math.PI / 2, 0); ws.rotateX(-0.365); ws.castShadow = false;
  put(new T.BoxGeometry(0.12, 0.26, 2.3), ink, -3.98, 0.62, 0);
  [-0.78, 0.78].forEach((z) => put(new T.BoxGeometry(0.06, 0.2, 0.34), red, -4.0, 1.02, z));
  const hs = [[[0, 0], [22, 0], [22, 100], [0, 100]], [[62, 0], [84, 0], [84, 100], [62, 100]], [[39, 39], [63, 39], [63, 61], [34, 61]]].map((p) => { const s = new T.Shape(); p.forEach(([x, y], i) => { const X = (x - 42) * 0.0046, Y = (50 - y) * 0.0046; i ? s.lineTo(X, Y) : s.moveTo(X, Y); }); return s; });
  const hm = put(new T.ShapeGeometry(hs), M(0x0B7A70, { side: T.DoubleSide }), -2.42, 1.18, 1.18); hm.castShadow = false;
  const wheels = []; [[-3, 1], [-3, -1], [0.9, 1], [0.9, -1], [2.5, 1], [2.5, -1]].forEach(([x, z]) => {
    const w = new T.Group(); w.position.set(x, 0.46, z * 1.02); const t = new T.Mesh(new T.CylinderGeometry(0.46, 0.46, 0.36, 28), ink), h = new T.Mesh(new T.CylinderGeometry(0.22, 0.22, 0.38, 20), hub);
    const b = new T.Mesh(new T.BoxGeometry(0.1, 0.39, 0.3), ink); [t, h, b].forEach((o) => { o.rotation.x = Math.PI / 2; o.castShadow = true; w.add(o); }); truck.add(w); wheels.push(w);
  });

  // ---- monthly-target frames around the reps' piles ----
  const rings = new T.Group(); rig.add(rings); const ringM = M(0x0A1719);
  TARGET.forEach((n, i) => { const y = n / 36 * P, a = 2.14, g = new T.Group(); g.position.set(rx[i], y, 0);
    [[a, 0.05, 0, a / 2], [a, 0.05, 0, -a / 2], [0.05, a, a / 2, 0], [0.05, a, -a / 2, 0]].forEach(([w, d, x, z]) => { const m = new T.Mesh(new T.BoxGeometry(w + (d > 1 ? 0 : 0.05), 0.05, d), ringM); m.position.set(x, 0, z); g.add(m); });
    [[-1, 1], [1, 1], [-1, -1], [1, -1]].forEach(([sx, sz]) => { const m = new T.Mesh(new T.BoxGeometry(0.03, y, 0.03), ringM); m.position.set(sx * a / 2, -y / 2, sz * a / 2); g.add(m); });
    rings.add(g); });

  // ---- the crisp dashboard that covers the wall once it has assembled ----
  let dashReady = false;
  // phones get the system's own phone view of the same dashboard, so its numbers stay readable
  const small = () => (stage0.clientWidth || 1440) <= 700, stage0 = canvas.parentElement, texs = {};
  const pickDash = () => { const k = small() ? 'm' : 'd'; if (texs.on === k) return; texs.on = k;
    const use = (t) => { U.uDash.value = t; sm.uniforms.t.value = t; dashReady = true; dirty = 3; };
    if (texs[k]) return use(texs[k]);
    new T.TextureLoader().load(k === 'm' ? '/landing/v5/dashm.webp' : '/landing/v5/dash.webp', (t) => { t.anisotropy = 16; texs[k] = t; if (texs.on === k) use(t); }); };
  const sm = new T.ShaderMaterial({ uniforms: { t: { value: null }, o: { value: 0 } }, transparent: true, depthTest: false, vertexShader: 'varying vec2 v; void main(){ v = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }', fragmentShader: 'uniform sampler2D t; uniform float o; varying vec2 v; void main(){ gl_FragColor = vec4(texture2D(t, v).rgb, o); }' });
  const sheet = new T.Mesh(new T.PlaneGeometry(WW, WH), sm); sheet.position.set(0, WY, 0.1); sheet.renderOrder = 5; rig.add(sheet); pickDash();

  // look-at, view direction, and the width x height each scene needs on screen
  const V = [
    { at: [-0.45, 1.75, 0], dir: [-0.42, 0.3, 1], need: [9.5, 5.4] },
    { at: [0, 2.55, 0], dir: [0.2, 0.3, 1], need: [8.9, 6.7] },
    { at: [0, 2.35, 0], dir: [-0.26, 0.34, 1], need: [8.9, 6.4] },
    { at: [0, 2.2, 0], dir: [0.3, 0.32, 1], need: [7.6, 6.2] },
    { at: [0, WY, 0], dir: [-0.16, 0.03, 1], need: [8.9, 6] },
  ].map((v) => ({ at: new T.Vector3(...v.at), dir: new T.Vector3(...v.dir).normalize(), need: v.need }));
  // where each number sits in the scene
  const A = { truck: [0.95, 0.95 + 10.6 * P + 0.3, 0] };
  QTY.forEach((n, i) => { A['q' + i] = [px[i], Math.ceil(n / 18) * P + 0.45, 0]; });
  REP.forEach((n, i) => { A['r' + i] = [rx[i], Math.max(n, TARGET[i]) / 36 * P + 0.75, 0]; });
  A.g0 = [gx[0], 14 * P + 0.6, 0]; A.g1 = [gx[1], 4 * P + 0.75, 0];

  const stage = canvas.parentElement, story = canvas.closest('section'), texts = [...story.querySelectorAll('[data-step] .txt')];
  const labs = [...stage.querySelectorAll('[data-lab]')].map((el) => ({ el, step: +el.dataset.step3, p: new T.Vector3(...A[el.dataset.lab]) }));
  let W = 1, H = 1, tx = 0, ty = 0, mx = 0, my = 0, on = true, dirty = 3, lastKey = '', t0 = performance.now();
  const cl = (x) => Math.min(1, Math.max(0, x)), ss = (x) => { x = cl(x); return x * x * (3 - 2 * x); }, io3 = (x) => (x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2);
  const jit = Float32Array.from({ length: N * 3 }, rnd);
  const size = () => { W = stage.clientWidth || 1; H = stage.clientHeight || 1; r.setSize(W, H, false); cam.aspect = W / H; r.getDrawingBufferSize(D.uRes.value); D.uWide.value = W > 900 ? 1 : 0; pickDash(); dirty = 3; };
  let cards = [], lastHero = '';
  const phase = () => {
    const mid = stage.getBoundingClientRect(), c = mid.top + mid.height / 2; cards = texts.map((e) => { const b = e.getBoundingClientRect(); return { top: b.top - mid.top, bottom: b.bottom - mid.top }; });
    // the small-screen headline has no card, so it leaves before it reaches the truck
    const hero = W > 900 ? '' : (1 - ss((mid.height - cards[0].bottom - 6) / (mid.height * 0.1))).toFixed(2); if (hero !== lastHero) { texts[0].style.opacity = lastHero = hero; texts[0].style.visibility = hero === '0.00' ? 'hidden' : ''; }
    const ys = texts.map((e) => { const b = e.getBoundingClientRect(); return W > 900 ? b.top + b.height / 2 - c : b.bottom + 14 - mid.bottom; });
    if (ys[0] >= -8) return 0;
    for (let i = 0; i < ys.length - 1; i++) if (ys[i + 1] > 0) return i + -ys[i] / (ys[i + 1] - ys[i]);
    return ys.length - 1;
  };
  const m4 = new T.Matrix4(), q = new T.Quaternion(), eu = new T.Euler(), v = new T.Vector3(), sc = new T.Vector3(), look = new T.Vector3(), dir = new T.Vector3();
  const place = (a, b, k, intro) => {
    const Fa = F[a], Fb = F[b], Ka = K[a], Kb = K[b], col = boxes.instanceColor.array, wa = a === 4 ? 1 : 0, wb = b === 4 ? 1 : 0;
    for (let i = 0; i < N; i++) {
      const j = i * 3, d = jit[j] * 0.35 + cl(Fb[j + 1] / 5.5) * 0.25, e = io3(cl((k * 1.6 - d) / 1)), arc = Math.sin(Math.PI * e);
      v.set(Fa[j] + (Fb[j] - Fa[j]) * e, Fa[j + 1] + (Fb[j + 1] - Fa[j + 1]) * e + arc * (0.8 + jit[j + 1] * 1.9), Fa[j + 2] + (Fb[j + 2] - Fa[j + 2]) * e + arc * (jit[j + 2] - 0.35) * 2.6);
      if (intro < 1) { const f = cl(intro * 1.7 - cl((Fa[j + 1] - 0.8) / 3.2) * 0.62 - jit[j] * 0.08), g = 1 - Math.pow(1 - f, 3); v.y += (1 - g) * (7 + jit[j + 1] * 5); }
      eu.set(arc * (jit[j] - 0.5) * 5, arc * (jit[j + 1] - 0.5) * 5, 0); q.setFromEuler(eu);
      const wv = wa + (wb - wa) * e; sc.set(1 + (cw / S - 1) * wv, 1 + (ch / S - 1) * wv, 1 - 0.45 * wv);
      m4.compose(v, q, sc); m4.toArray(boxes.instanceMatrix.array, i * 16);
      for (let c = 0; c < 3; c++) col[j + c] = (e < 0.5 ? Ka : Kb)[j + c];
    }
    boxes.instanceMatrix.needsUpdate = boxes.instanceColor.needsUpdate = true;
  };
  const draw = () => {
    const now = (performance.now() - t0) / 1000, ph = phase(), a = Math.min(4, Math.floor(ph)), b = Math.min(4, a + 1);
    let k = a === b ? 0 : cl((ph - a - (W > 900 ? 0.2 : 0.42)) / (W > 900 ? 0.6 : 0.53)); if (reduce) k = k < 0.5 ? 0 : 1;
    const intro = reduce ? 1 : cl(now / 2.4), at0 = a + k;
    mx += (tx - mx) * 0.06; my += (ty - my) * 0.06;
    const key = a + '|' + k.toFixed(4) + '|' + intro.toFixed(3);
    const idle = key === lastKey && Math.abs(tx - mx) + Math.abs(ty - my) < 0.002 && !(at0 < 1 && !reduce);
    if (idle && dirty <= 0) return; dirty--;
    if (key !== lastKey) { place(a, b, k, intro); lastKey = key; }
    // the truck unloads, then drives off
    const go = ss((at0 - 0.3) / 0.6); truck.visible = go < 1; truck.position.x = -go * go * 16; const roll = go * go * 16 / 0.46 + (reduce || at0 > 0 ? 0 : 0); wheels.forEach((w) => { w.rotation.z = roll; });
    truck.position.y = at0 < 1 && !reduce ? Math.sin(now * 2.2) * 0.008 : 0;
    rings.visible = at0 > 1.7 && at0 < 2.45; rings.scale.y = Math.max(0.001, at0 <= 2 ? ss((at0 - 1.7) / 0.3) : 1 - ss((at0 - 2) / 0.4));
    const wall = dashReady ? ss((at0 - 3.72) / 0.26) : 0; U.uMix.value = wall; sm.uniforms.o.value = dashReady ? ss((at0 - 3.97) / 0.03) : 0; sheet.visible = sm.uniforms.o.value > 0;
    floor.material.opacity = 0.2 - 0.08 * ss(at0 - 3);
    // camera: fit the scene into its part of the stage
    const wide = W > 900, right = Math.min(0.575, (W - 466) / W), reg = wide ? { x: (right + 0.035) / 2, y: (H + 84) / 2 / H, w: right - 0.035, h: (H - 110) / H * 0.86 } : { x: 0.5, y: Math.max(0.325, 0.19 + 118 / H) + 0.075 * ss(at0 - 3) * (H > 720 ? 1 : 0.3), w: 0.96, h: 0.38 };
    const A0 = V[a], B0 = V[b], c = ss(k), th = 2 * Math.tan(cam.fov * Math.PI / 360);
    const dist = (o) => Math.max(o.need[0] / (th * cam.aspect * reg.w), o.need[1] / (th * reg.h));
    look.lerpVectors(A0.at, B0.at, c); dir.lerpVectors(A0.dir, B0.dir, c).normalize();
    cam.position.copy(look).addScaledVector(dir, dist(A0) * (1 - c) + dist(B0) * c); cam.lookAt(look);
    cam.setViewOffset(W, H, (0.5 - reg.x) * W, (0.5 - reg.y) * H, W, H);
    rig.rotation.y = mx * 0.16 + (reduce ? 0 : Math.sin(now * 0.35) * 0.03 * (at0 < 1 ? 1 - at0 : 0)); rig.rotation.x = my * 0.03;
    rig.updateMatrixWorld(); cam.updateMatrixWorld(); r.render(scene, cam);
    labs.forEach((l) => { const o = l.step === 0 ? (intro < 1 ? 0 : 1 - ss(at0 / 0.15)) : 1 - ss((Math.abs(at0 - l.step) - 0.02) / 0.12);
      if (o <= 0) { l.el.style.opacity = 0; return; } v.copy(l.p).applyMatrix4(rig.matrixWorld).project(cam);
      const y = (1 - v.y) / 2 * H, hw = l.el.offsetWidth / 2 + 6, x = Math.min(W - hw, Math.max(hw, (v.x + 1) / 2 * W)), hh = l.el.offsetHeight;
      // on small screens a number steps aside before a rising card reaches it
      const clear = W > 900 ? 1 : cards.reduce((m, b, i) => (i && b.bottom > y - hh && b.top < H ? Math.min(m, cl((b.top - y - 6) / 36)) : m), 1);
      l.el.style.opacity = o * clear; l.el.style.transform = `translate(${x.toFixed(1)}px,${y.toFixed(1)}px) translate(-50%,-100%)`; });
  };
  const loop = () => { cancelAnimationFrame(raf); if (!on) return; draw(); raf = requestAnimationFrame(loop); };
  const move = (e) => { if (reduce || e.pointerType === 'touch') return; tx = e.clientX / window.innerWidth * 2 - 1; ty = e.clientY / window.innerHeight * 2 - 1; };
  window.addEventListener('pointermove', move);
  const ro = new ResizeObserver(size); ro.observe(stage); size();
  const io = new IntersectionObserver((en) => { on = en[en.length - 1].isIntersecting; if (on) loop(); }); io.observe(stage);
  loop();
  return () => { on = false; cancelAnimationFrame(raf); window.removeEventListener('pointermove', move); ro.disconnect(); io.disconnect(); r.dispose(); };
}
