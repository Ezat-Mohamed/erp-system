/* أدوات مشتركة بين شاشات لوحة المزوّد */
import { createClient } from "@supabase/supabase-js";
import { X } from "lucide-react";

export const card = "bg-white rounded-2xl shadow-sm border border-stone-200 p-4";
export const inp = "w-full border border-stone-300 rounded-lg px-3 py-2 bg-white text-stone-800 focus:outline-none focus:ring-2 focus:ring-brand-500";
export const btnP = "inline-flex items-center justify-center gap-2 bg-brand-700 hover:bg-brand-800 text-white font-semibold rounded-lg px-4 py-2 disabled:opacity-50";
export const btnS = "inline-flex items-center justify-center gap-2 bg-stone-100 hover:bg-stone-200 text-stone-800 rounded-lg px-3 py-2 disabled:opacity-50";
export const N = (v) => Number(v) || 0;
export const nf = (n, d = 0) => N(n).toLocaleString("en-US", { maximumFractionDigits: d });
export const money = (n) => nf(n) + " ج.م";
export const day = (iso) => (iso ? new Date(iso).toLocaleDateString("ar-EG-u-nu-latn", { day: "numeric", month: "short", year: "numeric" }) : "—");
export const ago = (iso) => { if (!iso) return "—"; const d = Math.floor((Date.now() - new Date(iso)) / 864e5); return d <= 0 ? "النهارده" : d === 1 ? "امبارح" : `من ${nf(d)} يوم`; };
export const toInputDate = (iso) => (iso ? new Date(iso).toISOString().slice(0, 10) : "");
export const daysLeft = (iso) => (iso ? Math.ceil((new Date(iso) - Date.now()) / 864e5) : null);
export const ROLE = { admin: "أدمن", rep: "مندوب", keeper: "مخزن", accountant: "محاسب", callcenter: "اتصال", hr: "موارد بشرية" };
const clients = {};
export const clientFor = (c) => (clients[c.id] ||= createClient(c.url, c.key, { auth: { persistSession: false, autoRefreshToken: false, storageKey: "vendor-" + c.id } }));
export async function call(c, secret, fn, args = {}) {
  const { data, error } = await clientFor(c).rpc(fn, { p_secret: secret, ...args });
  if (error) throw new Error(/not find|does not exist/.test(error.message) ? (fn === "vendor_status" ? "النسخة دي محتاجة ملف 12_vendor.sql يتشغل" : `${fn}: النسخة دي محتاجة آخر تحديث يتشغل`) : error.message);
  if (data?.error) throw new Error(data.error);
  return data;
}


export function Modal({ title, onClose, children, wide }) {
  return (
    <div className="fixed inset-0 z-50 bg-black/40 flex items-end sm:items-center justify-center sm:p-4" onClick={onClose}>
      <div className={"bg-white w-full rounded-t-2xl sm:rounded-2xl max-h-[92vh] overflow-y-auto p-5 " + (wide ? "sm:max-w-3xl" : "sm:max-w-lg")} onClick={(e) => e.stopPropagation()}>
        <div className="flex items-center justify-between mb-4"><h3 className="font-bold text-lg">{title}</h3><button onClick={onClose} className="p-1 rounded hover:bg-stone-100" aria-label="إغلاق"><X size={20} /></button></div>
        {children}
      </div>
    </div>
  );
}
export const Field = ({ label, hint, children }) => <label className="block mb-3"><span className="block text-sm text-stone-600 mb-1">{label}</span>{children}{hint && <span className="block text-xs text-stone-500 mt-1">{hint}</span>}</label>;


// كلمة سر سهلة القراية ومن غير حروف متشابهة (l و 1 و O و 0)
export function genPass(n = 10) {
  const a = "abcdefghjkmnpqrstuvwxyz23456789"; const r = new Uint32Array(n); crypto.getRandomValues(r);
  return Array.from(r, (x) => a[x % a.length]).join("");
}
