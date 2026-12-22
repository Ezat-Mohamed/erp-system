/* =====================================================================
   الكول سنتر: قايمة الاتصال • تسجيل مكالمة • إعادة الاتصال • الزيارات المطلوبة • التقرير اليومي • سجل المكالمات
   ===================================================================== */
import { useState, useMemo } from "react";
import { Phone, PhoneCall, PhoneMissed, PhoneOff, Search, Save, MapPin, Clock, CheckCircle, XCircle, Download, CalendarClock, UserRound, Pencil, ListChecks, BarChart3, History, Store } from "lucide-react";
import { card, inp, inpAuto, btnP, btnS, th, td, h2, Field, Modal, Empty, Spin, ErrBox, Stat, N, sum, nf, dt, isoDay, datePreset, downloadCSV } from "./App.jsx";

export const RESULT = {
  answered: ["تم الرد", "bg-emerald-100 text-emerald-800"], no_answer: ["لم يتم الرد", "bg-brand-100 text-brand-800"], busy: ["مشغول", "bg-brand-100 text-brand-800"],
  closed: ["مغلق", "bg-stone-200 text-stone-700"], wrong_number: ["رقم غير مطابق", "bg-rose-100 text-rose-700"], missing_number: ["الرقم ناقص", "bg-rose-100 text-rose-700"],
};
export const STATUS = { active: ["نشط", "bg-emerald-100 text-emerald-800"], intermittent: ["متقطع", "bg-brand-100 text-brand-800"], stopped: ["متوقف", "bg-rose-100 text-rose-700"], new: ["لسه مشتراش", "bg-sky-100 text-sky-800"] };
const RECALL = ["no_answer", "busy", "closed"];
const VISIT = { pending: ["مستنية", "bg-brand-100 text-brand-800"], sold: ["اتباع له ✔", "bg-emerald-100 text-emerald-800"], done: ["اتزار", "bg-sky-100 text-sky-800"], cancelled: ["اتلغت", "bg-stone-200"] };
const Badge = ({ m, k }) => (m[k] ? <span className={"text-xs rounded px-2 py-0.5 whitespace-nowrap " + m[k][1]}>{m[k][0]}</span> : null);
const ago = (iso) => { if (!iso) return "—"; const d = Math.floor((Date.now() - new Date(iso).getTime()) / 864e5); return d <= 0 ? "النهارده" : d === 1 ? "امبارح" : `من ${nf(d)} يوم`; };
const phonesOf = (c) => [c.phone, c.phone2, c.phone3].flatMap((p) => String(p || "").split(/[\/،,]/)).map((x) => x.trim()).filter(Boolean);
// حالة العميل: اللي الكول سنتر سجّلها، وإلا من آخر فاتورة
export const custStatus = (c, act) => {
  if (c.status) return c.status;
  const last = act?.last;
  if (!last) return "new";
  const d = (Date.now() - new Date(last).getTime()) / 864e5;
  return d <= 30 ? "active" : d <= 90 ? "intermittent" : "stopped";
};

function useCC(data) {
  return useMemo(() => {
    const byCust = {};
    (data.calls || []).forEach((c) => { (byCust[c.customerId] = byCust[c.customerId] || []).push(c); });
    Object.values(byCust).forEach((l) => l.sort((a, b) => (a.at < b.at ? 1 : -1)));
    const last = (cid) => byCust[cid]?.[0];
    const fails = (cid) => { let n = 0; for (const c of byCust[cid] || []) { if (c.result === "answered") break; n++; } return n; };
    return { byCust, last, fails };
  }, [data.calls]);
}

export function CallCenterHub({ data, act, view = "queue", go }) {
  if (!data.ccReady) return <div className={card}><ErrBox text="الكول سنتر محتاج تحديث لقاعدة البيانات: شغّل ملف 09_callcenter.sql في Supabase → SQL Editor مرة واحدة." /></div>;
  const p = { data, act, go };
  if (view === "recall") return <Recall {...p} />;
  if (view === "visits") return <Visits {...p} />;
  if (view === "report") return <DailyReport {...p} />;
  if (view === "log") return <CallLog {...p} />;
  return <Queue {...p} />;
}

