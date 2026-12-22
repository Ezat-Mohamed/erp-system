/* =====================================================================
   شغل المندوب من غير نت
   • نسخة من آخر بيانات اتحملت بتتحفظ على الموبايل، عشان التطبيق يفتح والنت فاصل
   • الفواتير اللي بتتعمل والنت فاصل بتتحفظ في «صندوق الصادر» وتتبعت لوحدها أول ما النت يرجع
   ===================================================================== */
const key = (k, uid) => `off_${k}_${uid}`;
export const loadJSON = (k) => { try { const v = localStorage.getItem(k); return v ? JSON.parse(v) : null; } catch { return null; } };
export const saveJSON = (k, v) => { try { localStorage.setItem(k, JSON.stringify(v)); return true; } catch { return false; } };

export const isNetErr = (e) => {
  if (typeof navigator !== "undefined" && navigator.onLine === false) return true;
  const m = String(e?.message || e?.details || e || "");
  return /Failed to fetch|NetworkError|Load failed|network request failed|fetch failed|ERR_INTERNET|ERR_NETWORK|timed? ?out|Internet connection appears to be offline|network connection was lost|AuthRetryableFetchError|^TypeError:/i.test(m)
    || e?.name === "AuthRetryableFetchError" || e?.name === "TypeError";
};
// مرة ما السيرفر يدعم الفواتير الأوفلاين بنفتكر ده على الموبايل (عشان لو أول تحميل جه والنت ضعيف)
export const markOffReady = (uid) => saveJSON(`off_ready_${uid}`, 1);
export const isOffReady = (uid) => !!loadJSON(`off_ready_${uid}`);
// أي طلب ياخد أكتر من ms بنعتبره النت مش شغال (الفاتورة ليها رقم مرجعي فمش هتتكرر لو كانت وصلت)
export const withTimeout = (pr, ms = 20000) => Promise.race([pr, new Promise((_, rej) => setTimeout(() => rej(new Error("timeout")), ms))]);
export const newRef = () => (crypto?.randomUUID ? crypto.randomUUID() : "r" + Date.now().toString(36) + Math.random().toString(36).slice(2));

// الملف الشخصي (عشان التطبيق يعرف مين المندوب والنت فاصل)
export const saveProfile = (p) => saveJSON("off_profile", p);
export const cachedProfile = () => loadJSON("off_profile");

// آخر بيانات اتحملت. لو كبيرة على الموبايل بنقلل الفواتير القديمة
export function saveSnapshot(uid, d) {
  if (saveJSON(key("data", uid), { at: Date.now(), d })) return;
  const cut = Date.now() - 45 * 864e5;
  const small = { ...d, invoices: (d.invoices || []).filter((i) => new Date(i.date).getTime() > cut), returns: [], requests: (d.requests || []).slice(0, 50) };
  saveJSON(key("data", uid), { at: Date.now(), d: small });
}
export const loadSnapshot = (uid) => loadJSON(key("data", uid));

// صندوق الصادر
export const getOutbox = (uid) => loadJSON(key("outbox", uid)) || [];
export const setOutbox = (uid, list) => saveJSON(key("outbox", uid), list);

// خصم الفواتير اللي لسه مااتبعتتش من بضاعة العربية، عشان المندوب مايبيعش نفس البضاعة مرتين
export function applyOutbox(d, uid, list) {
  if (!d || !list?.length) return d;
  const van = { ...(d.vans?.[uid] || {}) };
  const pp = Object.fromEntries((d.products || []).map((p) => [p.id, p.pieces || 1]));
  list.forEach((o) => (o.args?.p_items || []).forEach((x) => {
    const pcs = Math.round((Number(x.qty) || 0) * (pp[x.pid] || 1)) + (Number(x.bonus) || 0) + (Number(x.tasting) || 0) + (Number(x.gift) || 0);
    van[x.pid] = Math.max(0, (Number(van[x.pid]) || 0) - pcs);
  }));
  return { ...d, vans: { ...d.vans, [uid]: van } };
}

// عند الخروج من حساب مكتب (أدمن/محاسب/...) نمسح النسخة من الجهاز
export const clearSnapshot = (uid) => { try { localStorage.removeItem(key("data", uid)); } catch { /* */ } };
