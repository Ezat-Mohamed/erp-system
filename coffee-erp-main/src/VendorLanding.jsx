/* =====================================================================
   لوحة المزوّد: تعديل صفحة الموقع + طلبات التواصل اللي جاية منها
   ===================================================================== */
import { useState, useEffect, useCallback, lazy, Suspense } from "react";
import { supabase as hub } from "./supabase.js";
import { DEFAULT_LANDING, mergeLanding, LANDING_ICONS, LEAD_STATUS } from "./landingDefaults.js";
import { Save, Loader2, Plus, Trash2, Eye, X, ExternalLink, RotateCcw, MessageCircle, Phone, Download, Search, ChevronUp, ChevronDown, Inbox } from "lucide-react";

const Landing = lazy(() => import("./Landing.jsx"));
const card = "bg-white rounded-2xl shadow-sm border border-stone-200 p-4";
const inp = "w-full border border-stone-300 rounded-lg px-3 py-2 bg-white text-stone-800 focus:outline-none focus:ring-2 focus:ring-brand-500";
const btnP = "inline-flex items-center justify-center gap-2 bg-brand-700 hover:bg-brand-800 text-white font-semibold rounded-lg px-4 py-2 disabled:opacity-50";
const btnS = "inline-flex items-center justify-center gap-2 bg-stone-100 hover:bg-stone-200 text-stone-800 rounded-lg px-3 py-2 disabled:opacity-50";
const dt = (iso) => new Date(iso).toLocaleString("ar-EG-u-nu-latn", { day: "numeric", month: "short", hour: "numeric", minute: "2-digit" });
const waLink = (n, text) => { let d = String(n || "").replace(/\D/g, ""); if (!d) return ""; if (d.startsWith("0")) d = "2" + d; return `https://wa.me/${d}${text ? `?text=${encodeURIComponent(text)}` : ""}`; };
const missing = (e) => /landing_|get_landing|does not exist|not find/.test(e?.message || "");
const NEED_SQL = "صفحة الموقع محتاجة تشغّل ملف landing.sql في مشروع Supabase بتاعك الأول";

function Field({ label, hint, children }) {
  return <label className="block mb-3"><span className="block text-sm font-semibold mb-1">{label}</span>{children}{hint && <span className="block text-xs text-stone-500 mt-1">{hint}</span>}</label>;
}
function Section({ title, children, open: o = false }) {
  const [open, setOpen] = useState(o);
  return (
    <div className={card}>
      <button className="w-full flex justify-between items-center font-bold" onClick={() => setOpen(!open)} aria-expanded={open}>{title}{open ? <ChevronUp size={18} /> : <ChevronDown size={18} />}</button>
      {open && <div className="mt-4">{children}</div>}
    </div>
  );
}
// محرر قايمة (مميزات، خطوات، أسئلة...)
function ListEditor({ items, onChange, blank, render, addLabel }) {
  const up = (i, v) => onChange(items.map((x, k) => (k === i ? { ...x, ...v } : x)));
  const move = (i, d) => { const n = [...items]; const j = i + d; if (j < 0 || j >= n.length) return; [n[i], n[j]] = [n[j], n[i]]; onChange(n); };
  return (
    <div className="space-y-3">
      {items.map((x, i) => (
        <div key={i} className="border border-stone-200 rounded-xl p-3 bg-stone-50">
          <div className="flex justify-end gap-1 mb-1">
            <button className="p-1 text-stone-500 hover:text-stone-800" aria-label="لفوق" title="لفوق" onClick={() => move(i, -1)}><ChevronUp size={16} /></button>
            <button className="p-1 text-stone-500 hover:text-stone-800" aria-label="لتحت" title="لتحت" onClick={() => move(i, 1)}><ChevronDown size={16} /></button>
            <button className="p-1 text-stone-400 hover:text-rose-600" aria-label="مسح" title="مسح" onClick={() => onChange(items.filter((_, k) => k !== i))}><Trash2 size={16} /></button>
          </div>
          {render(x, (v) => up(i, v))}
        </div>))}
      <button className={btnS + " text-sm"} onClick={() => onChange([...items, { ...blank }])}><Plus size={16} />{addLabel}</button>
    </div>
  );
}