/* ---------------- قايمة الاتصال ---------------- */
function CustomerCallCard({ c, data, cc, onCall }) {
  const lc = cc.last(c.id); const a = data.activity[c.id]; const st = custStatus(c, a);
  return (
    <div className={card + " !p-3"}>
      <div className="flex justify-between gap-2 items-start">
        <div className="min-w-0">
          <div className="font-semibold flex items-center gap-2 flex-wrap">{c.shop}<Badge m={STATUS} k={st} /></div>
          <div className="text-xs text-stone-500 truncate">{c.contact ? c.contact + " • " : ""}{c.route}{c.area ? " / " + c.area : ""} — {c.address}</div>
          <div className="text-xs text-stone-500 mt-0.5">آخر فاتورة: {a?.last ? ago(a.last) : "مفيش"}{a?.n30 ? ` • ${nf(a.n30)} فاتورة في 30 يوم` : ""}</div>
          {lc && <div className="text-xs mt-0.5 flex items-center gap-1 flex-wrap">آخر مكالمة: <Badge m={RESULT} k={lc.result} /> {ago(lc.at)}{lc.byName ? ` • ${lc.byName}` : ""}{cc.fails(c.id) > 1 && <b className="text-rose-700"> • {nf(cc.fails(c.id))} محاولات من غير رد</b>}</div>}
        </div>
        <button className={btnP + " !py-1.5 shrink-0"} onClick={() => onCall(c)}><PhoneCall size={16} />سجّل مكالمة</button>
      </div>
      <div className="flex gap-1 flex-wrap mt-2">{phonesOf(c).map((ph) => <a key={ph} href={"tel:" + ph} className="text-xs rounded-full border border-sky-200 text-sky-800 px-2 py-1 inline-flex items-center gap-1" dir="ltr"><Phone size={12} />{ph}</a>)}
        {phonesOf(c).length === 0 && <span className="text-xs text-rose-700">مفيش رقم</span>}</div>
    </div>
  );
}

function Queue({ data, act }) {
  const cc = useCC(data);
  const [q, setQ] = useState(""); const [route, setRoute] = useState(""); const [st, setSt] = useState(""); const [since, setSince] = useState("");
  const [call, setCall] = useState(null);
  const routes = [...new Set(data.customers.map((c) => c.route))];
  const rows = data.customers.filter((c) => {
    if (route && c.route !== route) return false;
    if (q && !`${c.shop} ${c.contact} ${c.phone} ${c.phone2 || ""} ${c.code} ${c.address} ${c.area || ""}`.includes(q.trim())) return false;
    if (st && custStatus(c, data.activity[c.id]) !== st) return false;
    const lc = cc.last(c.id);
    if (since === "never" && lc) return false;
    if (since && since !== "never" && lc && (Date.now() - new Date(lc.at).getTime()) / 864e5 < N(since)) return false;
    return true;
  }).sort((a, b) => String(cc.last(a.id)?.at || "").localeCompare(String(cc.last(b.id)?.at || "")));
  const today = isoDay(new Date());
  const todayCalls = (data.calls || []).filter((c) => isoDay(new Date(c.at)) === today);
  return (
    <div className="space-y-3">
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
        <Stat icon={PhoneCall} label="مكالمات النهارده" value={nf(todayCalls.length)} sub={`${nf(todayCalls.filter((c) => c.result === "answered").length)} رد`} color="green" />
        <Stat icon={PhoneMissed} label="محتاجين إعادة اتصال" value={nf(data.customers.filter((c) => RECALL.includes(cc.last(c.id)?.result)).length)} color="amber" />
        <Stat icon={MapPin} label="زيارات مستنية" value={nf((data.calls || []).filter((c) => c.needsVisit && c.visitStatus === "pending").length)} color="blue" />
        <Stat icon={Store} label="عملاء متوقفين" value={nf(data.customers.filter((c) => custStatus(c, data.activity[c.id]) === "stopped").length)} color="red" />
      </div>
      <div className={card + " !p-3 space-y-2"}>
        <div className="relative"><Search size={16} className="absolute top-3 right-3 text-stone-400" /><input id="cc-q" className={inp + " pr-9"} placeholder="بحث بالاسم أو التليفون أو العنوان..." value={q} onChange={(e) => setQ(e.target.value)} /></div>
        <div className="flex gap-2 flex-wrap">
          <select id="cc-route" className={inpAuto + " text-sm"} value={route} onChange={(e) => setRoute(e.target.value)}><option value="">كل خطوط السير</option>{routes.map((r) => <option key={r}>{r}</option>)}</select>
          <select id="cc-status" className={inpAuto + " text-sm"} value={st} onChange={(e) => setSt(e.target.value)}><option value="">كل الحالات</option>{Object.entries(STATUS).map(([k, [l]]) => <option key={k} value={k}>{l}</option>)}</select>
          <select id="cc-since" className={inpAuto + " text-sm"} value={since} onChange={(e) => setSince(e.target.value)}><option value="">أي وقت</option><option value="never">عمره ما اتكلم</option><option value="7">ماتكلمش من أسبوع</option><option value="30">ماتكلمش من شهر</option></select>
        </div>
        <div className="text-xs text-stone-500">{nf(rows.length)} عميل • مرتبين بالأقدم في الاتصال</div>
      </div>
      {rows.slice(0, 150).map((c) => <CustomerCallCard key={c.id} c={c} data={data} cc={cc} onCall={setCall} />)}
      {rows.length === 0 && <div className={card}><Empty text="مفيش عملاء مطابقين" /></div>}
      {rows.length > 150 && <div className="text-xs text-center text-stone-500">بيظهر أول 150. ضيّق البحث.</div>}
      {call && <CallForm c={call} data={data} act={act} onClose={() => setCall(null)} />}
    </div>
  );
}

