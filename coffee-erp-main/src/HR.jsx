/* =====================================================================
   مديول الموارد البشرية (HR)
   الموظفين وملفاتهم • الحضور • الإجازات • الإضافي • السلف بالأقساط • المرتبات وقسيمة المرتب • الأداء • الإعدادات
   + صفحة «حسابي» لكل موظف (حضور من الموبايل، طلب إجازة، قسايم المرتب)
   كل الحسابات في قاعدة البيانات (ملف 21_hr.sql)، والشاشات هنا بتعرض وبتنادي الدوال.
   ===================================================================== */
import { useState, useMemo } from "react";
import {
  LayoutDashboard, Users, CalendarCheck, Plane, Clock, HandCoins, Banknote, Star, Settings2, Plus, Pencil, Download, Save, CheckCircle,
  XCircle, UserX, Coffee, Eraser, Search, Printer, Trash2, FileText, Upload, MapPin, AlertTriangle, Cake, CalendarX, RotateCcw,
  LogIn, LogOut, Wallet, ShieldCheck, Briefcase,
} from "lucide-react";
import { card, inp, inpAuto, btnP, btnS, th, td, h2, Field, Modal, Empty, Spin, ErrBox, Stat, N, sum, nf, money, downloadCSV } from "./App.jsx";
import { useAsync, rpcData, today } from "./Accounting.jsx";
import { waNumber } from "./invoice.js";
import { supabase } from "./supabase.js";

/* ---------------- ثوابت وأدوات ---------------- */
const ST = {
  present: ["حاضر", "bg-emerald-100 text-emerald-800"], late: ["متأخر", "bg-amber-100 text-amber-900"], absent: ["غايب", "bg-rose-100 text-rose-800"],
  leave: ["إجازة", "bg-sky-100 text-sky-800"], off: ["راحة", "bg-stone-200 text-stone-700"],
};
const LEAVE = { annual: "اعتيادي", casual: "عارضة", sick: "مرضي", unpaid: "من غير مرتب", other: "أخرى" };
const LSTATUS = { pending: ["مستني", "bg-amber-100 text-amber-900"], approved: ["اتوافق", "bg-emerald-100 text-emerald-800"], rejected: ["اترفض", "bg-rose-100 text-rose-800"], cancelled: ["اتلغى", "bg-stone-200 text-stone-600"] };
const CONTRACT = { permanent: "دائم", temporary: "مؤقت", part_time: "جزئي", trainee: "تحت التدريب" };
const PAYM = { cash: "كاش", bank: "تحويل بنكي", wallet: "محفظة" };
const MODE = { shift: "من بدء العمل (مندوب)", checkin: "من الموبايل بالموقع", manual: "يدوي من الـ HR" };
const DOW = ["الأحد", "الاتنين", "التلات", "الأربع", "الخميس", "الجمعة", "السبت"];
const ROLE = { rep: "مندوب", keeper: "مخزن", accountant: "محاسب", callcenter: "اتصال", hr: "موارد بشرية", admin: "أدمن" };
const monthStart = (d = today()) => d.slice(0, 7) + "-01";
const monthLabel = (m) => new Date(m.slice(0, 7) + "-15T12:00:00").toLocaleDateString("ar-EG-u-nu-latn", { month: "long", year: "numeric" });
const dayLabel = (d) => (d ? new Date(d + "T12:00:00").toLocaleDateString("ar-EG-u-nu-latn", { weekday: "short", day: "numeric", month: "short" }) : "—");
const hm = (iso) => (iso ? new Date(iso).toLocaleTimeString("ar-EG-u-nu-latn", { hour: "numeric", minute: "2-digit" }) : "—");
const toIso = (day, t) => (t ? new Date(`${day}T${t}:00`).toISOString() : null);
const daysTo = (d) => Math.round((new Date(d + "T12:00:00") - new Date(today() + "T12:00:00")) / 864e5);
const pill = (cls, text) => <span className={"text-xs rounded-full px-2 py-0.5 whitespace-nowrap " + cls}>{text}</span>;
const getPos = () => new Promise((res) => {
  if (!navigator.geolocation) return res(null);
  navigator.geolocation.getCurrentPosition((p) => res({ lat: p.coords.latitude, lng: p.coords.longitude }), () => res(null), { enableHighAccuracy: true, timeout: 12000 });
});

function useHrBase(data) {
  const emps = useAsync(() => rpcData("hr_employees"), [data]);
  const settings = useAsync(async () => { const r = await supabase.from("app_settings").select("*").eq("id", 1).maybeSingle(); if (r.error) throw r.error; return r.data; }, [data]);
  const shifts = useAsync(async () => { const r = await supabase.from("work_shifts").select("*").order("created_at"); if (r.error) throw r.error; return r.data; }, [data]);
  return { emps: emps.data || [], empsLoading: emps.loading && !emps.data, empsErr: emps.error, s: settings.data || {}, shifts: shifts.data || [] };
}
const EmpSelect = ({ emps, value, onChange, id, all }) => (
  <select id={id} className={inp} value={value} onChange={(e) => onChange(e.target.value)}>
    <option value="">{all ? "كل الموظفين" : "— اختار الموظف —"}</option>
    {emps.map((e) => <option key={e.id} value={e.id}>{e.name}{e.job ? ` — ${e.job}` : ""}</option>)}
  </select>
);
const MonthInput = ({ value, onChange, id = "hr-month" }) => (
  <Field label="الشهر"><input id={id} type="month" className={inpAuto} value={value} onChange={(e) => e.target.value && onChange(e.target.value)} /></Field>
);

/* =====================================================================
   القائمة + المركز
   ===================================================================== */
export const hrNavGroup = (data) => ({
  label: "الموارد البشرية", icon: Briefcase, items: [
    ["hr_dash", "لوحة HR", LayoutDashboard],
    ["hr_emps", "الموظفين", Users],
    ["hr_att", "الحضور", CalendarCheck],
    ["hr_leaves", "الإجازات", Plane, N(data.hrPending)],
    ["hr_ot", "الإضافي", Clock],
    ["hr_adv", "السلف", HandCoins],
    ["hr_payroll", "المرتبات", Banknote],
    ["hr_perf", "الأداء", Star],
    ["hr_settings", "إعدادات HR", Settings2],
  ],
});

export function HRHub({ data, act, view = "dash", go }) {
  const base = useHrBase(data);
  if (base.empsErr && /hr_employees|function/.test(base.empsErr)) return <div className={card}><ErrBox text="مديول الـ HR محتاج ملف 21_hr.sql يتشغل في Supabase" /></div>;
  const p = { data, act, go, ...base };
  if (view === "emps") return <Employees {...p} />;
  if (view === "att") return <Attendance {...p} />;
  if (view === "leaves") return <Leaves {...p} />;
  if (view === "ot") return <Overtime {...p} />;
  if (view === "adv") return <Advances {...p} />;
  if (view === "payroll") return <Payroll {...p} />;
  if (view === "perf") return <Performance {...p} />;
  if (view === "settings") return <HrSettings {...p} />;
  return <Dashboard {...p} />;
}

/* =====================================================================
   اللوحة
   ===================================================================== */
function Dashboard({ data, go }) {
  const d = useAsync(() => rpcData("hr_dashboard"), [data]);
  if (d.loading && !d.data) return <div className={card}><Spin /></div>;
  if (d.error) return <div className={card}><ErrBox text={d.error} /></div>;
  const x = d.data || {};
  const t = x.today || {};
  const trend = x.payrollTrend || [];
  const maxCost = Math.max(1, ...trend.map((r) => N(r.cost)));
  const alerts = [
    ...(x.contracts || []).map((c) => ({ icon: FileText, tone: daysTo(c.date) < 0 ? "red" : "amber", text: `عقد ${c.name} ${daysTo(c.date) < 0 ? "خلص" : "بيخلص"} ${dayLabel(c.date)}`, go: "hr_emps" })),
    ...(x.docs || []).map((c) => ({ icon: AlertTriangle, tone: daysTo(c.date) < 0 ? "red" : "amber", text: `«${c.title}» بتاع ${c.name} ${daysTo(c.date) < 0 ? "انتهى" : "بينتهي"} ${dayLabel(c.date)}`, go: "hr_emps" })),
    ...(N(x.noSalary) ? [{ icon: Banknote, tone: "amber", text: `${nf(x.noSalary)} موظف من غير مرتب مكتوب`, go: "hr_emps" }] : []),
    ...(x.birthdays || []).map((c) => ({ icon: Cake, tone: "blue", text: `عيد ميلاد ${c.name} يوم ${new Date(c.date + "T12:00").getDate()}` })),
    ...(x.holidays || []).map((h) => ({ icon: CalendarX, tone: "stone", text: `إجازة رسمية: ${h.name} — ${dayLabel(h.day)}` })),
  ];
  const tone = { red: "bg-rose-50 text-rose-800 border-rose-200", amber: "bg-amber-50 text-amber-900 border-amber-200", blue: "bg-sky-50 text-sky-800 border-sky-200", stone: "bg-stone-50 text-stone-700 border-stone-200" };
  return (
    <div className="space-y-4">
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
        <Stat icon={Users} label="الموظفين الشغالين" value={nf(x.headcount)} sub={`${nf(x.insured)} مؤمّن عليهم`} color="stone" />
        <Stat icon={Banknote} label="المرتبات الأساسية في الشهر" value={money(x.monthlySalaries)} color="amber" />
        <Stat icon={CalendarCheck} label="حضور النهارده" value={nf(t.present)} sub={`${nf(t.late)} متأخر • ${nf(t.leave)} إجازة • ${nf(t.absent)} غايب`} color="green" />
        <Stat icon={HandCoins} label="سلف على الموظفين" value={money(x.advances)} color="red" />
      </div>
      {N(x.pendingLeaves) > 0 && (
        <button onClick={() => go("hr_leaves")} className="w-full text-right bg-amber-50 border border-amber-200 text-amber-900 rounded-2xl p-3 flex items-center gap-2 font-semibold">
          <Plane size={18} />فيه {nf(x.pendingLeaves)} طلب إجازة مستني موافقتك</button>)}
      <div className="grid lg:grid-cols-2 gap-4">
        <div className={card}>
          <h2 className={h2}><AlertTriangle size={20} className="text-brand-700" />تنبيهات</h2>
          {alerts.length === 0 ? <Empty text="مفيش تنبيهات" /> : <div className="space-y-2">{alerts.map((a, i) => (
            <button key={i} onClick={() => a.go && go(a.go)} className={"w-full text-right border rounded-xl p-2.5 text-sm flex items-center gap-2 " + tone[a.tone]}><a.icon size={16} className="shrink-0" />{a.text}</button>))}</div>}
        </div>
        <div className={card}>
          <h2 className={h2}><Banknote size={20} className="text-brand-700" />تكلفة المرتبات آخر 6 شهور</h2>
          {trend.length === 0 ? <Empty text="لسه مفيش مرتبات اتصرفت" /> : <div className="space-y-2">{trend.map((r) => (
            <div key={r.month}>
              <div className="flex justify-between text-sm mb-1"><span>{monthLabel(r.month)}</span><span className="tabular-nums">{money(r.cost)} <span className="text-xs text-stone-500">(صافي {money(r.net)})</span></span></div>
              <div className="h-2.5 rounded-full bg-stone-100 overflow-hidden"><div className="h-full bg-brand-600 rounded-full" style={{ width: `${(100 * N(r.cost)) / maxCost}%` }} /></div>
            </div>))}</div>}
          <p className="text-xs text-stone-500 mt-3">التكلفة = المرتب + البدلات + الإضافي + المكافآت + حصة الشركة في التأمينات − الخصومات.</p>
        </div>
      </div>
    </div>
  );
}

/* =====================================================================
   الموظفين
   ===================================================================== */