export function LandingEditor() {
  const [c, setC] = useState(null);
  const [published, setPublished] = useState(true);
  const [err, setErr] = useState("");
  const [msg, setMsg] = useState("");
  const [busy, setBusy] = useState(false);
  const [preview, setPreview] = useState(false);
  const [dirty, setDirty] = useState(false);
  useEffect(() => {
    hub.from("landing_page").select("*").eq("id", 1).maybeSingle().then(({ data, error }) => {
      if (error) { setErr(missing(error) ? NEED_SQL : error.message); return; }
      setC(mergeLanding(data?.content)); setPublished(data?.published !== false);
    });
  }, []);
  useEffect(() => { const f = (e) => { if (dirty) { e.preventDefault(); e.returnValue = ""; } }; window.addEventListener("beforeunload", f); return () => window.removeEventListener("beforeunload", f); }, [dirty]);
  if (err) return <div className="text-sm bg-rose-50 text-rose-800 rounded-lg p-3">{err}</div>;
  if (!c) return <Loader2 className="animate-spin text-stone-400" />;
  const set = (patch) => { setC({ ...c, ...patch }); setDirty(true); setMsg(""); };
  const setIn = (k) => (patch) => set({ [k]: { ...c[k], ...patch } });
  const save = async (pub = published) => {
    setBusy(true); setErr(""); setMsg("");
    const { error } = await hub.from("landing_page").update({ content: c, published: pub, updated_at: new Date().toISOString() }).eq("id", 1);
    setBusy(false);
    if (error) { setErr(error.message); return; }
    setPublished(pub); setDirty(false); setMsg(pub ? "اتحفظ ✔ والتعديلات ظهرت على الموقع" : "اتحفظ ✔ (الصفحة مخفية دلوقتي)");
  };
  const t = (k, label, o = {}) => <Field label={label} hint={o.hint}>{o.area ? <textarea className={inp + " min-h-20"} value={c[k] || ""} onChange={(e) => set({ [k]: e.target.value })} /> : <input className={inp} dir={o.ltr ? "ltr" : undefined} value={c[k] || ""} onChange={(e) => set({ [k]: e.target.value })} placeholder={o.ph} />}</Field>;
  return (
    <div className="space-y-3 pb-24">
      <div className={card + " flex flex-wrap items-center gap-2"}>
        <div className="flex-1 min-w-48"><div className="font-bold">صفحة الموقع</div><div className="text-xs text-stone-500">{published ? "منشورة: أي حد معاه اللينك يشوفها" : "مخفية: الزوار بيشوفوا «الصفحة بتتجهز»"}</div></div>
        <button className={btnS} onClick={() => setPreview(true)}><Eye size={18} />معاينة</button>
        {c.siteUrl && <a className={btnS} href={c.siteUrl} target="_blank" rel="noopener noreferrer"><ExternalLink size={18} />افتح الموقع</a>}
        <button className={btnS} onClick={() => save(!published)} disabled={busy}>{published ? "اخفي الصفحة" : "انشر الصفحة"}</button>
      </div>

      <Section title="الاسم وبيانات التواصل" open>
        {t("brand", "اسم السيستم")}
        {t("tagline", "جملة قصيرة تحت الاسم")}
        <div className="grid sm:grid-cols-3 gap-3">{t("phone", "رقم التليفون", { ltr: true, ph: "01xxxxxxxxx" })}{t("whatsapp", "رقم الواتساب", { ltr: true, ph: "01xxxxxxxxx", hint: "لو فاضي بيستخدم رقم التليفون" })}{t("email", "الإيميل", { ltr: true })}</div>
        {t("siteUrl", "رابط الصفحة", { ltr: true, ph: "https://...vercel.app", hint: "بعد ما تعمل المشروع على Vercel، عشان زرار «افتح الموقع»" })}
      </Section>

      <Section title="أول الصفحة (العنوان الكبير)">
        <Field label="العنوان"><textarea className={inp} value={c.hero.title} onChange={(e) => setIn("hero")({ title: e.target.value })} /></Field>
        <Field label="الوصف"><textarea className={inp + " min-h-24"} value={c.hero.subtitle} onChange={(e) => setIn("hero")({ subtitle: e.target.value })} /></Field>
        <div className="grid sm:grid-cols-2 gap-3">
          <Field label="كلام الزرار"><input className={inp} value={c.hero.cta} onChange={(e) => setIn("hero")({ cta: e.target.value })} /></Field>
          <Field label="سطر صغير تحت الزرار"><input className={inp} value={c.hero.note} onChange={(e) => setIn("hero")({ note: e.target.value })} /></Field>
        </div>
      </Section>

      <Section title={`أرقام سريعة (${c.stats.length})`}>
        <ListEditor items={c.stats} onChange={(stats) => set({ stats })} blank={{ value: "", label: "" }} addLabel="رقم جديد"
          render={(x, up) => <div className="grid sm:grid-cols-3 gap-2"><input className={inp} value={x.value} onChange={(e) => up({ value: e.target.value })} placeholder="مثلاً: 50+" /><input className={inp + " sm:col-span-2"} value={x.label} onChange={(e) => up({ label: e.target.value })} placeholder="مثلاً: شركة شغالة على السيستم" /></div>} />
      </Section>

      <Section title={`المميزات (${c.features.length})`}>
        <ListEditor items={c.features} onChange={(features) => set({ features })} blank={{ icon: "sales", title: "", text: "" }} addLabel="ميزة جديدة"
          render={(x, up) => <>
            <div className="grid sm:grid-cols-3 gap-2 mb-2">
              <select className={inp} value={x.icon} onChange={(e) => up({ icon: e.target.value })} aria-label="الأيقونة">{Object.entries(LANDING_ICONS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
              <input className={inp + " sm:col-span-2"} value={x.title} onChange={(e) => up({ title: e.target.value })} placeholder="العنوان" />
            </div>
            <textarea className={inp} value={x.text} onChange={(e) => up({ text: e.target.value })} placeholder="الوصف" />
          </>} />
      </Section>

      <Section title={`إزاي نبدأ (${c.steps.length} خطوات)`}>
        <ListEditor items={c.steps} onChange={(steps) => set({ steps })} blank={{ title: "", text: "" }} addLabel="خطوة جديدة"
          render={(x, up) => <><input className={inp + " mb-2"} value={x.title} onChange={(e) => up({ title: e.target.value })} placeholder="العنوان" /><textarea className={inp} value={x.text} onChange={(e) => up({ text: e.target.value })} placeholder="الوصف" /></>} />
      </Section>

      <Section title={`الباقات والأسعار (${c.plans.length})`}>
        <p className="text-xs text-stone-500 mb-3">لو سبت السعر فاضي هيظهر «كلمنا للسعر». امسح كل الباقات لو مش عايز القسم ده يظهر.</p>
        <ListEditor items={c.plans} onChange={(plans) => set({ plans })} blank={{ name: "", price: "", period: "شهرياً", highlight: false, features: [] }} addLabel="باقة جديدة"
          render={(x, up) => <>
            <div className="grid sm:grid-cols-3 gap-2 mb-2">
              <input className={inp} value={x.name} onChange={(e) => up({ name: e.target.value })} placeholder="اسم الباقة" />
              <input className={inp} value={x.price} onChange={(e) => up({ price: e.target.value })} placeholder="السعر (مثلاً 1,500 ج.م)" />
              <input className={inp} value={x.period} onChange={(e) => up({ period: e.target.value })} placeholder="شهرياً" />
            </div>
            <textarea className={inp + " min-h-24 mb-2"} value={(x.features || []).join("\n")} onChange={(e) => up({ features: e.target.value.split("\n") })} placeholder="كل ميزة في سطر" />
            <label className="flex items-center gap-2 text-sm"><input type="checkbox" checked={!!x.highlight} onChange={(e) => up({ highlight: e.target.checked })} />مميزة («الأكتر طلباً»)</label>
          </>} />
      </Section>

      <Section title={`أسئلة بتتسأل كتير (${c.faq.length})`}>
        <ListEditor items={c.faq} onChange={(faq) => set({ faq })} blank={{ q: "", a: "" }} addLabel="سؤال جديد"
          render={(x, up) => <><input className={inp + " mb-2"} value={x.q} onChange={(e) => up({ q: e.target.value })} placeholder="السؤال" /><textarea className={inp} value={x.a} onChange={(e) => up({ a: e.target.value })} placeholder="الإجابة" /></>} />
      </Section>

      <Section title="جزء «تواصل معانا»">
        <Field label="العنوان"><input className={inp} value={c.contact.title} onChange={(e) => setIn("contact")({ title: e.target.value })} /></Field>
        <Field label="الوصف"><textarea className={inp} value={c.contact.subtitle} onChange={(e) => setIn("contact")({ subtitle: e.target.value })} /></Field>
        <Field label="الرسالة بعد ما الزائر يبعت"><input className={inp} value={c.contact.thanks} onChange={(e) => setIn("contact")({ thanks: e.target.value })} /></Field>
      </Section>

      <Section title="جوجل والإعلانات">
        <Field label="عنوان الصفحة في جوجل" hint="لو فاضي: اسم السيستم + الجملة القصيرة"><input className={inp} value={c.seo.title} onChange={(e) => setIn("seo")({ title: e.target.value })} /></Field>
        <Field label="وصف الصفحة في جوجل" hint="لو فاضي: وصف أول الصفحة"><textarea className={inp} value={c.seo.description} onChange={(e) => setIn("seo")({ description: e.target.value })} /></Field>
        <div className="grid sm:grid-cols-2 gap-3">
          <Field label="Meta (Facebook) Pixel ID" hint="أرقام بس، من Events Manager. بيسجل زيارة الصفحة و«Lead» لما حد يبعت"><input className={inp} dir="ltr" value={c.tracking.metaPixel} onChange={(e) => setIn("tracking")({ metaPixel: e.target.value.replace(/\D/g, "") })} placeholder="1234567890" /></Field>
          <Field label="Google Analytics (GA4) ID" hint="بيبدأ بـ G-"><input className={inp} dir="ltr" value={c.tracking.ga4} onChange={(e) => setIn("tracking")({ ga4: e.target.value.trim().toUpperCase() })} placeholder="G-XXXXXXX" /></Field>
        </div>
      </Section>

      <button className="text-sm text-stone-500 underline inline-flex items-center gap-1" onClick={() => { if (window.confirm("ترجّع كل الكلام للافتراضي؟ (مش هيتحفظ غير لما تدوس حفظ)")) { setC({ ...DEFAULT_LANDING, siteUrl: c.siteUrl, phone: c.phone, whatsapp: c.whatsapp, email: c.email }); setDirty(true); } }}><RotateCcw size={14} />رجّع الكلام الافتراضي</button>

      <div className="fixed bottom-0 inset-x-0 z-30 bg-white/95 backdrop-blur border-t border-stone-200">
        <div className="max-w-6xl mx-auto px-4 py-3 flex items-center gap-3">
          <div className="flex-1 text-sm">{err ? <span className="text-rose-700">{err}</span> : msg ? <span className="text-emerald-700">{msg}</span> : dirty ? <span className="text-brand-800">فيه تعديلات لسه ماتحفظتش</span> : <span className="text-stone-500">كل التعديلات محفوظة</span>}</div>
          <button className={btnS} onClick={() => setPreview(true)}><Eye size={18} /><span className="hidden sm:inline">معاينة</span></button>
          <button className={btnP} disabled={busy || !dirty} onClick={() => save()}>{busy ? <Loader2 size={18} className="animate-spin" /> : <Save size={18} />}حفظ ونشر</button>
        </div>
      </div>
      {preview && (
        <div className="fixed inset-0 z-50 bg-black/60 flex flex-col">
          <div className="bg-stone-900 text-white px-4 py-2 flex items-center gap-2 text-sm"><Eye size={16} />معاينة (قبل الحفظ)<button className="mr-auto p-1.5 rounded hover:bg-stone-800" aria-label="إغلاق" onClick={() => setPreview(false)}><X size={20} /></button></div>
          <div className="flex-1 overflow-y-auto bg-white"><Suspense fallback={<Loader2 className="animate-spin m-6" />}><Landing content={c} preview /></Suspense></div>
        </div>)}
    </div>
  );
}

export function useNewLeads() {
  const [n, setN] = useState(null);
  const load = useCallback(() => hub.from("landing_leads").select("id", { count: "exact", head: true }).eq("status", "new").then(({ count, error }) => setN(error ? null : count || 0)), []);
  useEffect(() => {
    load();
    const ch = hub.channel("leads-badge").on("postgres_changes", { event: "*", schema: "public", table: "landing_leads" }, load).subscribe();
    return () => { hub.removeChannel(ch); };
  }, [load]);
  return [n, load];
}

export function LeadsView({ onChange }) {
  const [rows, setRows] = useState(null);
  const [err, setErr] = useState("");
  const [f, setF] = useState({ q: "", status: "" });
  const [notes, setNotes] = useState({});
  const load = useCallback(async () => {
    const { data, error } = await hub.from("landing_leads").select("*").order("created_at", { ascending: false }).limit(1000);
    if (error) { setErr(missing(error) ? NEED_SQL : error.message); return; }
    setRows(data || []);
  }, []);
  useEffect(() => {
    load();
    const ch = hub.channel("leads-list").on("postgres_changes", { event: "*", schema: "public", table: "landing_leads" }, load).subscribe();
    return () => { hub.removeChannel(ch); };
  }, [load]);
  const upd = async (id, patch) => {
    setRows((r) => r.map((x) => (x.id === id ? { ...x, ...patch } : x)));
    const { error } = await hub.from("landing_leads").update({ ...patch, updated_at: new Date().toISOString() }).eq("id", id);
    if (error) { setErr(error.message); load(); } else onChange?.();
  };
  const del = async (id) => { if (!window.confirm("تمسح الطلب ده؟")) return; await hub.from("landing_leads").delete().eq("id", id); load(); onChange?.(); };
  if (err) return <div className="text-sm bg-rose-50 text-rose-800 rounded-lg p-3">{err}</div>;
  if (!rows) return <Loader2 className="animate-spin text-stone-400" />;
  const q = f.q.trim();
  const list = rows.filter((r) => (!f.status || r.status === f.status) && (!q || `${r.name} ${r.company || ""} ${r.phone} ${r.city || ""}`.includes(q)));
  const counts = Object.fromEntries(Object.keys(LEAD_STATUS).map((k) => [k, rows.filter((r) => r.status === k).length]));
  const csv = () => {
    const head = ["التاريخ", "الاسم", "الشركة", "الموبايل", "المدينة", "المناديب", "الرسالة", "المصدر", "الحالة", "ملاحظات"];
    const esc = (v) => { let s = String(v ?? ""); if (/^[=+\-@\t\r\n＝＋－＠]/.test(s)) s = "'" + s; return `"${s.replace(/"/g, '""')}"`; };
    const body = list.map((r) => [new Date(r.created_at).toISOString().slice(0, 16).replace("T", " "), r.name, r.company, r.phone, r.city, r.reps, r.message, r.source, LEAD_STATUS[r.status]?.[0], r.notes].map(esc).join(","));
    const a = document.createElement("a"); a.href = URL.createObjectURL(new Blob(["﻿" + [head.map(esc).join(","), ...body].join("\n")], { type: "text/csv" }));
    a.download = `leads-${new Date().toISOString().slice(0, 10)}.csv`; document.body.appendChild(a); a.click(); a.remove();
  };
  return (
    <div className="space-y-3">
      <div className="grid grid-cols-2 sm:grid-cols-5 gap-2">{Object.entries(LEAD_STATUS).map(([k, [l, cls]]) => (
        <button key={k} onClick={() => setF({ ...f, status: f.status === k ? "" : k })} aria-pressed={f.status === k}
          className={card + " !p-3 text-right " + (f.status === k ? "ring-2 ring-brand-500" : "")}><div className={"inline-block text-xs rounded-full px-2 py-0.5 mb-1 " + cls}>{l}</div><div className="text-2xl font-bold">{counts[k]}</div></button>))}</div>
      <div className="flex flex-wrap gap-2">
        <div className="relative flex-1 min-w-48"><Search size={16} className="absolute right-3 top-3 text-stone-400" /><input className={inp + " pr-9"} value={f.q} onChange={(e) => setF({ ...f, q: e.target.value })} placeholder="دوّر بالاسم أو الشركة أو الرقم" /></div>
        <button className={btnS} onClick={csv} disabled={!list.length}><Download size={18} />Excel</button>
      </div>
      {list.length === 0 ? <div className={card + " text-center text-stone-500 py-10"}><Inbox size={36} className="mx-auto text-stone-300 mb-2" />{rows.length ? "مفيش طلبات بالفلتر ده" : "لسه مفيش طلبات. أول ما حد يبعت من الموقع هيظهر هنا على طول."}</div> : list.map((r) => (
        <div key={r.id} className={card + (r.status === "new" ? " border-sky-300" : "")}>
          <div className="flex flex-wrap items-start gap-2">
            <div className="flex-1 min-w-0">
              <div className="font-bold">{r.name}{r.company && <span className="font-normal text-stone-500"> • {r.company}</span>}</div>
              <div className="text-xs text-stone-500">{dt(r.created_at)}{r.city ? ` • ${r.city}` : ""}{r.reps ? ` • ${r.reps} مندوب` : ""}{r.source ? ` • من: ${r.source}` : ""}</div>
            </div>
            <select className={"text-sm rounded-full px-2 py-1 border-0 " + LEAD_STATUS[r.status][1]} value={r.status} onChange={(e) => upd(r.id, { status: e.target.value })} aria-label="الحالة">
              {Object.entries(LEAD_STATUS).map(([k, [l]]) => <option key={k} value={k}>{l}</option>)}</select>
          </div>
          {r.message && <p className="text-sm bg-stone-50 rounded-lg p-2 mt-2 whitespace-pre-wrap">{r.message}</p>}
          <div className="flex flex-wrap gap-2 mt-3">
            <a className={btnS + " !py-1.5 text-sm !bg-emerald-50 !text-emerald-800 hover:!bg-emerald-100"} href={waLink(r.phone, `أهلاً ${r.name}، معاك فريق السيستم. وصلنا طلبك من الموقع`)} target="_blank" rel="noopener noreferrer" onClick={() => r.status === "new" && upd(r.id, { status: "contacted" })}><MessageCircle size={16} />واتساب</a>
            <a className={btnS + " !py-1.5 text-sm"} href={`tel:${r.phone}`} onClick={() => r.status === "new" && upd(r.id, { status: "contacted" })}><Phone size={16} /><span dir="ltr">{r.phone}</span></a>
            <button className="mr-auto p-1.5 text-stone-400 hover:text-rose-600" aria-label="مسح" title="مسح" onClick={() => del(r.id)}><Trash2 size={16} /></button>
          </div>
          <div className="flex gap-2 mt-2">
            <input className={inp + " !py-1.5 text-sm"} value={notes[r.id] ?? r.notes ?? ""} onChange={(e) => setNotes({ ...notes, [r.id]: e.target.value })} placeholder="ملاحظاتك (مثلاً: هيكلمنا الأحد)" aria-label="ملاحظات" />
            {notes[r.id] != null && notes[r.id] !== (r.notes || "") && <button className={btnP + " !py-1.5 text-sm"} onClick={async () => { await upd(r.id, { notes: notes[r.id] }); setNotes((n) => { const x = { ...n }; delete x[r.id]; return x; }); }}><Save size={16} />حفظ</button>}
          </div>
        </div>))}
      <p className="text-xs text-stone-500">لما تدوس واتساب أو اتصال على طلب جديد، حالته بتبقى «اتكلمنا» لوحدها.</p>
    </div>
  );
}

