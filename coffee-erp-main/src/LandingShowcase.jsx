/* أقسام العرض في صفحة الموقع: شاشات توضيحية مرسومة بالكود (من غير صور)
   بتبان حادة على أي شاشة، ومفيهاش بيانات عملاء حقيقية */
import { MapPin, TrendingUp, Receipt, Gift, ShieldCheck, WifiOff, Warehouse, ClipboardList, RotateCcw, ArrowLeftRight, Navigation, Timer, Store, Route, CalendarRange, Target, FileSpreadsheet, AlertCircle, Sparkles } from "lucide-react";

/* سكرين شوتات حقيقية من السيستم (ببيانات تجريبية) — في public/landing */
function Browser({ src, alt }) {
  return (
    <div className="rounded-2xl border border-stone-200 bg-white shadow-xl overflow-hidden">
      <div className="flex items-center gap-2 px-3 py-2 border-b border-stone-200 bg-stone-50" dir="ltr">
        <span className="flex gap-1.5"><i className="w-2.5 h-2.5 rounded-full bg-stone-300" /><i className="w-2.5 h-2.5 rounded-full bg-stone-300" /><i className="w-2.5 h-2.5 rounded-full bg-stone-300" /></span>
        <span className="mx-auto text-[11px] text-stone-400 bg-white border border-stone-200 rounded-md px-3 py-0.5">Hacket ERP</span>
      </div>
      <img src={src} alt={alt} loading="lazy" className="block w-full h-auto" />
    </div>
  );
}
function Phone({ src, alt }) {
  return (
    <div className="mx-auto w-64 sm:w-80 rounded-[2.2rem] bg-stone-900 p-2.5 shadow-2xl border border-white/10">
      <img src={src} alt={alt} loading="lazy" width="620" height="1342" className="block w-full h-auto rounded-[1.7rem]" />
    </div>
  );
}
const InvoiceShot = () => <Phone src="/landing/invoice.webp" alt="فاتورة المندوب جاهزة للمشاركة على واتساب" />;
const VanShot = () => <Browser src="/landing/vans.webp" alt="رصيد عربيات المناديب" />;
const MapShot = () => <Browser src="/landing/map.webp" alt="خريطة المناديب والعملاء وخط السير" />;
const ReportShot = () => <Browser src="/landing/reports.webp" alt="تقرير المبيعات والتارجت" />;

const ROWS = [
  { k: "المبيعات والفواتير", K: Receipt, t: "فاتورة من الموبايل — توصل للعميل واتساب", d: "المندوب يختار العميل والأصناف، والعروض والهدايا تتحسب لوحدها. الفاتورة تطلع صورة واضحة باسم شركتك وتتبعت بضغطة.", M: InvoiceShot,
    items: [[Receipt, "فاتورة في ثواني", "كاش أو آجل أو جزء، والسعر من الإدارة"], [Gift, "عروض وهدايا", "بحد أقصى إنت بتحدده لكل صنف"], [ShieldCheck, "تعديل بموافقة", "المندوب يطلب والإدارة توافق أو ترفض"], [WifiOff, "شغال من غير نت", "الفواتير تترفع أول ما النت يرجع"]] },
  { k: "المخازن والعربيات", K: Warehouse, t: "كل كرتونة معروف مكانها — في المخزن ولا في العربية", d: "المندوب بيبيع من بضاعة عربيته بس. لما تخلص يطلب تحميل، ومسؤول المخزن يجهّزه، والرصيد يتحدث في نفس اللحظة.", M: VanShot, wide: true, zooms: [{ src: "/landing/zoom-van.webp", alt: "عربية مندوب: الرصيد بالكرتونة والعلبة", cls: "w-[42%] -bottom-12" }],
    items: [[Warehouse, "مخازن وفروع", "أكتر من مخزن، وكل مندوب على مخزنه"], [ClipboardList, "طلبات تحميل", "المندوب يطلب والمخزن يجهّز ويحمّل"], [ArrowLeftRight, "حركة كاملة", "رصيد أول وآخر المدة لكل عربية"], [RotateCcw, "تصفير وجرد", "نزّل حمولة العربية للمخزن بضغطة"]] },
  { k: "المتابعة", K: MapPin, t: "مناديبك على الخريطة، وعملاءك في أماكنهم", d: "مكان كل مندوب بيتحدث وهو شغال، وخط سيره في اليوم. ومكان كل محل بيتسجل من عند العميل، فالمندوب يعرف الأقرب ليه.", M: MapShot, wide: true, zooms: [{ src: "/landing/zoom-reps.webp", alt: "المناديب وآخر تحديث لمكانهم", cls: "w-[40%] -bottom-10" }],
    items: [[Timer, "بدء وإنهاء العمل", "ساعات شغل كل مندوب كل يوم"], [Route, "خط السير", "الطريق اللي مشي فيه من الصبح"], [Store, "مكان كل محل", "يتسجل من عند العميل بضغطة"], [Navigation, "الأقرب ليّا", "ترتيب العملاء حسب المسافة"]] },
  { k: "التقارير", K: TrendingUp, t: "الأرقام اللي محتاجها، من غير ما تستنى آخر الشهر", d: "مبيعات وتحصيل كل مندوب وكل خط، والتارجت متقسّم على أيام الشغل، فالمندوب يعرف خلّص تارجت النهارده ولا لأ.", M: ReportShot, wide: true, zooms: [{ src: "/landing/zoom-sales.webp", alt: "مبيعات الشهر", cls: "w-[40%] -top-8" }, { src: "/landing/zoom-profit.webp", alt: "ربح الشهر والتكلفة والعمولة", cls: "w-[40%] -bottom-10" }],
    items: [[CalendarRange, "أي فترة", "النهارده أو الشهر أو من وإلى"], [Target, "تارجت يومي", "متقسّم على أيام الشغل لوحده"], [AlertCircle, "أعمار الديون", "العملاء المتأخرين في الدفع"], [FileSpreadsheet, "تصدير Excel", "أي تقرير بضغطة"]] },
];