export function CallForm({ c, data, act, onClose }) {
  const phones = phonesOf(c);
  const repsFor = data.reps.filter((r) => r.active);
  const defRep = repsFor.find((r) => (r.routes || []).includes(c.route))?.id || repsFor[0]?.id || "";
  const [f, setF] = useState({ phone: phones[0] || "", result: "", buy: "", visit: false, rep: defRep, next: "", notes: "" });
  const [fix, setFix] = useState(false);
  const [fx, setFx] = useState({ shop: c.shop, contact: c.contact || "", address: c.address || "", phone: c.phone || "", phone2: c.phone2 || "", phone3: c.phone3 || "", shop_type: c.shopType || "", area: c.area || "" });
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const set = (k, v) => setF((o) => ({ ...o, [k]: v }));
  const save = async () => {
    if (!f.result) return setErr("اختار نتيجة المكالمة");
    if (f.visit && !f.rep) return setErr("اختار المندوب");
    const changes = fix ? Object.fromEntries(Object.entries(fx).filter(([k, v]) => String(v || "") !== String({ shop: c.shop, contact: c.contact, address: c.address, phone: c.phone, phone2: c.phone2, phone3: c.phone3, shop_type: c.shopType, area: c.area }[k] || ""))) : null;
    setBusy(true);
    const r = await act.logCall({ customer: c.id, phone: f.phone, result: f.result, buy: f.result === "answered" ? f.buy || null : null, visit: f.result === "answered" && f.visit, rep: f.rep, next: f.next || null, notes: f.notes, fix: changes && Object.keys(changes).length ? changes : null });
    setBusy(false); if (r.ok) onClose(); else setErr(r.error);
  };
  const chip = (on, cls) => "px-3 py-1.5 rounded-lg border text-sm " + (on ? cls : "border-stone-300 bg-white");
  return (
    <Modal title={`مكالمة: ${c.shop}`} onClose={onClose}>
      <div className="text-xs text-stone-500 mb-3">{c.contact ? c.contact + " • " : ""}{c.route} — {c.address}</div>
      <Field label="الرقم اللي اتصلت بيه">
        <div className="flex gap-1 flex-wrap">{phones.map((ph) => <button key={ph} dir="ltr" className={chip(f.phone === ph, "bg-sky-700 text-white border-sky-700")} onClick={() => set("phone", ph)}>{ph}</button>)}
          <input className={inpAuto + " !py-1.5 text-sm"} dir="ltr" placeholder="رقم تاني" value={phones.includes(f.phone) ? "" : f.phone} onChange={(e) => set("phone", e.target.value)} /></div>
      </Field>
      <Field label="نتيجة المكالمة *">
        <div className="flex gap-1 flex-wrap">{Object.entries(RESULT).map(([k, [l]]) => <button key={k} className={chip(f.result === k, k === "answered" ? "bg-emerald-600 text-white border-emerald-600" : "bg-stone-800 text-white border-stone-800")} onClick={() => { set("result", k); setErr(""); }}>{l}</button>)}</div>
      </Field>
      {f.result === "answered" && <>
        <Field label="حالة العميل">
          <div className="flex gap-1 flex-wrap">{["active", "intermittent", "stopped"].map((k) => <button key={k} className={chip(f.buy === k, "bg-brand-700 text-white border-brand-700")} onClick={() => set("buy", f.buy === k ? "" : k)}>{STATUS[k][0]}</button>)}</div>
        </Field>
        <label className="flex items-center gap-2 text-sm mb-2"><input type="checkbox" checked={f.visit} onChange={(e) => set("visit", e.target.checked)} />المندوب يروح له</label>
        {f.visit && <Field label="المندوب"><select id="call-rep" className={inp} value={f.rep} onChange={(e) => set("rep", e.target.value)}>{repsFor.map((r) => <option key={r.id} value={r.id}>{r.name}{(r.routes || []).includes(c.route) ? " (خط سيره)" : ""}</option>)}</select></Field>}
      </>}
      <div className="grid grid-cols-2 gap-x-3">
        <Field label="المتابعة الجاية"><input id="call-next" type="date" className={inp} value={f.next} onChange={(e) => set("next", e.target.value)} /></Field>
        <Field label="ملاحظات"><input id="call-notes" className={inp} value={f.notes} onChange={(e) => set("notes", e.target.value)} placeholder="مثال: عايز يجرب المحوج" /></Field>
      </div>
      <button className="text-sm text-brand-800 hover:underline flex items-center gap-1 mb-2" onClick={() => setFix(!fix)}><Pencil size={14} />{fix ? "إلغاء تصحيح البيانات" : "صحّح بيانات العميل"}</button>
      {fix && <div className="grid grid-cols-2 gap-x-3 bg-stone-50 rounded-xl p-2 mb-3">
        {[["shop", "اسم المحل"], ["contact", "اسم المتعامل"], ["address", "العنوان"], ["area", "المنطقة"], ["shop_type", "نوع المحل"], ["phone", "تليفون 1"], ["phone2", "تليفون 2"], ["phone3", "تليفون 3"]].map(([k, l]) => (
          <Field key={k} label={l}><input className={inp + " !py-1.5"} dir={k.startsWith("phone") ? "ltr" : undefined} value={fx[k]} onChange={(e) => setFx({ ...fx, [k]: e.target.value })} /></Field>))}
      </div>}
      <ErrBox text={err} />
      <button className={btnP + " w-full"} disabled={busy} onClick={save}>{busy ? <Spin /> : <Save size={18} />}تسجيل المكالمة</button>
    </Modal>
  );
}

