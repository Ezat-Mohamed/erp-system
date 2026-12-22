import * as T from "three";
import { BLOCKS, PINS } from "./mapBlocks.js";

// ---- the delivery map: the blocks of the system's own map, raised into a small city ----
export default function startMap(canvas, onFail) {
  let raf = 0;
  const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches, box = canvas.parentElement;
  let r; try { r = new T.WebGLRenderer({ canvas, antialias: true, alpha: true }); } catch (e) { onFail(); return () => {}; }
  r.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2)); r.outputEncoding = T.sRGBEncoding; r.shadowMap.enabled = true; r.shadowMap.type = T.PCFSoftShadowMap;
  const C = (h) => new T.Color(h).convertSRGBToLinear(), cl = (x) => Math.min(1, Math.max(0, x)), ss = (x) => { x = cl(x); return x * x * (3 - 2 * x); };
  const M = (h, o) => new T.MeshStandardMaterial(Object.assign({ color: C(h), roughness: 0.7 }, o));
  const scene = new T.Scene(), cam = new T.PerspectiveCamera(26, 1, 10, 600), city = new T.Group(); scene.add(city);
  scene.add(new T.HemisphereLight(0xffffff, C(0x7FA39D), 0.62));
  const sun = new T.DirectionalLight(0xffffff, 0.8); sun.position.set(-46, 62, 26); sun.castShadow = true; sun.shadow.mapSize.set(2048, 2048); sun.shadow.bias = -0.0008; sun.shadow.normalBias = 0.05; sun.shadow.radius = 4;
  Object.assign(sun.shadow.camera, { left: -56, right: 56, top: 56, bottom: -56, near: 1, far: 190 }); scene.add(sun);
  // one unit is ten pixels of the map picture; x0,y0 is the corner of the part shown
  const GW = 78, GD = 78, R = 38.6, wx = (px) => px / 10 - GW / 2, wz = (py) => py / 10 - GD / 2, at = (x, y) => [wx(x * 2 - 265), wz(y * 2 - 50)];
  const U = { uP: { value: 0 }, uT: { value: 0 } };
  const slab = new T.Mesh(new T.CylinderGeometry(R, R - 0.6, 3.6, 128), M(0x3A978B, { roughness: 0.5 })); slab.position.y = -1.82; city.add(slab);
  const gm = new T.MeshStandardMaterial({ roughness: 0.95, color: C(0xDCE6E3) }), ground = new T.Mesh(new T.CircleGeometry(R, 128), gm); ground.rotation.x = -Math.PI / 2; ground.receiveShadow = true; city.add(ground);
  gm.onBeforeCompile = (s) => { Object.assign(s.uniforms, U); s.fragmentShader = s.fragmentShader.replace('#include <common>', '#include <common>\nuniform float uT;')
    .replace('#include <map_fragment>', '#include <map_fragment>\nfloat wet = smoothstep(0.12, 0.28, diffuseColor.b - diffuseColor.r); float wave = sin(vUv.y * 260.0 + sin(vUv.x * 170.0) * 1.6 - uT * 1.6) * sin(vUv.x * 300.0 + vUv.y * 60.0 + uT * 0.7);\ndiffuseColor.rgb = mix(diffuseColor.rgb, vec3(0.075, 0.36, 0.42) + 0.10 * smoothstep(0.55, 1.0, wave), wet);'); };
  let ready = false; gm.map = new T.TextureLoader().load('/landing/v5/mapbase.webp', () => { ready = true; dirty = 4; }); gm.map.encoding = T.sRGBEncoding; gm.map.anisotropy = 16;

  const P = PINS.map(([x, y]) => at(x - 18, y - 200)), road = [[361, 381], [354, 362], [340, 358], [329, 329], [315, 335]].map(([x, y]) => { const a = at(x, y); return new T.Vector3(a[0], 0.3, a[1]); });
  const curve = new T.CatmullRomCurve3(road, false, 'catmullrom', 0.12), way = curve.getSpacedPoints(60);
  // blocks: x, y, width, depth and kind (building or park) packed seven characters each
  const n36 = (s) => parseInt(s, 36), raw = BLOCKS.match(/.{7}/g).map((s) => [wx(n36(s.slice(0, 2))), wz(n36(s.slice(2, 4))), n36(s[4]) / 10, n36(s[5]) / 10, +s[6]])
    .filter((b) => P.every((p) => Math.hypot(p[0] - b[0], p[1] - b[1]) > 1.25) && way.every((p) => Math.hypot(p.x - b[0], p.z - b[1]) > 1.75));
  let seed = 23; const rnd = () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647; };
  const bg = new T.BoxGeometry(1, 1, 1); bg.translate(0, 0.5, 0);
  const far = Float32Array.from(raw, (b) => Math.min(1, Math.hypot(b[0] - road[4].x, b[1] - road[4].z) / 62)); bg.setAttribute('aFar', new T.InstancedBufferAttribute(far, 1));
  const grow = (s) => { Object.assign(s.uniforms, U); s.vertexShader = s.vertexShader.replace('#include <common>', '#include <common>\nattribute float aFar; uniform float uP; varying float vUp;')
    .replace('#include <begin_vertex>', '#include <begin_vertex>\nfloat gk = clamp(uP * 1.75 - aFar * 0.75, 0.0, 1.0); gk = 1.0 - pow(1.0 - gk, 3.0); transformed.y *= max(gk, 0.001); vUp = position.y;'); };
  const bm = new T.MeshStandardMaterial({ roughness: 0.8 }); bm.onBeforeCompile = (s) => { grow(s); s.fragmentShader = s.fragmentShader.replace('#include <common>', '#include <common>\nvarying float vUp;').replace('#include <color_fragment>', '#include <color_fragment>\ndiffuseColor.rgb *= mix(0.62, 1.0, smoothstep(0.0, 0.9, vUp));'); };
  const dm = new T.MeshDepthMaterial({ depthPacking: T.RGBADepthPacking }); dm.onBeforeCompile = grow;
  const town = new T.InstancedMesh(bg, bm, raw.length), m = new T.Matrix4(), q = new T.Quaternion().setFromAxisAngle(new T.Vector3(0, 1, 0), 14 * Math.PI / 180), tint = [0xF2F7F5, 0xE4EFEC, 0xD3E5E1, 0xBCD8D2].map(C), leaf = C(0x86C5A4);
  raw.forEach((b, i) => { const h = b[4] ? 0.35 : 0.9 + rnd() * 1.7 + (rnd() > 0.9 ? 1.9 : 0); m.compose(new T.Vector3(b[0], 0, b[1]), q, new T.Vector3(b[2] * 0.94, h, b[3] * 0.94)); town.setMatrixAt(i, m); town.setColorAt(i, b[4] ? leaf : tint[Math.floor(rnd() * 4)]); });
  town.castShadow = town.receiveShadow = true; town.customDepthMaterial = dm; town.frustumCulled = false; city.add(town);

  // customers: one pin per shop on the system's map
  const headG = new T.SphereGeometry(0.92, 20, 14), stemG = new T.ConeGeometry(0.7, 3, 16); stemG.rotateX(Math.PI); stemG.translate(0, 1.5, 0); headG.translate(0, 3.35, 0);
  const pm = M(0x0B7A70, { roughness: 0.4 }), dot = new T.SphereGeometry(0.4, 14, 10); dot.translate(0, 3.6, 0.72); const wm = M(0xffffff, { roughness: 0.5 });
  const parts = [[headG, pm], [stemG, pm], [dot, wm]].map(([g, mt]) => { const o = new T.InstancedMesh(g, mt, P.length); o.castShadow = true; o.frustumCulled = false; city.add(o); return o; });
  // Karim: his route today, his van and where he was last seen
  const em = M(0xEE4B23, { roughness: 0.45 }), tubeG = new T.TubeGeometry(curve, 120, 0.34, 8, false), tube = new T.Mesh(tubeG, em); city.add(tube); const tubeN = tubeG.index.count;
  const start = new T.Mesh(new T.CylinderGeometry(0.85, 0.85, 0.3, 28), em); start.position.copy(road[0]); city.add(start); const sin2 = new T.Mesh(new T.CylinderGeometry(0.45, 0.45, 0.36, 24), wm); sin2.position.copy(road[0]); city.add(sin2);
  const ringM = new T.MeshBasicMaterial({ color: 0xEE4B23, transparent: true, depthWrite: false }), ring = new T.Mesh(new T.RingGeometry(0.86, 1, 48), ringM); ring.rotation.x = -Math.PI / 2; ring.position.set(road[4].x, 0.25, road[4].z); city.add(ring);
  const van = new T.Group(); city.add(van); const vb = (w, h, d, x, y, mt) => { const o = new T.Mesh(new T.BoxGeometry(w, h, d), mt); o.position.set(0, y, x); o.castShadow = true; van.add(o); return o; };
  vb(1.7, 1.75, 2.5, -0.55, 1.45, em); vb(1.6, 1.25, 1.15, 1.35, 1.15, M(0xffffff)); vb(1.42, 0.55, 0.1, 1.94, 1.4, M(0x0A2F2D, { roughness: 0.15 }));
  const tyre = M(0x0A1719); [[-0.8, -1.1], [0.8, -1.1], [-0.8, 1.2], [0.8, 1.2]].forEach(([x, z]) => { const w = new T.Mesh(new T.CylinderGeometry(0.42, 0.42, 0.3, 18), tyre); w.rotation.z = Math.PI / 2; w.position.set(x, 0.42, z); van.add(w); });

  const tag = box.querySelector('[data-tag]'); let W = 1, H = 1, on = false, dirty = 4, yaw = 0, vy = 0, drag = null, p = reduce ? 1 : 0, t0 = performance.now(), run = 0, last = 0;
  const size = () => { W = canvas.clientWidth || 1; H = canvas.clientHeight || 1; r.setSize(W, H, false); cam.aspect = W / H; dirty = 4; };
  const v = new T.Vector3(), one = new T.Vector3(), qi = new T.Quaternion(), ahead = new T.Vector3();
  const pins = () => { P.forEach((a, i) => { const k = cl((p - 0.42 - (i % 9) * 0.03) / 0.26), s = k === 0 ? 0.001 : 1 + Math.pow(1 - k, 2) * -1 + Math.sin(k * Math.PI) * 0.18; m.compose(v.set(a[0], (1 - k) * 5, a[1]), qi, one.set(s, s, s)); parts.forEach((o) => o.setMatrixAt(i, m)); }); parts.forEach((o) => { o.instanceMatrix.needsUpdate = true; }); };
  const draw = (now) => {
    const dt = Math.min(0.05, (now - last) / 1000 || 0); last = now;
    if (!reduce) { const b = box.getBoundingClientRect(), vh = Math.min(window.innerHeight, 1100), x = cl((vh - b.top) / (vh * 0.45 + Math.min(b.height, vh) * 0.62)); p += (1 - Math.pow(1 - x, 2) - p) * 0.14; } else if (this.forceMap != null) p = this.forceMap;
    if (!drag) { yaw += vy; vy *= 0.94; }
    if (reduce && !dirty && !drag && Math.abs(vy) < 0.0005) return; if (dirty) dirty--;
    U.uP.value = cl((p - 0.12) / 0.75); U.uT.value = reduce ? 0 : (now - t0) / 1000; pins();
    // the van drives the route, waits at the customer, then starts the day again
    if (p > 0.88 && !reduce) run += dt; const cyc = run % 10, k = reduce ? 1 : p <= 0.88 && run === 0 ? 0 : ss(cyc / 5.6), u = Math.max(0.002, k);
    curve.getPointAt(Math.min(0.998, u), v); van.position.set(v.x, 0.1, v.z); curve.getTangentAt(Math.min(0.998, u), ahead); van.rotation.y = Math.atan2(ahead.x, ahead.z); const vs = ss((p - 0.6) / 0.2) * 1.12; van.scale.setScalar(Math.max(0.001, vs)); tubeG.setDrawRange(0, Math.floor(tubeN * u / 6) * 6); tube.visible = start.visible = sin2.visible = p > 0.55;
    const pul = reduce ? 0.6 : (now - t0) / 1600 % 1; ring.visible = k > 0.97 && p > 0.8; ring.scale.setScalar(1.6 + pul * 3.4); ringM.opacity = 1 - pul;
    // from straight above, down to street level
    const e = ss(p), a = 0.10 + e * 0.62 + yaw + (reduce ? 0 : Math.sin((now - t0) / 4200) * 0.05 * e), el = 1.5 - e * 0.72, need = 97, th = 2 * Math.tan(cam.fov * Math.PI / 360), D = Math.max(need / (th * cam.aspect), (need * Math.sin(el) + 5) / th) * 1.04;
    city.rotation.y = a; cam.position.set(0, Math.sin(el) * D, Math.cos(el) * D); cam.lookAt(0, -1.5 * e, 0); city.updateMatrixWorld(); cam.updateMatrixWorld(); r.render(scene, cam);
    v.set(van.position.x, 5.2, van.position.z).applyMatrix4(city.matrixWorld).project(cam); tag.style.opacity = ss((p - 0.78) / 0.12); tag.style.transform = `translate(${((v.x + 1) / 2 * W).toFixed(1)}px,${((1 - v.y) / 2 * H).toFixed(1)}px) translate(-50%,-100%)`;
    if (ready && canvas.style.opacity !== '1') canvas.style.opacity = '1';
  };
  const loop = (now) => { if (!on) return; draw(now || performance.now()); raf = requestAnimationFrame(loop); };
  const down = (e) => { drag = e.clientX; vy = 0; canvas.setPointerCapture(e.pointerId); canvas.style.cursor = 'grabbing'; }, move = (e) => { if (drag == null) return; vy = (e.clientX - drag) * 0.006; yaw += vy; drag = e.clientX; dirty = 2; }, up = () => { drag = null; canvas.style.cursor = 'grab'; };
  canvas.addEventListener('pointerdown', down); canvas.addEventListener('pointermove', move); ['pointerup', 'pointercancel'].forEach((k) => canvas.addEventListener(k, up));
  const ro = new ResizeObserver(size); ro.observe(canvas); size();
  const io = new IntersectionObserver((en) => { const s = en[en.length - 1].isIntersecting; cancelAnimationFrame(raf); on = s; if (on) loop(); }, { rootMargin: '80px' }); io.observe(box);
  return () => { on = false; cancelAnimationFrame(raf); ro.disconnect(); io.disconnect(); r.dispose(); };
}