const Items = ({ items, cls = "" }) => (
  <div className={"grid grid-cols-2 gap-x-5 gap-y-7 " + cls}>{items.map(([I, h, x]) => (
    <div key={h}>
      <div className="w-11 h-11 rounded-xl bg-white border border-stone-200 shadow-sm text-brand-700 flex items-center justify-center mb-3"><I size={20} /></div>
      <div className="font-bold mb-1">{h}</div><div className="text-sm text-stone-600 leading-6">{x}</div>
    </div>))}</div>
);
const Badge = ({ K, k }) => <div className="inline-flex items-center gap-2 text-sm font-semibold text-brand-800 bg-brand-50 border border-brand-100 rounded-full px-3 py-1 mb-5"><K size={15} />{k}</div>;

/* أجزاء مكبّرة طايرة على طرف الصورة: بتوضّح أهم حاجة من غير ما تغطي الشاشة */
function Zooms({ zooms, outer }) {
  return (zooms || []).map((z, j) => (
    <img key={j} src={z.src} alt={z.alt} loading="lazy"
      className={"hidden sm:block absolute z-10 h-auto rounded-xl bg-white shadow-2xl shadow-stone-900/25 ring-1 ring-stone-900/10 " + z.cls + " " + (outer === "left" ? "left-2 xl:-left-10" : "right-2 xl:-right-10")} />
  ));
}

export default function Showcase() {
  return (
    <div id="tour">
      {ROWS.map(({ k, K, t, d, items, M, wide, zooms }, i) => {
        const flip = i % 2 === 1; // الصورة على اليمين في الصفوف الفردية
        return (
          <section key={k} className={(flip ? "bg-[#F5F8F7]" : "bg-white border-y border-stone-200") + " overflow-hidden"}>
            <div className={"max-w-6xl mx-auto px-4 py-20 lg:py-24 grid gap-12 lg:gap-16 items-center " + "lg:grid-cols-2"}>
              <div className={flip ? "lg:order-2" : ""}>
                <Badge K={K} k={k} />
                <h3 className="text-2xl md:text-[2rem] font-bold leading-[1.45] mb-4">{t}</h3>
                <p className="text-stone-600 leading-8 mb-9">{d}</p>
                <Items items={items} />
              </div>
              <div className={"relative " + (flip ? "lg:order-1" : "") + (wide ? " sm:mb-6 sm:mt-4" : "")}>
                {wide ? <><M /><Zooms zooms={zooms} outer={flip ? "right" : "left"} /></> : <div className="rounded-3xl p-5 md:p-8 bg-[#F5F8F7]"><M /></div>}
              </div>
            </div>
          </section>);
      })}
    </div>
  );
}
