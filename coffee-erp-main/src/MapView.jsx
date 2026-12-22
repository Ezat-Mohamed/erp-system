/* =====================================================================
   خريطة (Leaflet + OpenStreetMap) للمناديب والعملاء
   ===================================================================== */
import React, { useEffect, useRef } from "react";
import L from "leaflet";
import "leaflet/dist/leaflet.css";

const CAIRO = [30.045, 31.205];
const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));

/* markers: [{ id, lat, lng, kind: "rep" | "me" | "customer", color, label, popup (HTML) }]
   path: [[lat, lng], ...]  ·  focus: { lat, lng, zoom } */
export default function MapView({ markers = [], path = null, focus = null, height = 480, fitKey = "" }) {
  const box = useRef(null);
  const map = useRef(null);
  const layer = useRef(null);
  const fitted = useRef("");

  useEffect(() => {
    const m = L.map(box.current, { zoomControl: true, attributionControl: true }).setView(CAIRO, 12);
    L.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png", {
      maxZoom: 19,
      attribution: '&copy; <a href="https://www.openstreetmap.org/copyright" target="_blank">OpenStreetMap</a>',
    }).addTo(m);
    layer.current = L.layerGroup().addTo(m);
    map.current = m;
    const fix = setTimeout(() => m.invalidateSize(), 200);
    return () => { clearTimeout(fix); m.remove(); };
  }, []);

  useEffect(() => {
    const m = map.current, g = layer.current;
    if (!m || !g) return;
    g.clearLayers();
    const pts = [];
    markers.forEach((k) => {
      if (k.lat == null || k.lng == null) return;
      pts.push([k.lat, k.lng]);
      let mk;
      if (k.kind === "customer") {
        mk = L.circleMarker([k.lat, k.lng], { radius: 7, color: "#ffffff", weight: 2, fillColor: k.color || "#4A5F5D", fillOpacity: 0.95 });
      } else {
        const me = k.kind === "me";
        const html = `<div style="display:flex;flex-direction:column;align-items:center;transform:translateY(-6px)">
          <div style="background:${me ? "#0284c7" : (k.color || "#0B7A70")};color:#fff;font:700 12px IBM Plex Sans,IBM Plex Sans Arabic,Tahoma,sans-serif;padding:2px 8px;border-radius:999px;white-space:nowrap;box-shadow:0 1px 4px rgba(0,0,0,.35)">${esc(k.label || "")}</div>
          <div style="width:14px;height:14px;border-radius:50%;background:${me ? "#0284c7" : (k.color || "#0B7A70")};border:3px solid #fff;box-shadow:0 0 0 2px ${me ? "#0284c7" : (k.color || "#0B7A70")}55;margin-top:2px"></div></div>`;
        mk = L.marker([k.lat, k.lng], { icon: L.divIcon({ html, className: "", iconSize: [0, 0], iconAnchor: [0, 0] }), zIndexOffset: 1000 });
      }
      if (k.popup) mk.bindPopup(`<div dir="rtl" style="font:13px IBM Plex Sans,IBM Plex Sans Arabic,Tahoma,sans-serif;text-align:right;min-width:160px">${k.popup}</div>`);
      mk.addTo(g);
    });
    if (path && path.length > 1) {
      L.polyline(path, { color: "#096258", weight: 4, opacity: 0.8 }).addTo(g);
      L.circleMarker(path[0], { radius: 5, color: "#096258", fillColor: "#fff", fillOpacity: 1, weight: 3 }).bindTooltip("بداية اليوم").addTo(g);
      pts.push(...path);
    }
    if (focus) { m.setView([focus.lat, focus.lng], focus.zoom || 16); return; }
    if (fitted.current !== fitKey && pts.length) {
      fitted.current = fitKey;
      if (pts.length === 1) m.setView(pts[0], 15);
      else m.fitBounds(pts, { padding: [40, 40], maxZoom: 16 });
    }
  }, [markers, path, focus, fitKey]);

  return <div ref={box} style={{ height, width: "100%" }} className="rounded-xl overflow-hidden border border-stone-200 z-0 relative" />;
}

export { esc };
