/* =====================================================================
   صفحة الموقع للعامة (Landing): بتشتغل في نسخة VITE_LANDING=true بس
   بيانات التواصل وجوجل والتتبع بتتعدّل من لوحة المزوّد، وباقي الكلام مربوط بالتصميم وبيتعدّل من هنا
   ===================================================================== */
import { useEffect, useMemo, useRef, useState } from "react";
import { supabase } from "./supabase.js";
import { HacketErpLogo, HacketStudioLogo } from "./HacketLogo.jsx";
import { DEFAULT_LANDING, mergeLanding } from "./landingDefaults.js";
import { waLink } from "./landing/waLink.js";
import AskData from "./landing/AskData.jsx";
import LeadForm from "./landing/LeadForm.jsx";
import startMotion from "./landing/motion.js";
import { PINS } from "./landing/mapBlocks.js";
import "./landing/landing.css";

const NAV = [["#ask", "الأرقام"], ["#map", "الخريطة"], ["#rep", "المندوب"], ["#faq", "أسئلة"]];
const FEATURES = [
  ["حد آجل مايتعدّاش", "لكل عميل حد، والسيستم بيوقف الفاتورة لو عدّته.", <><path d="m12 14 4-4" /><path d="M3.34 19a10 10 0 1 1 17.32 0" /></>],
  ["تعديل بموافقة", "المندوب يطلب تعديل الفاتورة، وإنت توافق أو ترفض.", <><path d="M6 22a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h8a2.4 2.4 0 0 1 1.704.706l3.588 3.588A2.4 2.4 0 0 1 20 8v12a2 2 0 0 1-2 2z" /><path d="M14 2v5a1 1 0 0 0 1 1h5" /><path d="m9 15 2 2 4-4" /></>],
  ["شغال من غير نت", "يكمّل بيع عادي، والفواتير تترفع أول ما النت يرجع.", <><path d="M12 20h.01" /><path d="M8.5 16.429a5 5 0 0 1 7 0" /><path d="M5 12.859a10 10 0 0 1 5.17-2.69" /><path d="M19 12.859a10 10 0 0 0-2.007-1.523" /><path d="M2 8.82a15 15 0 0 1 4.177-2.643" /><path d="M22 8.82a15 15 0 0 0-11.288-3.764" /><path d="m2 2 20 20" /></>],
  ["مخازن وعربيات", "طلبات تحميل، وتحويلات بين المخازن، وجرد بالكرتونة والعلبة.", <><path d="M18 21V10a1 1 0 0 0-1-1H7a1 1 0 0 0-1 1v11" /><path d="M22 19a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V8a2 2 0 0 1 1.132-1.803l7.95-3.974a2 2 0 0 1 1.837 0l7.948 3.974A2 2 0 0 1 22 8z" /><path d="M6 13h12" /><path d="M6 17h12" /></>],
  ["قيود تلقائية", "قايمة دخل وميزانية وميزان مراجعة من غير إدخال تاني.", <><path d="M12 3v18" /><path d="m19 8 3 8a5 5 0 0 1-6 0zV7" /><path d="M3 7h1a17 17 0 0 0 8-2 17 17 0 0 0 8 2h1" /><path d="m5 8 3 8a5 5 0 0 1-6 0zV7" /><path d="M7 21h10" /></>],
  ["كل واحد وصلاحياته", "مندوب، ومخزن، ومحاسب، وكول سنتر، وإدارة. المندوب مش بيشوف التكلفة.", <><path d="M2.586 17.414A2 2 0 0 0 2 18.828V21a1 1 0 0 0 1 1h3a1 1 0 0 0 1-1v-1a1 1 0 0 1 1-1h1a1 1 0 0 0 1-1v-1a1 1 0 0 1 1-1h.172a2 2 0 0 0 1.414-.586l.814-.814a6.5 6.5 0 1 0-4-4z" /><circle cx="16.5" cy="7.5" r=".5" fill="currentColor" /></>],
];
const STEPS = [
  ["كلّمنا", "نفهم شغلك وعدد مناديبك وخطوط السير."],
  ["نجهّز حساب التجربة", "نستورد عملاءك وأصنافك من Excel، ويوصلك الحساب على واتساب."],
  ["مناديبك يبدأوا", "من الموبايل على طول، وإحنا معاك على واتساب."],
];
const FAQ = [
  ["شغّال على سيستم تاني، أقدر أنقل؟", "أيوه. صدّر عملاءك وأصنافك Excel وإحنا بنستوردهم."],
  ["بياناتي في أمان؟", "كل شركة ليها قاعدة بيانات لوحدها، وكل موظف بيشوف اللي يخصه بس."],
  ["محتاج أسطّب برنامج؟", "لأ. بيفتح من المتصفح على أي موبايل أو كمبيوتر."],
  ["السعر كام؟", "على حسب عدد المستخدمين عندك. سيب بياناتك ونبعتلك عرض سعر."],
];
// دبابيس الخريطة المسطحة (بتظهر بس لو الجهاز مفيهوش 3D)
const flatPin = (x, y, h, cls) => ({ x: `${((x - 18) / 6.12).toFixed(2)}%`, y: `${((y - 200) / 4.76).toFixed(2)}%`, h, cls });
const FLAT_PINS = [...PINS.map(([x, y]) => flatPin(x, y, 34, "pin")), flatPin(333, 535, 96, "pin me")];