function Employees({ data, act, emps, empsLoading, shifts, s }) {
  const [q, setQ] = useState("");
  const [showOff, setShowOff] = useState(false);
  const [edit, setEdit] = useState(null);
  const branches = data.tr?.branches || [];
  const list = emps.filter((e) => (showOff || e.active) && (!q || (e.name + " " + (e.job || "") + " " + (e.phone || "")).includes(q.trim())));
  const allw = (e) => sum(e.allowances || [], (a) => N(a.amount));
  const exportCSV = () => downloadCSV("ملف الموظفين", ["الاسم", "الوظيفة", "الموبايل", "تاريخ التعيين", "ترك الشغل", "العقد", "نهاية العقد", "المرتب", "البدلات", "مؤمّن عليه", "طريقة القبض", "الرقم القومي"],
    list.map((e) => [e.name, e.job, e.phone, e.hired_on, e.left_on, CONTRACT[e.contract_type], e.contract_end, e.salary, allw(e), e.insured ? "أيوه" : "لأ", PAYM[e.pay_method], e.national_id]));
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap gap-2 items-center">
        <div className="relative flex-1 min-w-[200px]"><Search size={16} className="absolute right-3 top-3 text-stone-400" />
          <input aria-label="بحث" className={inp + " pr-9"} placeholder="دوّر بالاسم أو الوظيفة أو الموبايل" value={q} onChange={(e) => setQ(e.target.value)} /></div>
        <button className={btnP} onClick={() => setEdit({})}><Plus size={18} />موظف جديد</button>
        <button className={btnS} onClick={exportCSV}><Download size={16} />Excel</button>
      </div>
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
        <Stat icon={Users} label="شغالين" value={nf(emps.filter((e) => e.active).length)} color="stone" />
        <Stat icon={Banknote} label="المرتبات + البدلات" value={money(sum(emps.filter((e) => e.active), (e) => N(e.salary) + allw(e)))} color="amber" />
        <Stat icon={ShieldCheck} label="مؤمّن عليهم" value={nf(emps.filter((e) => e.active && e.insured).length)} color="green" />
        <Stat icon={HandCoins} label="سلف عليهم" value={money(sum(emps, (e) => N(e.adv_balance)))} color="red" />
      </div>
      <div className={card}>
        {empsLoading ? <Spin /> : list.length === 0 ? <Empty text="مفيش موظفين" /> : (
          <div className="overflow-x-auto"><table className="w-full text-sm">
            <thead><tr>{["الموظف", "التعيين", "العقد", "المرتب", "البدلات", "تأمينات", "الحضور", "سلف", ""].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
            <tbody>{list.map((e) => (
              <tr key={e.id} className={"border-t " + (e.active ? "" : "opacity-50")}>
                <td className={td + " font-semibold"}>{e.name}
                  {e.role && <span className="text-[10px] bg-sky-100 text-sky-800 rounded px-1.5 mr-1">{ROLE[e.role] || e.role}</span>}
                  <div className="text-xs text-stone-500 font-normal">{e.job || "—"}{e.left_on ? ` • ساب ${dayLabel(e.left_on)}` : ""}</div></td>
                <td className={td}>{e.hired_on ? dayLabel(e.hired_on) : "—"}</td>
                <td className={td}>{CONTRACT[e.contract_type]}{e.contract_end && <div className={"text-xs " + (daysTo(e.contract_end) <= 30 ? "text-rose-700 font-semibold" : "text-stone-500")}>لحد {dayLabel(e.contract_end)}</div>}</td>
                <td className={td + " tabular-nums"}>{N(e.salary) ? money(e.salary) : <span className="text-brand-700 text-xs">اكتب المرتب</span>}</td>
                <td className={td + " tabular-nums"}>{allw(e) ? money(allw(e)) : "—"}</td>
                <td className={td}>{e.insured ? <ShieldCheck size={16} className="text-emerald-700" /> : "—"}</td>
                <td className={td + " text-xs"}>{MODE[e.att_mode]?.split(" (")[0] || "—"}</td>
                <td className={td + " tabular-nums " + (N(e.adv_balance) > 0 ? "text-rose-700 font-semibold" : "")}>{N(e.adv_balance) ? money(e.adv_balance) : "—"}</td>
                <td className={td}><button className={btnS + " !py-1 !px-2 text-sm"} onClick={() => setEdit(e)}><Pencil size={15} />الملف{N(e.docs) > 0 && <span className="text-[10px] bg-stone-300 rounded-full px-1.5">{nf(e.docs)}</span>}</button></td>
              </tr>))}</tbody>
          </table></div>)}
        <label className="flex items-center gap-2 mt-3 text-sm text-stone-600"><input type="checkbox" checked={showOff} onChange={(e) => setShowOff(e.target.checked)} />اعرض اللي سابوا الشغل</label>
        <p className="text-xs text-stone-500 mt-2">الموظفين اللي ليهم حساب دخول بيتعملوا من «المستخدمين». هنا بتكمّل ملفهم: المرتب والعقد والتأمينات والمستندات.</p>
      </div>
      {edit && <EmployeeModal e={edit.id ? edit : null} data={data} act={act} shifts={shifts} branches={branches} s={s} onClose={() => setEdit(null)} />}
    </div>
  );
}

