import React, { lazy, Suspense } from "react";
import { createRoot } from "react-dom/client";
import "./index.css";
// نسخة واحدة من الكود بتطلع 3 مواقع حسب المتغيرات في Vercel:
//  • VITE_LANDING=true        → صفحة الموقع للعامة (الإعلانات وطلبات التواصل)
//  • VITE_VENDOR_CONSOLE=true → لوحة المزوّد (hacket) — نسختك إنت بس
//  • من غير الاتنين           → السيستم نفسه (نسخ الشركات)
const LANDING = import.meta.env.VITE_LANDING === "true";
const VENDOR = !LANDING && import.meta.env.VITE_VENDOR_CONSOLE === "true";
const Root = lazy(() => (LANDING ? import("./Landing.jsx") : VENDOR ? import("./Vendor.jsx") : import("./App.jsx")));
createRoot(document.getElementById("root")).render(<Suspense fallback={null}><Root /></Suspense>);
// التطبيق يفتح والنت فاصل (للمناديب)
if (!VENDOR && !LANDING && import.meta.env.PROD && "serviceWorker" in navigator) {
  window.addEventListener("load", () => navigator.serviceWorker.register("/sw.js").catch(() => {}));
}