/* ---------------- إعادة الاتصال والمتابعات ---------------- */
function Recall({ data, act }) {
  const cc = useCC(data);
  const [call, setCall] = useState(null);
  const today = isoDay(new Date());
  const recall = data.customers.filter((c) => RECALL.includes(cc.last(c.id)?.result)).sort((a, b) => String(cc.last(a.id).at).localeCompare(String(cc.last(b.id).at)));
  const follow = data.customers.filter((c) => { const l = cc.last(c.id); return l && l.next && l.next <= today; }).sort((a, b) => String(cc.last(a.id).next).localeCompare(String(cc.last(b.id).next)));
  return (
    <div className="space-y-4">
      <div>
        <h2 className="font-bold text-lg flex items-center gap-2 mb-2"><CalendarClock className="text-brand-700" />متابعات معادها جه ({nf(follow.length)})</h2>
        {follow.length === 0 ? <div className={card}><Empty text="مفيش متابعات النهارده" /></div> : follow.map((c) => <div key={c.id}><div className="text-xs text-brand-800 mb-1 mr-1">معاد المتابعة: {cc.last(c.id).next}{cc.last(c.id).notes ? ` • ${cc.last(c.id).notes}` : ""}</div><CustomerCallCard c={c} data={data} cc={cc} onCall={setCall} /></div>)}
      </div>
      <div>
        <h2 className="font-bold text-lg flex items-center gap-2 mb-2"><PhoneMissed className="text-brand-700" />إعادة الاتصال: مردوش / مشغول / مقفول ({nf(recall.length)})</h2>
        {recall.length === 0 ? <div className={card}><Empty text="مفيش حد محتاج إعادة اتصال" /></div> : recall.map((c) => <CustomerCallCard key={c.id} c={c} data={data} cc={cc} onCall={setCall} />)}
      </div>
      {call && <CallForm c={call} data={data} act={act} onClose={() => setCall(null)} />}
    </div>
  );
}

