/* =====================================================================
   صفحة الموقع للعامة (Landing): بتشتغل في نسخة VITE_LANDING=true بس
   المحتوى بيتقري من مشروعك (get_landing) وبتعدّله من لوحة المزوّد
   ===================================================================== */
import { useEffect, useMemo, useState } from "react";
import { supabase } from "./supabase.js";
import { HacketErpLogo, PoweredBy } from "./HacketLogo.jsx";
import Showcase from "./LandingShowcase.jsx";
import { DEFAULT_LANDING, mergeLanding, REPS_OPTIONS } from "./landingDefaults.js";
import {
  Globe, Receipt, Truck, HandCoins, BarChart3, Users, MapPin, WifiOff, ShieldCheck, PhoneCall, Wallet, MessageCircle, Phone, Mail,
  CheckCircle, ChevronDown, Loader2, Send, Smartphone, Rocket, FileSpreadsheet, Timer, Zap, Languages, Warehouse, Calculator, LayoutDashboard, Menu, X,
} from "lucide-react";

const ICONS = { sales: Receipt, van: Truck, cash: HandCoins, chart: BarChart3, users: Users, map: MapPin, offline: WifiOff, shield: ShieldCheck, phone: PhoneCall, wallet: Wallet };
const waLink = (n, text) => { let d = String(n || "").replace(/\D/g, ""); if (!d) return ""; if (d.startsWith("0")) d = "2" + d; return `https://wa.me/${d}${text ? `?text=${encodeURIComponent(text)}` : ""}`; };
const inp = "w-full border border-stone-300 rounded-xl px-4 py-3 bg-white text-stone-800 focus:outline-none focus:ring-2 focus:ring-brand-500 placeholder:text-stone-400";

// بكسل فيسبوك وجوجل أناليتكس (لو حاطط الـ ID من اللوحة)
function useTracking(t) {
  useEffect(() => {
    const px = String(t?.metaPixel || "").trim(), ga = String(t?.ga4 || "").trim().toUpperCase();
    if (/^\d{6,20}$/.test(px) && !window.fbq) {
      /* eslint-disable */
      !function (f, b, e, v, n, t, s) { if (f.fbq) return; n = f.fbq = function () { n.callMethod ? n.callMethod.apply(n, arguments) : n.queue.push(arguments); }; if (!f._fbq) f._fbq = n; n.push = n; n.loaded = !0; n.version = "2.0"; n.queue = []; t = b.createElement(e); t.async = !0; t.src = v; s = b.getElementsByTagName(e)[0]; s.parentNode.insertBefore(t, s); }(window, document, "script", "https://connect.facebook.net/en_US/fbevents.js");
      /* eslint-enable */
      window.fbq("init", px); window.fbq("track", "PageView");
    }
    if (/^G-[A-Z0-9]{4,15}$/.test(ga) && !window.gtag) {
      const s = document.createElement("script"); s.async = true; s.src = `https://www.googletagmanager.com/gtag/js?id=${ga}`; document.head.appendChild(s);
      window.dataLayer = window.dataLayer || []; window.gtag = function () { window.dataLayer.push(arguments); }; window.gtag("js", new Date()); window.gtag("config", ga);
    }
  }, [t?.metaPixel, t?.ga4]);
}

