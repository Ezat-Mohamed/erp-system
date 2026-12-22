/* =====================================================================
   الحضور والانصراف • التقفيل اليومي • أعمار الديون • كشف الحساب على واتساب • سجل التعديلات • النسخة الاحتياطية • قائمة البداية
   ===================================================================== */
import { useState, useMemo } from "react";
import {
  CalendarCheck, Clock, UserX, Plane, Coffee, Eraser, Save, CheckCircle, XCircle, Send, Truck, Wallet, Receipt, Undo2, HandCoins,
  History, Download, Share2, AlertTriangle, ListChecks, ChevronLeft, X, Settings2, Search, Database,
} from "lucide-react";
import { card, inp, inpAuto, btnP, btnS, th, td, h2, Field, Modal, Empty, Spin, ErrBox, Stat, N, sum, nf, money, dt, isoDay, downloadCSV } from "./App.jsx";
import { useAsync, rpcData, today, balLabel } from "./Accounting.jsx";
import { waNumber } from "./invoice.js";
import { supabase } from "./supabase.js";

const ST = {
  present: ["حاضر", "bg-emerald-100 text-emerald-800"], late: ["متأخر", "bg-amber-100 text-amber-900"], absent: ["غايب", "bg-rose-100 text-rose-800"],
  leave: ["إجازة", "bg-sky-100 text-sky-800"], off: ["راحة", "bg-stone-200 text-stone-700"],
};
const DOW = ["الحد", "الاتنين", "التلات", "الأربع", "الخميس", "الجمعة", "السبت"];
const hm = (iso) => (iso ? new Date(iso).toLocaleTimeString("ar-EG-u-nu-latn", { hour: "numeric", minute: "2-digit" }) : "—");
const toLocalInput = (day, t) => (t ? new Date(`${day}T${t}:00`).toISOString() : null);