/* ---------------- الزيارات المطلوبة ---------------- */
function Visits({ data, act }) {
  const [f, setF] = useState("pending");
  const list = (data.calls || []).filter((c) => c.needsVisit && (!f || c.visitStatus === f));
  const cust = (id) => data.customers.find((c) => c.id === id);
  const rep = (id) => data.reps.find((r) => r.id === id)?.name || "—";
  return (
    <div className="space-y-3">
      <div className="flex gap-1 flex-wrap">{[["pending", "مستنية"], ["sold", "اتباع له"], ["done", "اتزار"], ["cancelled", "اتلغت"], ["", "الكل"]].map(([k, l]) => <button key={k || "all"} onClick={() => setF(k)} className={"px-3 py-1 rounded-full border text-sm " + (f === k ? "bg-brand-700 text-white border-brand-700" : "border-stone-300 bg-white")}>{l}</button>)}</div>
      <div className={card + " !p-0 overflow-x-auto"}><table className="w-full text-sm">
        <thead><tr>{["طلبت", "العميل", "المندوب", "الملاحظات", "الحالة", ""].map((h, i) => <th key={i} className={th}>{h}</th>)}</tr></thead>
        <tbody>{list.map((v) => { const c = cust(v.customerId); return (
          <tr key={v.id} className="border-t">
            <td className={td + " text-xs"}>{dt(v.at)}<div className="text-stone-500">{v.byName}</div></td>
            <td className={td}><b>{c?.shop || "—"}</b><div className="text-xs text-stone-500">{c?.route} — {c?.address}</div></td>
            <td className={td}>{rep(v.repId)}</td>
            <td className={td + " text-xs !whitespace-normal max-w-[220px]"}>{[v.notes, v.visitNote].filter(Boolean).join(" • ")}</td>
            <td className={td}><Badge m={VISIT} k={v.visitStatus} />{v.visitAt && <div className="text-xs text-stone-500">{ago(v.visitAt)}</div>}</td>
            <td className={td}>{v.visitStatus === "pending" && <button className={btnS + " !py-1 !px-2 text-xs !text-rose-700"} onClick={() => act.closeVisit(v.id, "cancelled")}><XCircle size={14} />إلغاء</button>}</td>
          </tr>); })}</tbody>
      </table>{list.length === 0 && <Empty text="مفيش زيارات" />}</div>
    </div>
  );
}

