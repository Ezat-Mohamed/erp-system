/* =====================================================================
   لوحة المزوّد: إنت بتتحكم منها في كل الشركات اللي شغالة على السيستم
   افتحها من أي نسخة: الرابط + #vendor  (مثلاً https://erp-coffe.vercel.app/#vendor)
   كل شركة ليها مشروع Supabase لوحدها، والدخول عليها بكلمة سر المزوّد اللي اتحطت بـ vendor_set_secret.
   بيانات الشركات (الرابط والمفتاح العام) بتتحفظ على جهازك إنت بس.
   ===================================================================== */
import { useState, useEffect, useCallback } from "react";
import { supabase as hub } from "./supabase.js";
import { HacketErpLogo } from "./HacketLogo.jsx";
import { card, inp, btnP, btnS, N, nf, money, day, ago, toInputDate, daysLeft, ROLE, call, Modal, Field } from "./vendorKit.jsx";
import { UsersManager, DemoView, TeamView, SetupGuide, teamRoleName } from "./VendorTeam.jsx";
import { LandingEditor, LeadsView, useNewLeads } from "./VendorLanding.jsx";
import {
  Building2, Plus, RefreshCw, Lock, Unlock, CalendarPlus, Users, Save, Trash2, X, Loader2, ShieldCheck, Hourglass, AlertTriangle,
  Ban, KeyRound, Database, Receipt, Activity, ChevronLeft, Bell, Eye, EyeOff, Download, Wallet, LogIn, Inbox, Globe, Sparkles,
} from "lucide-react";

// الأجزاء اللي ينفع تتباع لوحدها. الأساسي (البيع والعملاء والمناديب والمخازن والتقارير) دايماً شغال
const FEATURES = [
  ["accounting", "الحسابات", "القيود والسندات وأرصدة العملاء والموردين والقوائم المالية + حساب المحاسب"],
  ["treasury", "الخزنة والمرتبات والفروع", "الخزن وفودافون كاش والمصروفات والسلف والمرتبات والفروع"],
  ["callcenter", "الكول سنتر", "موظف الاتصال وسجل المكالمات والزيارات المطلوبة"],
  ["hr", "الموارد البشرية (HR)", "ملف الموظف والحضور بالموبايل والإجازات والإضافي والتأمينات والمرتبات وقسيمة المرتب + حساب موارد بشرية"],
  ["returns", "المرتجعات", "مرتجعات المبيعات من المناديب"],
  ["offers", "العروض والخصومات", "العروض التلقائية وأنواع الخصم في الفاتورة"],
  ["map", "الخريطة", "خريطة العملاء والمناديب"],
];
const PACKAGES = [
  ["أساسي", []],
  ["متوسط", ["accounting", "returns", "offers", "map"]],
  ["كامل", FEATURES.map((x) => x[0])],
];
const FREE_DB = 500 * 1024 * 1024;

// الشركات محفوظة في جدول vendor_clients في مشروعك إنت (محمي بتسجيل دخولك)
const fromRow = (r) => ({ id: r.id, name: r.name, url: r.url, key: r.anon_key, secret: r.secret || "", appUrl: r.app_url || "", isDemo: !!r.is_demo });

function statusOf(s) {
  const l = s?.license; if (!l) return { label: "—", tone: "stone" };
  if (l.plan === "suspended") return { label: "موقوف", tone: "red", icon: Ban };
  if (l.readOnly) return { label: l.plan === "readonly" ? "قراءة بس" : "متأخر — قراءة بس", tone: "red", icon: Eye };
  if (l.locked) return { label: l.plan === "trial" ? "التجربة خلصت" : "متأخر — واقف", tone: "red", icon: Lock };
  if (l.plan === "trial") return { label: `تجربة • باقي ${nf(daysLeft(l.trialUntil))} يوم`, tone: "blue", icon: Hourglass };
  const d = daysLeft(l.paidUntil);
  if (d != null && d < 0) return { label: `متأخر ${nf(-d)} يوم (سماح)`, tone: "amber", icon: AlertTriangle };
  if (d != null && d <= 5) return { label: `بيتجدد بعد ${nf(d)} يوم`, tone: "amber", icon: Hourglass };
  return { label: d != null ? `مفعّل لحد ${day(l.paidUntil)}` : "مفعّل", tone: "green", icon: ShieldCheck };
}
const TONE = { red: "bg-rose-100 text-rose-800", blue: "bg-sky-100 text-sky-800", amber: "bg-brand-100 text-brand-900", green: "bg-emerald-100 text-emerald-800", stone: "bg-stone-100 text-stone-700" };
const Badge = ({ s }) => { const I = s.icon; return <span className={"inline-flex items-center gap-1 text-xs font-semibold rounded-full px-2.5 py-1 " + TONE[s.tone]}>{I && <I size={13} />}{s.label}</span>; };