const closeMenu = (e) => e.currentTarget.closest("details").removeAttribute("open");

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

// بيحمّل مشهد الـ 3D بعد ما الصفحة تظهر، ولو الجهاز مايقدرش عليه بيرجّع true عشان نعرض الصورة بداله
function useScene(ref, load) {
  const [failed, setFailed] = useState(false);
  useEffect(() => {
    let stop, gone = false;
    const fail = () => { if (!gone) setFailed(true); };
    load().then((m) => { if (!gone && ref.current) stop = m.default(ref.current, fail); }).catch(fail);
    return () => { gone = true; stop?.(); };
  }, []);
  return failed;
}

export default function Landing({ content: forced, preview = false }) {
  const [saved, setSaved] = useState(null);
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

  const root = useRef(null), story = useRef(null), map = useRef(null);
  const noScene = useScene(story, () => import("./landing/scene.js"));
  const noMap = useScene(map, () => import("./landing/map.js"));
  useEffect(() => (root.current ? startMotion(root.current) : undefined), [noMap]);

  if (saved === false && !preview) return (
    <div dir="rtl" className="min-h-screen bg-stone-950 text-white flex items-center justify-center p-6 text-center">
      <div><HacketErpLogo height={36} tone="dark" className="mx-auto mb-5" /><h1 className="sr-only">{DEFAULT_LANDING.brand}</h1><p className="text-stone-400">الصفحة بتتجهز، ارجعلنا قريب.</p></div>
    </div>);

  const wa = waLink(c.whatsapp || c.phone, `أهلاً، عايز أعرف أكتر عن ${c.brand}`);
  return (
    <div ref={root} dir="rtl" lang="ar" className="lp" style={{ fontFamily: "'IBM Plex Sans','IBM Plex Sans Arabic',system-ui,sans-serif", color: "#0A1719", background: "#E4EEEC" }}>
      {/* NAV */}
      <header style={{ position: "sticky", top: "0", zIndex: 50, padding: "0 14px", height: "0" }}>
        <div style={{ maxWidth: "1200px", margin: "0 auto", display: "flex", alignItems: "center", gap: "18px", background: "#0A1719", borderRadius: "0 0 16px 16px", padding: "9px 10px", boxSizing: "border-box" }}>
          <a href="#top" aria-label="HACKET.erp" style={{ display: "flex", paddingInlineStart: "10px", direction: "ltr" }}><HacketErpLogo height={21} tone="dark" /></a>
          <nav className="navl" aria-label="أقسام الصفحة" style={{ display: "flex", gap: "2px", marginInlineStart: "auto", fontSize: "15px" }}>
            {NAV.map(([href, label]) => <a key={href} href={href} style={{ color: "#D6EBE8", textDecoration: "none", padding: "11px 13px" }}>{label}</a>)}
          </nav>
          <a href="#start" className="d btn navcta" style={{ background: "#7FCDC0", color: "#0A1719", textDecoration: "none", fontWeight: 700, fontSize: "15px", padding: "0 20px", borderRadius: "10px", minHeight: "44px", display: "inline-flex", alignItems: "center" }}>جرّب مجاناً</a>
          <details className="mnu"><summary aria-label="القايمة"><svg className="o" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round"><path d="M4 7h16M4 12h16M4 17h16"></path></svg><svg className="x" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round"><path d="M6 6l12 12M18 6L6 18"></path></svg></summary><nav aria-label="أقسام الصفحة">{[...NAV.slice(0, 3), ["#in", "جوه السيستم"], NAV[3], ["#start", "كلّمنا"]].map(([href, label]) => <a key={href} href={href} onClick={closeMenu}>{label}</a>)}</nav></details>
        </div>
      </header>
      {/* STORY: one 3D scene, 1,394 cartons, five arrangements */}
      <section id="top" className="story" style={{ position: "relative" }}>
        <div className="stage">
          <canvas ref={story} role="img" aria-label="مشهد ثلاثي الأبعاد: عربية توزيع محمّلة 1,394 كرتونة. مع النزول في الصفحة الكراتين بتترص حسب الصنف، وبعدين حسب المندوب، وبعدين التكلفة والربح، وفي الآخر بتتجمع وتعمل لوحة الإدارة الحقيقية" style={{ position: "absolute", inset: "0", width: "100%", height: "100%", display: "block" }}></canvas>
          {noScene && <img src="/landing/v5/dash.webp" alt="لوحة الإدارة في HACKET.erp" style={{ position: "absolute", left: "4%", top: "24%", width: "52%", borderRadius: "16px", boxShadow: "0 30px 60px rgba(10,47,45,.2)" }} />}
          <div aria-hidden="true">
            <div className="lab" data-lab="truck" data-step3="0"><b className="n">1,394 كرتونة</b><span>مبيعات شركة تجريبية في أسبوعين</span></div>
            <div className="lab" data-lab="q0" data-step3="1"><b className="n">294</b><span>سكر</span></div><div className="lab" data-lab="q1" data-step3="1"><b className="n">268</b><span>شاي</span></div><div className="lab" data-lab="q2" data-step3="1"><b className="n">238</b><span>مكرونة</span></div><div className="lab" data-lab="q3" data-step3="1"><b className="n">215</b><span>بسكويت</span></div><div className="lab" data-lab="q4" data-step3="1"><b className="n">199</b><span>زيت</span></div><div className="lab" data-lab="q5" data-step3="1"><b className="n">180</b><span>عصير</span></div>
            <div className="lab" data-lab="r0" data-step3="2"><b className="n">139.5%</b><span>سامح فؤاد</span></div><div className="lab" data-lab="r1" data-step3="2"><b className="n">82.6%</b><span>كريم عادل</span></div><div className="lab" data-lab="r2" data-step3="2"><b className="n">94.8%</b><span>محمود سعيد</span></div>
            <div className="lab" data-lab="g0" data-step3="3"><b className="n">357,431</b><span>تكلفة البضاعة</span></div><div className="lab" data-lab="g1" data-step3="3"><b className="n">100,815</b><span>الربح</span></div>
          </div>
        </div>
        <div className="step first" data-step><div className="wrap" style={{ width: "100%" }}><div className="txt">
              <h1 className="d" style={{ margin: "0 0 22px", fontSize: "clamp(34px,min(4.6vw,8.4vh),66px)", lineHeight: "1.42", fontWeight: 800, textWrap: "balance" }}>كل كرتونة بتخرج من المخزن، <span style={{ color: "#0B7A70" }}>رقمها عندك</span></h1>
              <p style={{ margin: "0 0 30px", fontSize: "19px", lineHeight: "1.85", color: "#35494B", maxWidth: "440px" }}>سيستم مبيعات وتوزيع لشركات الجملة. المندوب يبيع من الموبايل، والمخزن يحمّل العربيات، وإنت شايف الفلوس والبضاعة لحظة بلحظة.</p>
              <div className="cta" style={{ display: "flex", gap: "10px", flexWrap: "wrap", marginBottom: "20px" }}>
                <a href="#start" className="d btn" style={{ background: "#0B7A70", color: "#fff", textDecoration: "none", fontWeight: 700, fontSize: "17px", padding: "0 26px", borderRadius: "14px", minHeight: "56px", display: "inline-flex", alignItems: "center" }}>جرّب أسبوعين مجاناً</a>
                {wa && <a href={wa} target="_blank" rel="noopener noreferrer" className="btn" style={{ color: "#0A1719", textDecoration: "none", fontSize: "17px", padding: "0 22px", borderRadius: "14px", border: "1.5px solid #5E7371", minHeight: "53px", display: "inline-flex", alignItems: "center" }}>كلمنا واتساب</a>}
              </div>
              <p className="sm" style={{ margin: "0", fontSize: "15px", color: "#3F5452" }}>من غير بطاقة، ومن غير تسطيب. انزل وشوف الكراتين بتتحول لأرقام.</p>
        </div></div></div>
        <div className="step" data-step><div className="wrap" style={{ width: "100%" }}><div className="txt">
              <h2 className="d" style={{ margin: "0 0 14px", fontSize: "clamp(28px,3.2vw,44px)", lineHeight: "1.46", fontWeight: 700 }}>إيه اللي بيمشي، وإيه اللي واقف؟</h2>
              <p style={{ margin: "0 0 22px", fontSize: "18px", lineHeight: "1.85", color: "#35494B" }}>كل فاتورة بتعدّ الأصناف لوحدها. السكر في الأول بـ 294 كرتونة والعصير في الآخر بـ 180، فتعرف تشتري إيه قبل ما المخزن يفضى.</p>
              <img className="crop sq" src="/landing/v5/cqty.webp" alt="من السيستم: كارت الكميات المباعة لستة أصناف" style={{ maxWidth: "300px" }} />
        </div></div></div>
        <div className="step" data-step><div className="wrap" style={{ width: "100%" }}><div className="txt">
              <h2 className="d" style={{ margin: "0 0 14px", fontSize: "clamp(28px,3.2vw,44px)", lineHeight: "1.46", fontWeight: 700 }}>مين فيهم عدّى تارجته؟</h2>
              <p style={{ margin: "0 0 22px", fontSize: "18px", lineHeight: "1.85", color: "#35494B" }}>الإطار الأسود هو تارجت الشهر، والكراتين هي مبيعات كل مندوب. سامح باع بـ 167,446 وتارجته 120,000، وده ونص الشهر لسه قدامه.</p>
              <img className="crop" src="/landing/v5/creps.webp" alt="من السيستم: كارت المناديب الشهر ده ونسبة كل واحد من التارجت" />
        </div></div></div>
        <div className="step" data-step><div className="wrap" style={{ width: "100%" }}><div className="txt">
              <h2 className="d" style={{ margin: "0 0 14px", fontSize: "clamp(28px,3.2vw,44px)", lineHeight: "1.46", fontWeight: 700 }}>بعت بـ 458,246. كسبت كام؟</h2>
              <p style={{ margin: "0 0 22px", fontSize: "18px", lineHeight: "1.85", color: "#35494B" }}>من كل 100 جنيه مبيعات، 22 جنيه ربح بعد تكلفة البضاعة. الرقم قدامك كل يوم، مش آخر الشهر.</p>
              <img className="crop" src="/landing/v5/zprofit.webp" alt="من السيستم: كارت الربح 100,815 ج.م" style={{ maxWidth: "330px" }} />
        </div></div></div>
        <div className="step" data-step><div className="wrap" style={{ width: "100%" }}><div className="txt">
              <h2 className="d" style={{ margin: "0 0 14px", fontSize: "clamp(28px,3.2vw,44px)", lineHeight: "1.46", fontWeight: 700 }}>وكل ده في شاشة واحدة</h2>
              <p style={{ margin: "0 0 22px", fontSize: "18px", lineHeight: "1.85", color: "#35494B" }}>دي لوحة الإدارة زي ما هي في السيستم: مبيعات النهارده، والفلوس عند العملاء، والطلبات اللي مستنية موافقتك.</p>
              <a href="#ask" className="d btn" style={{ background: "#0A1719", color: "#fff", textDecoration: "none", fontWeight: 600, fontSize: "16px", padding: "0 22px", borderRadius: "12px", minHeight: "50px", display: "inline-flex", alignItems: "center" }}>اسأل السيستم بنفسك</a>
        </div></div></div>
      </section>
      {/* ASK THE DATA */}
      <section id="ask" className="sheet dp" style={{ background: "radial-gradient(70% 50% at 80% 0%,#fff 0%,rgba(255,255,255,0) 100%),linear-gradient(180deg,#FBFDFC,#E9F2F0)", borderRadius: "44px 44px 0 0", padding: "120px 0 130px", position: "relative" }}>
        <div className="wrap">
          <h2 className="d h2 up" style={{ maxWidth: "760px", marginBottom: "16px" }}>اسأل، والسيستم يجاوب</h2>
          <p className="up" style={{ margin: "0 0 36px", fontSize: "18px", lineHeight: "1.85", color: "#3F5452", maxWidth: "600px" }}>اختار سؤال من اللي بتسأله كل يوم. الأرقام من تقارير السيستم لنفس الشركة التجريبية.</p>
          <AskData />
        </div>
      </section>
      {/* MAP */}
      <section id="map" className="dp" style={{ "--o": ".15", background: "radial-gradient(60% 70% at 34% 48%,#14403C 0%,rgba(20,64,60,0) 100%),#0A1719", color: "#fff", padding: "120px 0 110px" }}>
        <div className="wrap two mapg" style={{ display: "grid", gridTemplateColumns: "minmax(0,.72fr) minmax(0,1.5fr)", gap: "56px", alignItems: "center" }}>
          <div className="mapt">
            <h2 className="d h2 up" style={{ marginBottom: "18px" }}>مناديبك فين؟ بُص على الخريطة</h2>
            <p className="up" style={{ margin: "0 0 28px", fontSize: "18px", lineHeight: "1.85", color: "#C2D1CE" }}>كل دبوس محل متسجل بمكانه. والعربية البرتقالي هي كريم، ماشية على مشواره من أول اليوم لآخر مكان ظهر فيه من دقيقة.</p>
            <img className="crop up" src="/landing/v5/zreps.webp" alt="من السيستم: قايمة المناديب وآخر ظهور لكل واحد: كريم من دقيقة، محمود من 3 دقايق، سامح من 38 دقيقة" style={{ maxWidth: "340px", boxShadow: "none" }} />
          </div>
          <div className="m3" style={{ minWidth: "0" }}><div className="m3b">
              <canvas ref={map} role="img" aria-label="خريطة ثلاثية الأبعاد من خريطة السيستم: محلات العملاء، وعربية المندوب كريم عادل ماشية على مشوار النهارده" style={{ position: "absolute", inset: "0", width: "100%", height: "100%", display: noMap ? "none" : "block", opacity: 0, transition: "opacity .5s", touchAction: "pan-y", cursor: "grab" }}></canvas>
              <div className="lab" data-tag aria-hidden="true" style={{ display: noMap ? "none" : "block" }}><b style={{ fontSize: "clamp(14px,1.2vw,17px)" }}>كريم عادل</b><span style={{ fontSize: "12px" }}>آخر ظهور من دقيقة</span></div>
              {noMap && <><div className="map3" data-p="map"><div className="plane" style={{ width: "100%", aspectRatio: "612/476" }}>
                    <img src="/landing/v5/cmap.webp" alt="خريطة السيستم الحقيقية: محلات العملاء وخط سير المندوب كريم عادل" style={{ position: "absolute", inset: "0", width: "100%", height: "100%", borderRadius: "20px" }} />
                    <svg viewBox="0 0 612 476" aria-hidden="true" style={{ position: "absolute", inset: "0", width: "100%", height: "100%", overflow: "visible" }}><path d="M361 381L354 362L340 358L329 329L315 335" fill="none" stroke="#EE4B23" strokeWidth="5" strokeLinejoin="round" strokeLinecap="round" pathLength={1} strokeDasharray="1" style={{ strokeDashoffset: "calc(1 - var(--g,1))" }}></path></svg>
                    {FLAT_PINS.map((p, i) => <span key={i} className={p.cls} aria-hidden="true" style={{ left: p.x, top: p.y, "--h": p.h }}><i></i><u></u></span>)}
            </div></div></>}</div>
          <p style={{ margin: "6px 0 0", display: "flex", alignItems: "center", justifyContent: "center", gap: "10px", fontSize: "15px", color: "#C2D1CE" }}><svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="#7FCDC0" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round" style={{ width: "20px", height: "20px" }}><path d="M21 12a9 9 0 1 1-9-9c2.52 0 4.93 1 6.74 2.74L21 8"></path><path d="M21 3v5h-5"></path></svg>اسحب الخريطة ولفّها بنفسك</p></div>
      </div>
    </section>
    {/* REP */}
    <section id="rep" className="dp" style={{ background: "radial-gradient(60% 60% at 50% 46%,#F7FBFA 0%,rgba(247,251,250,0) 100%),linear-gradient(180deg,#DCE8E5,#E4EEEC 50%,#D5E3E0)", padding: "130px 0" }}>
      <div className="wrap">
        <h2 className="d h2 up reph" style={{ maxWidth: "800px", marginBottom: "64px" }}>المندوب شايف رقمه، والعميل شايف فاتورته</h2>
        <div className="two reps" style={{ display: "grid", gridTemplateColumns: "repeat(2,minmax(0,1fr))", gap: "72px" }}>
          <div style={{ display: "grid", gridTemplateColumns: "minmax(0,1.15fr) minmax(0,1fr)", gap: "30px", alignItems: "center" }}>
            <div className="ph" data-p="ph"><div className="iph" style={{ "--ry": "48deg", "--re": "9deg" }}><div className="scr" style={{ background: "#214C42" }}><img src="/landing/v5/rep.webp" alt="شاشة لوحتي للمندوب كريم عادل: التارجت والعهدة" /></div></div></div>
            <dl style={{ margin: "0", display: "grid", gap: "26px" }}>
              <div><dt style={{ fontSize: "16px", lineHeight: "1.6", color: "#35494B" }}>حقق من تارجت النهارده</dt><dd className="d n" data-count style={{ textAlign: "right", margin: "2px 0 0", fontSize: "clamp(28px,3vw,42px)", fontWeight: 800, color: "#0B7A70" }} dir="ltr">150.8%</dd></div>
              <div><dt style={{ fontSize: "16px", lineHeight: "1.6", color: "#35494B" }}>كاش معاه دلوقتي</dt><dd className="d n" data-count style={{ textAlign: "right", margin: "2px 0 0", fontSize: "clamp(28px,3vw,42px)", fontWeight: 800 }} dir="ltr">8,450</dd></div>
              <div><dt style={{ fontSize: "16px", lineHeight: "1.6", color: "#35494B" }}>عمولته المستحقة</dt><dd className="d n" data-count style={{ textAlign: "right", margin: "2px 0 0", fontSize: "clamp(28px,3vw,42px)", fontWeight: 800 }} dir="ltr">2,150</dd></div>
            </dl>
          </div>
          <div style={{ display: "grid", gridTemplateColumns: "minmax(0,1.15fr) minmax(0,1fr)", gap: "30px", alignItems: "center" }}>
            <div className="ph" data-p="ph"><div className="iph" style={{ "--ry": "-48deg", "--re": "-9deg" }}><div className="scr" style={{ background: "#132A27" }}><img src="/landing/v5/inv.webp" alt="فاتورة رقم 1445 جاهزة للمشاركة على واتساب" /></div></div></div>
            <dl style={{ margin: "0", display: "grid", gap: "26px" }}>
              <div><dt style={{ fontSize: "16px", lineHeight: "1.6", color: "#35494B" }}>إجمالي الفاتورة</dt><dd className="d n" data-count style={{ textAlign: "right", margin: "2px 0 0", fontSize: "clamp(28px,3vw,42px)", fontWeight: 800, color: "#0B7A70" }} dir="ltr">2,817</dd></div>
              <div><dt style={{ fontSize: "16px", lineHeight: "1.6", color: "#35494B" }}>أصناف، والعروض بتتحسب لوحدها</dt><dd className="d n" data-count style={{ textAlign: "right", margin: "2px 0 0", fontSize: "clamp(28px,3vw,42px)", fontWeight: 800 }} dir="ltr">4</dd></div>
              <div><dt style={{ fontSize: "16px", lineHeight: "1.6", color: "#35494B" }}>توصل للعميل</dt><dd className="d" style={{ margin: "2px 0 0", fontSize: "clamp(24px,2.5vw,34px)", fontWeight: 800 }}>واتساب</dd></div>
            </dl>
          </div>
        </div>
      </div>
    </section>
    {/* WHAT'S INSIDE */}
    <section id="in" aria-label="جوه السيستم" className="dp flip" style={{ background: "radial-gradient(70% 80% at 85% 0%,#fff 0%,rgba(255,255,255,0) 100%),linear-gradient(180deg,#F5F8F7,#E9F2F0)", padding: "120px 0" }}>
      <div className="wrap">
        <h2 className="d h2 up" style={{ marginBottom: "56px" }}>ورا كل رقم، شغل بيتعمل لوحده</h2>
        <dl className="feats" style={{ margin: "0", display: "grid", gridTemplateColumns: "repeat(auto-fit,minmax(min(100%,300px),1fr))", gap: "20px" }}>
          {FEATURES.map(([title, text, icon]) => (
          <div key={title} className="up feat"><dt className="d" style={{ fontSize: "21px", lineHeight: "1.5", fontWeight: 700, marginBottom: "6px" }}><span className="cube" aria-hidden="true"><i className="fr"><svg viewBox="0 0 24 24" fill="none" stroke="#fff" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round">{icon}</svg></i><i className="sd"></i><i className="tp"></i></span>{title}</dt><dd style={{ margin: "0", fontSize: "16px", lineHeight: "1.85", color: "#3F5452" }}>{text}</dd></div>
          ))}
        </dl>
      </div>
    </section>
    {/* START + FAQ */}
    <section id="faq" className="dp" style={{ background: "radial-gradient(70% 70% at 20% 10%,#fff 0%,rgba(255,255,255,0) 100%),linear-gradient(180deg,#FBFDFC,#EAF3F1)", padding: "120px 0" }}>
      <div className="wrap two faqg" style={{ display: "grid", gridTemplateColumns: "repeat(2,minmax(0,1fr))", gap: "80px" }}>
        <div>
          <h2 className="d h2 up" style={{ marginBottom: "36px" }}>تشتغل في أيام، مش شهور</h2>
          <ol style={{ margin: "0", padding: "0", listStyle: "none", display: "grid", gap: "30px" }}>
            {STEPS.map(([title, text], i) => (
            <li key={title} className="up" style={{ display: "flex", gap: "20px" }}><span className="d" aria-hidden="true" style={{ flex: "none", width: "44px", height: "44px", background: "#0B7A70", color: "#fff", display: "grid", placeItems: "center", fontWeight: 700, fontSize: "19px", borderRadius: "10px" }}>{i + 1}</span><div><h3 className="d" style={{ margin: "4px 0 6px", fontSize: "21px", fontWeight: 700 }}>{title}</h3><p style={{ margin: "0", fontSize: "16px", lineHeight: "1.85", color: "#3F5452" }}>{text}</p></div></li>
            ))}
          </ol>
        </div>
        <div>
          <h2 className="d h2 up" style={{ marginBottom: "20px" }}>أسئلة قبل ما تبدأ</h2>
          {FAQ.map(([q, a], i) => (
          <details key={q} open={i === 0} style={{ borderBottom: "1px solid #C2D1CE", padding: "20px 0" }}><summary className="d" style={{ display: "flex", justifyContent: "space-between", gap: "16px", fontWeight: 600, fontSize: "18px", lineHeight: "1.6" }}>{q}<span className="pl" aria-hidden="true" style={{ fontSize: "26px", lineHeight: 1, color: "#0B7A70" }}>+</span></summary><p style={{ margin: "10px 0 0", fontSize: "16px", lineHeight: "1.9", color: "#3F5452" }}>{a}</p></details>
          ))}
        </div>
      </div>
    </section>
    {/* FORM */}
    <section id="start" className="dp" style={{ "--o": ".15", background: "radial-gradient(60% 80% at 75% 40%,#14403C 0%,rgba(20,64,60,0) 100%),#0A1719", color: "#fff", padding: "130px 0 140px" }}>
      <div className="wrap two stg" style={{ display: "grid", gridTemplateColumns: "repeat(2,minmax(0,1fr))", gap: "64px", alignItems: "center" }}>
        <div>
          <h2 className="d up" style={{ margin: "0 0 20px", fontSize: "clamp(36px,4.9vw,68px)", lineHeight: "1.75", fontWeight: 800 }}>دلوقتي شوفها <span style={{ color: "#7FCDC0" }}>بأرقامك إنت</span></h2>
          <p className="up" style={{ margin: "0 0 24px", fontSize: "18px", lineHeight: "1.85", color: "#C2D1CE", maxWidth: "440px" }}>أسبوعين تجربة على بيانات شركتك. سيب رقمك ونكلّمك نجهّزها معاك.</p>
          <div style={{ display: "grid", gap: "12px", justifyItems: "start" }}>
            {wa && <a href={wa} target="_blank" rel="noopener noreferrer" aria-label={`واتساب ${c.phone || c.whatsapp}`} className="d" style={{ fontSize: "21px", fontWeight: 600, color: "#7FCDC0", display: "inline-flex", alignItems: "center", gap: "14px", padding: "4px 0", textDecoration: "none" }}><span aria-hidden="true" style={{ flex: "none", width: "48px", height: "48px", borderRadius: "14px", background: "#7FCDC0", display: "grid", placeItems: "center" }}><svg viewBox="0 0 24 24" fill="#0A1719" style={{ width: "25px", height: "25px", display: "block" }}><path d="M17.472 14.382c-.297-.149-1.758-.867-2.03-.967-.273-.099-.471-.148-.67.15-.197.297-.767.966-.94 1.164-.173.199-.347.223-.644.075-.297-.15-1.255-.463-2.39-1.475-.883-.788-1.48-1.761-1.653-2.059-.173-.297-.018-.458.13-.606.134-.133.298-.347.446-.52.149-.174.198-.298.298-.497.099-.198.05-.371-.025-.52-.075-.149-.669-1.612-.916-2.207-.242-.579-.487-.5-.669-.51-.173-.008-.371-.01-.57-.01-.198 0-.52.074-.792.372-.272.297-1.04 1.016-1.04 2.479 0 1.462 1.065 2.875 1.213 3.074.149.198 2.096 3.2 5.077 4.487.709.306 1.262.489 1.694.625.712.227 1.36.195 1.871.118.571-.085 1.758-.719 2.006-1.413.248-.694.248-1.289.173-1.413-.074-.124-.272-.198-.57-.347m-5.421 7.403h-.004a9.87 9.87 0 01-5.031-1.378l-.361-.214-3.741.982.998-3.648-.235-.374a9.86 9.86 0 01-1.51-5.26c.001-5.45 4.436-9.884 9.888-9.884 2.64 0 5.122 1.03 6.988 2.898a9.825 9.825 0 012.893 6.994c-.003 5.45-4.437 9.884-9.885 9.884m8.413-18.297A11.815 11.815 0 0012.05 0C5.495 0 .16 5.335.157 11.892c0 2.096.547 4.142 1.588 5.945L.057 24l6.305-1.654a11.882 11.882 0 005.683 1.448h.005c6.554 0 11.89-5.335 11.893-11.893a11.821 11.821 0 00-3.48-8.413Z"></path></svg></span><span dir="ltr" style={{ textDecoration: "underline", textUnderlineOffset: "6px", textDecorationThickness: "1.5px" }}>{c.phone || c.whatsapp}</span></a>}
            {c.email && <a href={`mailto:${c.email}`} className="d" style={{ fontSize: "21px", fontWeight: 600, color: "#7FCDC0", display: "inline-flex", alignItems: "center", gap: "14px", padding: "4px 0", textDecoration: "none" }}><span aria-hidden="true" style={{ flex: "none", width: "48px", height: "48px", borderRadius: "14px", background: "#7FCDC0", display: "grid", placeItems: "center" }}><svg style={{ width: "25px", height: "25px", display: "block" }} viewBox="0 0 24 24" fill="none" stroke="#0A1719" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round"><path d="m22 7-8.991 5.727a2 2 0 0 1-2.009 0L2 7"></path> <rect x="2" y="4" width="20" height="16" rx="2"></rect></svg></span><span dir="ltr" style={{ textDecoration: "underline", textUnderlineOffset: "6px", textDecorationThickness: "1.5px" }}>{c.email}</span></a>}
          </div>
        </div>
        <LeadForm c={c} preview={preview} />
      </div>
    </section>
    <footer style={{ background: "#0A1719", borderTop: "1px solid #23393C", color: "#A9BDBA" }}>
      <div className="wrap" style={{ paddingTop: "26px", paddingBottom: "26px", display: "flex", flexWrap: "wrap", gap: "20px", alignItems: "center", justifyContent: "space-between", fontSize: "14px" }}>
        <span><bdi dir="ltr">© {new Date().getFullYear()} Hacket Studio</bdi> · جميع الحقوق محفوظة</span>
        <span>{c.address} · <a href={`mailto:${c.email}`} dir="ltr" style={{ color: "#A9BDBA" }}>{c.email}</a></span>
        <a href="https://hacket.studio" target="_blank" rel="noopener" style={{ display: "flex", alignItems: "center", gap: "10px", color: "#A9BDBA", textDecoration: "none", direction: "ltr" }}>Powered by <HacketStudioLogo height={14} tone="dark" /></a>
      </div>
    </footer>
  </div>
  );
}
