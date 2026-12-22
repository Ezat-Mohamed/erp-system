// حركة الموبايلات والخريطة مع السكرول، والأرقام اللي بتعدّ لحد قيمتها
export default function startMotion(root) {
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) return () => {};
  const cl = (x) => Math.min(1, Math.max(0, x)), els = [...root.querySelectorAll('[data-p]')], live = new Set(); let raf = 0;
  const tick = () => { live.forEach((el) => { const b = el.getBoundingClientRect(), vh = Math.min(window.innerHeight, 1100), x = cl((vh - b.top) / (vh * 0.5 + Math.min(b.height, vh) * 0.5)), p = 1 - Math.pow(1 - x, 2); el.style.setProperty('--p', p.toFixed(3)); el.style.setProperty('--g', cl((p - 0.72) / 0.28).toFixed(3)); }); raf = live.size ? requestAnimationFrame(tick) : 0; };
  const io = new IntersectionObserver((en) => { en.forEach((e) => { e.isIntersecting ? live.add(e.target) : live.delete(e.target); }); if (live.size && !raf) raf = requestAnimationFrame(tick); }); els.forEach((e) => io.observe(e));
  const nums = new IntersectionObserver((en) => en.forEach((e) => { if (!e.isIntersecting) return; nums.unobserve(e.target); const el = e.target, end = el.textContent, v = parseFloat(end.replace(/,/g, '')), dec = end.includes('.') ? 1 : 0, suf = end.includes('%') ? '%' : '', t0 = performance.now();
    const step = (t) => { const k = cl((t - t0) / 1100), x = v * (1 - Math.pow(1 - k, 4)); if (k < 1) { el.textContent = x.toLocaleString('en-US', { minimumFractionDigits: dec, maximumFractionDigits: dec }) + suf; requestAnimationFrame(step); } else el.textContent = end; }; requestAnimationFrame(step); }), { threshold: 0.6 });
  root.querySelectorAll('[data-count]').forEach((e) => nums.observe(e));
  return () => { cancelAnimationFrame(raf); io.disconnect(); nums.disconnect(); };
}