/* ---------------- التقرير اليومي ---------------- */
function DailyReport({ data }) {
  const [range, setRange] = useState(datePreset("month"));
  const calls = (data.calls || []).filter((c) => { const d = isoDay(new Date(c.at)); return d >= range[0] && d <= range[1]; });
  const cols = [["total", "المكالمات"], ["custs", "العملاء"], ["answered", "رد"], ["no_answer", "مردش"], ["closed", "مقفول"], ["busy", "مشغول"], ["missing_number", "رقم ناقص"], ["wrong_number", "رقم غلط"], ["active", "نشط"], ["intermittent", "متقطع"], ["stopped", "متوقف"], ["visit", "محتاج زيارة"], ["rate", "نسبة الرد"]];
  const agg = (list) => {
    const r = { total: list.length, custs: new Set(list.map((c) => c.customerId)).size, visit: list.filter((c) => c.needsVisit).length };
    Object.keys(RESULT).forEach((k) => { r[k] = list.filter((c) => c.result === k).length; });
    ["active", "intermittent", "stopped"].forEach((k) => { r[k] = list.filter((c) => c.buyStatus === k).length; });
    r.rate = r.total ? Math.round((r.answered / r.total) * 100) + "%" : "—";
    return r;
  };
  const days = [...new Set(calls.map((c) => isoDay(new Date(c.at))))].sort().reverse();
  const users = [...new Set(calls.map((c) => c.byName || "—"))];
  const T = agg(calls);
  const exportCSV = () => downloadCSV("تقرير_المكالمات", ["التاريخ", ...cols.map((c) => c[1])], [...days.map((d) => { const r = agg(calls.filter((c) => isoDay(new Date(c.at)) === d)); return [d, ...cols.map(([k]) => r[k])]; }), ["الإجمالي", ...cols.map(([k]) => T[k])]]);
  const Table = ({ rows, label }) => (
    <div className={card + " !p-0 overflow-x-auto"}><table className="w-full text-sm tabular-nums">
      <thead><tr><th className={th}>{label}</th>{cols.map(([k, l]) => <th key={k} className={th}>{l}</th>)}</tr></thead>
      <tbody>{rows.map(([name, r]) => <tr key={name} className="border-t"><td className={td + " font-semibold"}>{name}</td>{cols.map(([k]) => <td key={k} className={td}>{r[k]}</td>)}</tr>)}
        <tr className="border-t-2 border-stone-300 font-bold bg-stone-50"><td className={td}>الإجمالي</td>{cols.map(([k]) => <td key={k} className={td}>{T[k]}</td>)}</tr></tbody>
    </table>{rows.length === 0 && <Empty text="مفيش مكالمات في الفترة دي" />}</div>
  );
  return (
    <div className="space-y-3">
      <div className={card + " !p-3 flex flex-wrap gap-2 items-center justify-between"}>
        <div className="flex gap-2 flex-wrap items-center">{[["today", "النهارده"], ["week", "الأسبوع"], ["month", "الشهر"]].map(([k, l]) => <button key={k} className="px-3 py-1 rounded-full border border-stone-300 text-sm" onClick={() => setRange(datePreset(k))}>{l}</button>)}
          <input type="date" className={inpAuto + " !py-1.5 text-sm"} value={range[0]} onChange={(e) => setRange([e.target.value, range[1]])} /><input type="date" className={inpAuto + " !py-1.5 text-sm"} value={range[1]} onChange={(e) => setRange([range[0], e.target.value])} /></div>
        <button className={btnS} onClick={exportCSV}><Download size={16} />Excel</button>
      </div>
      <Table label="اليوم" rows={days.map((d) => [d, agg(calls.filter((c) => isoDay(new Date(c.at)) === d))])} />
      <h3 className="font-bold">حسب موظف الاتصال</h3>
      <Table label="الموظف" rows={users.map((u) => [u, agg(calls.filter((c) => (c.byName || "—") === u))])} />
    </div>
  );
}