export default function Landing({ content: forced, preview = false }) {
  const [saved, setSaved] = useState(forced ? null : undefined);
  useEffect(() => {
    if (forced || !supabase) return;
    supabase.rpc("get_landing").then(({ data, error }) => setSaved(error ? null : data === null ? false : data)).catch(() => setSaved(null));
  }, [forced]);
  const c = useMemo(() => mergeLanding(forced || saved || {}), [forced, saved]);
  useTracking(preview ? null : c.tracking);
  useEffect(() => {
    if (preview) return;
    document.title = c.seo?.title || `${c.brand} — ${c.tagline}`;
    let m = document.querySelector('meta[name="description"]');
    if (!m) { m = document.createElement("meta"); m.name = "description"; document.head.appendChild(m); }
    m.content = c.seo?.description || c.hero.subtitle;
  }, [c, preview]);
  const [menu, setMenu] = useState(false);

  if (saved === undefined) return <div className="min-h-screen bg-stone-950 flex items-center justify-center"><Loader2 className="animate-spin text-brand-500" size={32} /></div>;
  if (saved === false && !preview) return (
    <div dir="rtl" className="min-h-screen bg-stone-950 text-white flex items-center justify-center p-6 text-center">
      <div><HacketErpLogo height={36} tone="dark" className="mx-auto mb-5" /><h1 className="sr-only">{DEFAULT_LANDING.brand}</h1><p className="text-stone-400">الصفحة بتتجهز، ارجعلنا قريب.</p></div>
    </div>);

  const wa = waLink(c.whatsapp || c.phone, `أهلاً، عايز أعرف أكتر عن ${c.brand}`);
  const nav = [["#features", "المميزات"], ["#tour", "جولة"], ["#how", "إزاي نبدأ"], ...(c.plans?.length ? [["#plans", "الباقات"]] : []), ...(c.faq?.length ? [["#faq", "أسئلة"]] : [])];
  return (
    <div dir="rtl" lang="ar" className="min-h-screen bg-[#F5F8F7] text-stone-800 scroll-smooth">
      {/* الهيدر */}
      <header className={(preview ? "relative" : "sticky top-0") + " z-40 bg-stone-950/90 backdrop-blur border-b border-white/5"}>
        <div className="max-w-6xl mx-auto px-4 h-16 flex items-center gap-3">
          <a href="#top" className="flex items-center min-w-0" aria-label={c.brand}><HacketErpLogo height={24} tone="dark" /></a>
          <nav className="hidden md:flex items-center gap-6 mr-auto text-sm text-stone-300">{nav.map(([h, l]) => <a key={h} href={h} className="hover:text-white">{l}</a>)}</nav>
          <a href="#contact" className="hidden md:inline-flex mr-6 bg-brand-600 hover:bg-brand-500 text-white font-semibold rounded-xl px-4 py-2 text-sm">{c.hero.cta}</a>
          <button className="md:hidden mr-auto text-white p-2" aria-label="القائمة" onClick={() => setMenu(!menu)}>{menu ? <X /> : <Menu />}</button>
        </div>
        {menu && <div className="md:hidden border-t border-white/10 px-4 py-3 flex flex-col gap-1">{nav.map(([h, l]) => <a key={h} href={h} onClick={() => setMenu(false)} className="text-stone-200 py-2">{l}</a>)}
          <a href="#contact" onClick={() => setMenu(false)} className="bg-brand-600 text-white font-semibold rounded-xl px-4 py-2.5 text-center mt-1">{c.hero.cta}</a></div>}
      </header>

      {/* البداية */}
      <section id="top" className="relative overflow-hidden bg-stone-950 text-white">
        <div className="absolute inset-0 opacity-60" style={{ background: "radial-gradient(800px 400px at 85% 10%, rgba(14,142,130,.35), transparent 60%), radial-gradient(600px 300px at 10% 90%, rgba(127,205,192,.18), transparent 60%)" }} />
        <div className="relative max-w-6xl mx-auto px-4 py-16 md:py-24 grid lg:grid-cols-[1fr_1.15fr] gap-12 lg:gap-14 items-center">
          <div>
            <div className="inline-flex items-center gap-2 text-brand-300 bg-brand-500/10 border border-brand-500/20 rounded-full px-3 py-1 text-sm mb-5">{c.tagline}</div>
            <h1 className="text-3xl md:text-5xl font-bold leading-[1.45] md:leading-[1.4] mb-6">{c.hero.title}</h1>
            <p className="text-stone-300 text-lg leading-9 mb-8">{c.hero.subtitle}</p>
            <div className="flex flex-wrap gap-3">
              <a href="#contact" className="inline-flex items-center gap-2 bg-brand-600 hover:bg-brand-500 text-white font-bold rounded-xl px-6 py-3.5 text-lg">{c.hero.cta}</a>
              {wa && <a href={wa} target="_blank" rel="noopener noreferrer" className="inline-flex items-center gap-2 bg-white/10 hover:bg-white/15 border border-white/15 text-white rounded-xl px-5 py-3.5"><MessageCircle size={20} />كلمنا واتساب</a>}
            </div>
            {c.hero.note && <p className="text-sm text-stone-400 mt-5 leading-7">{c.hero.note}</p>}
          </div>
          <HeroShots />
        </div>
      </section>

      {/* أرقام */}
      {c.stats?.length > 0 && <section className="max-w-6xl mx-auto px-4 -mt-10 relative z-10">
        <div className={"bg-white rounded-2xl border border-stone-200 shadow-xl shadow-stone-900/5 grid divide-y md:divide-y-0 md:divide-x md:divide-x-reverse divide-stone-200 " + (c.stats.length >= 3 ? "md:grid-cols-3" : "md:grid-cols-2")}>{c.stats.map((s, i) => { const I = STAT_ICONS[i] || CheckCircle; return (
          <div key={i} className="flex items-center gap-4 p-6">
            <span className="w-12 h-12 shrink-0 rounded-xl bg-brand-50 text-brand-700 flex items-center justify-center"><I size={22} /></span>
            <div className="min-w-0"><div className="text-2xl font-bold text-stone-900 leading-tight mb-1" style={{ fontFamily: "var(--display)" }}>{s.value}</div><div className="text-sm text-stone-600 leading-6">{s.label}</div></div>
          </div>); })}</div>
      </section>}

      {/* المميزات */}
      <section id="features" className="max-w-6xl mx-auto px-4 py-20">
        <div className="text-center max-w-2xl mx-auto mb-14">
          <h2 className="text-2xl md:text-4xl font-bold leading-[1.4] mb-4">كل اللي شركة التوزيع محتاجاه</h2>
          <p className="text-stone-600 leading-8">من فاتورة المندوب لحد الخزنة والتقارير، <b className="text-stone-900">أنظمة متكاملة بتشتغل مع بعض.</b></p>
        </div>
        <div className="grid sm:grid-cols-2 lg:grid-cols-3 gap-x-8 gap-y-12">{(c.features || []).map((f, i) => { const I = ICONS[f.icon] || CheckCircle; return (
          <div key={i} className="text-center group">
            <div className="w-16 h-16 mx-auto mb-5 rounded-2xl bg-gradient-to-br from-brand-500 to-brand-800 text-white flex items-center justify-center shadow-lg shadow-brand-700/25 ring-4 ring-brand-50 transition-transform duration-200 group-hover:-translate-y-1"><I size={28} strokeWidth={2} /></div>
            <h3 className="font-bold text-lg mb-2">{f.title}</h3><p className="text-stone-600 leading-7 text-sm max-w-xs mx-auto">{f.text}</p>
          </div>); })}</div>
      </section>

      <Showcase />

      {/* كل واحد ليه شاشته */}
      <section className="bg-white border-y border-stone-200">
        <div className="max-w-6xl mx-auto px-4 py-20">
          <SectionTitle kicker="لكل الفريق" title="كل واحد في شركتك ليه شاشته وصلاحياته" />
          <div className="grid sm:grid-cols-2 lg:grid-cols-4 gap-4">{[
            [Smartphone, "المندوب", "يبيع ويحصّل من الموبايل، ويطلب تحميل لعربيته، ويقفّل يومه."],
            [Warehouse, "مسؤول المخزن", "يجهّز طلبات التحميل، ويستلم البضاعة، ويعمل الجرد والتحويلات."],
            [Calculator, "المحاسب", "يتابع العهد والخزن والمصروفات والمرتبات وأرصدة العملاء."],
            [LayoutDashboard, "الإدارة", "تشوف المبيعات والتحصيل ومكان كل مندوب، وتوافق على اللي محتاج موافقة."],
          ].map(([I, t, d]) => (
            <div key={t} className="rounded-2xl bg-[#F5F8F7] border border-stone-200 p-6"><I className="text-brand-700 mb-3" size={26} /><div className="font-bold mb-1">{t}</div><p className="text-sm text-stone-600 leading-7">{d}</p></div>))}</div>
        </div>
      </section>

      {/* إزاي نبدأ */}
      {c.steps?.length > 0 && <section id="how">
        <div className="max-w-6xl mx-auto px-4 py-20">
          <div className="text-center max-w-2xl mx-auto mb-16">
            <div className="inline-flex items-center gap-2 text-sm font-semibold text-brand-800 bg-brand-50 border border-brand-100 rounded-full px-3 py-1 mb-4"><Rocket size={15} />إزاي نبدأ</div>
            <h2 className="text-2xl md:text-4xl font-bold leading-[1.4] mb-4">تبدأ شغل في أيام، مش شهور</h2>
            <p className="text-stone-600 leading-8">من غير أجهزة ولا تسطيب. إحنا بنجهّز السيستم ببياناتك، وفريقك يبدأ من الموبايل على طول.</p>
          </div>
          <ol className={"relative grid gap-12 md:gap-8 " + (c.steps.length >= 3 ? "md:grid-cols-3" : "md:grid-cols-2")}>
            <div aria-hidden="true" className="hidden md:block absolute top-8 right-[16.6%] left-[16.6%] border-t-2 border-dashed border-brand-200" />
            {c.steps.map((s, i) => { const I = STEP_ICONS[i] || CheckCircle; return (
              <li key={i} className="relative text-center">
                <div className="relative w-16 h-16 mx-auto mb-6">
                  <div className="w-16 h-16 rounded-2xl bg-gradient-to-br from-brand-500 to-brand-800 text-white flex items-center justify-center shadow-lg shadow-brand-700/25 ring-8 ring-[#F5F8F7]"><I size={28} /></div>
                  <span className="absolute -top-2 -left-2 w-7 h-7 rounded-full bg-stone-900 text-white text-sm font-bold flex items-center justify-center ring-4 ring-[#F5F8F7]">{i + 1}</span>
                </div>
                <h3 className="font-bold text-xl mb-2">{s.title}</h3>
                <p className="text-stone-600 leading-7 max-w-xs mx-auto">{s.text}</p>
              </li>); })}
          </ol>
          <div className="mt-16 rounded-2xl bg-stone-950 text-white px-6 py-7 md:px-10 flex flex-col md:flex-row items-center gap-5 justify-between text-center md:text-right">
            <div><div className="text-xl font-bold mb-1">جاهز تجرب على شغلك الحقيقي؟</div><div className="text-stone-400">{c.hero.note || "كلمنا ونجهزلك تجربة على بياناتك."}</div></div>
            <a href="#contact" className="shrink-0 inline-flex items-center gap-2 bg-brand-600 hover:bg-brand-500 text-white font-bold rounded-xl px-6 py-3.5">{c.hero.cta}</a>
          </div>
        </div>
      </section>}

      {/* الباقات */}
      {c.plans?.length > 0 && <section id="plans" className="bg-stone-950 text-white">
        <div className="max-w-6xl mx-auto px-4 py-20">
          <SectionTitle kicker="الباقات" title="اختار الباقة اللي على قد شغلك" dark />
          <div className={"grid gap-4 " + (c.plans.length >= 3 ? "md:grid-cols-3" : "md:grid-cols-2") + " items-stretch"}>{c.plans.map((p, i) => (
            <div key={i} className={"rounded-2xl p-6 flex flex-col " + (p.highlight ? "bg-brand-600 text-white ring-4 ring-brand-500/30" : "bg-white/5 border border-white/10")}>
              {p.highlight && <div className="text-xs font-bold bg-white/20 rounded-full px-3 py-1 self-start mb-3">الأكتر طلباً</div>}
              <div className="text-lg font-bold mb-2">{p.name}</div>
              <div className="mb-5">{String(p.price || "").trim() ? <><span className="text-3xl font-bold">{p.price}</span> <span className={p.highlight ? "text-brand-100" : "text-stone-400"}>{p.period}</span></> : <span className={"text-lg " + (p.highlight ? "text-brand-50" : "text-stone-300")}>كلمنا للسعر</span>}</div>
              <ul className="space-y-2.5 text-sm flex-1 mb-6">{(p.features || []).filter(Boolean).map((f, k) => <li key={k} className="flex gap-2"><CheckCircle size={18} className={"shrink-0 " + (p.highlight ? "text-white" : "text-brand-500")} />{f}</li>)}</ul>
              <a href="#contact" className={"text-center font-semibold rounded-xl px-4 py-3 " + (p.highlight ? "bg-white text-brand-800 hover:bg-brand-50" : "bg-white/10 hover:bg-white/15")}>{c.hero.cta}</a>
            </div>))}</div>
        </div>
      </section>}

      {/* أسئلة */}
      {c.faq?.length > 0 && <section id="faq" className="max-w-3xl mx-auto px-4 py-20">
        <SectionTitle kicker="أسئلة" title="أسئلة بتتسأل كتير" />
        <div className="space-y-3">{c.faq.map((f, i) => (
          <details key={i} className="group bg-white rounded-2xl border border-stone-200 p-5 open:shadow-sm">
            <summary className="flex justify-between items-center gap-3 cursor-pointer list-none font-semibold">{f.q}<ChevronDown size={18} className="shrink-0 text-stone-400 group-open:rotate-180 transition-transform" /></summary>
            <p className="text-stone-600 leading-7 mt-3 text-sm">{f.a}</p>
          </details>))}</div>
      </section>}

      {/* تواصل معانا */}
      <section id="contact" className="bg-white border-t border-stone-200">
        <div className="max-w-6xl mx-auto px-4 py-20 grid md:grid-cols-5 gap-10">
          <div className="md:col-span-2">
            <div className="text-brand-700 font-semibold mb-2">تواصل معانا</div>
            <h2 className="text-3xl font-bold mb-3">{c.contact.title}</h2>
            <p className="text-stone-600 leading-8 mb-6">{c.contact.subtitle}</p>
            <div className="space-y-3">
              {wa && <a href={wa} target="_blank" rel="noopener noreferrer" className="flex items-center gap-3 rounded-xl bg-emerald-50 text-emerald-800 p-3 hover:bg-emerald-100"><MessageCircle size={20} />واتساب<span className="mr-auto" dir="ltr">{c.phone || c.whatsapp}</span></a>}
              {c.phone && <a href={`tel:${c.phone.replace(/[^\d+]/g, "")}`} className="flex items-center gap-3 rounded-xl bg-stone-50 p-3 hover:bg-stone-100"><Phone size={20} className="text-brand-700" />اتصل بينا<span className="mr-auto" dir="ltr">{c.phone}</span></a>}
              {c.email && <a href={`mailto:${c.email}`} className="flex items-center gap-3 rounded-xl bg-stone-50 p-3 hover:bg-stone-100"><Mail size={20} className="text-brand-700" />إيميل<span className="mr-auto" dir="ltr">{c.email}</span></a>}
              {c.address && <div className="flex items-center gap-3 rounded-xl bg-stone-50 p-3"><MapPin size={20} className="text-brand-700" />العنوان<span className="mr-auto">{c.address}</span></div>}
              <a href="https://hacket.studio" target="_blank" rel="noopener" className="flex items-center gap-3 rounded-xl bg-stone-50 p-3 hover:bg-stone-100"><Globe size={20} className="text-brand-700" />الموقع<span className="mr-auto" dir="ltr">hacket.studio</span></a>
            </div>
          </div>
          <div className="md:col-span-3"><ContactForm c={c} preview={preview} /></div>
        </div>
      </section>

      <footer className="bg-stone-950 text-stone-400 text-sm border-t border-white/5">
        <div className="max-w-6xl mx-auto px-4 pt-12 pb-6 grid gap-8 md:grid-cols-3">
          <div className="space-y-3"><HacketErpLogo height={22} tone="dark" /><p className="leading-7 max-w-xs">{c.tagline}</p></div>
          <div><div className="text-white font-semibold mb-3">الصفحة</div><ul className="space-y-2">{nav.map(([h, l]) => <li key={h}><a href={h} className="hover:text-brand-300">{l}</a></li>)}</ul></div>
          <div><div className="text-white font-semibold mb-3">تواصل معانا</div><ul className="space-y-2">
            {c.email && <li><a href={`mailto:${c.email}`} dir="ltr" className="hover:text-brand-300">{c.email}</a></li>}
            {c.phone && <li><a href={`tel:${c.phone.replace(/[^\d+]/g, "")}`} dir="ltr" className="hover:text-brand-300">{c.phone}</a></li>}
            {wa && <li><a href={wa} target="_blank" rel="noopener noreferrer" className="hover:text-brand-300">واتساب</a></li>}
            {c.address && <li>{c.address}</li>}
          </ul></div>
        </div>
        <PoweredBy dark studio className="!pt-2" />
      </footer>
      {wa && !preview && <a href={wa} target="_blank" rel="noopener noreferrer" aria-label="كلمنا واتساب" className="fixed bottom-5 left-5 z-40 w-14 h-14 rounded-full bg-emerald-500 hover:bg-emerald-600 text-white shadow-lg flex items-center justify-center"><MessageCircle size={26} /></a>}
    </div>
  );
}