/* ---------------- إضافة شركة ---------------- */
function ClientForm({ c, onSave, onDelete, onClose }) {
  const isEdit = !!c?.id;
  const [f, setF] = useState({ name: "", url: "", key: "", secret: "", appUrl: "", isDemo: false, ...(c || {}) });
  const [show, setShow] = useState(false);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const save = async () => {
    setErr(""); setBusy(true);
    const x = { ...f, id: f.id || "tmp" + Date.now(), url: f.url.trim().replace(/\/$/, ""), key: f.key.trim(), appUrl: (f.appUrl || "").trim().replace(/\/+$/, "").replace(/#.*$/, "") };
    if (x.appUrl && !/^https:\/\/[^\s]+$/.test(x.appUrl)) { setErr("رابط موقع الشركة لازم يبدأ بـ https://"); setBusy(false); return; }
    try { await call(x, f.secret, "vendor_status"); await onSave(x); }
    catch (e) { setErr(e.message); }
    setBusy(false);
  };
  return (
    <Modal title={isEdit ? `تعديل ${c.name}` : "إضافة شركة"} onClose={onClose}>
      <Field label="اسم الشركة (عندك)"><input className={inp} value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} placeholder="مثال: شركة النور للتوزيع" /></Field>
      <Field label="رابط موقع الشركة" hint="اللينك اللي الشركة بتفتح منه السيستم (من Vercel). محتاجينه لزرار «ادخل كأدمن»"><input className={inp} dir="ltr" value={f.appUrl || ""} onChange={(e) => setF({ ...f, appUrl: e.target.value })} placeholder="https://company-name.vercel.app" /></Field>
      <Field label="Project URL" hint="من Supabase → Project Settings → API"><input className={inp} dir="ltr" value={f.url} onChange={(e) => setF({ ...f, url: e.target.value })} placeholder="https://xxxx.supabase.co" /></Field>
      <Field label="anon public key" hint="المفتاح العام (anon) بس. أوعى تحط الـ service_role هنا"><input className={inp} dir="ltr" value={f.key} onChange={(e) => setF({ ...f, key: e.target.value })} /></Field>
      <Field label="كلمة سر المزوّد" hint="اللي حطيتها بـ vendor_set_secret في الشركة دي">
        <div className="relative"><input className={inp + " pl-10"} dir="ltr" type={show ? "text" : "password"} value={f.secret} onChange={(e) => setF({ ...f, secret: e.target.value })} />
          <button type="button" className="absolute left-2 top-2.5 text-stone-500" onClick={() => setShow(!show)} aria-label={show ? "إخفاء" : "إظهار"}>{show ? <EyeOff size={18} /> : <Eye size={18} />}</button></div>
      </Field>
      <label className="flex items-center gap-2 text-sm mb-3"><input type="checkbox" checked={!!f.isDemo} onChange={(e) => setF({ ...f, isDemo: e.target.checked })} />دي شركة ديمو (للعملاء المحتملين)</label>
      {err && <div className="mb-3 text-sm bg-rose-50 text-rose-800 rounded-lg p-2">{err}</div>}
      <div className="flex gap-2">
        <button className={btnP + " flex-1"} disabled={busy || !f.name.trim() || !f.url.trim() || !f.key.trim() || !f.secret} onClick={save}>{busy ? <Loader2 size={18} className="animate-spin" /> : <Save size={18} />}اتصل واحفظ</button>
        {isEdit && <button className={btnS + " !text-rose-700"} onClick={() => onDelete(c)}><Trash2 size={18} />شيلها</button>}
      </div>
    </Modal>
  );
}

/* ---------------- دفعات الاشتراك (محفوظة في مشروعك) ---------------- */
function Payments({ c, l, patch }) {
  const [rows, setRows] = useState(null);
  const [err, setErr] = useState("");
  const [f, setF] = useState({ amount: l.price || "", paidAt: new Date().toISOString().slice(0, 10), months: 1, method: "", note: "", extend: true });
  const [busy, setBusy] = useState(false);
  const load = useCallback(async () => {
    const { data, error } = await hub.from("vendor_payments").select("*").eq("client_id", c.id).order("paid_at", { ascending: false });
    if (error) setErr(/vendor_payments/.test(error.message) ? "سجل الدفعات محتاج تشغّل vendor_hub.sql تاني في مشروعك" : error.message); else setRows(data || []);
  }, [c.id]);
  useEffect(() => { load(); }, [load]);
  const add = async () => {
    setBusy(true); setErr("");
    const { error } = await hub.from("vendor_payments").insert({ client_id: c.id, amount: N(f.amount), paid_at: f.paidAt, months: Math.max(0, Math.floor(N(f.months))), method: f.method || null, note: f.note || null });
    if (error) { setErr(error.message); setBusy(false); return; }
    if (f.extend && N(f.months) > 0) {
      const base = l.paidUntil && new Date(l.paidUntil) > new Date() ? new Date(l.paidUntil) : new Date(); base.setMonth(base.getMonth() + Math.floor(N(f.months)));
      await patch({ plan: "active", paidUntil: base.toISOString() }, `اتسجلت الدفعة واتجدد لحد ${day(base.toISOString())} ✔`);
    }
    setF({ ...f, note: "" }); await load(); setBusy(false);
  };
  const del = async (id) => { if (!window.confirm("تمسح الدفعة دي من السجل؟")) return; await hub.from("vendor_payments").delete().eq("id", id); load(); };
  const total = (rows || []).reduce((a, r) => a + N(r.amount), 0);
  return (
    <div className={card}>
      <h3 className="font-bold mb-3 flex items-center gap-2"><Wallet size={18} />دفعات الاشتراك<span className="mr-auto text-sm font-normal text-stone-500">الإجمالي {money(total)}</span></h3>
      {err && <div className="text-sm bg-rose-50 text-rose-800 rounded-lg p-2 mb-2">{err}</div>}
      <div className="grid grid-cols-2 sm:grid-cols-5 gap-2 items-end mb-3">
        <Field label="المبلغ"><input className={inp} type="number" min="0" value={f.amount} onChange={(e) => setF({ ...f, amount: e.target.value })} /></Field>
        <Field label="التاريخ"><input className={inp} type="date" value={f.paidAt} onChange={(e) => setF({ ...f, paidAt: e.target.value })} /></Field>
        <Field label="عن كام شهر"><input className={inp} type="number" min="0" value={f.months} onChange={(e) => setF({ ...f, months: e.target.value })} /></Field>
        <Field label="طريقة الدفع"><input className={inp} value={f.method} onChange={(e) => setF({ ...f, method: e.target.value })} placeholder="كاش / فودافون" /></Field>
        <button className={btnP + " mb-3"} disabled={busy || !(N(f.amount) > 0)} onClick={add}>{busy ? <Loader2 size={18} className="animate-spin" /> : <Plus size={18} />}سجّل الدفعة</button>
      </div>
      <label className="flex items-center gap-2 text-sm mb-3"><input type="checkbox" checked={f.extend} onChange={(e) => setF({ ...f, extend: e.target.checked })} />مدّ الاشتراك بعدد الشهور دي كمان</label>
      {rows === null ? <Loader2 className="animate-spin text-stone-400" /> : rows.length === 0 ? <div className="text-sm text-stone-500">مفيش دفعات متسجلة</div> : (
        <div className="overflow-x-auto"><table className="w-full text-sm"><tbody>{rows.map((r) => (
          <tr key={r.id} className="border-t"><td className="px-2 py-1.5">{day(r.paid_at)}</td><td className="px-2 py-1.5 font-semibold">{money(r.amount)}</td>
            <td className="px-2 py-1.5">{r.months ? `${nf(r.months)} شهر` : "—"}</td><td className="px-2 py-1.5 text-stone-500">{r.method || ""}{r.note ? ` • ${r.note}` : ""}</td>
            <td className="px-2 py-1.5"><button className="text-stone-400 hover:text-rose-600" aria-label="مسح" title="مسح" onClick={() => del(r.id)}><Trash2 size={15} /></button></td></tr>))}</tbody></table></div>)}
    </div>
  );
}

/* ---------------- تفاصيل شركة ---------------- */
function ClientPanel({ c, s, secret, onChanged, onBack, onEdit, can }) {
  const l = s.license;
  const fromServer = (l) => ({
    plan: l.plan, trialUntil: toInputDate(l.trialUntil), paidUntil: toInputDate(l.paidUntil), graceDays: l.graceDays ?? 3, maxUsers: l.maxUsers ?? "",
    planName: l.planName || "", price: l.price ?? "", clientName: l.clientName || "", vendorName: l.vendorName || "", vendorPhone: l.vendorPhone || "",
    suspendMessage: l.suspendMessage || "", notice: l.notice || "", features: Object.fromEntries(FEATURES.map(([k]) => [k, l.features?.[k] !== false])),
    ...(l.overdueAction ? { overdueAction: l.overdueAction } : {}),
  });
  const [f, setF] = useState(() => fromServer(l));
  // أي تغيير اتحفظ على السيرفر بيرجع للفورم
  const sig = JSON.stringify(l);
  useEffect(() => { setF(fromServer(l)); }, [sig]); // eslint-disable-line
  const [busy, setBusy] = useState("");
  const [msg, setMsg] = useState(null);
  const [newSecret, setNewSecret] = useState("");
  const set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  const run = async (key, fn, args, okText) => {
    setBusy(key); setMsg(null);
    try { const d = await call(c, secret, fn, args); if (d && typeof d === "object") onChanged(d); setMsg({ ok: true, t: okText }); }
    catch (e) { setMsg({ ok: false, t: e.message }); }
    setBusy("");
  };
  const patch = (p, t) => run("p", "vendor_update", { p_patch: p }, t);
  const iso = (d) => (d ? new Date(d + "T23:59:00").toISOString() : "");
  const saveAll = () => patch({ ...f, trialUntil: iso(f.trialUntil), paidUntil: iso(f.paidUntil), maxUsers: f.maxUsers === "" ? "" : N(f.maxUsers),
    graceDays: N(f.graceDays), price: f.price === "" ? "" : N(f.price) }, "اتحفظ ✔ والتغيير وصل للشركة فوراً");
  const addMonth = () => { const base = l.paidUntil && new Date(l.paidUntil) > new Date() ? new Date(l.paidUntil) : new Date(); base.setMonth(base.getMonth() + 1);
    patch({ plan: "active", paidUntil: base.toISOString() }, `اتجدد لحد ${day(base.toISOString())} ✔`); };
  const addTrial = () => { const base = l.trialUntil && new Date(l.trialUntil) > new Date() ? new Date(l.trialUntil) : new Date(); base.setDate(base.getDate() + 7);
    patch({ plan: "trial", trialUntil: base.toISOString() }, `التجربة اتمدت لحد ${day(base.toISOString())} ✔`); };
  const st = statusOf(s);
  const db = N(s.dbBytes);
  return (
    <div className="space-y-4">
      <div className="flex items-center gap-2 flex-wrap">
        <button className={btnS + " !py-1.5"} onClick={onBack}><ChevronLeft size={16} className="rotate-180" />كل الشركات</button>
        <h2 className="font-bold text-xl">{c.name}</h2><Badge s={st} />
        {can("manage") && <button className="text-sm text-stone-500 underline mr-auto" onClick={onEdit}>بيانات الاتصال</button>}
      </div>
      {msg && <div className={"text-sm rounded-lg p-2 " + (msg.ok ? "bg-emerald-50 text-emerald-800" : "bg-rose-50 text-rose-800")}>{msg.t}</div>}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
        <div className={card}><div className="text-xs text-stone-500 flex items-center gap-1"><Users size={14} />المستخدمين</div><div className="text-xl font-bold">{nf(s.activeUsers)}{l.maxUsers ? ` / ${nf(l.maxUsers)}` : ""}</div></div>
        <div className={card}><div className="text-xs text-stone-500 flex items-center gap-1"><Receipt size={14} />مبيعات آخر 30 يوم</div><div className="text-xl font-bold">{money(s.sales30)}</div><div className="text-xs text-stone-500">{nf(s.invoices30)} فاتورة • {nf(s.customers)} عميل</div></div>
        <div className={card}><div className="text-xs text-stone-500 flex items-center gap-1"><Activity size={14} />آخر نشاط</div><div className="text-lg font-bold">{ago(s.lastInvoice || s.lastSignIn)}</div><div className="text-xs text-stone-500">آخر دخول {ago(s.lastSignIn)}</div></div>
        <div className={card}><div className="text-xs text-stone-500 flex items-center gap-1"><Database size={14} />حجم البيانات</div><div className="text-lg font-bold">{nf(db / 1048576, 1)} MB</div>
          <div className="h-1.5 bg-stone-100 rounded mt-1"><div className={"h-1.5 rounded " + (db > FREE_DB * 0.8 ? "bg-rose-600" : "bg-brand-600")} style={{ width: `${Math.min(100, (db / FREE_DB) * 100)}%` }} /></div>
          <div className="text-[11px] text-stone-500">من 500 MB في الباقة المجانية</div></div>
      </div>
      <div className="text-xs text-stone-500">آخر تحديث قاعدة بيانات متركب عندهم: {s.schema ? `${s.schema}` : "12 أو أقدم"}</div>
      {can("manage") && <Payments c={c} l={l} patch={patch} />}

      <div className={card}>
        <h3 className="font-bold mb-3">أوامر سريعة</h3>
        <div className="flex flex-wrap gap-2">
          {can("manage") && <>
          <button className={btnP + " !bg-emerald-600 hover:!bg-emerald-700"} disabled={!!busy} onClick={addMonth}><CalendarPlus size={18} />جدّد شهر</button>
          <button className={btnS} disabled={!!busy} onClick={addTrial}><Hourglass size={18} />مدّ التجربة 7 أيام</button>
          {l.plan !== "suspended"
            ? <button className={btnS + " !text-rose-700"} disabled={!!busy} onClick={() => { const m = window.prompt("الرسالة اللي هتظهرلهم:", f.suspendMessage || `برجاء التواصل مع ${f.vendorName || "مزوّد النظام"} لتجديد الاشتراك`); if (m != null) patch({ plan: "suspended", suspendMessage: m }, "الموقع اتوقف عندهم دلوقتي"); }}><Lock size={18} />وقّف الموقع دلوقتي</button>
            : <button className={btnP} disabled={!!busy} onClick={() => patch({ plan: "active" }, "الموقع رجع يشتغل ✔")}><Unlock size={18} />شغّل الموقع</button>}
          {l.overdueAction && l.plan !== "readonly" && <button className={btnS} disabled={!!busy} onClick={() => patch({ plan: "readonly" }, "بقى «قراءة بس»: يشوفوا بياناتهم ومايسجلوش جديد")}><Eye size={18} />قراءة بس</button>}
          {l.plan === "readonly" && <button className={btnP} disabled={!!busy} onClick={() => patch({ plan: "active" }, "رجع يشتغل عادي ✔")}><Unlock size={18} />رجّعه عادي</button>}
          <button className={btnS} disabled={!!busy} onClick={async () => {
            setBusy("b"); setMsg(null);
            try { const d = await call(c, secret, "vendor_backup");
              const a = document.createElement("a"); a.href = URL.createObjectURL(new Blob([JSON.stringify(d)], { type: "application/json" }));
              a.download = `backup-${(c.code || "client")}-${new Date().toISOString().slice(0, 10)}.json`; document.body.appendChild(a); a.click(); a.remove(); setMsg({ ok: true, t: "اتنزلت النسخة الاحتياطية ✔" });
            } catch (e) { setMsg({ ok: false, t: /vendor_backup/.test(e.message) ? "النسخة الاحتياطية محتاجة ملف 15_daily.sql يتشغل في الشركة دي" : e.message }); }
            setBusy("");
          }}>{busy === "b" ? <Loader2 size={18} className="animate-spin" /> : <Download size={18} />}نسخة احتياطية</button>
          </>}
          <button className={btnS} disabled={!!busy} title={c.appUrl ? "يفتح السيستم بتاعهم كأدمن في تاب جديدة" : "حط رابط موقع الشركة الأول من «تعديل»"} onClick={async () => {
            setMsg(null);
            if (!c.appUrl) { setMsg({ ok: false, t: "حط «رابط موقع الشركة» الأول من زرار التعديل ✎" }); return; }
            const w = window.open("about:blank", "_blank");
            setBusy("s");
            try {
              const d = await call(c, secret, "vendor_support_login");
              if (w) w.location.href = `${c.appUrl}/#support=${d.token}`; else window.location.href = `${c.appUrl}/#support=${d.token}`;
              setMsg({ ok: true, t: "اتفتح السيستم بتاعهم كأدمن في تاب جديدة. أي تعديل هتعمله هيتسجل باسم «الدعم الفني»" });
            } catch (e) { if (w) w.close(); setMsg({ ok: false, t: /vendor_support_login/.test(e.message) ? "الدخول كأدمن محتاج ملف 17_support.sql يتشغل في الشركة دي" : e.message }); }
            setBusy("");
          }}>{busy === "s" ? <Loader2 size={18} className="animate-spin" /> : <LogIn size={18} />}ادخل كأدمن</button>
        </div>
        <p className="text-xs text-stone-500 mt-2">الإيقاف بيوصل فوراً لكل المستخدمين، والبيانات بتفضل محفوظة. الاشتراك المدفوع بيقف لوحده بعد تاريخ الانتهاء + أيام السماح.</p>
      </div>

      {can("manage") && <>
      <div className="grid lg:grid-cols-2 gap-4">
        <div className={card}>
          <h3 className="font-bold mb-3">الاشتراك والباقة</h3>
          <div className="grid grid-cols-2 gap-x-3">
            <Field label="الحالة"><select className={inp} value={f.plan} onChange={set("plan")}><option value="trial">تجربة</option><option value="active">مفعّل (مدفوع)</option><option value="suspended">موقوف</option>{l.overdueAction && <option value="readonly">قراءة بس</option>}</select></Field>
            <Field label="عدد المستخدمين المسموح" hint="فاضي = مفتوح"><input className={inp} type="number" min="1" value={f.maxUsers} onChange={set("maxUsers")} /></Field>
            {f.plan === "trial" && <Field label="التجربة لحد"><input className={inp} type="date" value={f.trialUntil} onChange={set("trialUntil")} /></Field>}
            {f.plan !== "trial" && <Field label="مدفوع لحد" hint="فاضي = من غير تاريخ انتهاء"><input className={inp} type="date" value={f.paidUntil} onChange={set("paidUntil")} /></Field>}
            {f.plan !== "trial" && <Field label="أيام السماح بعد الانتهاء"><input className={inp} type="number" min="0" value={f.graceDays} onChange={set("graceDays")} /></Field>}
            {f.plan === "active" && l.overdueAction && <Field label="لو عدّى السماح ومادفعش"><select className={inp} value={f.overdueAction} onChange={set("overdueAction")}>
              <option value="lock">الموقع يقف خالص</option><option value="readonly">يبقى «قراءة بس»</option></select></Field>}
            <Field label="اسم الباقة"><input className={inp} value={f.planName} onChange={set("planName")} placeholder="مثال: 5 مستخدمين" /></Field>
            <Field label="السعر الشهري (عندك بس)"><input className={inp} type="number" min="0" value={f.price} onChange={set("price")} /></Field>
          </div>
          <div className="text-sm font-semibold mb-2">الأجزاء المتاحة في الباقة</div>
          <div className="flex flex-wrap gap-1.5 mb-2">{PACKAGES.map(([n, on]) => (
            <button key={n} type="button" className={btnS + " !py-1 text-xs"} onClick={() => setF({ ...f, planName: f.planName || n, features: Object.fromEntries(FEATURES.map(([k]) => [k, on.includes(k)])) })}>باقة {n}</button>))}</div>
          {FEATURES.map(([k, t, d]) => <label key={k} className="flex items-start gap-2 mb-2 text-sm"><input type="checkbox" className="mt-1" checked={f.features[k]} onChange={(e) => setF({ ...f, features: { ...f.features, [k]: e.target.checked } })} />
            <span><b>{t}</b><span className="block text-xs text-stone-500">{d}</span></span></label>)}
          <p className="text-xs text-stone-500">الأساسي دايماً شغال: البيع والفواتير والعملاء والمناديب والمخازن والعربيات والتقارير. أي جزء بتقفله بيختفي عندهم فوراً، وبياناته بتفضل محفوظة لو فتحته بعدين.</p>
        </div>
        <div className={card}>
          <h3 className="font-bold mb-3">الرسايل والتواصل</h3>
          <Field label="رسالة لكل المستخدمين (بتظهر فوق)" hint="مثال: برجاء سداد اشتراك الشهر قبل يوم 5. فاضي = مفيش رسالة"><textarea rows={2} className={inp} value={f.notice} onChange={set("notice")} /></Field>
          <Field label="رسالة الإيقاف"><textarea rows={2} className={inp} value={f.suspendMessage} onChange={set("suspendMessage")} placeholder="برجاء التواصل معانا لتجديد الاشتراك" /></Field>
          <div className="grid grid-cols-2 gap-x-3">
            <Field label="اسمك"><input className={inp} value={f.vendorName} onChange={set("vendorName")} /></Field>
            <Field label="رقمك"><input className={inp} dir="ltr" value={f.vendorPhone} onChange={set("vendorPhone")} /></Field>
          </div>
          <Field label="اسم العميل"><input className={inp} value={f.clientName} onChange={set("clientName")} /></Field>
        </div>
      </div>
      <button className={btnP + " w-full sm:w-auto"} disabled={!!busy} onClick={saveAll}>{busy === "p" ? <Loader2 size={18} className="animate-spin" /> : <Save size={18} />}حفظ كل التعديلات</button>
      </>}

      <UsersManager c={c} s={s} secret={secret} onChanged={onChanged} />

      {can("manage") &&       <div className={card}>
        <h3 className="font-bold mb-2 flex items-center gap-2"><KeyRound size={18} />تغيير كلمة سر المزوّد للشركة دي</h3>
        <div className="flex gap-2 flex-wrap"><input className={inp + " !w-auto flex-1"} dir="ltr" type="password" placeholder="12 حرف على الأقل" value={newSecret} onChange={(e) => setNewSecret(e.target.value)} />
          <button className={btnS} disabled={newSecret.length < 12 || !!busy} onClick={async () => { await run("s", "vendor_change_secret", { p_new: newSecret }, "اتغيرت ✔"); onEdit(newSecret); setNewSecret(""); }}>غيّر</button></div>
      </div>}
    </div>
  );
}

/* ---------------- اللوحة ---------------- */
/* ---------------- دخولك إنت ---------------- */
export default function VendorConsole() {
  const [session, setSession] = useState(undefined);
  useEffect(() => {
    document.title = "لوحة المزوّد";
    if (!hub) { setSession(null); return; }
    hub.auth.getSession().then(({ data }) => setSession(data.session || null));
    const { data } = hub.auth.onAuthStateChange((_e, s) => setSession(s || null));
    return () => data.subscription.unsubscribe();
  }, []);
  if (!hub) return <Shell><div className={card}>لوحة المزوّد محتاجة إعدادات Supabase (VITE_SUPABASE_URL و VITE_SUPABASE_ANON_KEY) في النسخة دي.</div></Shell>;
  if (session === undefined) return <Shell><Loader2 className="animate-spin mx-auto text-stone-400" /></Shell>;
  if (!session) return <VendorLogin />;
  return <VendorGate session={session} />;
}
// لازم الحساب يكون متسجل «مزوّد» في vendor_admins، غير كده بيخرج
function VendorGate({ session }) {
  const [ok, setOk] = useState(null);
  useEffect(() => { hub.rpc("is_vendor").then(({ data, error }) => setOk(error ? "setup" : !!data)); }, [session.user.id]);
  if (ok === null) return <Shell><Loader2 className="animate-spin mx-auto text-stone-400" /></Shell>;
  if (ok !== true) return (
    <Shell><div className="bg-white rounded-2xl p-6 max-w-sm text-center space-y-3">
      <Ban className="mx-auto text-rose-600" size={36} />
      <div className="font-bold">{ok === "setup" ? "شغّل ملف vendor_hub.sql في مشروعك الأول" : "الحساب ده مش حساب مزوّد"}</div>
      <button className={btnS} onClick={() => hub.auth.signOut()}>خروج</button>
    </div></Shell>);
  return <Console email={session.user.email} />;
}
function Shell({ children }) {
  return <div dir="rtl" lang="ar" className="min-h-screen bg-stone-900 flex items-center justify-center p-4">{children}</div>;
}
function VendorLogin() {
  const [email, setEmail] = useState("");
  const [pw, setPw] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const go = async (e) => {
    e.preventDefault(); setBusy(true); setErr("");
    const { error } = await hub.auth.signInWithPassword({ email: email.trim(), password: pw });
    if (error) setErr(/Invalid login/i.test(error.message) ? "الإيميل أو كلمة المرور غلط" : error.message);
    setBusy(false);
  };
  return (
    <Shell>
      <form onSubmit={go} className="bg-white rounded-2xl shadow-xl p-6 w-full max-w-sm space-y-3">
        <div className="flex items-center gap-2 mb-2"><ShieldCheck className="text-brand-700" size={28} /><div><div className="font-bold text-lg">لوحة المزوّد</div><div className="text-xs text-stone-500">دخول المزوّد بس</div></div></div>
        <Field label="الإيميل"><input className={inp} dir="ltr" type="email" autoComplete="username" value={email} onChange={(e) => setEmail(e.target.value)} /></Field>
        <Field label="كلمة المرور"><input className={inp} dir="ltr" type="password" autoComplete="current-password" value={pw} onChange={(e) => setPw(e.target.value)} /></Field>
        {err && <div className="text-sm bg-rose-50 text-rose-800 rounded-lg p-2">{err}</div>}
        <button className={btnP + " w-full"} disabled={busy || !email || !pw}>{busy ? <Loader2 size={18} className="animate-spin" /> : <Lock size={18} />}دخول</button>
      </form>
    </Shell>
  );
}

function Console({ email }) {
  const [role, setRole] = useState(null);
  useEffect(() => { hub.rpc("vendor_role").then(({ data, error }) => setRole(error ? "owner" : data || "support")); }, []);
  const can = useCallback((x) => {
    const r = role || "support";
    return x === "team" ? r === "owner" : x === "manage" ? ["owner", "admin"].includes(r) : x === "support" ? r !== "sales" : true;
  }, [role]);
  const [view, setView] = useState(() => { try { return localStorage.getItem("vendor_view") || "clients"; } catch { return "clients"; } });
  const go = (v) => { setView(v); try { localStorage.setItem("vendor_view", v); } catch {} };
  const NEED = { clients: "support", demo: "demo", leads: "demo", landing: "manage", team: "team" };
  const tab = can(NEED[view] || "support") ? view : can("support") ? "clients" : "demo";
  const [newLeads, reloadLeads] = useNewLeads();
  const [list, setList] = useState([]);
  const [hubErr, setHubErr] = useState("");
  const [secrets, setSecrets] = useState({});
  const loadList = useCallback(async () => {
    const { data, error } = await hub.from("vendor_clients").select("*").order("created_at");
    if (error) { setHubErr(/vendor_clients/.test(error.message) ? "شغّل ملف vendor_hub.sql في مشروع Supabase بتاعك الأول" : error.message); return; }
    const l = (data || []).map(fromRow); setList(l); setSecrets(Object.fromEntries(l.filter((c) => c.secret).map((c) => [c.id, c.secret])));
  }, []);
  useEffect(() => { loadList(); }, [loadList]);
  const [stat, setStat] = useState({});
  const [open, setOpen] = useState(null);
  const [form, setForm] = useState(null);
  const [ask, setAsk] = useState(null);
  const [guide, setGuide] = useState(null);
  const refresh = useCallback(async (only) => {
    for (const c of list.filter((x) => !only || x.id === only)) {
      const sec = secrets[c.id];
      if (!sec) { setStat((s) => ({ ...s, [c.id]: { needSecret: true } })); continue; }
      setStat((s) => ({ ...s, [c.id]: { ...s[c.id], loading: true } }));
      try { const d = await call(c, sec, "vendor_status"); setStat((s) => ({ ...s, [c.id]: d })); }
      catch (e) { setStat((s) => ({ ...s, [c.id]: { error: e.message } })); }
    }
  }, [list, secrets]);
  useEffect(() => { refresh(); }, [refresh]);
  const saveClient = async (x) => {
    const row = { name: x.name.trim(), url: x.url, anon_key: x.key, secret: x.secret, ...(x.appUrl ? { app_url: x.appUrl } : {}), ...(x.isDemo || !x.id.startsWith("tmp") ? { is_demo: !!x.isDemo } : {}) };
    const { error } = x.id.startsWith("tmp") ? await hub.from("vendor_clients").insert(row) : await hub.from("vendor_clients").update(row).eq("id", x.id);
    if (error) throw new Error(/app_url/.test(error.message) ? "رابط الموقع محتاج تشغّل vendor_hub.sql الجديد في مشروعك الأول" : /is_demo/.test(error.message) ? "شركة الديمو محتاجة تشغّل vendor_team.sql في مشروعك الأول" : error.message);
    setForm(null); await loadList();
  };
  const del = async (c) => { if (!window.confirm(`تشيل «${c.name}» من اللوحة؟ (بيانات الشركة نفسها مش هتتمسح)`)) return;
    await hub.from("vendor_clients").delete().eq("id", c.id); setForm(null); setOpen(null); loadList(); };
  const cur = list.find((c) => c.id === open);
  const [monthPaid, setMonthPaid] = useState(null);
  useEffect(() => { const m0 = new Date(); m0.setDate(1);
    hub.from("vendor_payments").select("amount").gte("paid_at", m0.toISOString().slice(0, 10)).then(({ data, error }) => setMonthPaid(error ? null : (data || []).reduce((a, r) => a + N(r.amount), 0))); }, [list.length]);
  const real = list.filter((c) => !c.isDemo);
  const demos = list.filter((c) => c.isDemo);
  const totals = { clients: real.length, active: real.filter((c) => stat[c.id]?.license && !stat[c.id].license.locked && stat[c.id].license.plan === "active").length,
    trial: real.filter((c) => stat[c.id]?.license?.plan === "trial" && !stat[c.id].license.locked).length,
    monthly: real.reduce((a, c) => a + (stat[c.id]?.license?.plan === "active" ? N(stat[c.id].license.price) : 0), 0) };
  return (
    <div dir="rtl" lang="ar" className="min-h-screen bg-stone-100 text-stone-800">
      <header className="bg-stone-900 text-white px-4 py-3 flex items-center gap-3">
        <HacketErpLogo height={20} tone="dark" /><div className="border-r border-stone-700 pr-3 mr-1"><div className="font-bold">لوحة المزوّد</div><div className="text-xs text-stone-400">{role ? teamRoleName(role) : "التحكم في كل الشركات"}</div></div>
        <button className={btnS + " mr-auto !py-1.5 !bg-stone-800 !text-white hover:!bg-stone-700"} onClick={() => refresh()}><RefreshCw size={16} /><span className="hidden sm:inline">تحديث</span></button>
        <button className={btnS + " !py-1.5 !bg-stone-800 !text-white hover:!bg-stone-700"} title={email} onClick={() => hub.auth.signOut()}><Lock size={16} /><span className="hidden sm:inline">خروج</span></button>
      </header>
      <nav className="bg-stone-900 border-t border-stone-800" aria-label="أقسام اللوحة"><div className="max-w-6xl mx-auto px-2 flex gap-1 overflow-x-auto">
        {[["clients", "الشركات", Building2, 0, "support"], ["demo", "الديمو", Sparkles, 0, "demo"], ["leads", "طلبات التواصل", Inbox, newLeads, "demo"], ["landing", "صفحة الموقع", Globe, 0, "manage"], ["team", "الفريق", ShieldCheck, 0, "team"]]
          .filter((t) => can(t[4])).map(([k, l, I, b]) => (
          <button key={k} onClick={() => go(k)} aria-current={tab === k ? "page" : undefined}
            className={"flex items-center gap-2 px-4 py-2.5 text-sm whitespace-nowrap border-b-2 " + (tab === k ? "border-brand-500 text-white font-semibold" : "border-transparent text-stone-400 hover:text-white")}>
            <I size={16} />{l}{N(b) > 0 && <span className="bg-rose-600 text-white text-[11px] rounded-full min-w-5 h-5 px-1.5 inline-flex items-center justify-center">{b}</span>}</button>))}
      </div></nav>
      <main className="max-w-6xl mx-auto p-4 space-y-4">
        {role === null ? <Loader2 className="animate-spin mx-auto text-stone-400" /> : <>
        {tab === "leads" && <LeadsView onChange={reloadLeads} />}
        {tab === "landing" && <LandingEditor />}
        {tab === "team" && <TeamView />}
        {tab === "demo" && <DemoView demos={demos} stat={stat} secrets={secrets} onStatus={(id, d) => setStat((s) => ({ ...s, [id]: d }))} onAskSecret={setAsk} onAddDemo={() => setGuide({ demo: true })} canSetup={can("manage")} />}
        {tab === "clients" && hubErr && <div className="text-sm bg-rose-50 text-rose-800 rounded-lg p-3">{hubErr}</div>}
        {tab !== "clients" ? null : cur && stat[cur.id]?.license ? (
          <ClientPanel key={cur.id} c={cur} s={stat[cur.id]} secret={secrets[cur.id]} can={can} onBack={() => setOpen(null)}
            onChanged={(d) => setStat((s) => ({ ...s, [cur.id]: d }))}
            onEdit={(newSec) => { if (typeof newSec === "string") { setSecrets((s) => ({ ...s, [cur.id]: newSec })); hub.from("vendor_clients").update({ secret: newSec }).eq("id", cur.id).then(() => {}); } else setForm(cur); }} />
        ) : <>
          <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
            <div className={card}><div className="text-xs text-stone-500">الشركات</div><div className="text-2xl font-bold">{nf(totals.clients)}</div></div>
            <div className={card}><div className="text-xs text-stone-500">مفعّلة</div><div className="text-2xl font-bold text-emerald-700">{nf(totals.active)}</div></div>
            <div className={card}><div className="text-xs text-stone-500">في التجربة</div><div className="text-2xl font-bold text-sky-700">{nf(totals.trial)}</div></div>
            <div className={card}><div className="text-xs text-stone-500">الدخل الشهري المتوقع</div><div className="text-2xl font-bold">{money(totals.monthly)}</div>
              {monthPaid != null && <div className="text-xs text-emerald-700">اتحصّل الشهر ده {money(monthPaid)}</div>}</div>
          </div>
          <div className="flex justify-between items-center gap-2 flex-wrap"><h2 className="font-bold text-lg">الشركات</h2>
            {can("manage") && <div className="flex gap-2"><button className={btnS} onClick={() => setForm({})}><Plus size={18} />شركة موجودة</button><button className={btnP} onClick={() => setGuide({})}><Plus size={18} />إعداد شركة جديدة</button></div>}</div>
          {list.length === 0 && <div className={card + " text-center text-stone-500 py-10"}>
            <Building2 size={40} className="mx-auto text-stone-300 mb-2" />ضيف أول شركة: هتحتاج رابط مشروع Supabase بتاعها، والمفتاح العام، وكلمة سر المزوّد.</div>}
          <div className="grid sm:grid-cols-2 lg:grid-cols-3 gap-3">
            {list.map((c) => { const s = stat[c.id] || {}; const st = s.license ? statusOf(s) : null; return (
              <div key={c.id} className={card + " flex flex-col gap-2"}>
                <div className="flex items-start gap-2"><div className="min-w-0 flex-1"><div className="font-bold truncate">{c.name}{c.isDemo && <span className="mr-1 text-[11px] bg-sky-100 text-sky-800 rounded-full px-2 py-0.5 align-middle">ديمو</span>}</div><div className="text-xs text-stone-500 truncate">{s.company || c.url.replace("https://", "")}</div></div>{st && <Badge s={st} />}</div>
                {s.loading && !s.license && <Loader2 className="animate-spin text-stone-400" />}
                {s.error && <div className="text-sm text-rose-700 bg-rose-50 rounded p-2">{s.error}</div>}
                {s.needSecret && <button className={btnS + " text-sm"} onClick={() => setAsk(c)}><KeyRound size={16} />اكتب كلمة السر</button>}
                {s.license && <>
                  <div className="grid grid-cols-3 gap-2 text-center text-sm">
                    <div className="bg-stone-50 rounded-lg p-1.5"><div className="text-[11px] text-stone-500">مستخدمين</div><b>{nf(s.activeUsers)}{s.license.maxUsers ? `/${nf(s.license.maxUsers)}` : ""}</b></div>
                    <div className="bg-stone-50 rounded-lg p-1.5"><div className="text-[11px] text-stone-500">مبيعات 30 يوم</div><b>{nf(s.sales30)}</b></div>
                    <div className="bg-stone-50 rounded-lg p-1.5"><div className="text-[11px] text-stone-500">آخر نشاط</div><b className="text-xs">{ago(s.lastInvoice || s.lastSignIn)}</b></div>
                  </div>
                  {s.license.notice && <div className="text-xs bg-amber-50 rounded p-1.5 flex gap-1"><Bell size={13} className="shrink-0 mt-0.5" />{s.license.notice}</div>}
                  <button className={btnS + " text-sm"} onClick={() => setOpen(c.id)}>إدارة<ChevronLeft size={16} /></button>
                </>}
                {(s.error) && can("manage") && <button className="text-xs text-stone-500 underline" onClick={() => setForm(c)}>بيانات الاتصال</button>}
              </div>); })}
          </div>
          <p className="text-xs text-stone-500">بيانات الشركات محفوظة في مشروعك ومحمية بتسجيل دخولك، فتقدر تفتح اللوحة من أي جهاز.</p>
        </>}
        </>}
      </main>
      {form && <ClientForm c={form.id ? { ...form, secret: secrets[form.id] || "" } : form} onSave={saveClient} onDelete={del} onClose={() => setForm(null)} />}
      {guide && <SetupGuide demo={guide.demo} onClose={() => setGuide(null)} onReady={(p) => { setGuide(null); setForm(p); }} />}
      {ask && <SecretAsk c={ask} onClose={() => setAsk(null)} onOk={(sec) => { setSecrets((s) => ({ ...s, [ask.id]: sec })); setAsk(null); }} />}
    </div>
  );
}
function SecretAsk({ c, onOk, onClose }) {
  const [v, setV] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  return (
    <Modal title={`كلمة سر ${c.name}`} onClose={onClose}>
      <input className={inp} dir="ltr" type="password" autoFocus value={v} onChange={(e) => setV(e.target.value)} />
      {err && <div className="mt-2 text-sm text-rose-700">{err}</div>}
      <button className={btnP + " w-full mt-3"} disabled={!v || busy} onClick={async () => { setBusy(true); setErr(""); try { await call(c, v, "vendor_status"); onOk(v); } catch (e) { setErr(e.message); } setBusy(false); }}>
        {busy ? <Loader2 size={18} className="animate-spin" /> : <Unlock size={18} />}دخول</button>
    </Modal>
  );
}