/* =================== الحضور والانصراف (المحاسب/الأدمن) =================== */
export function AttendanceView({ data, act }) {
  const [day, setDay] = useState(today());
  const [month, setMonth] = useState(today().slice(0, 7));
  const [edit, setEdit] = useState(null);
  const [showSet, setShowSet] = useState(false);
  const att = useAsync(async () => {
    const { data: r, error } = await supabase.from("attendance").select("*").eq("day", day);
    if (error) throw error; return r;
  }, [day, data]);
  const sm = useAsync(() => rpcData("attendance_summary", { p_month: month + "-01" }), [month, data]);
  if (att.error && /attendance/.test(att.error)) return <div className={card}><ErrBox text="الحضور محتاج ملف 15_daily.sql يتشغل في Supabase" /></div>;
  const byEmp = Object.fromEntries((att.data || []).map((a) => [a.employee_id, a]));
  const emps = (data.tr?.employees || []).filter((e) => e.active);
  const sumBy = Object.fromEntries((sm.data || []).map((r) => [r.employee_id, r]));
  const s = data.settings;
  const counts = Object.fromEntries(Object.keys(ST).map((k) => [k, emps.filter((e) => byEmp[e.id]?.status === k).length]));
  const exportCSV = () => downloadCSV(`حضور ${month}`, ["الموظف", "أيام الشغل", "حضور", "تأخير (أيام)", "دقايق التأخير", "غياب", "إجازة", "الخصم المقترح"],
    emps.map((e) => { const r = sumBy[e.id] || {}; return [e.name, r.work_days, r.present, r.late_days, r.late_min, r.absent, r.leave_days, r.deduction]; }));
  return (
    <div className="space-y-4">
      <div className={card + " flex flex-wrap gap-3 items-end"}>
        <Field label="اليوم"><input type="date" className={inpAuto} value={day} max={today()} onChange={(e) => e.target.value && setDay(e.target.value)} /></Field>
        <div className="flex flex-wrap gap-2 mb-3">{Object.entries(ST).map(([k, [l, c]]) => <span key={k} className={"text-xs rounded-full px-2.5 py-1 " + c}>{l}: {nf(counts[k])}</span>)}</div>
        <button className={btnS + " mb-3 mr-auto"} onClick={() => setShowSet(true)}><Settings2 size={16} />مواعيد الشغل والخصم</button>
      </div>
      <div className={card}>
        <h2 className={h2}><CalendarCheck size={20} className="text-brand-700" />حضور يوم {new Date(day + "T12:00").toLocaleDateString("ar-EG-u-nu-latn", { weekday: "long", day: "numeric", month: "long" })}</h2>
        {att.loading && !att.data ? <Spin /> : emps.length === 0 ? <Empty text="مفيش موظفين" /> : (
          <div className="overflow-x-auto"><table className="w-full text-sm">
            <thead><tr>{["الموظف", "الحالة", "حضور", "انصراف", "تأخير", ""].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
            <tbody>{emps.map((e) => { const a = byEmp[e.id]; return (
              <tr key={e.id} className="border-t">
                <td className={td + " font-semibold"}>{e.name}<div className="text-xs text-stone-500 font-normal">{e.job}</div></td>
                <td className={td}>{a ? <span className={"text-xs rounded-full px-2 py-0.5 " + ST[a.status][1]}>{ST[a.status][0]}</span> : <span className="text-xs text-stone-400">مش متسجل</span>}
                  {a?.source === "shift" && <span className="text-[10px] text-stone-500 mr-1">من بدء العمل</span>}</td>
                <td className={td}>{hm(a?.check_in)}</td><td className={td}>{hm(a?.check_out)}</td>
                <td className={td}>{a?.late_min ? `${nf(a.late_min)} دقيقة` : "—"}</td>
                <td className={td}><div className="flex gap-1">
                  {[["present", CheckCircle], ["absent", UserX], ["leave", Plane], ["off", Coffee]].map(([k, I]) => (
                    <button key={k} title={ST[k][0]} aria-label={ST[k][0]} className={"p-1.5 rounded-lg border " + (a?.status === k ? "border-brand-600 bg-brand-50" : "border-stone-200 hover:bg-stone-50")}
                      onClick={() => (k === "present" ? setEdit({ e, a }) : act.accRpc("set_attendance", { p_emp: e.id, p_day: day, p_status: k }, `${e.name}: ${ST[k][0]}`))}><I size={15} /></button>))}
                  {a && <button title="امسح" aria-label="امسح" className="p-1.5 rounded-lg border border-stone-200 hover:bg-stone-50 text-stone-400" onClick={() => act.accRpc("set_attendance", { p_emp: e.id, p_day: day, p_status: "clear" }, "اتمسح")}><Eraser size={15} /></button>}
                </div></td>
              </tr>); })}</tbody>
          </table></div>)}
        <p className="text-xs text-stone-500 mt-2">المناديب حضورهم بيتسجل لوحده من «بدء العمل» و«إنهاء العمل». الباقي سجّلهم من هنا. الشغل بيبدأ {s.workStart || "09:00"} وفي سماح {nf(s.lateGrace ?? 15)} دقيقة.</p>
      </div>
      <div className={card}>
        <div className="flex flex-wrap gap-2 items-center mb-3">
          <h2 className="font-bold flex items-center gap-2"><Clock size={20} className="text-brand-700" />ملخص الشهر</h2>
          <input type="month" className={inpAuto + " !py-1.5"} value={month} onChange={(e) => e.target.value && setMonth(e.target.value)} />
          <button className={btnS + " !py-1.5 mr-auto"} onClick={exportCSV}><Download size={16} />Excel</button>
        </div>
        {sm.loading && !sm.data ? <Spin /> : <div className="overflow-x-auto"><table className="w-full text-sm">
          <thead><tr>{["الموظف", "أيام الشغل", "حضور", "تأخير", "غياب", "إجازة", "الخصم المقترح"].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
          <tbody>{emps.map((e) => { const r = sumBy[e.id] || {}; return (
            <tr key={e.id} className="border-t"><td className={td + " font-semibold"}>{e.name}</td><td className={td}>{nf(r.work_days)}</td><td className={td}>{nf(r.present)}</td>
              <td className={td}>{nf(r.late_days)}{r.late_min ? <span className="text-xs text-stone-500"> ({nf(r.late_min)} د)</span> : ""}</td>
              <td className={td + (r.absent ? " text-rose-700 font-semibold" : "")}>{nf(r.absent)}</td><td className={td}>{nf(r.leave_days)}</td>
              <td className={td + " font-bold"}>{N(r.deduction) ? money(r.deduction) : "—"}</td></tr>); })}</tbody>
        </table></div>}
        <p className="text-xs text-stone-500 mt-2">الخصم = أيام الغياب × (المرتب ÷ {nf(s.workDaysMonth || 26)}) + أيام التأخير × {money(s.latePenalty || 0)}. بيتحط لوحده في خانة «جزاءات» في شاشة المرتبات وتقدر تغيّره.</p>
      </div>
      {edit && <PresentModal e={edit.e} a={edit.a} day={day} act={act} onClose={() => setEdit(null)} />}
      {showSet && <AttSettings data={data} act={act} onClose={() => setShowSet(false)} />}
    </div>
  );
}
function PresentModal({ e, a, day, act, onClose }) {
  const t = (iso) => (iso ? new Date(iso).toLocaleTimeString("en-GB", { hour: "2-digit", minute: "2-digit", hour12: false, timeZone: "Africa/Cairo" }) : "");
  const [f, setF] = useState({ in: t(a?.check_in) || "09:00", out: t(a?.check_out), note: a?.note || "" });
  const [busy, setBusy] = useState(false);
  return (
    <Modal title={`حضور ${e.name}`} onClose={onClose}>
      <div className="grid grid-cols-2 gap-x-3">
        <Field label="وقت الحضور"><input type="time" className={inp} value={f.in} onChange={(x) => setF({ ...f, in: x.target.value })} /></Field>
        <Field label="وقت الانصراف"><input type="time" className={inp} value={f.out} onChange={(x) => setF({ ...f, out: x.target.value })} /></Field>
      </div>
      <Field label="ملاحظات"><input className={inp} value={f.note} onChange={(x) => setF({ ...f, note: x.target.value })} /></Field>
      <button className={btnP + " w-full"} disabled={busy || !f.in} onClick={async () => { setBusy(true);
        const r = await act.accRpc("set_attendance", { p_emp: e.id, p_day: day, p_status: "present", p_in: toLocalInput(day, f.in), p_out: toLocalInput(day, f.out), p_note: f.note }, "اتسجل الحضور ✔");
        setBusy(false); if (r.ok) onClose(); }}>{busy ? <Spin /> : <Save size={18} />}حفظ</button>
    </Modal>
  );
}
function AttSettings({ data, act, onClose }) {
  const s = data.settings;
  const [f, setF] = useState({ start: (s.workStart || "09:00").slice(0, 5), grace: s.lateGrace ?? 15, penalty: s.latePenalty ?? 0, days: s.workDaysMonth ?? 26, off: s.weeklyOff || [5] });
  const [busy, setBusy] = useState(false);
  return (
    <Modal title="مواعيد الشغل والخصم" onClose={onClose}>
      <div className="grid grid-cols-2 gap-x-3">
        <Field label="الشغل بيبدأ الساعة"><input type="time" className={inp} value={f.start} onChange={(e) => setF({ ...f, start: e.target.value })} /></Field>
        <Field label="سماح التأخير (دقيقة)"><input type="number" min="0" className={inp} value={f.grace} onChange={(e) => setF({ ...f, grace: e.target.value })} /></Field>
        <Field label="خصم يوم التأخير (ج.م)"><input type="number" min="0" className={inp} value={f.penalty} onChange={(e) => setF({ ...f, penalty: e.target.value })} /></Field>
        <Field label="أيام الشغل في الشهر (لحساب اليومية)"><input type="number" min="20" max="31" className={inp} value={f.days} onChange={(e) => setF({ ...f, days: e.target.value })} /></Field>
      </div>
      <div className="text-sm font-semibold mb-1">أيام الإجازة الأسبوعية</div>
      <div className="flex flex-wrap gap-1.5 mb-4">{DOW.map((d, i) => (
        <button key={i} className={"px-2.5 py-1 rounded-full border text-sm " + (f.off.includes(i) ? "bg-brand-700 text-white border-brand-700" : "border-stone-300")}
          onClick={() => setF({ ...f, off: f.off.includes(i) ? f.off.filter((x) => x !== i) : [...f.off, i] })}>{d}</button>))}</div>
      <button className={btnP + " w-full"} disabled={busy} onClick={async () => { setBusy(true);
        const r = await act.saveSettingsRaw({ work_start: f.start, late_grace: Math.max(0, Math.floor(N(f.grace))), late_penalty: Math.max(0, N(f.penalty)), work_days_month: Math.min(31, Math.max(20, Math.floor(N(f.days)) || 26)), weekly_off: f.off }, "اتحفظت المواعيد ✔");
        setBusy(false); if (r.ok) onClose(); }}>{busy ? <Spin /> : <Save size={18} />}حفظ</button>
    </Modal>
  );
}

/* =================== التقفيل اليومي =================== */
const SumGrid = ({ s }) => (
  <div className="grid grid-cols-2 sm:grid-cols-3 gap-2 text-sm">
    {[["المبيعات", money(s.sales), `${nf(s.invoices)} فاتورة • ${nf(s.customers)} عميل`, Receipt], ["كاش مع البيع", money(s.cashAtSale), "", Wallet],
      ["آجل", money(s.credit), "", Receipt], ["تحصيل ديون قديمة", money(s.collections), "", HandCoins], ["مرتجعات", money(s.returns), s.refunds ? `اترجع كاش ${money(s.refunds)}` : "", Undo2],
      ["اتورّد للخزنة", money(s.handedOver), "", Send]].map(([l, v, sub, I]) => (
      <div key={l} className="bg-stone-50 rounded-xl p-2"><div className="text-xs text-stone-500 flex items-center gap-1"><I size={13} />{l}</div><div className="font-bold">{v}</div>{sub && <div className="text-[11px] text-stone-500">{sub}</div>}</div>))}
    <div className="col-span-2 sm:col-span-3 bg-brand-50 rounded-xl p-2 flex justify-between items-center"><span className="font-semibold">العهدة اللي معاه دلوقتي</span><b className="text-lg text-brand-800">{money(s.custody)}</b></div>
    {s.van?.length > 0 && <div className="col-span-2 sm:col-span-3 text-xs text-stone-600"><Truck size={13} className="inline ml-1" />في العربية: {s.van.map((v) => `${v.name} ${v.text}`).join(" • ")}</div>}
  </div>
);
export function ClosingCard({ data, rep, act }) {
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const s = useAsync(() => rpcData("rep_day_summary", { p_rep: rep.id, p_day: today() }), [data]);
  if (!data.dailyReady) return null;
  const mine = (data.closings || []).find((c) => c.repId === rep.id && c.day === today());
  return (
    <div className={card}>
      <h2 className={h2}><ListChecks size={20} className="text-brand-700" />تقفيل النهارده
        {mine && <span className={"text-xs rounded-full px-2 py-0.5 mr-auto " + (mine.status === "approved" ? "bg-emerald-100 text-emerald-800" : mine.status === "rejected" ? "bg-rose-100 text-rose-800" : "bg-sky-100 text-sky-800")}>
          {mine.status === "approved" ? "اتوافق عليه ✔" : mine.status === "rejected" ? "اترفض" : "اتبعت، مستني المراجعة"}</span>}</h2>
      {s.error ? <ErrBox text={s.error} /> : !s.data ? <Spin /> : <SumGrid s={s.data} />}
      {mine?.status === "rejected" && <div className="mt-2 text-sm bg-rose-50 text-rose-800 rounded-lg p-2">سبب الرفض: {mine.reviewNote}</div>}
      {mine?.status !== "approved" && <div className="mt-3 flex gap-2 flex-wrap">
        <input className={inp + " flex-1 min-w-[160px]"} placeholder="ملاحظة للإدارة (اختياري)" value={note} onChange={(e) => setNote(e.target.value)} />
        <button className={btnP} disabled={busy || !s.data} onClick={async () => { setBusy(true); const r = await act.accRpc("submit_closing", { p_note: note || null }, "اتبعت التقفيل للإدارة ✔"); setBusy(false); if (r.ok) { setNote(""); s.reload(); } }}>
          {busy ? <Spin /> : <Send size={18} />}{mine ? "ابعته تاني" : "ابعت التقفيل"}</button>
      </div>}
    </div>
  );
}
export function ClosingsView({ data, act }) {
  const [day, setDay] = useState("");
  const [open, setOpen] = useState(null);
  const [rej, setRej] = useState(null);
  const rows = (data.closings || []).filter((c) => !day || c.day === day);
  const repName = (id) => data.reps.find((r) => r.id === id)?.name || "مندوب";
  const pending = rows.filter((c) => c.status === "submitted");
  return (
    <div className="space-y-4">
      <div className={card + " flex flex-wrap gap-3 items-end"}>
        <Field label="اليوم"><input type="date" className={inpAuto} value={day} onChange={(e) => setDay(e.target.value)} /></Field>
        {day && <button className={btnS + " mb-3"} onClick={() => setDay("")}>كل الأيام</button>}
        <div className="mb-3 text-sm mr-auto">{nf(pending.length)} تقفيل مستني المراجعة</div>
      </div>
      {rows.length === 0 ? <div className={card}><Empty text="مفيش تقفيلات لسه. المندوب بيبعته من «لوحتي» آخر اليوم" /></div> : rows.map((c) => (
        <div key={c.id} className={card}>
          <div className="flex flex-wrap items-center gap-2">
            <b>{repName(c.repId)}</b><span className="text-sm text-stone-500">{c.day}</span>
            <span className="text-sm">• مبيعات {money(c.summary.sales)} • عهدة {money(c.summary.custody)}</span>
            <span className={"text-xs rounded-full px-2 py-0.5 mr-auto " + (c.status === "approved" ? "bg-emerald-100 text-emerald-800" : c.status === "rejected" ? "bg-rose-100 text-rose-800" : "bg-sky-100 text-sky-800")}>
              {c.status === "approved" ? "اتوافق" : c.status === "rejected" ? "اترفض" : "مستني"}</span>
            <button className={btnS + " !py-1 text-sm"} onClick={() => setOpen(open === c.id ? null : c.id)}>{open === c.id ? "اقفل" : "التفاصيل"}</button>
          </div>
          {open === c.id && <div className="mt-3 space-y-2">
            <SumGrid s={c.summary} />
            {c.note && <div className="text-sm bg-stone-50 rounded p-2">ملاحظة المندوب: {c.note}</div>}
            {c.reviewNote && <div className="text-sm text-rose-700">سبب الرفض: {c.reviewNote}</div>}
            <div className="text-xs text-stone-500">بدأ {hm(c.summary.shiftStart)} • خلّص {hm(c.summary.shiftEnd)}</div>
          </div>}
          {c.status === "submitted" && <div className="mt-3 flex gap-2">
            <button className={btnP + " !py-1.5"} onClick={() => act.accRpc("review_closing", { p_id: c.id, p_approve: true }, "اتوافق على التقفيل ✔")}><CheckCircle size={16} />موافقة</button>
            <button className={btnS + " !py-1.5 !text-rose-700"} onClick={() => setRej(c)}><XCircle size={16} />رفض</button>
          </div>}
        </div>))}
      {rej && <RejectModal c={rej} act={act} onClose={() => setRej(null)} />}
    </div>
  );
}
function RejectModal({ c, act, onClose }) {
  const [n, setN] = useState("");
  return (
    <Modal title="رفض التقفيل" onClose={onClose}>
      <Field label="السبب (هيوصل للمندوب)"><input className={inp} value={n} onChange={(e) => setN(e.target.value)} placeholder="مثال: العهدة ناقصة 200" /></Field>
      <button className={btnP + " w-full !bg-rose-600"} disabled={!n.trim()} onClick={async () => { const r = await act.accRpc("review_closing", { p_id: c.id, p_approve: false, p_note: n.trim() }, "اترفض التقفيل"); if (r.ok) onClose(); }}><XCircle size={18} />رفض</button>
    </Modal>
  );
}

/* =================== كشف حساب العميل على واتساب =================== */
const SRC = { invoice: "فاتورة", payment: "دفعة", return: "مرتجع", opening: "رصيد سابق", reversal: "تصحيح", receipt: "دفعة", manual: "قيد" };
export async function statementText(c, company, days = 60) {
  const from = isoDay(new Date(Date.now() - days * 864e5)), to = today();
  const st = await rpcData("party_statement", { p_sys: "ar", p_party: c.id, p_from: from, p_to: to });
  let bal = N(st.opening);
  const lines = (st.rows || []).map((r) => {
    bal += N(r.debit) - N(r.credit);
    const d = new Date(r.date + "T12:00").toLocaleDateString("ar-EG-u-nu-latn", { day: "numeric", month: "numeric" });
    const what = SRC[r.source] || "حركة";
    const amt = N(r.debit) > 0 ? `+${money(r.debit)}` : `−${money(r.credit)}`;
    return `${d} ${what}${r.memo?.match(/#\d+/) ? " " + r.memo.match(/#\d+/)[0] : ""}: ${amt}`;
  });
  const shown = lines.slice(-25);
  return [`كشف حساب — ${c.shop}`, `من ${from} لـ ${to}`, `الرصيد قبل الفترة: ${balLabel(st.opening, "عليك", "ليك")}`, "",
    ...(lines.length > shown.length ? [`(آخر ${shown.length} حركة)`] : []), ...shown, "", `الرصيد دلوقتي: ${balLabel(bal, "عليك", "ليك")}`, company ? `— ${company}` : ""].join("\n");
}
export function StatementWhatsApp({ c, data, className = btnS + " !py-1.5 text-sm" }) {
  const [busy, setBusy] = useState(false);
  const n = waNumber(c.phone);
  return (
    <button className={className} disabled={busy} title={n ? "ابعت كشف الحساب للعميل" : "العميل ملوش رقم موبايل"} onClick={async () => {
      setBusy(true);
      try {
        const text = await statementText(c, data.settings?.brand?.name);
        const url = n ? `https://wa.me/${n}?text=${encodeURIComponent(text)}` : `https://wa.me/?text=${encodeURIComponent(text)}`;
        window.open(url, "_blank", "noopener");
      } catch (e) { alert(e.message); }
      setBusy(false);
    }}>{busy ? <Spin /> : <Share2 size={16} />}كشف واتساب</button>
  );
}

/* =================== أعمار الديون =================== */
export function AgingView({ data }) {
  const r = useAsync(() => rpcData("customer_aging", {}), [data]);
  const [route, setRoute] = useState("");
  const [q, setQ] = useState("");
  if (r.error) return <div className={card}><ErrBox text={/customer_aging/.test(r.error) ? "أعمار الديون محتاجة ملف 15_daily.sql يتشغل في Supabase" : r.error} /></div>;
  const cm = Object.fromEntries(data.customers.map((c) => [c.id, c]));
  const rows = (r.data || []).map((x) => ({ ...x, c: cm[x.customer_id] })).filter((x) => x.c && (!route || x.c.route === route) && (!q || x.c.shop.includes(q.trim())))
    .sort((a, b) => N(b.d90p) - N(a.d90p) || N(b.d61_90) - N(a.d61_90) || N(b.balance) - N(a.balance));
  const t = (k) => sum(rows, (x) => N(x[k]));
  const routes = [...new Set(data.customers.map((c) => c.route))].filter(Boolean);
  const cell = (v, hot) => <td className={td + " tabular-nums " + (N(v) > 0 && hot ? "text-rose-700 font-semibold" : "")}>{N(v) > 0 ? money(v) : "—"}</td>;
  return (
    <div className="space-y-4">
      <div className="grid grid-cols-2 lg:grid-cols-5 gap-3">
        <Stat icon={Wallet} label="إجمالي الديون" value={money(t("balance"))} sub={`${nf(rows.length)} عميل`} />
        <Stat icon={Clock} label="لحد 30 يوم" value={money(t("d0_30"))} color="green" />
        <Stat icon={Clock} label="31 – 60 يوم" value={money(t("d31_60"))} color="amber" />
        <Stat icon={AlertTriangle} label="61 – 90 يوم" value={money(t("d61_90"))} color="red" />
        <Stat icon={AlertTriangle} label="أكتر من 90 يوم" value={money(t("d90p"))} color="red" />
      </div>
      <div className={card}>
        <div className="flex flex-wrap gap-2 mb-3">
          <select className={inpAuto + " !py-1.5"} value={route} onChange={(e) => setRoute(e.target.value)} aria-label="خط السير"><option value="">كل الخطوط</option>{routes.map((x) => <option key={x}>{x}</option>)}</select>
          <div className="relative"><Search size={16} className="absolute right-3 top-2.5 text-stone-400" /><input className={inpAuto + " !py-1.5 pr-9"} placeholder="بحث باسم العميل" value={q} onChange={(e) => setQ(e.target.value)} /></div>
          <button className={btnS + " !py-1.5 mr-auto"} onClick={() => downloadCSV("أعمار الديون", ["العميل", "الخط", "التليفون", "الإجمالي", "لحد 30", "31-60", "61-90", "+90", "أقدم دين (يوم)"],
            rows.map((x) => [x.c.shop, x.c.route, x.c.phone, x.balance, x.d0_30, x.d31_60, x.d61_90, x.d90p, x.oldest_days]))}><Download size={16} />Excel</button>
        </div>
        {r.loading && !r.data ? <Spin /> : rows.length === 0 ? <Empty text="مفيش ديون 🎉" /> : (
          <div className="overflow-x-auto"><table className="w-full text-sm">
            <thead><tr>{["العميل", "الإجمالي", "لحد 30", "31-60", "61-90", "+90", "أقدم دين", ""].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
            <tbody>{rows.map((x) => (
              <tr key={x.customer_id} className="border-t">
                <td className={td + " font-semibold"}>{x.c.shop}<div className="text-xs text-stone-500 font-normal">{x.c.route}{x.c.phone ? ` • ${x.c.phone}` : ""}</div></td>
                <td className={td + " font-bold tabular-nums"}>{money(x.balance)}</td>
                {cell(x.d0_30)}{cell(x.d31_60)}{cell(x.d61_90, true)}{cell(x.d90p, true)}
                <td className={td}>{nf(x.oldest_days)} يوم</td>
                <td className={td}><StatementWhatsApp c={x.c} data={data} className={btnS + " !py-1 !px-2 text-xs"} /></td>
              </tr>))}</tbody>
          </table></div>)}
        <p className="text-xs text-stone-500 mt-2">الدفعات بتتخصم من أقدم فواتير الأول، فاللي فاضل على العميل بيتحسب عمره من تاريخ آخر فواتيره اللي لسه مادفعهاش.</p>
      </div>
    </div>
  );
}

/* =================== سجل التعديلات =================== */
const TBL = { customers: "عميل", products: "صنف", product_costs: "تكلفة صنف", invoices: "فاتورة", customer_payments: "دفعة", treasury_tx: "حركة خزنة",
  emp_advances: "سلفة", payroll: "مرتب", profiles: "موظف (حساب)", app_settings: "إعدادات الشركة", offers: "عرض", sales_returns: "مرتجع",
  employees: "موظف", accounts: "حساب", cash_categories: "باب خزنة", journal_entries: "قيد يدوي" };
const ACT = { update: ["عدّل", "bg-sky-100 text-sky-800"], delete: ["مسح", "bg-rose-100 text-rose-800"], insert: ["ضاف", "bg-emerald-100 text-emerald-800"] };
const FLD = { shop: "الاسم", name: "الاسم", price: "السعر", phone: "التليفون", route: "خط السير", address: "العنوان", active: "شغال", voided: "ملغي", amount: "المبلغ",
  role: "الصلاحية", credit_limit: "حد الآجل", raw: "التكلفة", salary: "المرتب", status: "الحالة", notes: "ملاحظات", contact: "المسؤول", total: "الإجمالي", void_reason: "سبب الإلغاء" };
const showV = (v) => (v == null ? "—" : typeof v === "object" ? JSON.stringify(v).slice(0, 60) : String(v).slice(0, 60));
export function AuditView({ data }) {
  const [tbl, setTbl] = useState("");
  const [user, setUser] = useState("");
  const [from, setFrom] = useState(isoDay(new Date(Date.now() - 30 * 864e5)));
  const r = useAsync(async () => {
    let qy = supabase.from("audit_log").select("*").gte("at", new Date(from + "T00:00:00").toISOString()).order("at", { ascending: false }).limit(500);
    if (tbl) qy = qy.eq("table_name", tbl);
    if (user) qy = qy.eq("user_id", user);
    const { data: d, error } = await qy; if (error) throw error; return d;
  }, [tbl, user, from]);
  if (r.error) return <div className={card}><ErrBox text={/audit_log/.test(r.error) ? "سجل التعديلات محتاج ملف 15_daily.sql يتشغل في Supabase" : r.error} /></div>;
  const people = [{ id: data.me.id, name: data.me.name }, ...data.reps, ...(data.keepers || []), ...(data.accountants || []), ...(data.callcenters || [])];
  return (
    <div className="space-y-4">
      <div className={card + " flex flex-wrap gap-2 items-end"}>
        <Field label="من يوم"><input type="date" className={inpAuto} value={from} onChange={(e) => e.target.value && setFrom(e.target.value)} /></Field>
        <Field label="النوع"><select className={inpAuto} value={tbl} onChange={(e) => setTbl(e.target.value)}><option value="">الكل</option>{Object.entries(TBL).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></Field>
        <Field label="مين"><select className={inpAuto} value={user} onChange={(e) => setUser(e.target.value)}><option value="">الكل</option>{people.map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}</select></Field>
      </div>
      <div className={card}>
        <h2 className={h2}><History size={20} className="text-brand-700" />سجل التعديلات</h2>
        {r.loading && !r.data ? <Spin /> : !r.data?.length ? <Empty text="مفيش تعديلات في الفترة دي" /> : (
          <div className="space-y-2">{r.data.map((x) => (
            <div key={x.id} className="border-b pb-2 text-sm">
              <div className="flex flex-wrap items-center gap-2">
                <span className={"text-xs rounded-full px-2 py-0.5 " + (ACT[x.action]?.[1] || "")}>{ACT[x.action]?.[0] || x.action}</span>
                <b>{x.user_name || "—"}</b><span>{TBL[x.table_name] || x.table_name}{x.label ? `: ${x.label}` : ""}</span>
                <span className="text-xs text-stone-500 mr-auto">{dt(x.at)}</span>
              </div>
              {x.action === "update" && <div className="text-xs text-stone-600 mt-1 space-y-0.5">{Object.entries(x.changes || {}).slice(0, 6).map(([k, [a, b]]) => (
                <div key={k}>{FLD[k] || k}: <span className="line-through text-stone-400">{showV(a)}</span> ← <b>{showV(b)}</b></div>))}</div>}
            </div>))}</div>)}
        <p className="text-xs text-stone-500 mt-2">بيتسجل أي تعديل أو مسح للعملاء والأصناف والأسعار والفواتير والدفعات والخزنة والسلف والمرتبات والموظفين والإعدادات، ومين عمله وإمتى. الفواتير والحركات الجديدة العادية مش بتتسجل هنا لأنها ظاهرة في شاشاتها.</p>
      </div>
    </div>
  );
}

/* =================== نسخة احتياطية (للأدمن) =================== */
export function BackupCard({ data }) {
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  return (
    <div className={card}>
      <h2 className={h2}><Database size={20} className="text-brand-700" />نسخة احتياطية</h2>
      <p className="text-sm text-stone-600 mb-3">بتنزّل ملف فيه كل بيانات الشركة: العملاء والفواتير والمخزون والحسابات والخزنة. احتفظ بيه في مكان آمن، ويُفضّل مرة كل أسبوع.</p>
      {err && <div className="mb-2"><ErrBox text={err} /></div>}
      <button className={btnP} disabled={busy} onClick={async () => {
        setBusy(true); setErr("");
        try {
          const d = await rpcData("admin_backup", {});
          const blob = new Blob([JSON.stringify(d)], { type: "application/json" });
          const a = document.createElement("a"); a.href = URL.createObjectURL(blob); a.download = `backup-${today()}.json`; document.body.appendChild(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 5000);
        } catch (e) { setErr(/admin_backup/.test(e.message) ? "النسخة الاحتياطية محتاجة ملف 15_daily.sql يتشغل في Supabase" : e.message); }
        setBusy(false);
      }}>{busy ? <Spin /> : <Download size={18} />}نزّل نسخة احتياطية</button>
    </div>
  );
}

/* =================== قائمة البداية (أول ما الشركة تبدأ) =================== */
export function SetupChecklist({ data, go }) {
  const [hidden, setHidden] = useState(() => { try { return localStorage.getItem("setup_done") === "1"; } catch { return false; } });
  const steps = useMemo(() => {
    const s = data.settings || {};
    return [
      ["اسم الشركة واللوجو", (!!s.brand?.name && s.brand.name !== "بن التلقيمة بالجملة" && s.brand.name !== "Hacket ERP") || !!s.brand?.logo, "company"],
      ["خطوط السير", (s.routes || []).length > 0, "company"],
      ["الأصناف بأسعارها وتكلفتها", data.products.length > 0 && data.products.every((p) => N(p.raw) + N(p.pack) > 0 || p.isGift), "pricing"],
      ["المناديب والموظفين", data.reps.length > 0, "reps"],
      ["العملاء (أو استوردهم من Excel)", data.customers.length > 0, data.customers.length ? "crm" : "import"],
      ["بضاعة في المخزن", data.products.some((p) => N(p.wh) + N(p.van) > 0), "wh"],
      ...(data.tr?.ready ? [["رصيد أول المدة للخزن", (data.tr.tx || []).some((t) => data.tr.cats.find((c) => c.id === t.categoryId)?.name === "رصيد أول المدة"), "tr_boxes"],
        ["مرتبات الموظفين", (data.tr.employees || []).every((e) => !e.active || N(e.salary) > 0), "tr_staff"]] : []),
    ];
  }, [data]); // eslint-disable-line
  const done = steps.filter((x) => x[1]).length;
  if (hidden || done === steps.length) return null;
  return (
    <div className={card + " border-brand-300"}>
      <div className="flex items-center gap-2 mb-2">
        <ListChecks className="text-brand-700" size={22} /><h2 className="font-bold text-lg">ابدأ هنا: جهّز السيستم ({nf(done)} من {nf(steps.length)})</h2>
        <button className="mr-auto text-stone-400 hover:text-stone-700" aria-label="إخفاء" title="إخفاء" onClick={() => { setHidden(true); try { localStorage.setItem("setup_done", "1"); } catch { /* */ } }}><X size={18} /></button>
      </div>
      <div className="h-1.5 bg-stone-100 rounded mb-3"><div className="h-1.5 bg-brand-600 rounded" style={{ width: `${(done / steps.length) * 100}%` }} /></div>
      <div className="grid sm:grid-cols-2 gap-1.5">{steps.map(([l, ok, tab]) => (
        <button key={l} onClick={() => go?.(tab)} className={"flex items-center gap-2 text-sm rounded-lg px-2 py-1.5 text-right " + (ok ? "text-stone-400" : "hover:bg-brand-50")}>
          {ok ? <CheckCircle size={16} className="text-emerald-600 shrink-0" /> : <span className="w-4 h-4 rounded-full border-2 border-brand-600 shrink-0" />}
          <span className={ok ? "line-through" : "font-semibold"}>{l}</span>{!ok && <ChevronLeft size={14} className="mr-auto text-stone-400" />}</button>))}</div>
    </div>
  );
}