function EmployeeModal({ e, act, shifts, branches, s, onClose }) {
  const [tab, setTab] = useState("basic");
  const [f, setF] = useState({
    name: e?.name || "", job: e?.job || "", phone: e?.phone || "", branchId: e?.branch_id || branches.find((b) => b.active)?.id || "",
    hiredOn: e?.hired_on || today(), leftOn: e?.left_on || "", nationalId: e?.national_id || "", birthDate: e?.birth_date || "",
    address: e?.address || "", emergency: e?.emergency || "", payMethod: e?.pay_method || "cash", payAccount: e?.pay_account || "",
    contractType: e?.contract_type || "permanent", contractEnd: e?.contract_end || "", shiftId: e?.shift_id || "", attMode: e?.att_mode || "manual",
    salary: e?.salary ?? "", insured: !!e?.insured, insuranceSalary: e?.insurance_salary ?? "", allowances: e?.allowances?.length ? e.allowances : [],
    annualLeave: e?.annual_leave ?? "", monthlyTax: e?.monthly_tax ?? "", notes: e?.notes || "",
  });
  const [busy, setBusy] = useState(false);
  const set = (k) => (v) => setF((o) => ({ ...o, [k]: v?.target ? (v.target.type === "checkbox" ? v.target.checked : v.target.value) : v }));
  const linked = !!e?.profile_id;
  const isRep = e?.role === "rep";
  const save = async () => {
    setBusy(true);
    const r = await act.accRpc("hr_save_employee", { p: { ...f, id: e?.id || null, salary: N(f.salary), allowances: f.allowances.filter((a) => a.name && N(a.amount) > 0).map((a) => ({ name: a.name, amount: N(a.amount) })),
      attMode: isRep ? "shift" : f.attMode } }, "اتحفظ ملف الموظف ✔");
    setBusy(false); if (r.ok) onClose();
  };
  const tabs = [["basic", "البيانات"], ["job", "الشغل والمرتب"], ...(e ? [["docs", "المستندات"]] : [])];
  return (
    <Modal title={e ? `ملف ${e.name}` : "موظف جديد"} onClose={onClose} wide>
      <div className="flex gap-1 border-b border-stone-200 mb-4">{tabs.map(([k, l]) => (
        <button key={k} onClick={() => setTab(k)} className={"px-3 py-2 text-sm border-b-2 -mb-px " + (tab === k ? "border-brand-700 text-brand-800 font-semibold" : "border-transparent text-stone-500")}>{l}</button>))}</div>
      {tab === "basic" && <>
        {linked && <p className="text-sm bg-sky-50 text-sky-900 rounded-lg p-2 mb-3">الموظف ده ليه حساب دخول ({ROLE[e.role] || e.role}). اسمه وإيقافه من شاشة المستخدمين.</p>}
        <div className="grid sm:grid-cols-2 gap-x-3">
          <Field label="الاسم *"><input id="hr-name" className={inp} value={f.name} onChange={set("name")} disabled={linked} /></Field>
          <Field label="الوظيفة"><input id="hr-job" className={inp} value={f.job} onChange={set("job")} placeholder="مثال: سواق" /></Field>
          <Field label="الموبايل"><input id="hr-phone" className={inp} dir="ltr" inputMode="tel" value={f.phone} onChange={set("phone")} /></Field>
          <Field label="الرقم القومي"><input id="hr-nid" className={inp} dir="ltr" inputMode="numeric" maxLength={14} value={f.nationalId} onChange={set("nationalId")} /></Field>
          <Field label="تاريخ الميلاد"><input id="hr-birth" type="date" className={inp} value={f.birthDate} onChange={set("birthDate")} /></Field>
          <Field label="رقم طوارئ (اسم ورقم)"><input id="hr-emerg" className={inp} value={f.emergency} onChange={set("emergency")} placeholder="مثال: أخوه محمد 0100..." /></Field>
        </div>
        <Field label="العنوان"><input id="hr-addr" className={inp} value={f.address} onChange={set("address")} /></Field>
        <Field label="ملاحظات"><input id="hr-notes" className={inp} value={f.notes} onChange={set("notes")} /></Field>
      </>}
      {tab === "job" && <>
        <div className="grid sm:grid-cols-3 gap-x-3">
          <Field label="تاريخ التعيين"><input id="hr-hired" type="date" className={inp} value={f.hiredOn} onChange={set("hiredOn")} /></Field>
          <Field label="نوع العقد"><select id="hr-contract" className={inp} value={f.contractType} onChange={set("contractType")}>{Object.entries(CONTRACT).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></Field>
          <Field label="نهاية العقد (لو فيه)"><input id="hr-cend" type="date" className={inp} value={f.contractEnd} onChange={set("contractEnd")} /></Field>
          {branches.length > 1 && <Field label="الفرع"><select id="hr-branch" className={inp} value={f.branchId} onChange={set("branchId")}>{branches.filter((b) => b.active || b.id === f.branchId).map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}</select></Field>}
          <Field label="الشيفت"><select id="hr-shift" className={inp} value={f.shiftId} onChange={set("shiftId")}>
            <option value="">مواعيد الشركة ({(s.work_start || "09:00").slice(0, 5)})</option>{shifts.filter((x) => x.active || x.id === f.shiftId).map((x) => <option key={x.id} value={x.id}>{x.name} ({x.start_time.slice(0, 5)} – {x.end_time.slice(0, 5)})</option>)}</select></Field>
          <Field label="تسجيل الحضور">{isRep ? <div className="text-sm text-stone-600 py-2">{MODE.shift}</div> : <select id="hr-mode" className={inp} value={f.attMode} onChange={set("attMode")}>
            <option value="manual">{MODE.manual}</option><option value="checkin">{MODE.checkin}</option></select>}</Field>
        </div>
        <div className="grid sm:grid-cols-3 gap-x-3">
          <Field label="المرتب الأساسي الشهري"><input id="hr-salary" type="number" min="0" step="50" inputMode="decimal" className={inp + " font-bold"} value={f.salary} onChange={set("salary")} /></Field>
          <Field label="طريقة القبض"><select id="hr-paym" className={inp} value={f.payMethod} onChange={set("payMethod")}>{Object.entries(PAYM).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></Field>
          {f.payMethod !== "cash" && <Field label={f.payMethod === "bank" ? "رقم الحساب / IBAN" : "رقم المحفظة"}><input id="hr-pacc" className={inp} dir="ltr" value={f.payAccount} onChange={set("payAccount")} /></Field>}
        </div>
        <div className="text-sm font-semibold mb-2">البدلات الثابتة (بتنزل كل شهر مع المرتب)</div>
        <div className="space-y-2 mb-3">{f.allowances.map((a, i) => (
          <div key={i} className="grid grid-cols-[1fr_120px_auto] gap-2">
            <input aria-label="اسم البدل" className={inp + " !py-1.5"} value={a.name} placeholder="مثال: انتقالات" onChange={(x) => set("allowances")(f.allowances.map((y, j) => (j === i ? { ...y, name: x.target.value } : y)))} />
            <input aria-label="المبلغ" type="number" min="0" className={inp + " !py-1.5"} value={a.amount} onChange={(x) => set("allowances")(f.allowances.map((y, j) => (j === i ? { ...y, amount: x.target.value } : y)))} />
            <button aria-label="شيل البدل" className={btnS + " !px-2 !text-rose-700"} onClick={() => set("allowances")(f.allowances.filter((_, j) => j !== i))}><Trash2 size={16} /></button>
          </div>))}
          <button className={btnS + " !py-1.5 text-sm"} onClick={() => set("allowances")([...f.allowances, { name: "", amount: "" }])}><Plus size={16} />بدل</button></div>
        <div className="grid sm:grid-cols-3 gap-x-3 items-end">
          <label className="flex items-center gap-2 mb-3 text-sm"><input type="checkbox" checked={f.insured} onChange={set("insured")} />مؤمّن عليه (تأمينات اجتماعية)</label>
          {f.insured && <Field label="أجر التأمين (فاضي = المرتب)"><input id="hr-ins" type="number" min="0" className={inp} value={f.insuranceSalary} onChange={set("insuranceSalary")} /></Field>}
          <Field label="ضريبة ثابتة في الشهر (فاضي = من الشرايح)"><input id="hr-tax" type="number" min="0" className={inp} value={f.monthlyTax} onChange={set("monthlyTax")} /></Field>
          <Field label={`رصيد الاعتيادي في السنة (فاضي = ${nf(s.annual_leave_days ?? 21)})`}><input id="hr-al" type="number" min="0" max="60" className={inp} value={f.annualLeave} onChange={set("annualLeave")} /></Field>
          <Field label="ساب الشغل يوم (لو ساب)"><input id="hr-left" type="date" className={inp} value={f.leftOn} onChange={set("leftOn")} /></Field>
        </div>
        {f.leftOn && <p className="text-xs text-stone-500 -mt-1 mb-3">آخر مرتب بيتحسب بالأيام لحد اليوم ده، والموظف بيفضل ظاهر في المرتبات لحد ما يتصرف له.</p>}
      </>}
      {tab === "docs" && e && <DocsTab e={e} act={act} />}
      {tab !== "docs" && <button className={btnP + " w-full"} disabled={busy || (!linked && !f.name.trim())} onClick={save}>{busy ? <Spin /> : <Save size={18} />}حفظ</button>}
    </Modal>
  );
}

function DocsTab({ e, act }) {
  const [ver, setVer] = useState(0);
  const docs = useAsync(async () => { const r = await supabase.from("emp_docs").select("*").eq("employee_id", e.id).order("created_at", { ascending: false }); if (r.error) throw r.error; return r.data; }, [e.id, ver]);
  const [f, setF] = useState({ title: "", expires: "", file: null });
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const upload = async () => {
    setErr("");
    if (!f.title.trim() || !f.file) return setErr("اكتب اسم المستند واختار الملف");
    if (f.file.size > 5 * 1024 * 1024) return setErr("الملف أكبر من 5 ميجا");
    if (!/^(image\/(png|jpeg|webp)|application\/pdf)$/.test(f.file.type)) return setErr("الملف لازم يكون صورة أو PDF");
    setBusy(true);
    const ext = f.file.type === "application/pdf" ? "pdf" : f.file.type.split("/")[1].replace("jpeg", "jpg");
    const path = `${e.id}/${Date.now()}.${ext}`;
    const up = await supabase.storage.from("hr-docs").upload(path, f.file, { contentType: f.file.type, upsert: false });
    if (up.error) { setBusy(false); return setErr(up.error.message); }
    const r = await act.accRpc("hr_save_doc", { p_emp: e.id, p_title: f.title.trim(), p_path: path, p_expires: f.expires || null }, "اترفع المستند ✔");
    setBusy(false);
    if (r.ok) { setF({ title: "", expires: "", file: null }); setVer((v) => v + 1); }
  };
  const open = async (d) => {
    const w = window.open("", "_blank");
    const r = await supabase.storage.from("hr-docs").createSignedUrl(d.path, 300);
    if (r.error || !w) { w?.close(); return setErr(r.error?.message || "المتصفح منع فتح الملف"); }
    w.location.href = r.data.signedUrl;
  };
  const del = async (d) => {
    const r = await act.accRpc("hr_delete_doc", { p_id: d.id }, "اتمسح المستند");
    if (r.ok) { await supabase.storage.from("hr-docs").remove([d.path]); setVer((v) => v + 1); }
  };
  return (
    <div>
      <div className="grid sm:grid-cols-[1fr_150px] gap-x-3">
        <Field label="اسم المستند"><input id="doc-title" className={inp} value={f.title} onChange={(x) => setF({ ...f, title: x.target.value })} placeholder="مثال: صورة البطاقة، فيش، شهادة صحية، العقد" /></Field>
        <Field label="ينتهي يوم (لو ليه تاريخ)"><input id="doc-exp" type="date" className={inp} value={f.expires} onChange={(x) => setF({ ...f, expires: x.target.value })} /></Field>
      </div>
      <div className="flex flex-wrap gap-2 items-center mb-3">
        <input id="doc-file" type="file" accept="image/png,image/jpeg,image/webp,application/pdf" className="text-sm flex-1" onChange={(x) => setF({ ...f, file: x.target.files?.[0] || null })} />
        <button className={btnP} disabled={busy} onClick={upload}>{busy ? <Spin /> : <Upload size={16} />}رفع</button>
      </div>
      <ErrBox text={err} />
      {docs.loading && !docs.data ? <Spin /> : (docs.data || []).length === 0 ? <Empty text="مفيش مستندات" /> : (
        <div className="space-y-2">{docs.data.map((d) => (
          <div key={d.id} className="flex items-center gap-2 border border-stone-200 rounded-xl p-2.5 text-sm">
            <FileText size={18} className="text-brand-700 shrink-0" />
            <button className="flex-1 text-right font-semibold hover:underline" onClick={() => open(d)}>{d.title}</button>
            {d.expires_on && <span className={"text-xs " + (daysTo(d.expires_on) <= 30 ? "text-rose-700 font-semibold" : "text-stone-500")}>لحد {dayLabel(d.expires_on)}</span>}
            <button aria-label="امسح المستند" className="text-stone-400 hover:text-rose-600 p-1" onClick={() => act.confirm ? act.confirm(`مسح «${d.title}»؟`, () => del(d)) : del(d)}><Trash2 size={16} /></button>
          </div>))}</div>)}
      <p className="text-xs text-stone-500 mt-3">المستندات محفوظة في مكان خاص، والـ HR والأدمن والمحاسب بس اللي يقدروا يفتحوها.</p>
    </div>
  );
}

/* =====================================================================
   الحضور
   ===================================================================== */
function Attendance({ data, act, emps }) {
  const [day, setDay] = useState(today());
  const [month, setMonth] = useState(today().slice(0, 7));
  const [edit, setEdit] = useState(null);
  const att = useAsync(async () => { const r = await supabase.from("attendance").select("*").eq("day", day); if (r.error) throw r.error; return r.data; }, [day, data]);
  const hol = useAsync(async () => { const r = await supabase.from("hr_holidays").select("*").eq("day", day).maybeSingle(); return r.data; }, [day]);
  const sm = useAsync(() => rpcData("hr_attendance_summary", { p_month: month + "-01" }), [month, data]);
  const byEmp = Object.fromEntries((att.data || []).map((a) => [a.employee_id, a]));
  const list = emps.filter((e) => (e.active || (e.left_on && e.left_on >= day)) && (!e.hired_on || e.hired_on <= day));
  const sumBy = Object.fromEntries((sm.data || []).map((r) => [r.employee_id, r]));
  const counts = Object.fromEntries(Object.keys(ST).map((k) => [k, list.filter((e) => byEmp[e.id]?.status === k).length]));
  const monthEmps = emps.filter((e) => sumBy[e.id]);
  const exportCSV = () => downloadCSV(`حضور ${month}`, ["الموظف", "أيام الشغل", "حضور", "تأخير (أيام)", "دقايق التأخير", "غياب", "إجازة مدفوعة", "من غير مرتب", "الخصم"],
    monthEmps.map((e) => { const r = sumBy[e.id]; return [e.name, r.work_days, r.present, r.late_days, r.late_min, r.absent, r.leave_days, r.unpaid_days, r.deduction]; }));
  return (
    <div className="space-y-4">
      <div className={card + " flex flex-wrap gap-3 items-end"}>
        <Field label="اليوم"><input id="att-day" type="date" className={inpAuto} value={day} max={today()} onChange={(e) => e.target.value && setDay(e.target.value)} /></Field>
        <div className="flex flex-wrap gap-2 mb-3">{Object.entries(ST).map(([k, [l, c]]) => <span key={k} className={"text-xs rounded-full px-2.5 py-1 " + c}>{l}: {nf(counts[k])}</span>)}</div>
      </div>
      {hol.data && <div className="bg-sky-50 border border-sky-200 text-sky-900 rounded-2xl p-3 text-sm flex items-center gap-2"><CalendarX size={18} />اليوم ده إجازة رسمية: {hol.data.name}. محدش بيتحسب عليه غياب.</div>}
      <div className={card}>
        <h2 className={h2}><CalendarCheck size={20} className="text-brand-700" />حضور {dayLabel(day)}</h2>
        {att.loading && !att.data ? <Spin /> : list.length === 0 ? <Empty text="مفيش موظفين" /> : (
          <div className="overflow-x-auto"><table className="w-full text-sm">
            <thead><tr>{["الموظف", "الحالة", "حضور", "انصراف", "تأخير", ""].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
            <tbody>{list.map((e) => { const a = byEmp[e.id]; return (
              <tr key={e.id} className="border-t">
                <td className={td + " font-semibold"}>{e.name}<div className="text-xs text-stone-500 font-normal">{e.job}</div></td>
                <td className={td}>{a ? pill(ST[a.status][1], a.status === "leave" && a.leave_kind ? `إجازة ${LEAVE[a.leave_kind] || ""}` : ST[a.status][0]) : <span className="text-xs text-stone-400">مش متسجل</span>}
                  {a?.source === "shift" && <span className="text-[10px] text-stone-500 mr-1">من بدء العمل</span>}
                  {a?.source === "checkin" && <span className="text-[10px] text-stone-500 mr-1 inline-flex items-center gap-0.5"><MapPin size={10} />من الموبايل</span>}</td>
                <td className={td}>{hm(a?.check_in)}</td><td className={td}>{hm(a?.check_out)}</td>
                <td className={td}>{a?.late_min ? `${nf(a.late_min)} دقيقة` : "—"}</td>
                <td className={td}><div className="flex gap-1">
                  {[["present", CheckCircle], ["absent", UserX], ["off", Coffee]].map(([k, I]) => (
                    <button key={k} title={ST[k][0]} aria-label={ST[k][0]} className={"p-1.5 rounded-lg border " + (a?.status === k ? "border-brand-600 bg-brand-50" : "border-stone-200 hover:bg-stone-50")}
                      onClick={() => (k === "present" ? setEdit({ e, a }) : act.accRpc("hr_set_attendance", { p_emp: e.id, p_day: day, p_status: k }, `${e.name}: ${ST[k][0]}`))}><I size={15} /></button>))}
                  {a && <button title="امسح" aria-label="امسح" className="p-1.5 rounded-lg border border-stone-200 hover:bg-stone-50 text-stone-400" onClick={() => act.accRpc("hr_set_attendance", { p_emp: e.id, p_day: day, p_status: "clear" }, "اتمسح")}><Eraser size={15} /></button>}
                </div></td>
              </tr>); })}</tbody>
          </table></div>)}
        <p className="text-xs text-stone-500 mt-2">المناديب بيتسجلوا من «بدء العمل»، واللي حضورهم «من الموبايل» بيسجلوا بنفسهم من «حسابي». الإجازات بتتسجل من شاشة الإجازات.</p>
      </div>
      <div className={card}>
        <div className="flex flex-wrap gap-2 items-end mb-1">
          <h2 className="font-bold flex items-center gap-2 mb-3"><Clock size={20} className="text-brand-700" />ملخص الشهر</h2>
          <div className="mr-auto flex gap-2 items-end"><MonthInput value={month} onChange={setMonth} id="att-month" /><button className={btnS + " mb-3"} onClick={exportCSV}><Download size={16} />Excel</button></div>
        </div>
        {sm.loading && !sm.data ? <Spin /> : sm.error ? <ErrBox text={sm.error} /> : (
          <div className="overflow-x-auto"><table className="w-full text-sm">
            <thead><tr>{["الموظف", "أيام الشغل", "حضور", "تأخير", "غياب", "إجازة", "من غير مرتب", "الخصم"].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
            <tbody>{monthEmps.map((e) => { const r = sumBy[e.id]; return (
              <tr key={e.id} className="border-t"><td className={td + " font-semibold"}>{e.name}{N(r.prorate) < 1 && <div className="text-[11px] text-stone-500 font-normal">جزء من الشهر</div>}</td>
                <td className={td}>{nf(r.work_days)}</td><td className={td}>{nf(r.present)}</td>
                <td className={td}>{nf(r.late_days)}{r.late_min ? <span className="text-xs text-stone-500"> ({nf(r.late_min)} د)</span> : ""}</td>
                <td className={td + (r.absent ? " text-rose-700 font-semibold" : "")}>{nf(r.absent)}</td><td className={td}>{nf(r.leave_days)}</td>
                <td className={td}>{nf(r.unpaid_days)}</td><td className={td + " font-bold"}>{N(r.deduction) ? money(r.deduction) : "—"}</td></tr>); })}</tbody>
          </table></div>)}
        <p className="text-xs text-stone-500 mt-2">الخصم = (أيام الغياب + الإجازة من غير مرتب) × اليومية + أيام التأخير × خصم التأخير. الإجازات الرسمية والراحة مش بتتحسب.</p>
      </div>
      {edit && <PresentModal e={edit.e} a={edit.a} day={day} act={act} onClose={() => setEdit(null)} />}
    </div>
  );
}
function PresentModal({ e, a, day, act, onClose }) {
  const t = (iso) => (iso ? new Date(iso).toLocaleTimeString("en-GB", { hour: "2-digit", minute: "2-digit", hour12: false }) : "");
  const [f, setF] = useState({ in: t(a?.check_in) || "09:00", out: t(a?.check_out), note: a?.note || "" });
  const [busy, setBusy] = useState(false);
  return (
    <Modal title={`حضور ${e.name}`} onClose={onClose}>
      <div className="grid grid-cols-2 gap-x-3">
        <Field label="وقت الحضور"><input id="pm-in" type="time" className={inp} value={f.in} onChange={(x) => setF({ ...f, in: x.target.value })} /></Field>
        <Field label="وقت الانصراف"><input id="pm-out" type="time" className={inp} value={f.out} onChange={(x) => setF({ ...f, out: x.target.value })} /></Field>
      </div>
      <Field label="ملاحظات"><input id="pm-note" className={inp} value={f.note} onChange={(x) => setF({ ...f, note: x.target.value })} /></Field>
      <button className={btnP + " w-full"} disabled={busy || !f.in} onClick={async () => { setBusy(true);
        const r = await act.accRpc("hr_set_attendance", { p_emp: e.id, p_day: day, p_status: "present", p_in: toIso(day, f.in), p_out: toIso(day, f.out), p_note: f.note }, "اتسجل الحضور ✔");
        setBusy(false); if (r.ok) onClose(); }}>{busy ? <Spin /> : <Save size={18} />}حفظ</button>
    </Modal>
  );
}

/* =====================================================================
   الإجازات
   ===================================================================== */
function Leaves({ data, act, emps, s }) {
  const [year, setYear] = useState(new Date().getFullYear());
  const [status, setStatus] = useState("");
  const [modal, setModal] = useState(null);
  const lr = useAsync(async () => {
    const r = await supabase.from("leave_requests").select("*").gte("to_day", `${year}-01-01`).lte("from_day", `${year}-12-31`).order("from_day", { ascending: false });
    if (r.error) throw r.error; return r.data;
  }, [year, data]);
  const rows = lr.data || [];
  const name = (id) => emps.find((e) => e.id === id)?.name || "—";
  const pending = rows.filter((r) => r.status === "pending");
  const shown = rows.filter((r) => !status || r.status === status);
  const used = (id, k) => sum(rows.filter((r) => r.employee_id === id && r.kind === k && r.status === "approved" && r.from_day.startsWith(String(year))), (r) => N(r.days));
  const active = emps.filter((e) => e.active);
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap gap-2 items-end">
        <Field label="السنة"><select id="lv-year" className={inpAuto} value={year} onChange={(e) => setYear(Number(e.target.value))}>{[0, 1, 2].map((i) => new Date().getFullYear() + 1 - i).map((y) => <option key={y} value={y}>{y}</option>)}</select></Field>
        <button className={btnP + " mb-3 mr-auto"} onClick={() => setModal({ t: "new" })}><Plus size={18} />تسجيل إجازة</button>
      </div>
      {pending.length > 0 && (
        <div className={card + " border-amber-300"}>
          <h2 className={h2}><Plane size={20} className="text-amber-600" />طلبات مستنية موافقتك ({nf(pending.length)})</h2>
          <div className="space-y-2">{pending.map((r) => (
            <div key={r.id} className="border border-stone-200 rounded-xl p-3 flex flex-wrap gap-2 items-center">
              <div className="flex-1 min-w-[200px]"><div className="font-semibold">{name(r.employee_id)} — {LEAVE[r.kind]} {nf(r.days)} يوم</div>
                <div className="text-xs text-stone-500">من {dayLabel(r.from_day)} لحد {dayLabel(r.to_day)}{r.reason ? ` • ${r.reason}` : ""}</div></div>
              <button className={btnP + " !py-1.5"} onClick={() => act.accRpc("hr_decide_leave", { p_id: r.id, p_approve: true, p_note: null }, "اتوافق على الإجازة ✔")}><CheckCircle size={16} />موافقة</button>
              <button className={btnS + " !py-1.5 !text-rose-700"} onClick={() => setModal({ t: "reject", r })}><XCircle size={16} />رفض</button>
            </div>))}</div>
        </div>)}
      <div className={card}>
        <div className="flex flex-wrap gap-2 items-center mb-3">
          <h2 className="font-bold flex items-center gap-2"><Plane size={20} className="text-brand-700" />كل الإجازات</h2>
          <div className="flex gap-1 mr-auto">{[["", "الكل"], ...Object.entries(LSTATUS).map(([k, v]) => [k, v[0]])].map(([k, l]) => (
            <button key={k} className={"px-3 py-1 rounded-full border text-sm " + (status === k ? "bg-brand-700 text-white border-brand-700" : "border-stone-300")} onClick={() => setStatus(k)}>{l}</button>))}</div>
        </div>
        {lr.loading && !lr.data ? <Spin /> : shown.length === 0 ? <Empty text="مفيش إجازات" /> : (
          <div className="overflow-x-auto"><table className="w-full text-sm">
            <thead><tr>{["#", "الموظف", "النوع", "من", "لحد", "الأيام", "الحالة", "السبب", ""].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
            <tbody>{shown.map((r) => (
              <tr key={r.id} className="border-t">
                <td className={td + " font-mono text-xs"}>{r.no}</td><td className={td + " font-semibold"}>{name(r.employee_id)}</td><td className={td}>{LEAVE[r.kind]}</td>
                <td className={td}>{dayLabel(r.from_day)}</td><td className={td}>{dayLabel(r.to_day)}</td><td className={td}>{nf(r.days)}</td>
                <td className={td}>{pill(LSTATUS[r.status][1], LSTATUS[r.status][0])}</td>
                <td className={td + " !whitespace-normal text-xs"}>{r.reason}{r.decision_note && <div className="text-rose-700">{r.decision_note}</div>}</td>
                <td className={td}>{(r.status === "approved" || r.status === "pending") && <button className="text-xs text-stone-500 hover:text-rose-600 underline" onClick={() => act.confirm(`إلغاء إجازة ${name(r.employee_id)}؟ الأيام هترجع لرصيده.`, () => act.accRpc("hr_cancel_leave", { p_id: r.id }, "اتلغت الإجازة"))}>إلغاء</button>}</td>
              </tr>))}</tbody>
          </table></div>)}
      </div>
      <div className={card}>
        <h2 className={h2}><CalendarCheck size={20} className="text-brand-700" />أرصدة {year}</h2>
        <div className="overflow-x-auto"><table className="w-full text-sm">
          <thead><tr>{["الموظف", "اعتيادي (المستخدم / الرصيد)", "فاضل", "عارضة", "مرضي", "من غير مرتب"].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
          <tbody>{active.map((e) => { const al = e.annual_leave ?? s.annual_leave_days ?? 21; const ua = used(e.id, "annual"); return (
            <tr key={e.id} className="border-t"><td className={td + " font-semibold"}>{e.name}</td><td className={td}>{nf(ua)} / {nf(al)}</td>
              <td className={td + " font-bold " + (al - ua <= 2 ? "text-rose-700" : "text-emerald-700")}>{nf(al - ua)}</td>
              <td className={td}>{nf(used(e.id, "casual"))} / {nf(s.casual_leave_days ?? 6)}</td><td className={td}>{nf(used(e.id, "sick"))}</td><td className={td}>{nf(used(e.id, "unpaid"))}</td></tr>); })}</tbody>
        </table></div>
      </div>
      {modal?.t === "new" && <LeaveForm emps={active} act={act} hr onClose={() => setModal(null)} />}
      {modal?.t === "reject" && <ReasonModal title={`رفض إجازة ${name(modal.r.employee_id)}`} label="سبب الرفض" onClose={() => setModal(null)}
        onSave={(t) => act.accRpc("hr_decide_leave", { p_id: modal.r.id, p_approve: false, p_note: t }, "اترفض الطلب")} />}
    </div>
  );
}
function LeaveForm({ emps, act, hr, onClose }) {
  const [f, setF] = useState({ emp: "", kind: "annual", from: today(), to: today(), reason: "", approve: true });
  const [busy, setBusy] = useState(false);
  const save = async () => {
    setBusy(true);
    const r = await act.accRpc("hr_request_leave", { p_emp: hr ? f.emp : null, p_kind: f.kind, p_from: f.from, p_to: f.to, p_reason: f.reason || null, p_approve: hr ? f.approve : false },
      hr && f.approve ? "اتسجلت الإجازة ✔" : "اتبعت طلب الإجازة ✔");
    setBusy(false); if (r.ok) onClose();
  };
  return (
    <Modal title={hr ? "تسجيل إجازة" : "طلب إجازة"} onClose={onClose}>
      {hr && <Field label="الموظف"><EmpSelect id="lf-emp" emps={emps} value={f.emp} onChange={(v) => setF({ ...f, emp: v })} /></Field>}
      <div className="flex flex-wrap gap-2 mb-3">{Object.entries(LEAVE).map(([k, l]) => (
        <button key={k} className={(f.kind === k ? btnP : btnS) + " !py-1.5 text-sm"} onClick={() => setF({ ...f, kind: k })}>{l}</button>))}</div>
      <div className="grid grid-cols-2 gap-x-3">
        <Field label="من يوم"><input id="lf-from" type="date" className={inp} value={f.from} onChange={(e) => setF({ ...f, from: e.target.value, to: e.target.value > f.to ? e.target.value : f.to })} /></Field>
        <Field label="لحد يوم"><input id="lf-to" type="date" className={inp} min={f.from} value={f.to} onChange={(e) => setF({ ...f, to: e.target.value })} /></Field>
      </div>
      <Field label="السبب"><input id="lf-reason" className={inp} value={f.reason} onChange={(e) => setF({ ...f, reason: e.target.value })} /></Field>
      {hr && <label className="flex items-center gap-2 text-sm mb-3"><input type="checkbox" checked={f.approve} onChange={(e) => setF({ ...f, approve: e.target.checked })} />موافق عليها على طول</label>}
      <p className="text-xs text-stone-500 mb-3">أيام الراحة والإجازات الرسمية مش بتتحسب من الرصيد.</p>
      <button className={btnP + " w-full"} disabled={busy || (hr && !f.emp) || !f.from || !f.to} onClick={save}>{busy ? <Spin /> : <Save size={18} />}{hr ? "تسجيل" : "ابعت الطلب"}</button>
    </Modal>
  );
}
function ReasonModal({ title, label, onSave, onClose }) {
  const [t, setT] = useState("");
  const [busy, setBusy] = useState(false);
  return (
    <Modal title={title} onClose={onClose}>
      <Field label={label}><input id="reason-text" className={inp} value={t} onChange={(e) => setT(e.target.value)} autoFocus /></Field>
      <button className={btnP + " w-full"} disabled={busy || !t.trim()} onClick={async () => { setBusy(true); const r = await onSave(t.trim()); setBusy(false); if (r?.ok !== false) onClose(); }}>{busy ? <Spin /> : <Save size={18} />}تأكيد</button>
    </Modal>
  );
}

/* =====================================================================
   الإضافي
   ===================================================================== */
function Overtime({ data, act, emps, s }) {
  const [month, setMonth] = useState(today().slice(0, 7));
  const [f, setF] = useState({ emp: "", day: today(), hours: "", rate: "", note: "" });
  const [busy, setBusy] = useState(false);
  const m0 = month + "-01", m1 = new Date(Number(month.slice(0, 4)), Number(month.slice(5, 7)), 0).toISOString().slice(0, 10);
  const ot = useAsync(async () => { const r = await supabase.from("overtime").select("*").gte("day", m0).lte("day", m1).order("day", { ascending: false }); if (r.error) throw r.error; return r.data; }, [month, data]);
  const rows = ot.data || [];
  const name = (id) => emps.find((e) => e.id === id)?.name || "—";
  const e = emps.find((x) => x.id === f.emp);
  const rate = N(f.rate) || N(s.ot_rate) || 1.35;
  const est = e ? (N(e.salary) / (N(s.work_days_month) || 26) / (N(s.work_hours_day) || 8)) * N(f.hours) * rate : 0;
  const totals = Object.entries(rows.reduce((m, r) => { m[r.employee_id] = (m[r.employee_id] || 0) + N(r.amount); return m; }, {}));
  const add = async () => {
    setBusy(true);
    const r = await act.accRpc("hr_save_overtime", { p_id: null, p_emp: f.emp, p_day: f.day, p_hours: N(f.hours), p_rate: f.rate ? N(f.rate) : null, p_note: f.note || null }, "اتسجل الإضافي ✔");
    setBusy(false); if (r.ok) setF({ ...f, hours: "", note: "" });
  };
  return (
    <div className="space-y-4">
      <div className={card}>
        <h2 className={h2}><Plus size={20} className="text-brand-700" />تسجيل ساعات إضافي</h2>
        <div className="grid sm:grid-cols-5 gap-x-3 items-end">
          <div className="sm:col-span-2"><Field label="الموظف"><EmpSelect id="ot-emp" emps={emps.filter((x) => x.active)} value={f.emp} onChange={(v) => setF({ ...f, emp: v })} /></Field></div>
          <Field label="اليوم"><input id="ot-day" type="date" className={inp} max={today()} value={f.day} onChange={(x) => setF({ ...f, day: x.target.value })} /></Field>
          <Field label="عدد الساعات"><input id="ot-hours" type="number" min="0.5" step="0.5" className={inp} value={f.hours} onChange={(x) => setF({ ...f, hours: x.target.value })} /></Field>
          <Field label={`المعامل (الافتراضي ${N(s.ot_rate) || 1.35})`}><input id="ot-rate" type="number" min="1" step="0.05" className={inp} value={f.rate} onChange={(x) => setF({ ...f, rate: x.target.value })} placeholder={String(N(s.ot_rate) || 1.35)} /></Field>
        </div>
        <Field label="ملاحظات"><input id="ot-note" className={inp} value={f.note} onChange={(x) => setF({ ...f, note: x.target.value })} placeholder="مثال: جرد آخر الشهر" /></Field>
        <div className="flex flex-wrap gap-3 items-center">
          <button className={btnP} disabled={busy || !f.emp || N(f.hours) <= 0} onClick={add}>{busy ? <Spin /> : <Save size={18} />}تسجيل</button>
          {est > 0 && <span className="text-sm text-stone-600">هيتحسب تقريبًا {money(est)}</span>}
        </div>
        <p className="text-xs text-stone-500 mt-2">سعر الساعة = المرتب ÷ {nf(N(s.work_days_month) || 26)} يوم ÷ {nf(N(s.work_hours_day) || 8)} ساعات × المعامل. الإضافي بينزل لوحده في مرتب الشهر.</p>
      </div>
      <div className={card}>
        <div className="flex flex-wrap gap-2 items-end"><h2 className="font-bold flex items-center gap-2 mb-3"><Clock size={20} className="text-brand-700" />إضافي {monthLabel(m0)}</h2>
          <div className="mr-auto"><MonthInput value={month} onChange={setMonth} id="ot-month" /></div></div>
        {totals.length > 0 && <div className="flex flex-wrap gap-2 mb-3">{totals.map(([id, v]) => <span key={id} className="text-xs bg-brand-50 text-brand-800 rounded-full px-2.5 py-1">{name(id)}: {money(v)}</span>)}</div>}
        {ot.loading && !ot.data ? <Spin /> : rows.length === 0 ? <Empty text="مفيش إضافي الشهر ده" /> : (
          <div className="overflow-x-auto"><table className="w-full text-sm">
            <thead><tr>{["اليوم", "الموظف", "الساعات", "المعامل", "المبلغ", "ملاحظات", ""].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
            <tbody>{rows.map((r) => (
              <tr key={r.id} className="border-t"><td className={td}>{dayLabel(r.day)}</td><td className={td + " font-semibold"}>{name(r.employee_id)}</td><td className={td}>{nf(r.hours)}</td>
                <td className={td}>× {nf(r.rate)}</td><td className={td + " font-bold"}>{money(r.amount)}</td><td className={td + " !whitespace-normal"}>{r.note}</td>
                <td className={td}><button aria-label="امسح" className="text-stone-400 hover:text-rose-600" onClick={() => act.confirm("مسح الساعات دي؟", () => act.accRpc("hr_delete_overtime", { p_id: r.id }, "اتمسح"))}><Trash2 size={16} /></button></td></tr>))}</tbody>
          </table></div>)}
      </div>
    </div>
  );
}

/* =====================================================================
   السلف
   ===================================================================== */
const ADV_KIND = { cash: "نقدي", vodafone: "فودافون كاش", in_kind: "عينية من العهدة", shortage: "تسوية عجز", other: "أخرى" };
function Advances({ data, act, emps }) {
  const [modal, setModal] = useState(null);
  const advs = useAsync(async () => { const r = await supabase.from("emp_advances").select("*").order("no", { ascending: false }).limit(300); if (r.error) throw r.error; return r.data; }, [data]);
  const due = useAsync(() => rpcData("hr_adv_due"), [data]);
  const boxes = useAsync(() => rpcData("hr_pay_boxes"), [data]);
  const canPay = (boxes.data || []).length > 0;
  const name = (id) => emps.find((e) => e.id === id)?.name || "—";
  const dueRows = due.data || [];
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap gap-2 items-center">
        <div className="grid grid-cols-2 gap-3 flex-1 min-w-[260px]">
          <Stat icon={HandCoins} label="إجمالي السلف" value={money(sum(dueRows, (r) => N(r.balance)))} sub={`${nf(dueRows.length)} موظف`} color="red" />
          <Stat icon={Banknote} label="هيتخصم الشهر ده" value={money(sum(dueRows, (r) => N(r.due)))} color="amber" />
        </div>
        {canPay ? <button className={btnP} onClick={() => setModal({ t: "new" })}><Plus size={18} />سلفة جديدة</button>
          : <div className="text-sm text-stone-600 bg-stone-100 rounded-xl p-3">السلف بتتصرف من المحاسب. الأدمن يقدر يدّي الـ HR صلاحية الصرف من «إعدادات HR».</div>}
      </div>
      {dueRows.length > 0 && <div className={card}>
        <h2 className={h2}><Wallet size={20} className="text-brand-700" />اللي عليهم سلف</h2>
        <div className="overflow-x-auto"><table className="w-full text-sm">
          <thead><tr>{["الموظف", "الباقي عليه", "قسط الشهر ده"].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
          <tbody>{dueRows.map((r) => <tr key={r.employee_id} className="border-t"><td className={td + " font-semibold"}>{name(r.employee_id)}</td><td className={td + " text-rose-700 font-semibold"}>{money(r.balance)}</td><td className={td}>{money(r.due)}</td></tr>)}</tbody>
        </table></div>
      </div>}
      <div className={card}>
        <h2 className={h2}><HandCoins size={20} className="text-brand-700" />السلف</h2>
        {advs.loading && !advs.data ? <Spin /> : (advs.data || []).length === 0 ? <Empty text="مفيش سلف" /> : (
          <div className="overflow-x-auto"><table className="w-full text-sm">
            <thead><tr>{["#", "التاريخ", "الموظف", "النوع", "المبلغ", "القسط الشهري", "ملاحظات", ""].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
            <tbody>{advs.data.map((a) => (
              <tr key={a.id} className={"border-t " + (a.voided ? "opacity-50 line-through" : "")}>
                <td className={td + " font-mono text-xs"}>{a.no}</td><td className={td}>{dayLabel(a.date)}</td><td className={td + " font-semibold"}>{name(a.employee_id)}</td>
                <td className={td}>{ADV_KIND[a.kind]}</td><td className={td + " font-semibold tabular-nums"}>{money(a.amount)}</td>
                <td className={td}>{a.installment ? money(a.installment) : <span className="text-xs text-stone-500">مرة واحدة</span>}
                  {!a.voided && <button aria-label="غيّر القسط" className="mr-1 text-stone-400 hover:text-brand-700" onClick={() => setModal({ t: "inst", a })}><Pencil size={13} /></button>}</td>
                <td className={td + " !whitespace-normal text-xs"}>{a.note}{a.voided && <div className="text-rose-700">اتلغت: {a.void_reason}</div>}</td>
                <td className={td}>{!a.voided && canPay && <button title="إلغاء السلفة" aria-label="إلغاء السلفة" className="text-stone-400 hover:text-rose-600" onClick={() => setModal({ t: "void", a })}><RotateCcw size={16} /></button>}</td>
              </tr>))}</tbody>
          </table></div>)}
      </div>
      {modal?.t === "new" && <AdvanceForm emps={emps.filter((e) => e.active)} boxes={boxes.data || []} act={act} onClose={() => setModal(null)} />}
      {modal?.t === "inst" && <InstallmentModal a={modal.a} act={act} onClose={() => setModal(null)} />}
      {modal?.t === "void" && <ReasonModal title={`إلغاء سلفة #${modal.a.no}`} label="سبب الإلغاء" onClose={() => setModal(null)} onSave={(t) => act.accRpc("hr_void_advance", { p_id: modal.a.id, p_reason: t }, "اتلغت السلفة")} />}
    </div>
  );
}
function AdvanceForm({ emps, boxes, act, onClose }) {
  const [f, setF] = useState({ emp: "", kind: "cash", box: boxes[0]?.id || "", amount: "", installment: "", date: today(), note: "" });
  const [busy, setBusy] = useState(false);
  const e = emps.find((x) => x.id === f.emp);
  const isRep = e?.role === "rep";
  const fromCustody = f.kind === "in_kind" || f.kind === "shortage";
  const months = N(f.installment) > 0 ? Math.ceil(N(f.amount) / N(f.installment)) : 1;
  const save = async () => {
    setBusy(true);
    const r = await act.accRpc("hr_give_advance", { p_emp: f.emp, p_amount: N(f.amount), p_kind: f.kind, p_box: fromCustody ? null : f.box, p_installment: N(f.installment) > 0 ? N(f.installment) : null, p_date: f.date, p_note: f.note || null }, "اتسجلت السلفة ✔");
    setBusy(false); if (r.ok) onClose();
  };
  const kinds = [["cash", "نقدي من الخزنة"], ["vodafone", "فودافون كاش"], ...(isRep ? [["in_kind", "عينية (من عهدته)"], ["shortage", "تسوية عجز"]] : [])];
  return (
    <Modal title="سلفة لموظف" onClose={onClose}>
      <Field label="الموظف"><EmpSelect id="af-emp" emps={emps} value={f.emp} onChange={(v) => setF({ ...f, emp: v, kind: "cash" })} /></Field>
      {e && <div className="text-xs text-stone-500 -mt-2 mb-3">عليه سلف دلوقتي: {money(e.adv_balance)}{N(e.salary) ? ` • مرتبه ${money(e.salary)}` : ""}</div>}
      <div className="flex flex-wrap gap-2 mb-3">{kinds.map(([k, l]) => <button key={k} className={(f.kind === k ? btnP : btnS) + " !py-1.5 text-sm"} onClick={() => setF({ ...f, kind: k })}>{l}</button>)}</div>
      {!fromCustody && <Field label="اتصرفت من"><select id="af-box" className={inp} value={f.box} onChange={(x) => setF({ ...f, box: x.target.value })}>
        {boxes.map((b) => <option key={b.id} value={b.id}>{b.name} — {money(b.balance)}</option>)}</select></Field>}
      <div className="grid grid-cols-2 gap-x-3">
        <Field label="المبلغ"><input id="af-amount" type="number" min="0" step="50" inputMode="decimal" className={inp + " text-lg font-bold"} value={f.amount} onChange={(x) => setF({ ...f, amount: x.target.value })} /></Field>
        <Field label="القسط الشهري (فاضي = مرة واحدة)"><input id="af-inst" type="number" min="0" step="50" className={inp} value={f.installment} onChange={(x) => setF({ ...f, installment: x.target.value })} /></Field>
        <Field label="التاريخ"><input id="af-date" type="date" className={inp} value={f.date} onChange={(x) => setF({ ...f, date: x.target.value })} /></Field>
      </div>
      {N(f.installment) > 0 && N(f.amount) > 0 && <p className="text-sm bg-brand-50 rounded-lg p-2 mb-3">هتتخصم على {nf(months)} شهر من المرتب.</p>}
      <Field label="ملاحظات"><input id="af-note" className={inp} value={f.note} onChange={(x) => setF({ ...f, note: x.target.value })} /></Field>
      <button className={btnP + " w-full"} disabled={busy || !f.emp || N(f.amount) <= 0 || (!fromCustody && !f.box)} onClick={save}>{busy ? <Spin /> : <Save size={18} />}تسجيل السلفة</button>
    </Modal>
  );
}
function InstallmentModal({ a, act, onClose }) {
  const [v, setV] = useState(a.installment || "");
  const [busy, setBusy] = useState(false);
  return (
    <Modal title={`قسط سلفة #${a.no} (${money(a.amount)})`} onClose={onClose}>
      <Field label="القسط الشهري (فاضي = تتخصم كلها مرة واحدة)"><input id="inst-v" type="number" min="0" step="50" className={inp} value={v} onChange={(e) => setV(e.target.value)} /></Field>
      <button className={btnP + " w-full"} disabled={busy} onClick={async () => { setBusy(true); const r = await act.accRpc("hr_set_installment", { p_id: a.id, p_installment: N(v) > 0 ? N(v) : null }, "اتحفظ القسط ✔"); setBusy(false); if (r.ok) onClose(); }}>{busy ? <Spin /> : <Save size={18} />}حفظ</button>
    </Modal>
  );
}

/* =====================================================================
   المرتبات
   ===================================================================== */
function Payroll({ data, act, emps }) {
  const [month, setMonth] = useState(today().slice(0, 7));
  const [edits, setEdits] = useState({});
  const [sel, setSel] = useState({});
  const [box, setBox] = useState("");
  const [busy, setBusy] = useState(false);
  const [voiding, setVoiding] = useState(null);
  const m = month + "-01";
  const pv = useAsync(() => rpcData("hr_payroll_preview", { p_month: m }), [m, data]);
  const boxes = useAsync(() => rpcData("hr_pay_boxes"), [data]);
  const paidRows = useAsync(async () => { const r = await supabase.from("payroll").select("*").eq("month", m).eq("voided", false); if (r.error) throw r.error; return r.data; }, [m, data]);
  const canPay = (boxes.data || []).length > 0;
  const payBox = box || boxes.data?.[0]?.id || "";
  const paidBy = Object.fromEntries((paidRows.data || []).map((p) => [p.employee_id, p]));
  const rows = pv.data || [];
  // لو القسيمة لسه متحمّلتش، نعرض الصف كـ «اتصرف» من المعاينة
  rows.forEach((r) => { if (r.paid && !paidBy[r.employee_id]) paidBy[r.employee_id] = { id: r.payroll_id, gross: r.gross, allowances: r.allowances, overtime: r.overtime, bonus: 0, commission: r.commission, adv_deduct: r.adv, penalty: r.penalty, insurance: r.insurance, tax: r.tax, net: r.net, date: null }; });
  const row = (r) => {
    const e = { bonus: 0, extra: 0, ...edits[r.employee_id] };
    const adv = e.adv ?? r.adv;
    const penalty = N(r.penalty) + N(e.extra);
    const net = N(r.gross) + N(r.allowances) + N(r.overtime) + N(e.bonus) + N(r.commission) - N(adv) - penalty - N(r.insurance) - N(r.tax);
    return { ...r, bonus: N(e.bonus), extra: N(e.extra), adv: N(adv), penaltyAll: penalty, netX: Math.round(net * 100) / 100 };
  };
  const setE = (id, k, v) => setEdits((o) => ({ ...o, [id]: { ...o[id], [k]: v } }));
  const unpaid = rows.filter((r) => !paidBy[r.employee_id]);
  const chosen = unpaid.filter((r) => sel[r.employee_id] !== false && row(r).netX >= 0);
  const payload = (r) => { const x = row(r); return { emp: r.employee_id, gross: N(r.gross), allowances: N(r.allowances), overtime: N(r.overtime), bonus: x.bonus, commission: N(r.commission),
    adv: x.adv, penalty: x.penaltyAll, insurance: N(r.insurance), insCompany: N(r.ins_company), tax: N(r.tax), daysPaid: N(r.days_paid),
    absentDed: N(r.absent_ded), lateDed: N(r.late_ded), extraPenalty: x.extra, att: r.att }; };
  const payAll = async () => {
    setBusy(true);
    const res = await act.accRpc("hr_pay_all", { p_month: m, p_box: payBox || null, p_rows: chosen.map(payload), p_date: today() }, `اتصرف ${nf(chosen.length)} مرتب ✔`);
    setBusy(false); if (res.ok) { setEdits({}); setSel({}); }
  };
  const exportCSV = () => downloadCSV(`مرتبات ${month}`, ["الاسم", "الوظيفة", "أيام", "المرتب", "البدلات", "إضافي", "مكافأة", "عمولة", "خصم سلف", "غياب وتأخير وجزاءات", "تأمينات", "ضريبة", "الصافي", "الحالة"],
    rows.map((r) => { const p = paidBy[r.employee_id]; const x = row(r);
      return p ? [r.name, r.job, p.days_paid, p.gross, p.allowances, p.overtime, p.bonus, p.commission, p.adv_deduct, p.penalty, p.insurance, p.tax, p.net, "اتصرف"]
        : [r.name, r.job, r.days_paid, r.gross, r.allowances, r.overtime, x.bonus, r.commission, x.adv, x.penaltyAll, r.insurance, r.tax, x.netX, "لسه"]; }));
  const num = (r, k, v) => <input type="number" min="0" step="50" inputMode="decimal" aria-label={k} className="w-20 border border-stone-300 rounded px-1.5 py-1 tabular-nums text-sm" value={v} onChange={(x) => setE(r.employee_id, k, x.target.value)} />;
  return (
    <div className="space-y-4">
      <div className={card + " flex flex-wrap gap-3 items-end"}>
        <MonthInput value={month} onChange={(v) => { setMonth(v); setEdits({}); setSel({}); }} id="pay-month" />
        {canPay && <Field label="هتصرف من"><select id="pay-box" className={inpAuto} value={payBox} onChange={(e) => setBox(e.target.value)}>{(boxes.data || []).map((b) => <option key={b.id} value={b.id}>{b.name} — {money(b.balance)}</option>)}</select></Field>}
        <button className={btnS + " mb-3 mr-auto"} onClick={exportCSV}><Download size={16} />Excel</button>
      </div>
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
        <Stat icon={Banknote} label={`لسه هيتصرف — ${monthLabel(m)}`} value={money(sum(unpaid, (r) => Math.max(0, row(r).netX)))} sub={`${nf(unpaid.length)} موظف`} color="amber" />
        <Stat icon={CheckCircle} label="اتصرف" value={money(sum(Object.values(paidBy), (p) => N(p.net)))} sub={`${nf(Object.keys(paidBy).length)} موظف`} color="green" />
        <Stat icon={ShieldCheck} label="تأمينات (موظف + شركة)" value={money(sum(rows, (r) => N(r.insurance) + N(r.ins_company)))} color="blue" />
        <Stat icon={FileText} label="ضريبة كسب العمل" value={money(sum(rows, (r) => N(r.tax)))} color="stone" />
      </div>
      <div className={card}>
        {pv.loading && !pv.data ? <Spin /> : pv.error ? <ErrBox text={pv.error} /> : rows.length === 0 ? <Empty text="مفيش موظفين الشهر ده" /> : (
          <div className="overflow-x-auto"><table className="w-full text-sm">
            <thead><tr>{["", "الموظف", "المرتب", "بدلات", "إضافي", "مكافأة", "عمولة", "خصم سلف", "غياب/تأخير", "جزاء زيادة", "تأمينات", "ضريبة", "الصافي", ""].map((h, i) => <th key={i} className={th}>{h}</th>)}</tr></thead>
            <tbody>{rows.map((r) => { const p = paidBy[r.employee_id]; const x = row(r); return p ? (
              <tr key={r.employee_id} className="border-t bg-emerald-50/50">
                <td className={td}><CheckCircle size={16} className="text-emerald-700" /></td>
                <td className={td + " font-semibold"}>{r.name}<div className="text-xs text-stone-500 font-normal">اتصرف{p.date ? ` ${dayLabel(p.date)}` : ""}</div></td>
                <td className={td}>{money(p.gross)}</td><td className={td}>{N(p.allowances) ? money(p.allowances) : "—"}</td><td className={td}>{N(p.overtime) ? money(p.overtime) : "—"}</td>
                <td className={td}>{N(p.bonus) ? money(p.bonus) : "—"}</td><td className={td}>{N(p.commission) ? money(p.commission) : "—"}</td><td className={td}>{N(p.adv_deduct) ? money(p.adv_deduct) : "—"}</td>
                <td className={td} colSpan={2}>{N(p.penalty) ? money(p.penalty) : "—"}</td><td className={td}>{N(p.insurance) ? money(p.insurance) : "—"}</td><td className={td}>{N(p.tax) ? money(p.tax) : "—"}</td>
                <td className={td + " font-bold"}>{money(p.net)}</td>
                <td className={td}><div className="flex gap-1 items-center">
                  <button className={btnS + " !py-1 !px-2 text-xs"} onClick={() => openPayslip(p.id)}><Printer size={14} />القسيمة</button>
                  {canPay && <button className="text-xs text-stone-500 hover:text-rose-600 underline" onClick={() => setVoiding(p)}>إلغاء</button>}</div></td>
              </tr>) : (
              <tr key={r.employee_id} className="border-t">
                <td className={td}><input type="checkbox" aria-label={`اختار ${r.name}`} checked={sel[r.employee_id] !== false} disabled={!canPay} onChange={(e) => setSel({ ...sel, [r.employee_id]: e.target.checked })} /></td>
                <td className={td + " font-semibold"}>{r.name}<div className="text-[11px] text-stone-500 font-normal">{r.job}{N(r.prorate) < 1 ? ` • ${nf(r.days_paid)} يوم من ${nf(r.att?.month_days)}` : ""}</div>
                  {(N(r.att?.absent) > 0 || N(r.att?.late_days) > 0 || N(r.att?.unpaid_days) > 0) && <div className="text-[11px] text-rose-700 font-normal">غياب {nf(r.att.absent)} • تأخير {nf(r.att.late_days)}{N(r.att.unpaid_days) ? ` • بدون مرتب ${nf(r.att.unpaid_days)}` : ""}</div>}</td>
                <td className={td + " tabular-nums"}>{money(r.gross)}</td>
                <td className={td + " tabular-nums"}>{N(r.allowances) ? money(r.allowances) : "—"}</td>
                <td className={td + " tabular-nums"}>{N(r.overtime) ? money(r.overtime) : "—"}</td>
                <td className={td}>{num(r, "bonus", edits[r.employee_id]?.bonus ?? "")}</td>
                <td className={td + " tabular-nums"}>{N(r.commission) ? money(r.commission) : "—"}</td>
                <td className={td}>{N(r.adv_balance) > 0 ? <>{num(r, "adv", edits[r.employee_id]?.adv ?? r.adv)}<div className="text-[10px] text-stone-500">عليه {money(r.adv_balance)}</div></> : "—"}</td>
                <td className={td + " tabular-nums"}>{N(r.penalty) ? money(r.penalty) : "—"}</td>
                <td className={td}>{num(r, "extra", edits[r.employee_id]?.extra ?? "")}</td>
                <td className={td + " tabular-nums"}>{N(r.insurance) ? money(r.insurance) : "—"}</td>
                <td className={td + " tabular-nums"}>{N(r.tax) ? money(r.tax) : "—"}</td>
                <td className={td + " font-bold tabular-nums " + (x.netX < 0 ? "text-rose-700" : "")}>{money(x.netX)}</td>
                <td className={td} />
              </tr>); })}</tbody>
          </table></div>)}
        {unpaid.length > 0 && (canPay
          ? <div className="flex flex-wrap gap-3 items-center mt-4 border-t pt-4">
              <button className={btnP} disabled={busy || chosen.length === 0 || !payBox} onClick={() => act.confirm(`صرف ${nf(chosen.length)} مرتب بإجمالي ${money(sum(chosen, (r) => row(r).netX))} من ${(boxes.data || []).find((b) => b.id === payBox)?.name || "الخزنة"}؟`, payAll)}>
                {busy ? <Spin /> : <Banknote size={18} />}صرف المختارين ({nf(chosen.length)})</button>
              <span className="text-sm text-stone-600">إجمالي {money(sum(chosen, (r) => row(r).netX))}</span>
            </div>
          : <div className="mt-4 text-sm bg-stone-100 rounded-xl p-3">المرتبات جاهزة. الصرف بيتعمل من حساب المحاسب، أو الأدمن يدّي الـ HR صلاحية الصرف من «إعدادات HR».</div>)}
        <p className="text-xs text-stone-500 mt-3">المرتب بيتحسب بالأيام للي اتعيّن أو ساب في نص الشهر. السلف بتتخصم بالقسط. الغياب والتأخير والإجازة من غير مرتب بيتخصموا لوحدهم، وتقدر تزوّد مكافأة أو جزاء.</p>
      </div>
      {voiding && <ReasonModal title="إلغاء صرف المرتب" label="سبب الإلغاء" onClose={() => setVoiding(null)} onSave={(t) => act.accRpc("hr_void_salary", { p_id: voiding.id, p_reason: t }, "اتلغى المرتب ورجع للخزنة")} />}
    </div>
  );
}

/* ---------------- قسيمة المرتب (طباعة + واتساب) ---------------- */
const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
export async function openPayslip(id) {
  const w = window.open("", "_blank");
  const { data: p, error } = await supabase.rpc("hr_payslip", { p_id: id });
  if (error || !p) { if (w) { w.document.body.innerText = error?.message || "القسيمة مش موجودة"; } return; }
  if (!w) return;
  const line = (l, v, neg) => (N(v) ? `<tr><td>${esc(l)}</td><td class="n ${neg ? "neg" : ""}">${neg ? "− " : ""}${esc(money(v))}</td></tr>` : "");
  const items = (p.allowanceItems || []).map((a) => line(`بدل ${a.name}`, a.amount)).join("") || line("البدلات", p.allowances);
  const d = p.details || {};
  const phone = waNumber(p.employee?.phone);
  const text = `قسيمة مرتب ${monthLabel(p.month)} — ${p.employee?.name}\nالمرتب: ${money(p.gross)}${N(p.allowances) ? `\nالبدلات: ${money(p.allowances)}` : ""}${N(p.overtime) ? `\nالإضافي: ${money(p.overtime)}` : ""}${N(p.bonus) ? `\nمكافأة: ${money(p.bonus)}` : ""}${N(p.commission) ? `\nعمولة: ${money(p.commission)}` : ""}${N(p.adv) ? `\nخصم سلف: ${money(p.adv)}` : ""}${N(p.penalty) ? `\nخصومات: ${money(p.penalty)}` : ""}${N(p.insurance) ? `\nتأمينات: ${money(p.insurance)}` : ""}${N(p.tax) ? `\nضريبة: ${money(p.tax)}` : ""}\nالصافي: ${money(p.net)}\n${p.company || ""}`;
  w.document.write(`<!doctype html><html dir="rtl" lang="ar"><head><meta charset="utf-8"><title>قسيمة مرتب ${esc(p.employee?.name)}</title>
<style>body{font-family:Tahoma,Arial,sans-serif;max-width:560px;margin:24px auto;color:#1c1917;padding:0 12px}h1{font-size:20px;margin:0}.muted{color:#78716c;font-size:13px}
table{width:100%;border-collapse:collapse;margin-top:12px}td{padding:7px 4px;border-bottom:1px solid #e7e5e4;font-size:14px}.n{text-align:left;font-variant-numeric:tabular-nums}.neg{color:#be123c}
.tot td{font-weight:bold;font-size:17px;border-top:2px solid #1c1917;border-bottom:none}.head{display:flex;justify-content:space-between;align-items:center;gap:12px;border-bottom:2px solid #1c1917;padding-bottom:10px}
.btns{margin-top:18px;display:flex;gap:8px}.btns a,.btns button{flex:1;text-align:center;padding:10px;border-radius:8px;border:0;font:inherit;cursor:pointer;text-decoration:none}
.p{background:#1c1917;color:#fff}.w{background:#16a34a;color:#fff}@media print{.btns{display:none}}</style></head><body>
<div class="head"><div><h1>${esc(p.company)}</h1><div class="muted">قسيمة مرتب ${esc(monthLabel(p.month))}${p.voided ? " — ملغاة" : ""}</div></div>${p.logo ? `<img src="${esc(p.logo)}" alt="" style="max-height:48px">` : ""}</div>
<table><tr><td>الموظف</td><td class="n"><b>${esc(p.employee?.name)}</b></td></tr>${p.employee?.job ? `<tr><td>الوظيفة</td><td class="n">${esc(p.employee.job)}</td></tr>` : ""}
${p.daysPaid ? `<tr><td>أيام الشغل المحسوبة</td><td class="n">${esc(nf(p.daysPaid))}</td></tr>` : ""}<tr><td>تاريخ الصرف</td><td class="n">${esc(p.date)}</td></tr></table>
<table><tr><td colspan="2"><b>المستحقات</b></td></tr>${line("المرتب الأساسي", p.gross)}${items}${line("الإضافي", p.overtime)}${line("مكافأة", p.bonus)}${line("عمولة المبيعات", p.commission)}
<tr><td colspan="2"><b>الخصومات</b></td></tr>${line("قسط السلف", p.adv, 1)}${line("غياب", d.absentDed, 1)}${line("تأخير", d.lateDed, 1)}${line("جزاءات", d.extraPenalty, 1)}
${!d.absentDed && !d.lateDed && !d.extraPenalty ? line("خصومات", p.penalty, 1) : ""}${line("التأمينات الاجتماعية", p.insurance, 1)}${line("ضريبة كسب العمل", p.tax, 1)}
<tr class="tot"><td>الصافي</td><td class="n">${esc(money(p.net))}</td></tr></table>
<p class="muted">رقم القسيمة ${esc(p.no)}</p>
<div class="btns"><button class="p" type="button">طباعة</button>${phone ? `<a class="w" target="_blank" rel="noopener" href="https://wa.me/${phone}?text=${encodeURIComponent(text)}">ابعتها واتساب</a>` : ""}</div>
</body></html>`);
  w.document.close();
  // من غير سكريبت جوه الصفحة (سياسة الأمان بتمنعه): الزرار بيتربط من هنا
  w.document.querySelector("button.p")?.addEventListener("click", () => w.print());
}

/* =====================================================================
   الأداء
   ===================================================================== */
function Performance({ data, act, emps }) {
  const [month, setMonth] = useState(today().slice(0, 7));
  const [edit, setEdit] = useState(null);
  const pf = useAsync(() => rpcData("hr_performance", { p_month: month + "-01" }), [month, data]);
  const rows = (pf.data || []).map((r) => ({ ...r, e: emps.find((e) => e.id === r.employee_id) })).filter((r) => r.e);
  const stars = (n) => <span className="text-amber-500 tracking-tight">{"★".repeat(n || 0)}<span className="text-stone-300">{"★".repeat(5 - (n || 0))}</span></span>;
  return (
    <div className="space-y-4">
      <div className={card + " flex flex-wrap gap-3 items-end"}><MonthInput value={month} onChange={setMonth} id="pf-month" />
        <p className="text-sm text-stone-500 mb-3">نسبة الحضور من أيام الشغل، والمناديب: المبيعات قصاد التارجت. التقييم من 1 لـ 5 بيظهر للموظف في «حسابي».</p></div>
      <div className={card}>
        {pf.loading && !pf.data ? <Spin /> : pf.error ? <ErrBox text={pf.error} /> : rows.length === 0 ? <Empty text="مفيش بيانات" /> : (
          <div className="overflow-x-auto"><table className="w-full text-sm">
            <thead><tr>{["الموظف", "الحضور", "تأخير", "غياب", "المبيعات / التارجت", "التقييم", ""].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
            <tbody>{rows.map((r) => (
              <tr key={r.employee_id} className="border-t">
                <td className={td + " font-semibold"}>{r.e.name}<div className="text-xs text-stone-500 font-normal">{r.e.job}</div></td>
                <td className={td}>{r.att_pct == null ? "—" : <span className={N(r.att_pct) >= 90 ? "text-emerald-700 font-semibold" : N(r.att_pct) < 75 ? "text-rose-700 font-semibold" : ""}>{nf(r.att_pct)}%</span>} <span className="text-xs text-stone-500">({nf(r.present)}/{nf(r.work_days)})</span></td>
                <td className={td}>{nf(r.late_days)}</td><td className={td}>{nf(r.absent)}</td>
                <td className={td}>{r.target ? <>{money(r.sales)} / {money(r.target)} <b className={N(r.target_pct) >= 100 ? "text-emerald-700" : ""}>({nf(r.target_pct)}%)</b></> : r.sales != null ? money(r.sales) : "—"}</td>
                <td className={td}>{r.score ? stars(r.score) : <span className="text-xs text-stone-400">لسه</span>}{r.strengths && <div className="text-[11px] text-stone-500 !whitespace-normal">{r.strengths}</div>}</td>
                <td className={td}><button className={btnS + " !py-1 !px-2 text-xs"} onClick={() => setEdit(r)}><Star size={14} />قيّم</button></td>
              </tr>))}</tbody>
          </table></div>)}
      </div>
      {edit && <ReviewModal r={edit} month={month} act={act} onClose={() => setEdit(null)} />}
    </div>
  );
}
function ReviewModal({ r, month, act, onClose }) {
  const [f, setF] = useState({ score: r.score || 3, strengths: r.strengths || "", improve: r.improve || "" });
  const [busy, setBusy] = useState(false);
  return (
    <Modal title={`تقييم ${r.e.name} — ${monthLabel(month + "-01")}`} onClose={onClose}>
      <div className="flex gap-1 mb-4 justify-center">{[1, 2, 3, 4, 5].map((n) => (
        <button key={n} aria-label={`${n} من 5`} onClick={() => setF({ ...f, score: n })} className={"text-3xl " + (n <= f.score ? "text-amber-500" : "text-stone-300")}>★</button>))}</div>
      <Field label="نقط القوة"><input id="rv-str" className={inp} value={f.strengths} onChange={(e) => setF({ ...f, strengths: e.target.value })} /></Field>
      <Field label="محتاج يحسّن"><input id="rv-imp" className={inp} value={f.improve} onChange={(e) => setF({ ...f, improve: e.target.value })} /></Field>
      <button className={btnP + " w-full"} disabled={busy} onClick={async () => { setBusy(true); const x = await act.accRpc("hr_save_review", { p_emp: r.employee_id, p_month: month + "-01", p_score: f.score, p_strengths: f.strengths, p_improve: f.improve }, "اتحفظ التقييم ✔"); setBusy(false); if (x.ok) onClose(); }}>{busy ? <Spin /> : <Save size={18} />}حفظ</button>
    </Modal>
  );
}

/* =====================================================================
   الإعدادات: المواعيد والإجازات والإضافي والتأمينات والضريبة وأماكن الحضور والشيفتات والإجازات الرسمية
   ===================================================================== */
function HrSettings({ data, act, s, shifts }) {
  const isAdmin = data.me?.role === "admin";
  const [f, setF] = useState(null);
  const cur = f || {
    workStart: (s.work_start || "09:00").slice(0, 5), lateGrace: s.late_grace ?? 15, latePenalty: s.late_penalty ?? 0, workDaysMonth: s.work_days_month ?? 26,
    weeklyOff: s.weekly_off || [5], annualLeave: s.annual_leave_days ?? 21, casualLeave: s.casual_leave_days ?? 6, workHours: s.work_hours_day ?? 8, otRate: s.ot_rate ?? 1.35,
    insEmp: s.ins_emp_pct ?? 11, insCo: s.ins_co_pct ?? 18.75, taxExemption: s.tax_exemption ?? 0, taxBrackets: s.tax_brackets || [], radius: s.checkin_radius ?? 200,
    sites: s.hr_sites || [], canPay: !!s.hr_can_pay,
  };
  const set = (k, v) => setF({ ...cur, [k]: v });
  const [busy, setBusy] = useState(false);
  const [locBusy, setLocBusy] = useState(-1);
  const save = async () => {
    setBusy(true);
    const { canPay, ...rest } = cur;
    ["lateGrace", "latePenalty", "workDaysMonth", "annualLeave", "casualLeave", "workHours", "otRate", "insEmp", "insCo", "taxExemption", "radius"].forEach((k) => { rest[k] = rest[k] === "" || rest[k] == null ? null : N(rest[k]); });
    const r = await act.accRpc("hr_save_settings", { p: { ...rest, ...(isAdmin ? { canPay } : {}),
      taxBrackets: cur.taxBrackets.filter((b) => b.pct !== "" && b.pct != null).map((b) => ({ upTo: b.upTo === "" || b.upTo == null ? null : N(b.upTo), pct: N(b.pct) })),
      sites: cur.sites.filter((x) => x.name && x.lat !== "" && x.lng !== "").map((x) => ({ name: x.name, lat: N(x.lat), lng: N(x.lng) })) } }, "اتحفظت إعدادات الـ HR ✔");
    setBusy(false); if (r.ok) setF(null);
  };
  const here = async (i) => { setLocBusy(i); const p = await getPos(); setLocBusy(-1); if (p) set("sites", cur.sites.map((x, j) => (j === i ? { ...x, lat: p.lat.toFixed(6), lng: p.lng.toFixed(6) } : x))); };
  const numF = (k, label, props = {}) => <Field label={label}><input id={`hs-${k}`} type="number" className={inp} value={cur[k]} onChange={(e) => set(k, e.target.value)} {...props} /></Field>;
  if (!s.id) return <div className={card}><Spin /></div>;
  return (
    <div className="space-y-4">
      <div className={card}>
        <h2 className={h2}><Clock size={20} className="text-brand-700" />مواعيد الشغل والخصم</h2>
        <div className="grid sm:grid-cols-4 gap-x-3">
          <Field label="الشغل بيبدأ"><input id="hs-start" type="time" className={inp} value={cur.workStart} onChange={(e) => set("workStart", e.target.value)} /></Field>
          {numF("lateGrace", "سماح التأخير (دقيقة)", { min: 0 })}
          {numF("latePenalty", "خصم يوم التأخير (ج.م)", { min: 0 })}
          {numF("workDaysMonth", "أيام الشغل في الشهر (لليومية)", { min: 20, max: 31 })}
        </div>
        <div className="text-sm text-stone-600 mb-2">الراحة الأسبوعية</div>
        <div className="flex flex-wrap gap-2 mb-2">{DOW.map((d, i) => (
          <button key={i} className={"px-3 py-1.5 rounded-full border text-sm " + (cur.weeklyOff.includes(i) ? "bg-brand-700 text-white border-brand-700" : "border-stone-300")}
            onClick={() => set("weeklyOff", cur.weeklyOff.includes(i) ? cur.weeklyOff.filter((x) => x !== i) : [...cur.weeklyOff, i])}>{d}</button>))}</div>
      </div>
      <div className={card}>
        <h2 className={h2}><Plane size={20} className="text-brand-700" />الإجازات والإضافي</h2>
        <div className="grid sm:grid-cols-4 gap-x-3">
          {numF("annualLeave", "رصيد الاعتيادي في السنة", { min: 0, max: 60 })}
          {numF("casualLeave", "رصيد العارضة في السنة", { min: 0, max: 30 })}
          {numF("workHours", "ساعات الشغل في اليوم", { min: 1, max: 16, step: 0.5 })}
          {numF("otRate", "معامل الإضافي", { min: 1, max: 5, step: 0.05 })}
        </div>
      </div>
      <div className={card}>
        <h2 className={h2}><ShieldCheck size={20} className="text-brand-700" />التأمينات وضريبة كسب العمل</h2>
        <div className="grid sm:grid-cols-3 gap-x-3">
          {numF("insEmp", "حصة الموظف في التأمينات %", { min: 0, max: 50, step: 0.25 })}
          {numF("insCo", "حصة الشركة في التأمينات %", { min: 0, max: 50, step: 0.25 })}
          {numF("taxExemption", "الإعفاء الشخصي السنوي (ج.م)", { min: 0 })}
        </div>
        <div className="text-sm font-semibold mb-2">شرايح الضريبة (سنوي)</div>
        <div className="space-y-2 mb-2">{cur.taxBrackets.map((b, i) => (
          <div key={i} className="grid grid-cols-[1fr_110px_auto] gap-2 items-center">
            <input aria-label="لحد مبلغ" type="number" min="0" className={inp + " !py-1.5"} value={b.upTo ?? ""} placeholder="لحد (فاضي = اللي بعد كده)" onChange={(e) => set("taxBrackets", cur.taxBrackets.map((x, j) => (j === i ? { ...x, upTo: e.target.value } : x)))} />
            <input aria-label="النسبة" type="number" min="0" max="100" step="0.5" className={inp + " !py-1.5"} value={b.pct ?? ""} placeholder="%" onChange={(e) => set("taxBrackets", cur.taxBrackets.map((x, j) => (j === i ? { ...x, pct: e.target.value } : x)))} />
            <button aria-label="شيل الشريحة" className={btnS + " !px-2 !text-rose-700"} onClick={() => set("taxBrackets", cur.taxBrackets.filter((_, j) => j !== i))}><Trash2 size={16} /></button>
          </div>))}</div>
        <button className={btnS + " !py-1.5 text-sm"} onClick={() => set("taxBrackets", [...cur.taxBrackets, { upTo: "", pct: "" }])}><Plus size={16} />شريحة</button>
        <p className="text-xs text-stone-500 mt-2">اكتب الشرايح زي ما المحاسب بتاعك بيقول (الضريبة بتتحسب على السنة وتتقسم على 12). لو مفيش شرايح، الضريبة صفر. وتقدر تكتب ضريبة ثابتة لموظف معيّن من ملفه.</p>
      </div>
      <div className={card}>
        <h2 className={h2}><MapPin size={20} className="text-brand-700" />أماكن الحضور من الموبايل</h2>
        <p className="text-sm text-stone-600 mb-3">الموظف اللي حضوره «من الموبايل» لازم يكون قريب من مكان من دول عشان يسجّل. لو مفيش أماكن، بيسجّل من أي حتة (والموقع بيتحفظ).</p>
        <div className="space-y-2 mb-2">{cur.sites.map((x, i) => (
          <div key={i} className="grid grid-cols-[1fr_110px_110px_auto_auto] gap-2 items-center">
            <input aria-label="اسم المكان" className={inp + " !py-1.5"} value={x.name} placeholder="مثال: المخزن الرئيسي" onChange={(e) => set("sites", cur.sites.map((y, j) => (j === i ? { ...y, name: e.target.value } : y)))} />
            <input aria-label="خط العرض" className={inp + " !py-1.5"} dir="ltr" value={x.lat} placeholder="lat" onChange={(e) => set("sites", cur.sites.map((y, j) => (j === i ? { ...y, lat: e.target.value } : y)))} />
            <input aria-label="خط الطول" className={inp + " !py-1.5"} dir="ltr" value={x.lng} placeholder="lng" onChange={(e) => set("sites", cur.sites.map((y, j) => (j === i ? { ...y, lng: e.target.value } : y)))} />
            <button className={btnS + " !py-1.5 text-xs"} onClick={() => here(i)}>{locBusy === i ? <Spin size={14} /> : <MapPin size={14} />}مكاني</button>
            <button aria-label="شيل المكان" className={btnS + " !px-2 !text-rose-700"} onClick={() => set("sites", cur.sites.filter((_, j) => j !== i))}><Trash2 size={16} /></button>
          </div>))}</div>
        <div className="flex flex-wrap gap-3 items-end">
          <button className={btnS + " !py-1.5 text-sm mb-3"} onClick={() => set("sites", [...cur.sites, { name: "", lat: "", lng: "" }])}><Plus size={16} />مكان</button>
          <div className="w-48">{numF("radius", "المسافة المسموحة (متر)", { min: 20, max: 5000 })}</div>
        </div>
      </div>
      {isAdmin && <div className={card}>
        <label className="flex items-start gap-2 text-sm"><input type="checkbox" className="mt-1" checked={cur.canPay} onChange={(e) => set("canPay", e.target.checked)} />
          <span><b>موظف الـ HR يقدر يصرف المرتبات والسلف من الخزنة</b><br /><span className="text-stone-500">لو مقفولة، الـ HR بيجهّز المرتبات والمحاسب هو اللي بيصرف.</span></span></label>
      </div>}
      <button className={btnP + " w-full sm:w-auto"} disabled={busy || !f} onClick={save}>{busy ? <Spin /> : <Save size={18} />}حفظ الإعدادات</button>
      <div className="grid lg:grid-cols-2 gap-4">
        <ShiftsCard shifts={shifts} act={act} />
        <HolidaysCard data={data} act={act} />
      </div>
    </div>
  );
}
function ShiftsCard({ shifts, act }) {
  const [edit, setEdit] = useState(null);
  return (
    <div className={card}>
      <div className="flex items-center mb-3"><h2 className="font-bold flex items-center gap-2"><Clock size={20} className="text-brand-700" />الشيفتات</h2>
        <button className={btnS + " !py-1.5 text-sm mr-auto"} onClick={() => setEdit({})}><Plus size={16} />شيفت</button></div>
      {shifts.length === 0 ? <Empty text="كل الموظفين على مواعيد الشركة" /> : <div className="space-y-2">{shifts.map((x) => (
        <div key={x.id} className={"border border-stone-200 rounded-xl p-2.5 text-sm flex items-center gap-2 " + (x.active ? "" : "opacity-50")}>
          <div className="flex-1"><b>{x.name}</b> <span className="tabular-nums">{x.start_time.slice(0, 5)} – {x.end_time.slice(0, 5)}</span>
            <div className="text-xs text-stone-500">سماح {nf(x.grace)} دقيقة • راحة: {x.off_days?.length ? x.off_days.map((d) => DOW[d]).join("، ") : "زي الشركة"}</div></div>
          <button aria-label="تعديل" className="p-1 text-stone-500 hover:text-brand-700" onClick={() => setEdit(x)}><Pencil size={15} /></button>
        </div>))}</div>}
      {edit && <ShiftModal x={edit.id ? edit : null} act={act} onClose={() => setEdit(null)} />}
    </div>
  );
}
function ShiftModal({ x, act, onClose }) {
  const [f, setF] = useState({ name: x?.name || "", start: x?.start_time?.slice(0, 5) || "09:00", end: x?.end_time?.slice(0, 5) || "17:00", grace: x?.grace ?? 15, offDays: x?.off_days || [], active: x ? x.active : true });
  const [busy, setBusy] = useState(false);
  return (
    <Modal title={x ? `شيفت ${x.name}` : "شيفت جديد"} onClose={onClose}>
      <Field label="الاسم"><input id="sh-name" className={inp} value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} placeholder="مثال: المخزن الصبح" /></Field>
      <div className="grid grid-cols-3 gap-x-3">
        <Field label="من"><input id="sh-start" type="time" className={inp} value={f.start} onChange={(e) => setF({ ...f, start: e.target.value })} /></Field>
        <Field label="لحد"><input id="sh-end" type="time" className={inp} value={f.end} onChange={(e) => setF({ ...f, end: e.target.value })} /></Field>
        <Field label="سماح (دقيقة)"><input id="sh-grace" type="number" min="0" className={inp} value={f.grace} onChange={(e) => setF({ ...f, grace: e.target.value })} /></Field>
      </div>
      <div className="text-sm text-stone-600 mb-2">الراحة (لو مختارتش = زي الشركة)</div>
      <div className="flex flex-wrap gap-2 mb-3">{DOW.map((d, i) => (
        <button key={i} className={"px-3 py-1 rounded-full border text-sm " + (f.offDays.includes(i) ? "bg-brand-700 text-white border-brand-700" : "border-stone-300")}
          onClick={() => setF({ ...f, offDays: f.offDays.includes(i) ? f.offDays.filter((y) => y !== i) : [...f.offDays, i] })}>{d}</button>))}</div>
      {x && <label className="flex items-center gap-2 text-sm mb-3"><input type="checkbox" checked={f.active} onChange={(e) => setF({ ...f, active: e.target.checked })} />شغال</label>}
      <button className={btnP + " w-full"} disabled={busy || !f.name.trim()} onClick={async () => { setBusy(true); const r = await act.accRpc("hr_save_shift", { p: { ...f, id: x?.id || null, grace: N(f.grace) } }, "اتحفظ الشيفت ✔"); setBusy(false); if (r.ok) onClose(); }}>{busy ? <Spin /> : <Save size={18} />}حفظ</button>
    </Modal>
  );
}
function HolidaysCard({ data, act }) {
  const [f, setF] = useState({ day: "", name: "" });
  const hol = useAsync(async () => { const r = await supabase.from("hr_holidays").select("*").gte("day", `${new Date().getFullYear()}-01-01`).order("day"); if (r.error) throw r.error; return r.data; }, [data]);
  return (
    <div className={card}>
      <h2 className={h2}><CalendarX size={20} className="text-brand-700" />الإجازات الرسمية</h2>
      <div className="grid grid-cols-[140px_1fr_auto] gap-2 mb-3">
        <input aria-label="اليوم" type="date" className={inp + " !py-1.5"} value={f.day} onChange={(e) => setF({ ...f, day: e.target.value })} />
        <input aria-label="اسم الإجازة" className={inp + " !py-1.5"} value={f.name} placeholder="مثال: عيد الفطر" onChange={(e) => setF({ ...f, name: e.target.value })} />
        <button className={btnP + " !py-1.5"} disabled={!f.day || !f.name.trim()} onClick={async () => { const r = await act.accRpc("hr_save_holiday", { p_day: f.day, p_name: f.name, p_delete: false }, "اتضافت الإجازة ✔"); if (r.ok) setF({ day: "", name: "" }); }}><Plus size={16} /></button>
      </div>
      {hol.loading && !hol.data ? <Spin /> : <div className="space-y-1 max-h-72 overflow-y-auto">{(hol.data || []).map((h) => (
        <div key={h.day} className={"flex items-center gap-2 text-sm border-b border-stone-100 py-1.5 " + (h.day < today() ? "text-stone-400" : "")}>
          <span className="w-28 tabular-nums">{dayLabel(h.day)}</span><span className="flex-1">{h.name}</span>
          <button aria-label="امسح" className="text-stone-400 hover:text-rose-600" onClick={() => act.accRpc("hr_save_holiday", { p_day: h.day, p_name: h.name, p_delete: true }, "اتمسحت")}><Trash2 size={15} /></button>
        </div>))}</div>}
      <p className="text-xs text-stone-500 mt-2">الإجازات الثابتة متسجلة. ضيف الأعياد اللي بتتغير كل سنة (الفطر والأضحى والمولد ورأس السنة الهجرية وشم النسيم) أول ما تتعلن.</p>
    </div>
  );
}

/* =====================================================================
   «حسابي»: صفحة الموظف نفسه
   ===================================================================== */
export function MyHR({ data, act, onClose }) {
  const me = useAsync(() => rpcData("hr_me"), [data]);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState("");
  const [leave, setLeave] = useState(false);
  const x = me.data;
  const checkin = async () => {
    setBusy(true); setMsg("");
    const p = await getPos();
    const r = await act.accRpc("hr_checkin", { p_lat: p?.lat ?? null, p_lng: p?.lng ?? null }, null);
    setBusy(false);
    if (r.ok) setMsg(r.data?.action === "in" ? (r.data.late > 0 ? `اتسجل حضورك. متأخر ${nf(r.data.late)} دقيقة` : "اتسجل حضورك ✔") : "اتسجل انصرافك ✔");
  };
  const t = x?.today;
  const b = x?.balance || {};
  return (
    <Modal title="حسابي" onClose={onClose} wide>
      {me.loading && !me.data ? <Spin /> : me.error ? <ErrBox text={/hr_me/.test(me.error) ? "الخدمة دي محتاجة تحديث من الإدارة" : me.error} /> : !x ? <Empty text="حسابك مش مربوط بملف موظف. كلّم الـ HR." /> : (
        <div className="space-y-4">
          <div className="bg-stone-50 rounded-2xl p-4">
            <div className="flex flex-wrap items-center gap-3">
              <div className="flex-1 min-w-[180px]"><div className="font-bold">{x.name}</div><div className="text-xs text-stone-500">{x.job}{x.hiredOn ? ` • من ${dayLabel(x.hiredOn)}` : ""}</div>
                <div className="text-sm mt-2">النهارده: {t ? <>{pill(ST[t.status]?.[1] || "", ST[t.status]?.[0] || t.status)} {t.check_in && `حضور ${hm(t.check_in)}`}{t.check_out && ` • انصراف ${hm(t.check_out)}`}</> : <span className="text-stone-500">لسه متسجلش</span>}</div></div>
              {x.mode === "checkin" && (!t?.check_out) && t?.status !== "leave" && (
                <button className={btnP + " !py-3 !px-5 text-base"} disabled={busy} onClick={checkin}>{busy ? <Spin /> : t?.check_in ? <LogOut size={20} /> : <LogIn size={20} />}{t?.check_in ? "تسجيل انصراف" : "تسجيل حضور"}</button>)}
              {x.mode === "shift" && <div className="text-xs text-stone-500">حضورك بيتسجل من «بدء العمل»</div>}
            </div>
            {msg && <div className="mt-2 text-sm text-emerald-700 font-semibold">{msg}</div>}
          </div>
          <div className="grid grid-cols-2 sm:grid-cols-4 gap-2 text-center">
            {[["حضور الشهر", x.month?.present], ["أيام تأخير", x.month?.late], ["غياب", x.month?.absent], ["سلف عليك", null, money(x.advance)]].map(([l, v, s2]) => (
              <div key={l} className="border border-stone-200 rounded-xl p-2"><div className="text-xs text-stone-500">{l}</div><div className="font-bold text-lg">{s2 ?? nf(v)}</div></div>))}
          </div>
          <div className="border border-stone-200 rounded-2xl p-3">
            <div className="flex items-center mb-2"><b className="flex items-center gap-1"><Plane size={16} />إجازاتي {b.year}</b>
              <button className={btnP + " !py-1.5 text-sm mr-auto"} onClick={() => setLeave(true)}><Plus size={16} />طلب إجازة</button></div>
            <div className="text-sm text-stone-700 mb-2">اعتيادي: فاضل <b>{nf(N(b.annual) - N(b.usedAnnual))}</b> من {nf(b.annual)} • عارضة: فاضل <b>{nf(N(b.casual) - N(b.usedCasual))}</b> من {nf(b.casual)}</div>
            {(x.leaves || []).length > 0 && <div className="space-y-1">{x.leaves.slice(0, 8).map((l) => (
              <div key={l.id} className="flex items-center gap-2 text-sm border-t border-stone-100 pt-1.5">
                <span className="flex-1">{LEAVE[l.kind]} {nf(l.days)} يوم — {dayLabel(l.from_day)}{l.to_day !== l.from_day ? ` لحد ${dayLabel(l.to_day)}` : ""}</span>
                {pill(LSTATUS[l.status][1], LSTATUS[l.status][0])}
                {l.status === "pending" && <button className="text-xs text-stone-500 underline" onClick={() => act.accRpc("hr_cancel_leave", { p_id: l.id }, "اتلغى الطلب")}>إلغاء</button>}
              </div>))}</div>}
          </div>
          <div className="border border-stone-200 rounded-2xl p-3">
            <b className="flex items-center gap-1 mb-2"><FileText size={16} />قسايم المرتب</b>
            {(x.payslips || []).length === 0 ? <div className="text-sm text-stone-500">لسه مفيش</div> : <div className="flex flex-wrap gap-2">{x.payslips.map((p) => (
              <button key={p.id} className={btnS + " !py-1.5 text-sm"} onClick={() => openPayslip(p.id)}><Printer size={14} />{monthLabel(p.month)} — {money(p.net)}</button>))}</div>}
          </div>
          {leave && <LeaveForm emps={[]} act={act} onClose={() => setLeave(false)} />}
        </div>)}
    </Modal>
  );
}