const STEP_ICONS = [PhoneCall, FileSpreadsheet, Rocket];
const STAT_ICONS = [Timer, Zap, Languages];

function SectionTitle({ kicker, title, dark }) {
  return <div className="text-center mb-12"><div className={"font-semibold mb-2 " + (dark ? "text-brand-400" : "text-brand-700")}>{kicker}</div><h2 className={"text-2xl md:text-4xl font-bold " + (dark ? "text-white" : "")}>{title}</h2></div>;
}

// صور حقيقية من السيستم (ببيانات تجريبية): لوحة الأدمن على الكمبيوتر + شاشة المندوب على الموبايل
function HeroShots() {
  return (
    <div className="relative pb-16 md:pb-20 pl-6 md:pl-12">
      <div className="rounded-2xl overflow-hidden border border-white/10 bg-stone-900 shadow-2xl shadow-black/50">
        <div className="flex items-center gap-2 px-3 py-2 bg-stone-800/80 border-b border-white/10" dir="ltr">
          <span className="flex gap-1.5"><i className="w-2.5 h-2.5 rounded-full bg-white/20" /><i className="w-2.5 h-2.5 rounded-full bg-white/20" /><i className="w-2.5 h-2.5 rounded-full bg-white/20" /></span>
          <span className="mx-auto text-[11px] text-stone-400 bg-white/5 rounded-md px-3 py-0.5">لوحة الإدارة</span>
        </div>
        <img src="/landing/hero-dashboard.webp" alt="لوحة تحكم Hacket ERP: مبيعات النهارده وتارجت المناديب وآخر الفواتير" className="block w-full h-auto" fetchpriority="high" />
      </div>
      <div className="absolute bottom-0 left-0 w-[28%] max-w-[165px] min-w-[105px] rounded-[1.6rem] bg-stone-950 p-1.5 shadow-2xl shadow-black/60 ring-1 ring-white/15">
        <img src="/landing/hero-phone.webp" alt="شاشة المندوب: تارجت النهارده والعهدة" className="block w-full h-auto rounded-[1.25rem]" />
      </div>
      <div className="hidden sm:flex absolute bottom-6 md:bottom-8 right-4 md:right-8 items-center gap-2 bg-white text-stone-900 rounded-xl shadow-lg px-3 py-2 text-sm">
        <span className="w-2 h-2 rounded-full bg-emerald-500" /><b>3 مناديب</b><span className="text-stone-500">شغالين دلوقتي</span>
      </div>
    </div>
  );
}