/* ---------------- سجل المكالمات ---------------- */
function CallLog({ data }) {
  const [q, setQ] = useState(""); const [res, setRes] = useState("");
  const cust = (id) => data.customers.find((c) => c.id === id);
  const list = (data.calls || []).filter((c) => (!res || c.result === res) && (!q || `${cust(c.customerId)?.shop || ""} ${c.phone || ""} ${c.notes || ""} ${c.byName || ""}`.includes(q.trim())));
  const exportCSV = () => downloadCSV("سجل_المكالمات", ["التاريخ", "العميل", "خط السير", "الرقم", "النتيجة", "حالة العميل", "زيارة", "المندوب", "المتابعة", "الملاحظات", "الموظف"],
    list.map((c) => [dt(c.at), cust(c.customerId)?.shop, cust(c.customerId)?.route, c.phone, RESULT[c.result]?.[0], STATUS[c.buyStatus]?.[0] || "", c.needsVisit ? "أيوه" : "", data.reps.find((r) => r.id === c.repId)?.name || "", c.next || "", c.notes, c.byName]));
  return (
    <div className="space-y-3">
      <div className={card + " !p-3 flex gap-2 flex-wrap"}>
        <div className="relative flex-1 min-w-[180px]"><Search size={16} className="absolute top-3 right-3 text-stone-400" /><input className={inp + " pr-9"} placeholder="بحث..." value={q} onChange={(e) => setQ(e.target.value)} /></div>
        <select className={inpAuto} value={res} onChange={(e) => setRes(e.target.value)}><option value="">كل النتايج</option>{Object.entries(RESULT).map(([k, [l]]) => <option key={k} value={k}>{l}</option>)}</select>
        <button className={btnS} onClick={exportCSV}><Download size={16} />Excel</button>
      </div>
      <div className={card + " !p-0 overflow-x-auto"}><table className="w-full text-sm">
        <thead><tr>{["التاريخ", "العميل", "الرقم", "النتيجة", "الحالة", "الملاحظات", "الموظف"].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
        <tbody>{list.slice(0, 500).map((c) => (
          <tr key={c.id} className="border-t"><td className={td + " text-xs"}>{dt(c.at)}</td><td className={td}>{cust(c.customerId)?.shop || "—"}</td><td className={td} dir="ltr">{c.phone}</td>
            <td className={td}><Badge m={RESULT} k={c.result} />{c.needsVisit && <span className="mr-1 text-xs bg-sky-100 text-sky-800 rounded px-1">زيارة</span>}</td><td className={td}><Badge m={STATUS} k={c.buyStatus} /></td>
            <td className={td + " text-xs !whitespace-normal max-w-[240px]"}>{c.notes}{c.fixes && <div className="text-brand-700">صحّح: {Object.keys(c.fixes).join("، ")}</div>}</td><td className={td + " text-xs"}>{c.byName}</td></tr>))}</tbody>
      </table>{list.length === 0 && <Empty text="مفيش مكالمات" />}</div>
    </div>
  );
}

/* ---------------- للمندوب: الزيارات المطلوبة ---------------- */
export function RepVisitsCard({ data, rep, act, openProfile }) {
  const mine = (data.calls || []).filter((c) => c.needsVisit && c.repId === rep.id && c.visitStatus === "pending");
  if (!data.ccReady || mine.length === 0) return null;
  return (
    <div className={card + " !border-sky-300 !bg-sky-50"}>
      <h2 className={h2}><ListChecks size={20} className="text-sky-700" />زيارات مطلوبة من الكول سنتر ({nf(mine.length)})</h2>
      <div className="divide-y divide-sky-200">{mine.map((v) => { const c = data.customers.find((x) => x.id === v.customerId); return (
        <div key={v.id} className="py-2 flex justify-between items-start gap-2">
          <div className="min-w-0"><button className="font-semibold hover:underline text-right" onClick={() => c && openProfile?.(c.id)}>{c?.shop || "—"}</button>
            <div className="text-xs text-stone-600">{c?.address}{v.notes ? ` • ${v.notes}` : ""}</div><div className="text-xs text-stone-500">طلبتها {v.byName} {ago(v.at)}</div></div>
          <button className={btnS + " !py-1 !px-2 text-xs shrink-0"} onClick={() => act.closeVisit(v.id, "done")}><CheckCircle size={14} />زرته</button>
        </div>); })}</div>
      <p className="text-xs text-stone-500 mt-2">لو بعت للعميل، الزيارة بتتقفل لوحدها.</p>
    </div>
  );
}

/* ---------------- في بروفايل العميل: آخر المكالمات ---------------- */
export function CustomerCalls({ c, data }) {
  const list = (data.calls || []).filter((x) => x.customerId === c.id).slice(0, 8);
  if (!data.ccReady || list.length === 0) return null;
  return (
    <div className="rounded-xl border border-stone-200 p-3">
      <div className="font-semibold text-sm mb-2 flex items-center gap-1"><History size={16} />آخر المكالمات</div>
      <div className="space-y-1.5 text-sm">{list.map((x) => (
        <div key={x.id} className="flex flex-wrap items-center gap-2"><span className="text-xs text-stone-500">{dt(x.at)}</span><Badge m={RESULT} k={x.result} /><Badge m={STATUS} k={x.buyStatus} />{x.notes && <span className="text-xs">{x.notes}</span>}<span className="text-xs text-stone-400">{x.byName}</span></div>))}</div>
    </div>
  );
}
