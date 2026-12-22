/* =====================================================================
   أدوات الموقع: GPS للمندوب، المسافات، روابط خرائط جوجل
   ===================================================================== */
import { useEffect, useRef, useState } from "react";

/* المسافة بالكيلومتر بين نقطتين */
export function distanceKm(a, b) {
  if (!a || !b || a.lat == null || b.lat == null) return null;
  const R = 6371, rad = (d) => (d * Math.PI) / 180;
  const dLat = rad(b.lat - a.lat), dLng = rad(b.lng - a.lng);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(h));
}
export function fmtDistance(km) {
  if (km == null) return "";
  return km < 1 ? `${Math.round(km * 1000)} متر` : `${km.toFixed(km < 10 ? 1 : 0)} كم`;
}

/* روابط خرائط جوجل */
export const directionsLink = (lat, lng) => `https://www.google.com/maps/dir/?api=1&destination=${lat},${lng}`;
export const placeLink = (lat, lng) => `https://www.google.com/maps/search/?api=1&query=${lat},${lng}`;

/* قراءة إحداثيات من نص: "30.05, 31.21" أو رابط خرائط جوجل */
export function parseCoords(text) {
  if (!text) return null;
  const t = String(text).trim();
  const pats = [/@(-?\d+\.\d+),\s*(-?\d+\.\d+)/, /[?&](?:q|query|destination|ll)=(-?\d+\.\d+),\s*(-?\d+\.\d+)/, /!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)/, /^(-?\d+(?:\.\d+)?)\s*[,،\s]\s*(-?\d+(?:\.\d+)?)$/];
  for (const re of pats) {
    const m = t.match(re);
    if (m) {
      const lat = Number(m[1]), lng = Number(m[2]);
      if (Math.abs(lat) <= 90 && Math.abs(lng) <= 180) return { lat, lng };
    }
  }
  return null;
}

const geoErr = (e) => e?.code === 1 ? "denied" : e?.code === 3 ? "timeout" : "error";
export const GEO_MSG = {
  denied: "الموقع مقفول للتطبيق. افتح إعدادات المتصفح ← إذن الموقع ← اسمح، وبعدين اعمل Refresh.",
  timeout: "الموبايل مقدرش يحدد مكانك. اتأكد إن الـ GPS شغال وجرب تاني.",
  error: "مقدرناش نحدد مكانك. اتأكد إن الـ GPS شغال وجرب تاني.",
  unsupported: "المتصفح ده مش بيدعم تحديد الموقع.",
};

/* تحديد المكان مرة واحدة (لتسجيل مكان عميل) */
export function getPosition() {
  return new Promise((resolve, reject) => {
    if (!navigator.geolocation) return reject("unsupported");
    navigator.geolocation.getCurrentPosition(
      (p) => resolve({ lat: p.coords.latitude, lng: p.coords.longitude, accuracy: p.coords.accuracy }),
      (e) => reject(geoErr(e)),
      { enableHighAccuracy: true, timeout: 20000, maximumAge: 15000 },
    );
  });
}

/* تتبع المندوب طول ما التطبيق مفتوح: بيبعت المكان كل دقيقة أو لما يتحرك 50 متر */
export function useTracking(enabled, send) {
  const [pos, setPos] = useState(null);
  const [status, setStatus] = useState("asking"); // asking | on | denied | timeout | error | unsupported
  const last = useRef({ t: 0, p: null });
  const sendRef = useRef(send);
  sendRef.current = send;
  useEffect(() => {
    if (!enabled) return;
    if (!navigator.geolocation) { setStatus("unsupported"); return; }
    const onPos = (p) => {
      const cur = { lat: p.coords.latitude, lng: p.coords.longitude, accuracy: p.coords.accuracy };
      setPos(cur); setStatus("on");
      const now = Date.now(), moved = distanceKm(last.current.p, cur);
      if (now - last.current.t > 60000 || moved == null || moved > 0.05) {
        last.current = { t: now, p: cur };
        sendRef.current?.(cur);
      }
    };
    const onErr = (e) => setStatus(geoErr(e));
    const id = navigator.geolocation.watchPosition(onPos, onErr, { enableHighAccuracy: true, maximumAge: 30000, timeout: 30000 });
    // ضمان إرسال كل دقيقة حتى لو المندوب واقف
    const tick = setInterval(() => { if (last.current.p && Date.now() - last.current.t > 60000) { last.current.t = Date.now(); sendRef.current?.(last.current.p); } }, 30000);
    return () => { navigator.geolocation.clearWatch(id); clearInterval(tick); };
  }, [enabled]);
  return { pos, status };
}