function ContactForm({ c, preview }) {
  const [f, setF] = useState({ name: "", company: "", phone: "", city: "", reps: "", message: "", website: "" });
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const [done, setDone] = useState(false);
  const set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  const source = useMemo(() => { try { const q = new URLSearchParams(window.location.search); return [q.get("utm_source"), q.get("utm_campaign")].filter(Boolean).join(" / ") || (document.referrer ? new URL(document.referrer).hostname : ""); } catch { return ""; } }, []);
  const submit = async (e) => {
    e.preventDefault(); setErr("");
    if (preview) { setErr("ده معاينة بس، الرسالة مش هتتبعت"); return; }
    if (f.name.trim().length < 2) return setErr("اكتب اسمك");
    if (!/^\+?[0-9]{8,15}$/.test(f.phone.replace(/[^0-9+]/g, ""))) return setErr("اكتب رقم موبايل صحيح عشان نعرف نكلمك");
    setBusy(true);
    const { error } = await supabase.rpc("submit_lead", { p: { ...f, source } });
    setBusy(false);
    if (error) return setErr(error.message || "حصلت مشكلة، جرّب تاني أو كلمنا واتساب");
    try { window.fbq?.("track", "Lead"); window.gtag?.("event", "generate_lead"); } catch {}
    setDone(true);
  };
  if (done) return (
    <div className="h-full rounded-2xl bg-emerald-50 border border-emerald-200 p-8 text-center flex flex-col items-center justify-center">
      <CheckCircle size={48} className="text-emerald-600 mb-3" /><div className="text-xl font-bold mb-2">{c.contact.thanks}</div>
      {waLink(c.whatsapp || c.phone) && <a href={waLink(c.whatsapp || c.phone, `أهلاً، أنا ${f.name} وبعتلكم طلب من الموقع`)} target="_blank" rel="noopener noreferrer" className="mt-3 inline-flex items-center gap-2 bg-emerald-600 hover:bg-emerald-700 text-white rounded-xl px-5 py-3"><MessageCircle size={18} />مستعجل؟ كلمنا واتساب</a>}
    </div>);
  return (
    <form onSubmit={submit} className="rounded-2xl bg-[#F5F8F7] border border-stone-200 p-6 grid sm:grid-cols-2 gap-4" noValidate>
      <label className="block"><span className="block text-sm font-semibold mb-1.5">الاسم *</span><input className={inp} value={f.name} onChange={set("name")} autoComplete="name" required /></label>
      <label className="block"><span className="block text-sm font-semibold mb-1.5">رقم الموبايل *</span><input className={inp} value={f.phone} onChange={set("phone")} inputMode="tel" dir="ltr" autoComplete="tel" placeholder="01xxxxxxxxx" required /></label>
      <label className="block"><span className="block text-sm font-semibold mb-1.5">اسم الشركة</span><input className={inp} value={f.company} onChange={set("company")} autoComplete="organization" /></label>
      <label className="block"><span className="block text-sm font-semibold mb-1.5">المدينة</span><input className={inp} value={f.city} onChange={set("city")} /></label>
      <label className="block sm:col-span-2"><span className="block text-sm font-semibold mb-1.5">عندك كام مندوب؟</span>
        <div className="flex flex-wrap gap-2">{REPS_OPTIONS.map((o) => (
          <button type="button" key={o} onClick={() => setF({ ...f, reps: f.reps === o ? "" : o })} aria-pressed={f.reps === o}
            className={"rounded-xl px-4 py-2 border text-sm " + (f.reps === o ? "bg-stone-900 text-white border-stone-900" : "bg-white border-stone-300 hover:border-stone-500")}>{o}</button>))}</div></label>
      <label className="block sm:col-span-2"><span className="block text-sm font-semibold mb-1.5">رسالتك (اختياري)</span><textarea className={inp + " min-h-24"} value={f.message} onChange={set("message")} placeholder="مثلاً: عندنا 6 مناديب وعايزين نتابع التحصيل" /></label>
      <input type="text" name="website" value={f.website} onChange={set("website")} tabIndex={-1} autoComplete="off" className="hidden" aria-hidden="true" />
      {err && <div className="sm:col-span-2 text-sm bg-rose-50 text-rose-800 rounded-xl p-3">{err}</div>}
      <button type="submit" disabled={busy} className="sm:col-span-2 inline-flex items-center justify-center gap-2 bg-brand-700 hover:bg-brand-800 text-white font-bold rounded-xl px-6 py-3.5 text-lg disabled:opacity-60">{busy ? <Loader2 className="animate-spin" size={20} /> : <Send size={20} />}ابعت</button>
      <p className="sm:col-span-2 text-xs text-stone-500 text-center">بياناتك بنستخدمها عشان نكلمك بس.</p>
    </form>
  );
}
