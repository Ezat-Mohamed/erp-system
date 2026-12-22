/* =====================================================================
   الحسابات: قيود مزدوجة • سندات قبض وصرف • العملاء والموردين والمناديب • التقارير المالية
   كل القيود بتتسجل من دوال في قاعدة البيانات (متوازنة إجبارياً)، والشاشات هنا بتعرض وبتنادي الدوال دي.
   ===================================================================== */
import { useState, useEffect, useMemo, useCallback } from "react";
import {
  Wallet, Landmark, Users, UserCog, Truck, BookOpen, FileText, Plus, Minus, Trash2, Save, Download, Search, CheckCircle, XCircle,
  ArrowDownCircle, ArrowUpCircle, Scale, ChevronDown, ChevronLeft, Lock, Unlock, Receipt, HandCoins, AlertTriangle, Package, Pencil,
  FolderTree, Printer, RotateCcw, Coins, CircleDollarSign, Building2, Clock, Phone, Navigation,
} from "lucide-react";
import { distanceKm, fmtDistance, directionsLink } from "./geo.js";
import { supabase } from "./supabase.js";
import {
  card, inp, inpAuto, btnP, btnS, th, td, h2, Field, Modal, Empty, Spin, ErrBox, Stat,
  N, sum, nf, money, dt, isoDay, datePreset, downloadCSV,
} from "./App.jsx";
import { AgingView, StatementWhatsApp } from "./Daily.jsx";

/* ---------------- ثوابت ومساعدات ---------------- */
export const TYPE_LABEL = { asset: "الأصول", liability: "الخصوم", equity: "حقوق الملكية", revenue: "الإيرادات", expense: "المصروفات" };
const TYPE_ORDER = ["asset", "liability", "equity", "revenue", "expense"];
export const PARTY_LABEL = { customer: "العميل", supplier: "المورد", rep: "المندوب", employee: "الموظف" };
export const SOURCE_LABEL = {
  manual: "قيد يدوي", invoice: "فاتورة بيع", payment: "تحصيل", handover: "توريد مندوب", purchase: "شراء/إنتاج", stock: "استلام بضاعة",
  opening: "رصيد افتتاحي", receipt: "سند قبض", disbursement: "سند صرف", bill: "فاتورة مورد", adjust: "تسوية", reversal: "عكس قيد",
  treasury: "حركة خزنة", transfer: "تحويل بين خزن", advance: "سلفة", payroll: "مرتب",
};
const VOIDABLE = ["manual", "receipt", "disbursement", "bill", "adjust", "opening", "stock", "purchase"];
const debitNormal = (type) => type === "asset" || type === "expense";
export const today = () => isoDay(new Date());
const yearStart = () => `${new Date().getFullYear()}-01-01`;
export const BEGIN = "2000-01-01";
const amt = (n) => (Math.abs(N(n)) < 0.005 ? "—" : money(n));
// رصيد بإشارة واضحة: عليه / ليه
export const balLabel = (b, onLabel = "عليه", forLabel = "ليه") => (Math.abs(N(b)) < 0.005 ? "مسدد" : `${money(Math.abs(b))} ${N(b) > 0 ? onLabel : forLabel}`);

export function useAccHelpers(data) {
  return useMemo(() => {
    const accounts = data.acc?.accounts || [];
    const byId = Object.fromEntries(accounts.map((a) => [a.id, a]));
    const bySys = Object.fromEntries(accounts.filter((a) => a.sys).map((a) => [a.sys, a]));
    const postable = accounts.filter((a) => !a.is_group && a.active);
    const boxes = postable.filter((a) => a.kind);
    const partyName = (type, id) => {
      if (!id) return "";
      if (type === "customer") return data.customers.find((c) => c.id === id)?.shop || "عميل";
      if (type === "supplier") return (data.acc?.suppliers || []).find((s) => s.id === id)?.name || "مورد";
      if (type === "rep") return data.reps.find((r) => r.id === id)?.name || "مندوب";
      if (type === "employee") return (data.tr?.employees || []).find((e) => e.id === id)?.name || "موظف";
      return "";
    };
    // المجموعة الكبيرة اللي الحساب تحتها (عشان نفصل تكلفة المبيعات عن المصروفات)
    const root = (a) => { let x = a; let g = 0; while (x?.parent_id && byId[x.parent_id] && g++ < 20) x = byId[x.parent_id]; return x; };
    return { accounts, byId, bySys, postable, boxes, partyName, root };
  }, [data.acc, data.customers, data.reps, data.tr]);
}

export function useAsync(fn, deps) {
  const [state, setState] = useState({ loading: true, data: null, error: "" });
  const run = useCallback(async () => {
    setState((s) => ({ ...s, loading: true }));
    try { const d = await fn(); setState({ loading: false, data: d, error: "" }); }
    catch (e) { setState({ loading: false, data: null, error: e?.message || String(e) }); }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, deps);
  useEffect(() => { run(); }, [run]);
  return { ...state, reload: run };
}
export const rpcData = async (name, args) => { const { data, error } = await supabase.rpc(name, args); if (error) throw error; return data; };

export function AccountSelect({ helpers, value, onChange, id, filter = () => true, placeholder = "— اختار الحساب —", className = inp }) {
  const list = helpers.postable.filter(filter);
  return (
    <select id={id} className={className} value={value || ""} onChange={(e) => onChange(e.target.value)}>
      <option value="">{placeholder}</option>
      {TYPE_ORDER.map((t) => { const xs = list.filter((a) => a.type === t); return xs.length ? (
        <optgroup key={t} label={TYPE_LABEL[t]}>{xs.map((a) => <option key={a.id} value={a.id}>{a.code} — {a.name}</option>)}</optgroup>) : null; })}
    </select>
  );
}
function PartySelect({ type, data, value, onChange, id, className = inp }) {
  const list = type === "customer" ? data.customers.map((c) => [c.id, `${c.shop}${c.code ? ` (${c.code})` : ""}`])
    : type === "supplier" ? (data.acc?.suppliers || []).filter((s) => s.active || s.id === value).map((s) => [s.id, s.name])
    : type === "employee" ? (data.tr?.employees || []).filter((e) => e.active || e.id === value).map((e) => [e.id, e.name])
    : data.reps.map((r) => [r.id, r.name]);
  return (
    <select id={id} className={className} value={value || ""} onChange={(e) => onChange(e.target.value)}>
      <option value="">— اختار {PARTY_LABEL[type]} —</option>
      {list.map(([v, l]) => <option key={v} value={v}>{l}</option>)}
    </select>
  );
}
export function PeriodPicker({ from, to, onChange }) {
  const presets = [["month", "الشهر ده"], ["lastmonth", "الشهر اللي فات"], ["year", "السنة دي"], ["all", "من الأول"]];
  const pick = (k) => k === "year" ? onChange(yearStart(), today()) : k === "all" ? onChange(BEGIN, today()) : onChange(...datePreset(k));
  return (
    <div className="flex flex-wrap gap-2 items-center">
      {presets.map(([k, l]) => <button key={k} className="px-3 py-1 rounded-full border border-stone-300 text-sm hover:bg-stone-50" onClick={() => pick(k)}>{l}</button>)}
      <span className="text-sm text-stone-500 flex items-center gap-1">من <input type="date" className={inpAuto + " !py-1.5 text-sm"} value={from === BEGIN ? "" : from} onChange={(e) => onChange(e.target.value || BEGIN, to)} /></span>
      <span className="text-sm text-stone-500 flex items-center gap-1">إلى <input type="date" className={inpAuto + " !py-1.5 text-sm"} value={to} onChange={(e) => onChange(from, e.target.value || today())} /></span>
    </div>
  );
}
const NotReady = () => <div className={card}><ErrBox text="الحسابات محتاجة تحديث لقاعدة البيانات: شغّل ملف 07_accounting.sql في Supabase → SQL Editor مرة واحدة، وبعدين ارجع هنا." /></div>;

/* =====================================================================
   مركز الحسابات (الأدمن والمحاسب) — view بيتحدد من القائمة الجانبية
   ===================================================================== */
export function AccountingHub({ data, act, view = "overview", go }) {
  const helpers = useAccHelpers(data);
  if (!data.acc?.ready) return <NotReady />;
  const p = { data, act, helpers, go };
  if (view === "vouchers") return <Vouchers {...p} />;
  if (view === "customers") return <CustomerBalances {...p} />;
  if (view === "aging") return <AgingView data={data} />;
  if (view === "reps") return <RepsCash {...p} />;
  if (view === "suppliers") return <Suppliers {...p} />;
  if (view === "reports") return <Reports {...p} />;
  if (view === "chart") return <ChartOfAccounts {...p} />;
  return <Overview {...p} />;
}

/* ---------------- نظرة عامة ---------------- */
function Overview({ data, act, helpers, go }) {
  const [m0, m1] = datePreset("month");
  const bal = useAsync(() => rpcData("account_balances", { p_from: m0, p_to: today() }), [data]);
  const inv = useAsync(() => rpcData("inventory_check"), [data]);
  const [decide, setDecide] = useState(null);
  const rows = bal.data || [];
  const closing = (id) => { const r = rows.find((x) => x.account_id === id); return r ? N(r.opening) + N(r.debit) - N(r.credit) : 0; };
  const period = (a) => { const r = rows.find((x) => x.account_id === a.id); return r ? N(r.debit) - N(r.credit) : 0; };
  const cash = sum(helpers.boxes, (a) => closing(a.id));
  const ar = sum(Object.values(data.acc.custBal), (b) => Math.max(0, b));
  const ap = -closing(helpers.bySys.ap?.id);
  const custody = sum(Object.values(data.acc.repBal), (r) => r.custody);
  const comm = sum(Object.values(data.acc.repBal), (r) => r.commission);
  const rev = -sum(helpers.postable.filter((a) => a.type === "revenue"), period);
  const exp = sum(helpers.postable.filter((a) => a.type === "expense"), period);
  const pending = data.acc.handovers.filter((h) => h.status === "pending");
  const debtors = data.customers.map((c) => ({ c, b: N(data.acc.custBal[c.id]) })).filter((x) => x.b > 0.005).sort((a, b) => b.b - a.b).slice(0, 6);
  const diff = inv.data ? N(inv.data.actual) - N(inv.data.book) : 0;
  return (
    <div className="space-y-4">
      <div className="grid grid-cols-2 lg:grid-cols-3 gap-3">
        <Stat icon={Wallet} label="النقدية في الخزاين والبنك" value={bal.loading ? "…" : money(cash)} color="green" />
        <Stat icon={Users} label="فلوس عند العملاء (آجل)" value={money(ar)} sub={`${nf(Object.values(data.acc.custBal).filter((b) => b > 0.005).length)} عميل`} color="amber" />
        <Stat icon={HandCoins} label="عهدة نقدية مع المناديب" value={money(custody)} sub={pending.length ? `${nf(pending.length)} طلب توريد مستني` : "مفيش طلبات توريد"} color="blue" />
        <Stat icon={Building2} label="مستحق للموردين" value={bal.loading ? "…" : money(ap)} color="red" />
        <Stat icon={Coins} label="عمولات مستحقة للمناديب" value={money(comm)} color="stone" />
        <Stat icon={Scale} label={`صافي ربح الشهر (${new Date(m1).toLocaleDateString("ar-EG-u-nu-latn", { month: "long" })})`} value={bal.loading ? "…" : money(rev - exp)} sub={`إيرادات ${money(rev)} • مصروفات وتكلفة ${money(exp)}`} color={rev - exp >= 0 ? "green" : "red"} />
      </div>

      <div className="grid lg:grid-cols-2 gap-4">
        <div className={card}>
          <h2 className={h2}><HandCoins size={20} className="text-brand-700" />طلبات توريد النقدية{pending.length > 0 && <span className="bg-rose-600 text-white text-xs rounded-full px-2">{nf(pending.length)}</span>}</h2>
          {pending.length === 0 ? <Empty text="مفيش طلبات توريد مستنية" /> : <div className="divide-y">{pending.map((h) => (
            <div key={h.id} className="py-2 flex items-center justify-between gap-2 flex-wrap">
              <div><div className="font-semibold">{helpers.partyName("rep", h.repId)} — {money(h.amount)}</div><div className="text-xs text-stone-500">{dt(h.date)}{h.note ? ` • ${h.note}` : ""}</div></div>
              <button className={btnP + " !py-1.5"} onClick={() => setDecide(h)}><CheckCircle size={16} />استلام</button>
            </div>))}</div>}
        </div>
        <div className={card}>
          <h2 className={h2}><Landmark size={20} className="text-brand-700" />أرصدة الخزاين والبنوك</h2>
          {helpers.boxes.map((a) => <div key={a.id} className="flex justify-between py-1.5 border-b last:border-0"><span>{a.name}</span><b className="tabular-nums">{bal.loading ? "…" : money(closing(a.id))}</b></div>)}
          <div className="flex gap-2 mt-3 flex-wrap">
            <button className={btnS} onClick={() => go?.("acc_vouchers")}><ArrowDownCircle size={16} className="text-emerald-700" />سند قبض / صرف</button>
          </div>
        </div>
        <div className={card}>
          <h2 className={h2}><Users size={20} className="text-brand-700" />أكبر مديونيات العملاء</h2>
          {debtors.length === 0 ? <Empty text="مفيش عملاء عليهم فلوس" /> : debtors.map(({ c, b }) => (
            <div key={c.id} className="flex justify-between py-1.5 border-b last:border-0 gap-2"><span className="truncate">{c.shop} <span className="text-xs text-stone-500">{c.route}</span></span><b className="text-rose-700 tabular-nums shrink-0">{money(b)}</b></div>))}
          <button className={btnS + " mt-3"} onClick={() => go?.("acc_customers")}>كل أرصدة العملاء<ChevronLeft size={16} /></button>
        </div>
        <div className={card}>
          <h2 className={h2}><Package size={20} className="text-brand-700" />مطابقة المخزون</h2>
          {inv.loading ? <Spin /> : inv.error ? <ErrBox text={inv.error} /> : <>
            <div className="grid grid-cols-2 gap-1 text-sm">
              <span>رصيد حساب المخزون في الدفاتر:</span><b>{money(inv.data.book)}</b>
              <span>قيمة البضاعة الفعلية بالتكلفة الحالية:</span><b>{money(inv.data.actual)}</b>
              <span>الفرق:</span><b className={Math.abs(diff) < 0.01 ? "text-emerald-700" : "text-brand-700"}>{Math.abs(diff) < 0.01 ? "متطابق ✔" : money(diff)}</b>
            </div>
            {Math.abs(diff) >= 0.01 && <>
              <p className="text-xs text-stone-500 mt-2">الفرق بييجي من تغيير تكلفة الأصناف أو تعديلات قديمة. التسوية بتعمل قيد على حساب «هالك وتسويات مخزون».</p>
              <button className={btnS + " mt-2"} onClick={() => act.confirm(`تعمل قيد تسوية بفرق ${money(diff)}؟`, () => act.accRpc("adjust_inventory", { p_memo: null }, "اتعمل قيد التسوية"))}><Scale size={16} />سوّي الفرق</button>
            </>}
          </>}
        </div>
      </div>
      {decide && <HandoverDecision h={decide} data={data} act={act} helpers={helpers} onClose={() => setDecide(null)} />}
    </div>
  );
}

/* ---------------- استلام توريد من مندوب ---------------- */
function HandoverDecision({ h, data, act, helpers, onClose }) {
  const [received, setReceived] = useState(h.amount);
  const [box, setBox] = useState(helpers.bySys.cash_main?.id || helpers.boxes[0]?.id || "");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const short = N(h.amount) - N(received);
  const go = async (approve) => {
    setBusy(true);
    const r = await act.accRpc("decide_handover", { p_id: h.id, p_approve: approve, p_received: N(received), p_account: box || null, p_note: note || null },
      approve ? "اتسجل استلام النقدية ✔" : "اترفض طلب التوريد");
    setBusy(false); if (r.ok) onClose();
  };
  return (
    <Modal title={`توريد نقدية من ${helpers.partyName("rep", h.repId)}`} onClose={onClose}>
      <div className="bg-stone-50 rounded-xl p-3 text-sm mb-3">المندوب بيقول إنه سلّم <b>{money(h.amount)}</b>{h.note ? ` — ${h.note}` : ""}. عهدته كلها: <b>{money(data.acc.repBal[h.repId]?.custody)}</b></div>
      <Field label="المبلغ اللي استلمته فعلاً"><input id="ho-received" type="number" min="0" step="0.5" className={inp} value={received} onChange={(e) => setReceived(e.target.value)} /></Field>
      {short > 0.004 && <div className="text-sm bg-amber-50 text-amber-900 rounded-lg p-2 mb-3 flex gap-2"><AlertTriangle size={16} className="shrink-0" />ناقص {money(short)}: هيفضلوا في عهدة المندوب لحد ما يسلّمهم أو تسوّيهم.</div>}
      <Field label="استلمتها في"><select id="ho-box" className={inp} value={box} onChange={(e) => setBox(e.target.value)}>{helpers.boxes.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}</select></Field>
      <Field label="ملاحظة (اختياري)"><input id="ho-note" className={inp} value={note} onChange={(e) => setNote(e.target.value)} /></Field>
      <div className="grid grid-cols-2 gap-2">
        <button className={btnP} disabled={busy || !(N(received) > 0) || !box} onClick={() => go(true)}>{busy ? <Spin /> : <CheckCircle size={18} />}تأكيد الاستلام</button>
        <button className={btnS + " !text-rose-700"} disabled={busy} onClick={() => go(false)}><XCircle size={18} />رفض</button>
      </div>
    </Modal>
  );
}

/* ---------------- السندات والقيود ---------------- */
function Vouchers({ data, act, helpers }) {
  const [range, setRange] = useState(datePreset("month"));
  const [src, setSrc] = useState("");
  const [q, setQ] = useState("");
  const [open, setOpen] = useState(null);
  const [modal, setModal] = useState(null);
  const list = useAsync(async () => {
    const { data: d, error } = await supabase.from("journal_entries").select("*, journal_lines(*)")
      .gte("date", range[0] || BEGIN).lte("date", range[1] || today()).order("no", { ascending: false }).limit(1500);
    if (error) throw error; return d;
  }, [data, range[0], range[1]]);
  const entries = (list.data || []).filter((e) => (!src || e.source === src) && (!q || `${e.no} ${e.memo || ""}`.includes(q.trim())));
  const tot = (e) => sum(e.journal_lines || [], (l) => l.debit);
  const exportCSV = () => downloadCSV("القيود", ["رقم القيد", "التاريخ", "النوع", "البيان", "الحساب", "الطرف", "مدين", "دائن"],
    entries.flatMap((e) => (e.journal_lines || []).map((l) => [e.no, e.date, SOURCE_LABEL[e.source], e.memo, helpers.byId[l.account_id]?.name, helpers.partyName(l.party_type, l.party_id), N(l.debit), N(l.credit)])));
  return (
    <div className="space-y-4">
      <div className="grid grid-cols-2 sm:grid-cols-4 gap-2">
        <button className={btnS + " !py-3 border border-emerald-200 !bg-emerald-50 hover:!bg-emerald-100"} onClick={() => setModal("receipt")}><ArrowDownCircle size={20} className="text-emerald-700" />سند قبض</button>
        <button className={btnS + " !py-3 border border-rose-200 !bg-rose-50 hover:!bg-rose-100"} onClick={() => setModal("disbursement")}><ArrowUpCircle size={20} className="text-rose-700" />سند صرف</button>
        <button className={btnS + " !py-3 border border-stone-300"} onClick={() => setModal("bill")}><FileText size={20} />فاتورة مورد</button>
        <button className={btnS + " !py-3 border border-stone-300"} onClick={() => setModal("manual")}><BookOpen size={20} />قيد يدوي</button>
      </div>
      <div className={card + " space-y-2"}>
        <div className="flex flex-wrap gap-2 justify-between items-center">
          <h2 className={h2 + " !mb-0"}><BookOpen size={20} className="text-brand-700" />دفتر اليومية</h2>
          <button className={btnS} onClick={exportCSV}><Download size={16} />تصدير Excel</button>
        </div>
        <PeriodPicker from={range[0]} to={range[1]} onChange={(a, b) => setRange([a, b])} />
        <div className="flex flex-wrap gap-2">
          <div className="relative flex-1 min-w-[180px]"><Search size={16} className="absolute top-3 right-3 text-stone-400" /><input id="je-q" className={inp + " pr-9"} placeholder="بحث برقم القيد أو البيان..." value={q} onChange={(e) => setQ(e.target.value)} /></div>
          <select id="je-src" className={inpAuto} value={src} onChange={(e) => setSrc(e.target.value)}><option value="">كل الأنواع</option>{Object.entries(SOURCE_LABEL).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
        </div>
      </div>
      <div className={card + " !p-0"}>
        {list.loading ? <div className="p-6 flex justify-center"><Spin /></div> : list.error ? <div className="p-3"><ErrBox text={list.error} /></div> : entries.length === 0 ? <Empty text="مفيش قيود في الفترة دي" /> :
          <div className="divide-y">{entries.map((e) => (
            <div key={e.id}>
              <button className="w-full text-right px-3 py-2 flex items-center gap-3 hover:bg-stone-50" onClick={() => setOpen(open === e.id ? null : e.id)}>
                {open === e.id ? <ChevronDown size={16} className="shrink-0" /> : <ChevronLeft size={16} className="shrink-0" />}
                <span className="font-mono text-xs text-stone-500 w-12 shrink-0">#{e.no}</span>
                <span className="text-xs text-stone-500 w-20 shrink-0">{e.date}</span>
                <span className="flex-1 min-w-0 truncate">{e.memo || "—"}{e.reversed && <span className="mr-2 text-xs bg-stone-200 rounded px-1.5">اتعكس</span>}</span>
                <span className={"text-xs rounded px-2 py-0.5 shrink-0 hidden sm:inline " + (e.source === "reversal" ? "bg-stone-200" : "bg-brand-50 text-brand-800")}>{SOURCE_LABEL[e.source]}</span>
                <b className="tabular-nums shrink-0">{money(tot(e))}</b>
              </button>
              {open === e.id && (
                <div className="px-3 pb-3 bg-stone-50/60">
                  <div className="overflow-x-auto"><table className="w-full text-sm">
                    <thead><tr>{["الحساب", "الطرف", "مدين", "دائن"].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
                    <tbody>{(e.journal_lines || []).sort((a, b) => N(b.debit) - N(a.debit)).map((l) => (
                      <tr key={l.id} className="border-t"><td className={td}>{helpers.byId[l.account_id]?.code} — {helpers.byId[l.account_id]?.name}</td><td className={td}>{helpers.partyName(l.party_type, l.party_id)}</td><td className={td}>{amt(l.debit)}</td><td className={td}>{amt(l.credit)}</td></tr>))}</tbody>
                  </table></div>
                  {VOIDABLE.includes(e.source) && !e.reversed && <button className={btnS + " mt-2 !text-rose-700 !py-1.5 text-sm"} onClick={() => setModal({ void: e })}><RotateCcw size={14} />إلغاء القيد (بقيد عكسي)</button>}
                </div>)}
            </div>))}</div>}
      </div>
      {modal === "receipt" || modal === "disbursement" ? <VoucherModal kind={modal} data={data} act={act} helpers={helpers} onClose={() => setModal(null)} /> : null}
      {modal === "bill" && <BillModal data={data} act={act} helpers={helpers} onClose={() => setModal(null)} />}
      {modal === "manual" && <ManualEntryModal data={data} act={act} helpers={helpers} onClose={() => setModal(null)} />}
      {modal?.void && <VoidModal e={modal.void} act={act} onClose={() => setModal(null)} />}
    </div>
  );
}

function VoidModal({ e, act, onClose }) {
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  return (
    <Modal title={`إلغاء قيد #${e.no}`} onClose={onClose}>
      <p className="text-sm text-stone-600 mb-3">القيد مش بيتمسح: بيتعمل قيد عكسي بنفس المبالغ بتاريخ النهارده، والاتنين بيفضلوا ظاهرين في الدفتر.</p>
      <Field label="سبب الإلغاء"><input id="void-reason" className={inp} value={reason} onChange={(x) => setReason(x.target.value)} /></Field>
      <button className={btnP + " w-full !bg-rose-600 hover:!bg-rose-700"} disabled={busy || !reason.trim()} onClick={async () => { setBusy(true); const r = await act.accRpc("void_entry", { p_id: e.id, p_reason: reason.trim() }, "اتلغى القيد بقيد عكسي"); setBusy(false); if (r.ok) onClose(); }}>{busy ? <Spin /> : <RotateCcw size={18} />}إلغاء القيد</button>
    </Modal>
  );
}

export function VoucherModal({ kind, data, act, helpers, onClose, preset = {} }) {
  const recv = kind === "receipt";
  const [f, setF] = useState({ date: today(), box: helpers.bySys.cash_main?.id || helpers.boxes[0]?.id || "", account: preset.account || "", party: preset.party || "", amount: preset.amount || "", memo: preset.memo || "" });
  const [busy, setBusy] = useState(false);
  const acc = helpers.byId[f.account];
  const set = (k) => (v) => setF((o) => ({ ...o, [k]: v?.target ? v.target.value : v, ...(k === "account" ? { party: "" } : {}) }));
  const ok = f.box && f.account && N(f.amount) > 0 && (!acc?.party || f.party) && f.account !== f.box;
  const save = async () => {
    setBusy(true);
    const r = await act.accRpc("record_voucher", { p_kind: kind, p_date: f.date, p_box: f.box, p_account: f.account, p_party: f.party || null, p_amount: N(f.amount), p_memo: f.memo || null }, recv ? "اتسجل سند القبض ✔" : "اتسجل سند الصرف ✔");
    setBusy(false); if (r.ok) onClose();
  };
  return (
    <Modal title={recv ? "سند قبض (فلوس داخلة)" : "سند صرف (فلوس خارجة)"} onClose={onClose}>
      <div className="grid grid-cols-2 gap-x-3">
        <Field label="التاريخ"><input id="v-date" type="date" className={inp} value={f.date} onChange={set("date")} /></Field>
        <Field label={recv ? "دخلت في" : "اتصرفت من"}><select id="v-box" className={inp} value={f.box} onChange={set("box")}>{helpers.boxes.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}</select></Field>
      </div>
      <Field label={recv ? "مقبوضة من حساب (مثلاً: العملاء، رأس المال، إيرادات أخرى)" : "مصروفة على حساب (مثلاً: إيجار، الموردين، عمولات مستحقة)"}>
        <AccountSelect id="v-account" helpers={helpers} value={f.account} onChange={set("account")} filter={(a) => a.id !== f.box} />
      </Field>
      {acc?.party && <Field label={PARTY_LABEL[acc.party]}><PartySelect id="v-party" type={acc.party} data={data} value={f.party} onChange={set("party")} /></Field>}
      {acc?.party === "customer" && f.party && <div className="text-xs text-stone-600 -mt-2 mb-3">رصيد العميل: {balLabel(data.acc.custBal[f.party])}</div>}
      <Field label="المبلغ"><input id="v-amount" type="number" min="0" step="0.5" inputMode="decimal" className={inp + " text-lg font-bold"} value={f.amount} onChange={set("amount")} /></Field>
      <Field label="البيان"><input id="v-memo" className={inp} value={f.memo} onChange={set("memo")} placeholder={recv ? "مثال: دفعة من الحساب" : "مثال: إيجار شهر نوفمبر"} /></Field>
      {acc && N(f.amount) > 0 && <div className="text-xs bg-stone-50 rounded-lg p-2 mb-3">القيد: من حـ/ {recv ? helpers.byId[f.box]?.name : acc.name} إلى حـ/ {recv ? acc.name : helpers.byId[f.box]?.name} — {money(f.amount)}</div>}
      <button className={btnP + " w-full"} disabled={busy || !ok} onClick={save}>{busy ? <Spin /> : <Save size={18} />}تسجيل السند</button>
    </Modal>
  );
}

export function BillModal({ data, act, helpers, onClose, supplierId = "" }) {
  const [f, setF] = useState({ date: today(), supplier: supplierId, account: helpers.bySys.grni?.id || "", amount: "", memo: "" });
  const [busy, setBusy] = useState(false);
  const set = (k) => (v) => setF((o) => ({ ...o, [k]: v?.target ? v.target.value : v }));
  return (
    <Modal title="فاتورة مورد (آجل)" onClose={onClose}>
      <p className="text-sm text-stone-600 mb-3">بتسجل إن عليك فلوس للمورد. لما تدفعله اعمل «سند صرف» على حساب الموردين.</p>
      <div className="grid grid-cols-2 gap-x-3">
        <Field label="التاريخ"><input id="b-date" type="date" className={inp} value={f.date} onChange={set("date")} /></Field>
        <Field label="المورد"><PartySelect id="b-supplier" type="supplier" data={data} value={f.supplier} onChange={set("supplier")} /></Field>
      </div>
      <Field label="على حساب"><AccountSelect id="b-account" helpers={helpers} value={f.account} onChange={set("account")} filter={(a) => ["asset", "expense", "liability"].includes(a.type) && !a.kind && !a.party} /></Field>
      <p className="text-xs text-stone-500 -mt-2 mb-3">لو البضاعة دخلت المخزن قبل كده من مسؤول المخزن، اختار «بضاعة مستلمة تحت التسوية». لو مصروف (نقل، صيانة...) اختار حساب المصروف.</p>
      <Field label="المبلغ"><input id="b-amount" type="number" min="0" step="0.5" className={inp + " text-lg font-bold"} value={f.amount} onChange={set("amount")} /></Field>
      <Field label="البيان"><input id="b-memo" className={inp} value={f.memo} onChange={set("memo")} placeholder="مثال: فاتورة رقم 125" /></Field>
      <button className={btnP + " w-full"} disabled={busy || !f.supplier || !f.account || !(N(f.amount) > 0)} onClick={async () => { setBusy(true); const r = await act.accRpc("record_bill", { p_date: f.date, p_supplier: f.supplier, p_account: f.account, p_amount: N(f.amount), p_memo: f.memo || null }, "اتسجلت فاتورة المورد ✔"); setBusy(false); if (r.ok) onClose(); }}>{busy ? <Spin /> : <Save size={18} />}تسجيل</button>
    </Modal>
  );
}

function ManualEntryModal({ data, act, helpers, onClose }) {
  const blank = () => ({ acc: "", party: "", dr: "", cr: "" });
  const [date, setDate] = useState(today());
  const [memo, setMemo] = useState("");
  const [lines, setLines] = useState([blank(), blank()]);
  const [busy, setBusy] = useState(false);
  const upd = (i, k, v) => setLines(lines.map((l, j) => (j === i ? { ...l, [k]: v, ...(k === "acc" ? { party: "" } : {}), ...(k === "dr" && N(v) ? { cr: "" } : {}), ...(k === "cr" && N(v) ? { dr: "" } : {}) } : l)));
  const D = sum(lines, (l) => l.dr), C = sum(lines, (l) => l.cr), diff = Math.round((D - C) * 100) / 100;
  const valid = memo.trim() && D > 0 && Math.abs(diff) < 0.005 && lines.filter((l) => l.acc && (N(l.dr) || N(l.cr))).length >= 2
    && lines.every((l) => !l.acc || !helpers.byId[l.acc]?.party || l.party);
  const save = async () => {
    setBusy(true);
    const payload = lines.filter((l) => l.acc && (N(l.dr) || N(l.cr))).map((l) => ({ acc: l.acc, dr: N(l.dr), cr: N(l.cr), ...(l.party ? { party: l.party } : {}) }));
    const r = await act.accRpc("post_manual", { p_date: date, p_memo: memo.trim(), p_lines: payload }, "اتسجل القيد ✔");
    setBusy(false); if (r.ok) onClose();
  };
  return (
    <Modal title="قيد يومية يدوي" onClose={onClose} wide>
      <div className="grid sm:grid-cols-[160px_1fr] gap-x-3">
        <Field label="التاريخ"><input id="m-date" type="date" className={inp} value={date} onChange={(e) => setDate(e.target.value)} /></Field>
        <Field label="البيان"><input id="m-memo" className={inp} value={memo} onChange={(e) => setMemo(e.target.value)} placeholder="مثال: إثبات رأس المال" /></Field>
      </div>
      <div className="space-y-2">{lines.map((l, i) => { const a = helpers.byId[l.acc]; return (
        <div key={i} className="border border-stone-200 rounded-xl p-2 grid sm:grid-cols-[1fr_110px_110px_auto] gap-2 items-start">
          <div className="space-y-1">
            <AccountSelect id={`m-acc-${i}`} helpers={helpers} value={l.acc} onChange={(v) => upd(i, "acc", v)} className={inp + " !py-1.5 text-sm"} />
            {a?.party && <PartySelect id={`m-party-${i}`} type={a.party} data={data} value={l.party} onChange={(v) => upd(i, "party", v)} className={inp + " !py-1.5 text-sm"} />}
          </div>
          <input id={`m-dr-${i}`} aria-label="مدين" type="number" min="0" step="0.01" placeholder="مدين" className={inp + " !py-1.5"} value={l.dr} onChange={(e) => upd(i, "dr", e.target.value)} />
          <input id={`m-cr-${i}`} aria-label="دائن" type="number" min="0" step="0.01" placeholder="دائن" className={inp + " !py-1.5"} value={l.cr} onChange={(e) => upd(i, "cr", e.target.value)} />
          <button className={btnS + " !px-2 !py-1.5 !text-rose-700"} aria-label="شيل السطر" disabled={lines.length <= 2} onClick={() => setLines(lines.filter((_, j) => j !== i))}><Trash2 size={16} /></button>
        </div>); })}</div>
      <button className={btnS + " mt-2 !py-1.5 text-sm"} onClick={() => setLines([...lines, blank()])}><Plus size={16} />سطر</button>
      <div className={"mt-3 rounded-xl p-3 text-sm grid grid-cols-3 gap-2 " + (Math.abs(diff) < 0.005 && D > 0 ? "bg-emerald-50" : "bg-brand-50")}>
        <span>مدين: <b>{money(D)}</b></span><span>دائن: <b>{money(C)}</b></span><span>{Math.abs(diff) < 0.005 ? (D > 0 ? "متوازن ✔" : "") : <>الفرق: <b className="text-rose-700">{money(diff)}</b></>}</span>
      </div>
      <button className={btnP + " w-full mt-3"} disabled={busy || !valid} onClick={save}>{busy ? <Spin /> : <Save size={18} />}تسجيل القيد</button>
    </Modal>
  );
}

/* ---------------- كشف الحساب (عميل / مورد / مندوب / أي حساب) ---------------- */
export function StatementModal({ title, sys, accountId, party, data, helpers, onClose, natural = "debit" }) {
  return <Modal title={title} onClose={onClose} wide><StatementView sys={sys} accountId={accountId} party={party} data={data} helpers={helpers} natural={natural} name={title} /></Modal>;
}
export function StatementView({ sys, accountId, party, data, helpers, natural = "debit", name = "كشف حساب" }) {
  const [range, setRange] = useState([BEGIN, today()]);
  const st = useAsync(() => accountId ? rpcData("account_ledger", { p_account: accountId, p_party: party || null, p_from: range[0], p_to: range[1] })
    : rpcData("party_statement", { p_sys: sys, p_party: party, p_from: range[0], p_to: range[1] }), [data, sys, accountId, party, range[0], range[1]]);
  const sign = natural === "debit" ? 1 : -1;
  let run = N(st.data?.opening) * sign;
  const rows = (st.data?.rows || []).map((r) => { run += (N(r.debit) - N(r.credit)) * sign; return { ...r, bal: run }; });
  const exportCSV = () => downloadCSV(name, ["التاريخ", "رقم القيد", "البيان", "مدين", "دائن", "الرصيد"],
    [["", "", "رصيد أول المدة", "", "", N(st.data?.opening) * sign], ...rows.map((r) => [r.date, r.no, r.memo, N(r.debit), N(r.credit), r.bal])]);
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap gap-2 justify-between items-center">
        <PeriodPicker from={range[0]} to={range[1]} onChange={(a, b) => setRange([a, b])} />
        <div className="flex gap-2">
          <button className={btnS + " !py-1.5"} onClick={exportCSV}><Download size={16} />Excel</button>
          <button className={btnS + " !py-1.5"} onClick={() => window.print()}><Printer size={16} />طباعة</button>
        </div>
      </div>
      {st.loading ? <div className="flex justify-center p-6"><Spin /></div> : st.error ? <ErrBox text={st.error} /> : (
        <div className="overflow-x-auto"><table className="w-full text-sm">
          <thead><tr>{["التاريخ", "#", "البيان", "مدين", "دائن", "الرصيد"].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
          <tbody>
            <tr className="border-t bg-stone-50"><td className={td} colSpan={5}>رصيد أول المدة</td><td className={td + " font-semibold"}>{money(N(st.data.opening) * sign)}</td></tr>
            {rows.map((r) => (
              <tr key={r.line} className="border-t"><td className={td}>{r.date}</td><td className={td + " font-mono text-xs"}>{r.no}</td><td className={td + " !whitespace-normal min-w-[220px]"}>{r.memo}<span className="text-xs text-stone-400 mr-1">({SOURCE_LABEL[r.source]})</span></td>
                <td className={td}>{amt(r.debit)}</td><td className={td}>{amt(r.credit)}</td><td className={td + " font-semibold tabular-nums"}>{money(r.bal)}</td></tr>))}
            <tr className="border-t-2 border-stone-300 font-bold"><td className={td} colSpan={3}>الإجمالي / رصيد آخر المدة</td><td className={td}>{money(sum(rows, (r) => r.debit))}</td><td className={td}>{money(sum(rows, (r) => r.credit))}</td><td className={td}>{money(run)}</td></tr>
          </tbody>
        </table>{rows.length === 0 && <Empty text="مفيش حركات في الفترة دي" />}</div>
      )}
    </div>
  );
}

/* ---------------- أرصدة العملاء ---------------- */
function CustomerBalances({ data, act, helpers }) {
  const [filter, setFilter] = useState("owe");
  const [q, setQ] = useState("");
  const [route, setRoute] = useState("");
  const [modal, setModal] = useState(null);
  const lastInv = useMemo(() => { const m = {}; data.invoices.forEach((i) => { if (!m[i.customerId] || i.date > m[i.customerId]) m[i.customerId] = i.date; }); return m; }, [data.invoices]);
  const rows = data.customers.map((c) => ({ c, b: N(data.acc.custBal[c.id]) }))
    .filter(({ c, b }) => (filter === "owe" ? b > 0.005 : filter === "credit" ? b < -0.005 : filter === "over" ? c.creditLimit != null && b > c.creditLimit : true))
    .filter(({ c }) => (!route || c.route === route) && (!q || `${c.shop} ${c.code} ${c.phone}`.includes(q.trim())))
    .sort((a, b) => b.b - a.b);
  const routes = [...new Set(data.customers.map((c) => c.route))];
  const exportCSV = () => downloadCSV("أرصدة_العملاء", ["الكود", "العميل", "خط السير", "التليفون", "الرصيد (عليه +)", "حد الآجل", "آخر فاتورة"],
    rows.map(({ c, b }) => [c.code, c.shop, c.route, c.phone, b, c.creditLimit ?? "", lastInv[c.id] ? dt(lastInv[c.id]) : ""]));
  return (
    <div className="space-y-4">
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
        <Stat icon={Users} label="إجمالي اللي عند العملاء" value={money(sum(data.customers, (c) => Math.max(0, N(data.acc.custBal[c.id]))))} color="amber" />
        <Stat icon={Coins} label="أرصدة دائنة (ليهم)" value={money(-sum(data.customers, (c) => Math.min(0, N(data.acc.custBal[c.id]))))} color="blue" />
        <Stat icon={AlertTriangle} label="عدّوا حد الآجل" value={nf(data.customers.filter((c) => c.creditLimit != null && N(data.acc.custBal[c.id]) > c.creditLimit).length)} color="red" />
        <Stat icon={Receipt} label="عملاء عليهم فلوس" value={nf(data.customers.filter((c) => N(data.acc.custBal[c.id]) > 0.005).length)} color="stone" />
      </div>
      <div className={card + " space-y-2"}>
        <div className="flex flex-wrap gap-2 items-center justify-between">
          <div className="flex flex-wrap gap-1">{[["owe", "عليهم فلوس"], ["over", "عدّوا الحد"], ["credit", "ليهم رصيد"], ["all", "الكل"]].map(([k, l]) => <button key={k} onClick={() => setFilter(k)} className={"px-3 py-1 rounded-full border text-sm " + (filter === k ? "bg-brand-700 text-white border-brand-700" : "border-stone-300")}>{l}</button>)}</div>
          <button className={btnS} onClick={exportCSV}><Download size={16} />Excel</button>
        </div>
        <div className="flex flex-wrap gap-2">
          <div className="relative flex-1 min-w-[180px]"><Search size={16} className="absolute top-3 right-3 text-stone-400" /><input id="cb-q" className={inp + " pr-9"} placeholder="بحث بالاسم أو الكود أو التليفون..." value={q} onChange={(e) => setQ(e.target.value)} /></div>
          <select id="cb-route" className={inpAuto} value={route} onChange={(e) => setRoute(e.target.value)}><option value="">كل خطوط السير</option>{routes.map((r) => <option key={r}>{r}</option>)}</select>
        </div>
      </div>
      <div className={card + " !p-0 overflow-x-auto"}><table className="w-full text-sm">
        <thead><tr>{["العميل", "خط السير", "الرصيد", "حد الآجل", "آخر فاتورة", ""].map((h, i) => <th key={i} className={th}>{h}</th>)}</tr></thead>
        <tbody>{rows.slice(0, 500).map(({ c, b }) => (
          <tr key={c.id} className="border-t hover:bg-stone-50">
            <td className={td + " font-semibold"}>{c.shop}<div className="text-xs text-stone-500 font-normal">{c.code}{c.phone ? ` • ${c.phone}` : ""}</div></td>
            <td className={td}>{c.route}</td>
            <td className={td + " font-bold tabular-nums " + (b > 0.005 ? "text-rose-700" : b < -0.005 ? "text-sky-700" : "text-stone-400")}>{balLabel(b)}</td>
            <td className={td}><button className={"text-sm hover:underline " + (c.creditLimit != null && b > c.creditLimit ? "text-rose-700 font-bold" : "text-stone-600")} onClick={() => setModal({ limit: c })}>{c.creditLimit != null ? money(c.creditLimit) : "مفتوح"} <Pencil size={12} className="inline" /></button></td>
            <td className={td + " text-xs"}>{lastInv[c.id] ? dt(lastInv[c.id]) : "—"}</td>
            <td className={td}><div className="flex gap-1">
              <button className={btnS + " !py-1 !px-2 text-xs"} onClick={() => setModal({ pay: c })}><HandCoins size={14} />تحصيل</button>
              <button className={btnS + " !py-1 !px-2 text-xs"} onClick={() => setModal({ st: c })}><FileText size={14} />كشف حساب</button>
            </div></td>
          </tr>))}</tbody>
      </table>{rows.length === 0 && <Empty text="مفيش عملاء مطابقين" />}{rows.length > 500 && <div className="text-xs text-center text-stone-500 p-2">بيظهر أول 500. استخدم البحث.</div>}</div>
      {modal?.pay && <VoucherModal kind="receipt" data={data} act={act} helpers={helpers} onClose={() => setModal(null)} preset={{ account: helpers.bySys.ar?.id, party: modal.pay.id, amount: Math.max(0, N(data.acc.custBal[modal.pay.id])) || "", memo: `تحصيل من ${modal.pay.shop}` }} />}
      {modal?.st && <StatementModal title={`كشف حساب: ${modal.st.shop}`} sys="ar" party={modal.st.id} data={data} helpers={helpers} onClose={() => setModal(null)} />}
      {modal?.limit && <CreditLimitModal c={modal.limit} act={act} onClose={() => setModal(null)} />}
    </div>
  );
}

function CreditLimitModal({ c, act, onClose }) {
  const [v, setV] = useState(c.creditLimit ?? "");
  const [busy, setBusy] = useState(false);
  const save = async (val) => { setBusy(true); const r = await act.accRpc("set_credit_limit", { p_customer: c.id, p_limit: val }, "اتحفظ حد الآجل"); setBusy(false); if (r.ok) onClose(); };
  return (
    <Modal title={`حد الآجل: ${c.shop}`} onClose={onClose}>
      <p className="text-sm text-stone-600 mb-3">أقصى مبلغ ممكن يبقى على العميل. لو بيعة هتخليه يعدّيه، السيستم هيرفضها لحد ما يدفع أكتر. اكتب 0 لو مش مسموح له بآجل خالص.</p>
      <Field label="حد الآجل (ج.م)"><input id="cl-v" type="number" min="0" step="50" className={inp} value={v} onChange={(e) => setV(e.target.value)} /></Field>
      <div className="grid grid-cols-2 gap-2">
        <button className={btnP} disabled={busy || v === ""} onClick={() => save(N(v))}><Save size={18} />حفظ</button>
        <button className={btnS} disabled={busy} onClick={() => save(null)}><Unlock size={18} />من غير حد</button>
      </div>
    </Modal>
  );
}

/* ---------------- المناديب: العهدة والتوريد والعمولات ---------------- */
function RepsCash({ data, act, helpers }) {
  const [modal, setModal] = useState(null);
  const pending = data.acc.handovers.filter((h) => h.status === "pending");
  return (
    <div className="space-y-4">
      {pending.length > 0 && <div className={card + " !border-brand-300 !bg-brand-50"}>
        <h2 className={h2}><Clock size={20} className="text-brand-700" />طلبات توريد مستنية ({nf(pending.length)})</h2>
        <div className="divide-y divide-brand-200">{pending.map((h) => (
          <div key={h.id} className="py-2 flex justify-between items-center gap-2 flex-wrap"><div><b>{helpers.partyName("rep", h.repId)}</b> — {money(h.amount)}<div className="text-xs text-stone-600">{dt(h.date)}{h.note ? ` • ${h.note}` : ""}</div></div>
            <button className={btnP + " !py-1.5"} onClick={() => setModal({ decide: h })}><CheckCircle size={16} />استلام</button></div>))}</div>
      </div>}
      <div className="grid md:grid-cols-2 xl:grid-cols-3 gap-3">{data.reps.map((r) => { const b = data.acc.repBal[r.id] || { custody: 0, commission: 0 }; const today0 = isoDay(new Date());
        const coll = sum(data.acc.payments.filter((p) => p.repId === r.id && !p.voided && isoDay(new Date(p.at)) === today0), (p) => p.amount); return (
        <div key={r.id} className={card}>
          <div className="flex justify-between items-center mb-2"><b className="text-lg">{r.name}</b>{!r.active && <span className="text-xs bg-stone-200 rounded px-2">موقوف</span>}</div>
          <div className="grid grid-cols-2 gap-1 text-sm mb-3">
            <span>العهدة النقدية:</span><b className={b.custody > 0.005 ? "text-brand-800" : ""}>{money(b.custody)}</b>
            <span>حصّل النهارده:</span><b>{money(coll)}</b>
            <span>عمولة مستحقة له:</span><b className="text-sky-700">{money(b.commission)}</b>
          </div>
          <div className="flex flex-wrap gap-1">
            <button className={btnP + " !py-1.5 text-sm"} disabled={b.custody <= 0.005} onClick={() => setModal({ recv: r })}><HandCoins size={16} />استلام نقدية</button>
            <button className={btnS + " !py-1.5 text-sm"} disabled={b.commission <= 0.005} onClick={() => setModal({ comm: r })}><Coins size={16} />صرف عمولة</button>
            <button className={btnS + " !py-1.5 text-sm"} onClick={() => setModal({ st: r, sys: "rep_custody" })}><FileText size={16} />كشف العهدة</button>
            <button className={btnS + " !py-1.5 text-sm"} onClick={() => setModal({ st: r, sys: "comm_payable" })}><FileText size={16} />كشف العمولة</button>
          </div>
        </div>); })}</div>
      <div className={card}>
        <h2 className={h2}><Clock size={20} className="text-brand-700" />سجل التوريدات</h2>
        <div className="overflow-x-auto"><table className="w-full text-sm">
          <thead><tr>{["#", "التاريخ", "المندوب", "المطلوب", "المستلم", "الحالة", "ملاحظة"].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
          <tbody>{data.acc.handovers.slice(0, 200).map((h) => (
            <tr key={h.id} className="border-t"><td className={td + " font-mono"}>{h.no}</td><td className={td}>{dt(h.date)}</td><td className={td}>{helpers.partyName("rep", h.repId)}</td><td className={td}>{money(h.amount)}</td>
              <td className={td + (h.received != null && h.received < h.amount ? " text-rose-700 font-bold" : "")}>{h.received != null ? money(h.received) : "—"}</td>
              <td className={td}><HandoverBadge s={h.status} /></td><td className={td + " text-xs"}>{[h.note, h.decisionNote].filter(Boolean).join(" • ")}</td></tr>))}</tbody>
        </table>{data.acc.handovers.length === 0 && <Empty text="مفيش توريدات لسه" />}</div>
      </div>
      {modal?.decide && <HandoverDecision h={modal.decide} data={data} act={act} helpers={helpers} onClose={() => setModal(null)} />}
      {modal?.recv && <ReceiveFromRep rep={modal.recv} data={data} act={act} helpers={helpers} onClose={() => setModal(null)} />}
      {modal?.comm && <VoucherModal kind="disbursement" data={data} act={act} helpers={helpers} onClose={() => setModal(null)} preset={{ account: helpers.bySys.comm_payable?.id, party: modal.comm.id, amount: N(data.acc.repBal[modal.comm.id]?.commission), memo: `صرف عمولة ${modal.comm.name}` }} />}
      {modal?.st && <StatementModal title={`${modal.sys === "rep_custody" ? "كشف عهدة" : "كشف عمولة"}: ${modal.st.name}`} sys={modal.sys} party={modal.st.id} natural={modal.sys === "rep_custody" ? "debit" : "credit"} data={data} helpers={helpers} onClose={() => setModal(null)} />}
    </div>
  );
}
export const HandoverBadge = ({ s }) => {
  const [c, t] = { pending: ["bg-brand-100 text-brand-800", "مستني تأكيد"], confirmed: ["bg-emerald-100 text-emerald-800", "اتسلّم"], rejected: ["bg-rose-100 text-rose-700", "مرفوض"] }[s] || ["bg-stone-100", s];
  return <span className={"text-xs rounded px-2 py-0.5 whitespace-nowrap " + c}>{t}</span>;
};
function ReceiveFromRep({ rep, data, act, helpers, onClose }) {
  const [amount, setAmount] = useState(N(data.acc.repBal[rep.id]?.custody));
  const [box, setBox] = useState(helpers.bySys.cash_main?.id || helpers.boxes[0]?.id || "");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  return (
    <Modal title={`استلام نقدية من ${rep.name}`} onClose={onClose}>
      <div className="text-sm bg-stone-50 rounded-lg p-2 mb-3">عهدته: <b>{money(data.acc.repBal[rep.id]?.custody)}</b></div>
      <Field label="المبلغ المستلم"><input id="rr-amount" type="number" min="0" step="0.5" className={inp + " text-lg font-bold"} value={amount} onChange={(e) => setAmount(e.target.value)} /></Field>
      <Field label="استلمتها في"><select id="rr-box" className={inp} value={box} onChange={(e) => setBox(e.target.value)}>{helpers.boxes.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}</select></Field>
      <Field label="ملاحظة"><input id="rr-note" className={inp} value={note} onChange={(e) => setNote(e.target.value)} /></Field>
      <button className={btnP + " w-full"} disabled={busy || !(N(amount) > 0) || !box} onClick={async () => { setBusy(true); const r = await act.accRpc("receive_from_rep", { p_rep: rep.id, p_amount: N(amount), p_account: box, p_note: note || null }, "اتسجل الاستلام ✔"); setBusy(false); if (r.ok) onClose(); }}>{busy ? <Spin /> : <CheckCircle size={18} />}تسجيل الاستلام</button>
    </Modal>
  );
}

/* ---------------- الموردين ---------------- */
function Suppliers({ data, act, helpers }) {
  const bals = useAsync(() => rpcData("party_balances", { p_sys: "ap" }), [data]);
  const owed = (id) => -N((bals.data || []).find((x) => x.party_id === id)?.balance);
  const [modal, setModal] = useState(null);
  const list = data.acc.suppliers;
  return (
    <div className="space-y-4">
      <div className="flex justify-between items-center flex-wrap gap-2">
        <h2 className="font-bold text-xl flex items-center gap-2"><Truck className="text-brand-700" />الموردين</h2>
        <button className={btnP} onClick={() => setModal({ edit: {} })}><Plus size={18} />مورد جديد</button>
      </div>
      <div className={card + " !p-0 overflow-x-auto"}><table className="w-full text-sm">
        <thead><tr>{["المورد", "التليفون", "مستحق له", ""].map((h, i) => <th key={i} className={th}>{h}</th>)}</tr></thead>
        <tbody>{list.map((s) => { const o = owed(s.id); return (
          <tr key={s.id} className={"border-t " + (s.active ? "" : "opacity-60")}>
            <td className={td + " font-semibold"}>{s.name}{s.notes && <div className="text-xs text-stone-500 font-normal">{s.notes}</div>}</td><td className={td} dir="ltr">{s.phone}</td>
            <td className={td + " font-bold " + (o > 0.005 ? "text-rose-700" : "text-stone-400")}>{bals.loading ? "…" : Math.abs(o) < 0.005 ? "—" : money(o)}</td>
            <td className={td}><div className="flex gap-1 flex-wrap">
              <button className={btnS + " !py-1 !px-2 text-xs"} onClick={() => setModal({ bill: s })}><FileText size={14} />فاتورة</button>
              <button className={btnS + " !py-1 !px-2 text-xs"} onClick={() => setModal({ pay: s, amount: Math.max(0, o) })}><ArrowUpCircle size={14} />دفع</button>
              <button className={btnS + " !py-1 !px-2 text-xs"} onClick={() => setModal({ st: s })}><BookOpen size={14} />كشف حساب</button>
              <button className={btnS + " !py-1 !px-2 text-xs"} onClick={() => setModal({ edit: s })}><Pencil size={14} /></button>
            </div></td>
          </tr>); })}</tbody>
      </table>{list.length === 0 && <Empty text="ضيف أول مورد" />}</div>
      {modal?.edit && <SupplierForm s={modal.edit} act={act} onClose={() => setModal(null)} />}
      {modal?.bill && <BillModal supplierId={modal.bill.id} data={data} act={act} helpers={helpers} onClose={() => setModal(null)} />}
      {modal?.pay && <VoucherModal kind="disbursement" data={data} act={act} helpers={helpers} onClose={() => setModal(null)} preset={{ account: helpers.bySys.ap?.id, party: modal.pay.id, amount: modal.amount || "", memo: `دفعة للمورد ${modal.pay.name}` }} />}
      {modal?.st && <StatementModal title={`كشف حساب المورد: ${modal.st.name}`} sys="ap" party={modal.st.id} natural="credit" data={data} helpers={helpers} onClose={() => setModal(null)} />}
    </div>
  );
}
function SupplierForm({ s, act, onClose }) {
  const [f, setF] = useState({ name: s.name || "", phone: s.phone || "", notes: s.notes || "", active: s.active !== false });
  const [busy, setBusy] = useState(false);
  return (
    <Modal title={s.id ? "تعديل مورد" : "مورد جديد"} onClose={onClose}>
      <Field label="اسم المورد"><input id="sp-name" className={inp} value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} /></Field>
      <Field label="التليفون"><input id="sp-phone" className={inp} dir="ltr" value={f.phone} onChange={(e) => setF({ ...f, phone: e.target.value })} /></Field>
      <Field label="ملاحظات"><input id="sp-notes" className={inp} value={f.notes} onChange={(e) => setF({ ...f, notes: e.target.value })} /></Field>
      {s.id && <label className="flex items-center gap-2 text-sm mb-3"><input type="checkbox" checked={f.active} onChange={(e) => setF({ ...f, active: e.target.checked })} />مورد شغال</label>}
      <button className={btnP + " w-full"} disabled={busy || !f.name.trim()} onClick={async () => { setBusy(true); const r = await act.accSave("suppliers", { ...(s.id ? { id: s.id } : {}), name: f.name.trim(), phone: f.phone.trim() || null, notes: f.notes.trim() || null, active: f.active }, "اتحفظ المورد"); setBusy(false); if (r.ok) onClose(); }}>{busy ? <Spin /> : <Save size={18} />}حفظ</button>
    </Modal>
  );
}

/* ---------------- التقارير المالية ---------------- */
function Reports({ data, helpers }) {
  const [kind, setKind] = useState("pl");
  const [range, setRange] = useState(datePreset("month"));
  const [ledgerAcc, setLedgerAcc] = useState("");
  const [ledgerParty, setLedgerParty] = useState("");
  const bal = useAsync(() => rpcData("account_balances", { p_from: range[0] || BEGIN, p_to: range[1] || today() }), [data, range[0], range[1]]);
  const rows = bal.data || [];
  const R = (id) => rows.find((x) => x.account_id === id) || { opening: 0, debit: 0, credit: 0 };
  const closing = (a) => { const r = R(a.id); return N(r.opening) + N(r.debit) - N(r.credit); };
  const period = (a) => { const r = R(a.id); return N(r.debit) - N(r.credit); };
  const acc = helpers.postable.concat(helpers.accounts.filter((a) => !a.is_group && !a.active));
  const isCogs = (a) => helpers.root(a)?.code === "5" || a.sys === "cogs";
  const tabs = [["pl", "قائمة الدخل"], ["bs", "الميزانية العمومية"], ["tb", "ميزان المراجعة"], ["ledger", "كشف حساب"]];
  const la = helpers.byId[ledgerAcc];
  return (
    <div className="space-y-4">
      <div className="flex gap-1 flex-wrap">{tabs.map(([k, l]) => <button key={k} onClick={() => setKind(k)} className={"px-3 py-1.5 rounded-full text-sm border " + (kind === k ? "bg-stone-800 text-white border-stone-800" : "bg-white border-stone-300")}>{l}</button>)}</div>
      <div className={card}><PeriodPicker from={range[0]} to={range[1]} onChange={(a, b) => setRange([a, b])} />
        {kind === "bs" && <p className="text-xs text-stone-500 mt-2">الميزانية بتتحسب كما في تاريخ «إلى».</p>}</div>
      {kind === "ledger" ? (
        <div className={card + " space-y-3"}>
          <div className="grid sm:grid-cols-2 gap-2">
            <AccountSelect id="lg-acc" helpers={helpers} value={ledgerAcc} onChange={(v) => { setLedgerAcc(v); setLedgerParty(""); }} />
            {la?.party && <PartySelect id="lg-party" type={la.party} data={data} value={ledgerParty} onChange={setLedgerParty} />}
          </div>
          {la && <StatementView key={ledgerAcc + ledgerParty} accountId={ledgerAcc} party={ledgerParty || null} data={data} helpers={helpers} natural={debitNormal(la.type) ? "debit" : "credit"} name={`كشف حساب ${la.name}`} />}
          {la?.party && !ledgerParty && <p className="text-xs text-stone-500">من غير ما تختار {PARTY_LABEL[la.party]}، الكشف بيبقى للحساب كله.</p>}
        </div>
      ) : bal.loading ? <div className="flex justify-center p-8"><Spin /></div> : bal.error ? <ErrBox text={bal.error} /> : (
        kind === "pl" ? <IncomeStatement acc={acc} period={period} isCogs={isCogs} range={range} /> :
        kind === "bs" ? <BalanceSheet acc={acc} closing={closing} range={range} /> :
        <TrialBalance acc={acc} R={R} range={range} />
      )}
    </div>
  );
}
function ReportTable({ title, sections, footer, csvName }) {
  const exportCSV = () => downloadCSV(csvName, ["البند", "المبلغ"], sections.flatMap((s) => [[s.title, ""], ...s.rows.map((r) => [r[0], r[1]]), ["إجمالي " + s.title, s.total]]).concat(footer.map((f) => [f[0], f[1]])));
  return (
    <div className={card}>
      <div className="flex justify-between items-center mb-3 flex-wrap gap-2"><h2 className={h2 + " !mb-0"}><FileText size={20} className="text-brand-700" />{title}</h2>
        <div className="flex gap-2"><button className={btnS + " !py-1.5"} onClick={exportCSV}><Download size={16} />Excel</button><button className={btnS + " !py-1.5"} onClick={() => window.print()}><Printer size={16} />طباعة</button></div></div>
      <div className="space-y-4">{sections.map((s) => (
        <div key={s.title}>
          <div className="font-bold text-stone-700 bg-stone-50 rounded-lg px-3 py-1.5">{s.title}</div>
          {s.rows.length === 0 ? <div className="text-sm text-stone-400 px-3 py-1">—</div> : s.rows.map((r, i) => <div key={i} className="flex justify-between px-3 py-1 text-sm border-b border-stone-100"><span>{r[0]}</span><span className="tabular-nums">{money(r[1])}</span></div>)}
          <div className="flex justify-between px-3 py-1.5 font-bold"><span>إجمالي {s.title}</span><span className="tabular-nums">{money(s.total)}</span></div>
        </div>))}
        {footer.map(([l, v, strong, color], i) => <div key={i} className={"flex justify-between px-3 py-2 rounded-xl " + (strong ? "text-lg font-bold bg-brand-50 border border-brand-200" : "font-semibold bg-stone-50") + " " + (color || "")}><span>{l}</span><span className="tabular-nums">{money(v)}</span></div>)}
      </div>
    </div>
  );
}
function IncomeStatement({ acc, period, isCogs, range }) {
  const pick = (f, sign) => acc.filter(f).map((a) => [a.name, sign * period(a)]).filter((r) => Math.abs(r[1]) > 0.004);
  const rev = pick((a) => a.type === "revenue", -1), cogs = pick((a) => a.type === "expense" && isCogs(a), 1), exp = pick((a) => a.type === "expense" && !isCogs(a), 1);
  const R = sum(rev, (r) => r[1]), C = sum(cogs, (r) => r[1]), E = sum(exp, (r) => r[1]);
  return <ReportTable title={`قائمة الدخل من ${range[0]} إلى ${range[1]}`} csvName="قائمة_الدخل"
    sections={[{ title: "الإيرادات", rows: rev, total: R }, { title: "تكلفة المبيعات", rows: cogs, total: C }, { title: "المصروفات", rows: exp, total: E }]}
    footer={[["مجمل الربح (الإيرادات − تكلفة المبيعات)", R - C, false], [R - C - E >= 0 ? "صافي الربح" : "صافي الخسارة", R - C - E, true, R - C - E >= 0 ? "text-emerald-800" : "text-rose-700"]]} />;
}
function BalanceSheet({ acc, closing, range }) {
  const pick = (t, sign) => acc.filter((a) => a.type === t).map((a) => [a.name, sign * closing(a)]).filter((r) => Math.abs(r[1]) > 0.004);
  const A = pick("asset", 1), L = pick("liability", -1), Q = pick("equity", -1);
  const earnings = -sum(acc.filter((a) => a.type === "revenue" || a.type === "expense"), closing);
  const Qall = Math.abs(earnings) > 0.004 ? [...Q, ["أرباح (خسائر) لم تُرحّل", earnings]] : Q;
  const tA = sum(A, (r) => r[1]), tL = sum(L, (r) => r[1]), tQ = sum(Qall, (r) => r[1]);
  const ok = Math.abs(tA - tL - tQ) < 0.01;
  return <ReportTable title={`الميزانية العمومية في ${range[1]}`} csvName="الميزانية"
    sections={[{ title: "الأصول", rows: A, total: tA }, { title: "الخصوم", rows: L, total: tL }, { title: "حقوق الملكية", rows: Qall, total: tQ }]}
    footer={[["إجمالي الخصوم وحقوق الملكية", tL + tQ, true, ok ? "text-emerald-800" : "text-rose-700"]]} />;
}
function TrialBalance({ acc, R, range }) {
  const rows = acc.map((a) => { const r = R(a.id); const o = N(r.opening), c = o + N(r.debit) - N(r.credit); return { a, o, d: N(r.debit), cr: N(r.credit), c }; })
    .filter((x) => Math.abs(x.o) > 0.004 || x.d || x.cr).sort((x, y) => x.a.code.localeCompare(y.a.code));
  const T = { od: sum(rows, (x) => Math.max(0, x.o)), oc: sum(rows, (x) => Math.max(0, -x.o)), d: sum(rows, (x) => x.d), cr: sum(rows, (x) => x.cr), cd: sum(rows, (x) => Math.max(0, x.c)), cc: sum(rows, (x) => Math.max(0, -x.c)) };
  const exportCSV = () => downloadCSV("ميزان_المراجعة", ["الكود", "الحساب", "أول المدة مدين", "أول المدة دائن", "حركة مدين", "حركة دائن", "آخر المدة مدين", "آخر المدة دائن"],
    rows.map((x) => [x.a.code, x.a.name, Math.max(0, x.o), Math.max(0, -x.o), x.d, x.cr, Math.max(0, x.c), Math.max(0, -x.c)]));
  const ok = Math.abs(T.cd - T.cc) < 0.01;
  return (
    <div className={card + " !p-0"}>
      <div className="flex justify-between items-center p-4 pb-2 flex-wrap gap-2"><h2 className={h2 + " !mb-0"}><Scale size={20} className="text-brand-700" />ميزان المراجعة من {range[0]} إلى {range[1]}</h2>
        <div className="flex gap-2 items-center"><span className={"text-xs rounded-full px-2 py-1 " + (ok ? "bg-emerald-100 text-emerald-800" : "bg-rose-100 text-rose-700")}>{ok ? "متوازن ✔" : "مش متوازن"}</span><button className={btnS + " !py-1.5"} onClick={exportCSV}><Download size={16} />Excel</button></div></div>
      <div className="overflow-x-auto"><table className="w-full text-sm">
        <thead><tr><th className={th} rowSpan={2}>الحساب</th><th className={th + " text-center"} colSpan={2}>أول المدة</th><th className={th + " text-center"} colSpan={2}>الحركة</th><th className={th + " text-center"} colSpan={2}>آخر المدة</th></tr>
          <tr>{["مدين", "دائن", "مدين", "دائن", "مدين", "دائن"].map((h, i) => <th key={i} className={th}>{h}</th>)}</tr></thead>
        <tbody>{rows.map((x) => (
          <tr key={x.a.id} className="border-t"><td className={td}><span className="font-mono text-xs text-stone-500 ml-2">{x.a.code}</span>{x.a.name}</td>
            <td className={td}>{amt(Math.max(0, x.o))}</td><td className={td}>{amt(Math.max(0, -x.o))}</td><td className={td}>{amt(x.d)}</td><td className={td}>{amt(x.cr)}</td>
            <td className={td + " font-semibold"}>{amt(Math.max(0, x.c))}</td><td className={td + " font-semibold"}>{amt(Math.max(0, -x.c))}</td></tr>))}
          <tr className="border-t-2 border-stone-400 font-bold bg-stone-50"><td className={td}>الإجمالي</td><td className={td}>{money(T.od)}</td><td className={td}>{money(T.oc)}</td><td className={td}>{money(T.d)}</td><td className={td}>{money(T.cr)}</td><td className={td}>{money(T.cd)}</td><td className={td}>{money(T.cc)}</td></tr>
        </tbody>
      </table>{rows.length === 0 && <Empty text="مفيش حركات" />}</div>
    </div>
  );
}

/* ---------------- دليل الحسابات ---------------- */
function ChartOfAccounts({ data, act, helpers }) {
  const bal = useAsync(() => rpcData("account_balances", { p_from: BEGIN, p_to: today() }), [data]);
  const [edit, setEdit] = useState(null);
  const [st, setSt] = useState(null);
  const [lock, setLock] = useState(data.acc.lockedUntil || "");
  const closingOf = (id) => { const r = (bal.data || []).find((x) => x.account_id === id); return r ? N(r.opening) + N(r.debit) - N(r.credit) : 0; };
  const children = (pid) => helpers.accounts.filter((a) => (a.parent_id || null) === pid).sort((a, b) => a.code.localeCompare(b.code));
  const total = (a) => (a.is_group ? sum(children(a.id), total) : closingOf(a.id));
  const shown = (a) => { const v = total(a); return debitNormal(a.type) ? v : -v; };
  const Row = ({ a, depth }) => (
    <>
      <div className={"flex items-center gap-2 py-1.5 border-b border-stone-100 " + (a.active ? "" : "opacity-50")} style={{ paddingRight: depth * 18 }}>
        {a.is_group ? <FolderTree size={15} className="text-brand-700 shrink-0" /> : <span className="w-[15px] shrink-0" />}
        <span className="font-mono text-xs text-stone-500 w-12 shrink-0">{a.code}</span>
        <button className={"flex-1 min-w-0 text-right truncate " + (a.is_group ? "font-bold" : "hover:underline")} onClick={() => !a.is_group && setSt(a)}>{a.name}</button>
        <span className="hidden sm:flex gap-1 shrink-0">
          {a.kind && <span className="text-[10px] bg-emerald-100 text-emerald-800 rounded px-1.5">{a.kind === "cash" ? "خزينة" : a.kind === "wallet" ? "محفظة" : "بنك"}</span>}
          {a.party && <span className="text-[10px] bg-sky-100 text-sky-800 rounded px-1.5">حسابات {a.party === "customer" ? "عملاء" : a.party === "supplier" ? "موردين" : "مناديب"}</span>}
          {a.sys && <span className="text-[10px] bg-stone-100 text-stone-600 rounded px-1.5">أساسي</span>}
        </span>
        <span className={"tabular-nums text-sm w-28 text-left shrink-0 " + (a.is_group ? "font-bold" : "")}>{bal.loading ? "…" : amt(shown(a))}</span>
        <button className="p-1 rounded hover:bg-stone-100 shrink-0" aria-label="تعديل" onClick={() => setEdit(a)}><Pencil size={14} /></button>
        {a.is_group && <button className="p-1 rounded hover:bg-brand-100 text-brand-800 shrink-0" aria-label="حساب جديد تحته" onClick={() => setEdit({ parent_id: a.id, type: a.type })}><Plus size={14} /></button>}
      </div>
      {children(a.id).map((c) => <Row key={c.id} a={c} depth={depth + 1} />)}
    </>
  );
  return (
    <div className="space-y-4">
      <div className={card}>
        <div className="flex justify-between items-center flex-wrap gap-2 mb-2"><h2 className={h2 + " !mb-0"}><FolderTree size={20} className="text-brand-700" />دليل الحسابات</h2>
          <button className={btnP} onClick={() => setEdit({ parent_id: helpers.accounts.find((a) => a.code === "6")?.id || null, type: "expense" })}><Plus size={18} />حساب جديد</button></div>
        <p className="text-xs text-stone-500 mb-2">الرصيد بطبيعة الحساب (الأصول والمصروفات مدينة، والباقي دائن). اضغط على اسم أي حساب تشوف كشفه.</p>
        <div className="text-sm">{children(null).map((a) => <Row key={a.id} a={a} depth={0} />)}</div>
      </div>
      <div className={card}>
        <h2 className={h2}><Lock size={20} className="text-brand-700" />قفل الدفاتر</h2>
        <p className="text-sm text-stone-600 mb-2">بعد ما تقفل شهر، محدش يقدر يسجل سند أو قيد يدوي بتاريخ قبل التاريخ ده. المبيعات والتحصيل بيكملوا عادي بتاريخ النهارده.</p>
        <div className="flex gap-2 items-center flex-wrap">
          <input id="lock-date" type="date" className={inpAuto} value={lock} onChange={(e) => setLock(e.target.value)} />
          <button className={btnP} onClick={() => act.accRpc("set_books_lock", { p_date: lock || null }, lock ? `الدفاتر اتقفلت لحد ${lock}` : "الدفاتر اتفتحت")}><Save size={16} />حفظ</button>
          {data.acc.lockedUntil && <button className={btnS} onClick={() => { setLock(""); act.accRpc("set_books_lock", { p_date: null }, "الدفاتر اتفتحت"); }}><Unlock size={16} />فتح</button>}
        </div>
      </div>
      {edit && <AccountForm a={edit} helpers={helpers} act={act} onClose={() => setEdit(null)} />}
      {st && <StatementModal title={`كشف حساب: ${st.code} ${st.name}`} accountId={st.id} natural={debitNormal(st.type) ? "debit" : "credit"} data={data} helpers={helpers} onClose={() => setSt(null)} />}
    </div>
  );
}
function AccountForm({ a, helpers, act, onClose }) {
  const groups = helpers.accounts.filter((x) => x.is_group && x.id !== a.id);
  const [f, setF] = useState({ code: a.code || "", name: a.name || "", parent_id: a.parent_id || "", is_group: !!a.is_group, kind: a.kind || "", active: a.active !== false });
  const [busy, setBusy] = useState(false);
  const parent = helpers.byId[f.parent_id];
  const type = parent?.type || a.type || "expense";
  const sys = !!a.sys;
  const suggest = () => { if (!parent) return ""; const sib = helpers.accounts.filter((x) => x.parent_id === parent.id).map((x) => Number(x.code)).filter(Number.isFinite); return String(sib.length ? Math.max(...sib) + 1 : Number(parent.code + "01")); };
  useEffect(() => { if (!a.id && !f.code) setF((o) => ({ ...o, code: suggest() })); /* eslint-disable-next-line */ }, [f.parent_id]);
  const save = async () => {
    setBusy(true);
    const row = { ...(a.id ? { id: a.id } : {}), code: f.code.trim(), name: f.name.trim(), parent_id: f.parent_id || null, type,
      ...(sys ? {} : { is_group: f.is_group, kind: type === "asset" && !f.is_group && f.kind ? f.kind : null, active: f.active }) };
    const r = await act.accSave("accounts", row, "اتحفظ الحساب");
    setBusy(false); if (r.ok) onClose();
  };
  const del = async () => { setBusy(true); const r = await act.accDelete("accounts", a.id, "اتمسح الحساب"); setBusy(false); if (r.ok) onClose(); };
  return (
    <Modal title={a.id ? `تعديل: ${a.name}` : "حساب جديد"} onClose={onClose}>
      {sys && <div className="text-xs bg-stone-50 rounded-lg p-2 mb-3">ده حساب أساسي بيستخدمه السيستم في القيود التلقائية: تقدر تغيّر اسمه وكوده بس.</div>}
      <Field label="تحت مجموعة"><select id="af-parent" className={inp} value={f.parent_id} disabled={sys} onChange={(e) => setF({ ...f, parent_id: e.target.value, code: a.id ? f.code : "" })}>
        <option value="">— مجموعة رئيسية —</option>{groups.map((g) => <option key={g.id} value={g.id}>{g.code} — {g.name} ({TYPE_LABEL[g.type]})</option>)}</select></Field>
      <div className="grid grid-cols-[110px_1fr] gap-x-3">
        <Field label="الكود"><input id="af-code" className={inp} dir="ltr" value={f.code} onChange={(e) => setF({ ...f, code: e.target.value })} /></Field>
        <Field label="اسم الحساب"><input id="af-name" className={inp} value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} placeholder="مثال: دعاية وإعلان" /></Field>
      </div>
      <div className="text-xs text-stone-500 -mt-2 mb-3">النوع: {TYPE_LABEL[type]}</div>
      {!sys && <>
        <label className="flex items-center gap-2 text-sm mb-2"><input type="checkbox" checked={f.is_group} onChange={(e) => setF({ ...f, is_group: e.target.checked })} />مجموعة (بيتجمع تحتها حسابات، ومش بيتقيد عليها مباشرة)</label>
        {type === "asset" && !f.is_group && <Field label="نوعه"><select id="af-kind" className={inp} value={f.kind} onChange={(e) => setF({ ...f, kind: e.target.value })}><option value="">حساب عادي</option><option value="cash">خزينة نقدية</option><option value="bank">حساب بنكي</option><option value="wallet">محفظة (فودافون كاش / إنستاباي)</option></select></Field>}
        {a.id && <label className="flex items-center gap-2 text-sm mb-3"><input type="checkbox" checked={f.active} onChange={(e) => setF({ ...f, active: e.target.checked })} />الحساب شغال</label>}
      </>}
      <div className="flex gap-2">
        <button className={btnP + " flex-1"} disabled={busy || !f.code.trim() || !f.name.trim()} onClick={save}>{busy ? <Spin /> : <Save size={18} />}حفظ</button>
        {a.id && !sys && <button className={btnS + " !text-rose-700"} disabled={busy} onClick={del}><Trash2 size={18} /></button>}
      </div>
    </Modal>
  );
}

/* =====================================================================
   للمندوب: العهدة والتوريد والتحصيل
   ===================================================================== */
export function RepCashCard({ data, rep, act }) {
  const [modal, setModal] = useState(null);
  if (!data.acc?.ready) return null;
  const b = data.acc.repBal[rep.id] || { custody: 0, commission: 0 };
  const mine = data.acc.handovers.filter((h) => h.repId === rep.id);
  const pending = sum(mine.filter((h) => h.status === "pending"), (h) => h.amount);
  const t0 = isoDay(new Date());
  const todayPays = data.acc.payments.filter((p) => p.repId === rep.id && !p.voided && isoDay(new Date(p.at)) === t0);
  const free = Math.max(0, b.custody - pending);
  return (
    <div className={card}>
      <h2 className={h2}><Wallet size={20} className="text-brand-700" />عهدتي النقدية</h2>
      <div className="grid grid-cols-3 gap-2 text-center mb-3">
        <div className="bg-brand-50 rounded-xl p-2"><div className="text-xs text-stone-600">معايا</div><div className="font-bold text-lg text-brand-800 tabular-nums">{money(b.custody)}</div></div>
        <div className="bg-stone-50 rounded-xl p-2"><div className="text-xs text-stone-600">حصّلت النهارده</div><div className="font-bold text-lg tabular-nums">{money(sum(todayPays, (p) => p.amount))}</div></div>
        <div className="bg-sky-50 rounded-xl p-2"><div className="text-xs text-stone-600">عمولتي المستحقة</div><div className="font-bold text-lg text-sky-800 tabular-nums">{money(b.commission)}</div></div>
      </div>
      {pending > 0 && <div className="text-sm bg-brand-50 text-brand-900 rounded-lg p-2 mb-2 flex items-center gap-2"><Clock size={16} />مستني المحاسب يأكد استلام {money(pending)}</div>}
      <div className="flex gap-2 flex-wrap">
        <button className={btnP} disabled={free <= 0.005} onClick={() => setModal("handover")}><HandCoins size={18} />سلّمت فلوس للمحاسب</button>
        <button className={btnS} onClick={() => setModal("st")}><FileText size={18} />كشف عهدتي</button>
      </div>
      {mine.length > 0 && <div className="mt-3 divide-y text-sm">{mine.slice(0, 5).map((h) => (
        <div key={h.id} className="py-1.5 flex justify-between items-center gap-2"><span>{dt(h.date)} — {money(h.amount)}{h.received != null && h.received !== h.amount && <span className="text-rose-700"> (اتسلّم {money(h.received)})</span>}</span><HandoverBadge s={h.status} /></div>))}</div>}
      {modal === "handover" && <HandoverRequest max={free} act={act} onClose={() => setModal(null)} />}
      {modal === "st" && <Modal title="كشف عهدتي" onClose={() => setModal(null)} wide><StatementView sys="rep_custody" party={rep.id} data={data} helpers={{}} name="كشف_عهدتي" /></Modal>}
    </div>
  );
}
function HandoverRequest({ max, act, onClose }) {
  const [amount, setAmount] = useState(Math.round(max * 100) / 100);
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  return (
    <Modal title="تسليم نقدية للمحاسب" onClose={onClose}>
      <p className="text-sm text-stone-600 mb-3">اكتب المبلغ اللي سلّمته. هيفضل في عهدتك لحد ما المحاسب يأكد إنه استلمه.</p>
      <Field label={`المبلغ (أقصى ${money(max)})`}><input id="hr-amount" type="number" min="0" step="0.5" inputMode="decimal" className={inp + " text-lg font-bold"} value={amount} onChange={(e) => setAmount(e.target.value)} /></Field>
      <Field label="ملاحظة (اختياري)"><input id="hr-note" className={inp} value={note} onChange={(e) => setNote(e.target.value)} placeholder="مثال: تحصيل يوم الأحد" /></Field>
      <button className={btnP + " w-full"} disabled={busy || !(N(amount) > 0) || N(amount) > max + 0.005} onClick={async () => { setBusy(true); const r = await act.accRpc("request_handover", { p_amount: N(amount), p_note: note || null }, "اتبعت للمحاسب ✔"); setBusy(false); if (r.ok) onClose(); }}>{busy ? <Spin /> : <HandCoins size={18} />}تأكيد التسليم</button>
    </Modal>
  );
}

/* رصيد العميل + تحصيل + كشف حساب (في بروفايل العميل لأي حد) */
export function CustomerAccountBox({ c, data, act, rep = false }) {
  const [modal, setModal] = useState(null);
  const helpers = useAccHelpers(data);
  if (!data.acc?.ready) return null;
  const b = N(data.acc.custBal[c.id]);
  const canAcc = !rep;
  const over = c.creditLimit != null && b > c.creditLimit;
  return (
    <div className={"rounded-xl p-3 border " + (b > 0.005 ? "bg-rose-50 border-rose-200" : "bg-emerald-50 border-emerald-200")}>
      <div className="flex justify-between items-center gap-2 flex-wrap">
        <div><div className="text-xs text-stone-600">رصيد الحساب</div><div className={"text-xl font-bold " + (b > 0.005 ? "text-rose-700" : "text-emerald-700")}>{balLabel(b)}</div>
          <div className="text-xs text-stone-600">حد الآجل: {c.creditLimit != null ? money(c.creditLimit) : "مفتوح"}{over && <b className="text-rose-700"> • عدّى الحد</b>}</div></div>
        <div className="flex gap-1 flex-wrap">
          <button className={btnP + " !py-1.5 text-sm"} onClick={() => setModal("pay")}><HandCoins size={16} />تحصيل</button>
          <button className={btnS + " !py-1.5 text-sm"} onClick={() => setModal("st")}><FileText size={16} />كشف حساب</button>
          {data.dailyReady && <StatementWhatsApp c={c} data={data} />}
          {canAcc && <button className={btnS + " !py-1.5 text-sm"} onClick={() => setModal("limit")}><Pencil size={16} />حد الآجل</button>}
        </div>
      </div>
      {modal === "pay" && (rep ? <CollectModal c={c} data={data} act={act} onClose={() => setModal(null)} />
        : <VoucherModal kind="receipt" data={data} act={act} helpers={helpers} onClose={() => setModal(null)} preset={{ account: helpers.bySys.ar?.id, party: c.id, amount: Math.max(0, b) || "", memo: `تحصيل من ${c.shop}` }} />)}
      {modal === "st" && <StatementModal title={`كشف حساب: ${c.shop}`} sys="ar" party={c.id} data={data} helpers={helpers} onClose={() => setModal(null)} />}
      {modal === "limit" && <CreditLimitModal c={c} act={act} onClose={() => setModal(null)} />}
    </div>
  );
}
export function CollectModal({ c, data, act, onClose }) {
  const b = N(data.acc.custBal[c.id]);
  const [amount, setAmount] = useState(b > 0 ? b : "");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  return (
    <Modal title={`تحصيل من ${c.shop}`} onClose={onClose}>
      <div className="text-sm bg-stone-50 rounded-lg p-2 mb-3">عليه دلوقتي: <b className={b > 0 ? "text-rose-700" : ""}>{balLabel(b)}</b></div>
      <Field label="المبلغ اللي استلمته"><input id="col-amount" type="number" min="0" step="0.5" inputMode="decimal" className={inp + " text-lg font-bold"} value={amount} onChange={(e) => setAmount(e.target.value)} /></Field>
      <Field label="ملاحظة (اختياري)"><input id="col-note" className={inp} value={note} onChange={(e) => setNote(e.target.value)} /></Field>
      {N(amount) > 0 && <div className="text-sm mb-3">رصيده بعد التحصيل: <b>{balLabel(b - N(amount))}</b></div>}
      <button className={btnP + " w-full"} disabled={busy || !(N(amount) > 0)} onClick={async () => { setBusy(true); const r = await act.accRpc("collect_payment", { p_customer: c.id, p_amount: N(amount), p_note: note || null }, `اتسجل تحصيل ${money(amount)} ✔ ودخل عهدتك`); setBusy(false); if (r.ok) onClose(); }}>{busy ? <Spin /> : <CheckCircle size={18} />}تسجيل التحصيل</button>
    </Modal>
  );
}

/* =====================================================================
   للمندوب: قايمة التحصيل (العملاء اللي عليهم فلوس)
   ===================================================================== */
const daysAgoLabel = (iso) => { if (!iso) return null; const d = Math.floor((Date.now() - new Date(iso).getTime()) / 86400000); return d <= 0 ? "النهارده" : d === 1 ? "امبارح" : `من ${nf(d)} يوم`; };
export function RepCollections({ data, rep, customers, act, myPos, openProfile }) {
  const [sort, setSort] = useState("amount");
  const [route, setRoute] = useState("");
  const [q, setQ] = useState("");
  const [modal, setModal] = useState(null);
  const helpers = useAccHelpers(data);
  if (!data.acc?.ready) return <div className={card}><Empty text="التحصيل هيشتغل بعد ما الإدارة تشغّل تحديث الحسابات" /></div>;
  const t0 = isoDay(new Date());
  const pays = data.acc.payments.filter((p) => !p.voided);
  const lastPay = {}; pays.forEach((p) => { if (!lastPay[p.customerId] || p.at > lastPay[p.customerId]) lastPay[p.customerId] = p.at; });
  const lastInv = {}; data.invoices.forEach((i) => { if (!lastInv[i.customerId] || i.date > lastInv[i.customerId]) lastInv[i.customerId] = i.date; });
  const dist = (c) => (myPos && c.lat != null && c.lng != null ? distanceKm(myPos, c) : null);
  const all = customers.map((c) => ({ c, b: N(data.acc.custBal[c.id]), d: dist(c) })).filter((x) => x.b > 0.005);
  const routes = [...new Set(all.map((x) => x.c.route))];
  const rows = all.filter(({ c }) => (!route || c.route === route) && (!q || `${c.shop} ${c.contact} ${c.phone} ${c.code}`.includes(q.trim())))
    .sort((a, b) => sort === "amount" ? b.b - a.b
      : sort === "oldest" ? String(lastPay[a.c.id] || "0").localeCompare(String(lastPay[b.c.id] || "0"))
      : (a.d ?? 1e9) - (b.d ?? 1e9));
  const todayPays = pays.filter((p) => p.repId === rep.id && isoDay(new Date(p.at)) === t0);
  const collectedToday = sum(todayPays, (p) => p.amount);
  const total = sum(all, (x) => x.b);
  return (
    <div className="space-y-3">
      <div className="grid grid-cols-3 gap-2">
        <div className={card + " !p-3 text-center"}><div className="text-xs text-stone-500">على عملائك</div><div className="font-bold text-lg text-rose-700 tabular-nums">{money(total)}</div></div>
        <div className={card + " !p-3 text-center"}><div className="text-xs text-stone-500">عملاء عليهم فلوس</div><div className="font-bold text-lg tabular-nums">{nf(all.length)}</div></div>
        <div className={card + " !p-3 text-center"}><div className="text-xs text-stone-500">حصّلت النهارده</div><div className="font-bold text-lg text-emerald-700 tabular-nums">{money(collectedToday)}</div></div>
      </div>
      <div className={card + " !p-3 space-y-2"}>
        <div className="relative"><Search size={16} className="absolute top-3 right-3 text-stone-400" /><input id="col-q" className={inp + " pr-9"} placeholder="بحث بالاسم أو التليفون..." value={q} onChange={(e) => setQ(e.target.value)} /></div>
        <div className="flex gap-1 flex-wrap items-center">
          <span className="text-xs text-stone-500">ترتيب:</span>
          {[["amount", "الأكبر مبلغ"], ["oldest", "أقدم تحصيل"], ...(myPos ? [["near", "الأقرب ليا"]] : [])].map(([k, l]) => (
            <button key={k} onClick={() => setSort(k)} className={"px-3 py-1 rounded-full border text-sm " + (sort === k ? "bg-brand-700 text-white border-brand-700" : "border-stone-300")}>{l}</button>))}
          {routes.length > 1 && <select id="col-route" className={inpAuto + " !py-1 text-sm"} value={route} onChange={(e) => setRoute(e.target.value)}><option value="">كل الخطوط</option>{routes.map((r) => <option key={r}>{r}</option>)}</select>}
        </div>
      </div>
      {rows.length === 0 ? <div className={card}><Empty text={all.length ? "مفيش نتايج" : "مفيش عملاء عليهم فلوس 👌"} /></div> : rows.map(({ c, b, d }) => {
        const over = c.creditLimit != null && b > c.creditLimit;
        const tel = c.phone ? c.phone.split(/[\/،,]/)[0].trim() : "";
        return (
          <div key={c.id} className={card + " !p-3"}>
            <div className="flex justify-between gap-2 items-start">
              <div className="min-w-0">
                <button className="font-semibold text-right hover:underline" onClick={() => openProfile?.(c.id)}>{c.shop}</button>
                <div className="text-xs text-stone-500 truncate">{c.route}{c.address ? ` — ${c.address}` : ""}</div>
                <div className="text-xs text-stone-500 mt-0.5 flex flex-wrap gap-x-3">
                  <span>آخر تحصيل: {daysAgoLabel(lastPay[c.id]) || "مفيش"}</span>
                  {lastInv[c.id] && <span>آخر فاتورة: {daysAgoLabel(lastInv[c.id])}</span>}
                  {d != null && <span className="text-sky-700">{fmtDistance(d)}</span>}
                </div>
              </div>
              <div className="text-left shrink-0">
                <div className="font-bold text-lg text-rose-700 tabular-nums">{money(b)}</div>
                {over && <div className="text-[11px] bg-rose-600 text-white rounded px-1.5">عدّى حد الآجل</div>}
              </div>
            </div>
            <div className="flex gap-1.5 mt-2 flex-wrap">
              <button className={btnP + " !py-1.5 flex-1"} onClick={() => setModal({ pay: c })}><HandCoins size={16} />تحصيل</button>
              {tel && <a href={"tel:" + tel} className={btnS + " !py-1.5"} aria-label="اتصال"><Phone size={16} /></a>}
              {c.lat != null && <a href={directionsLink(c.lat, c.lng)} target="_blank" rel="noopener noreferrer" className={btnS + " !py-1.5"} aria-label="الطريق"><Navigation size={16} /></a>}
              <button className={btnS + " !py-1.5"} aria-label="كشف حساب" onClick={() => setModal({ st: c })}><FileText size={16} /></button>
            </div>
          </div>);
      })}
      {todayPays.length > 0 && <div className={card}>
        <h2 className={h2}><CheckCircle size={20} className="text-emerald-600" />تحصيلات النهارده</h2>
        <div className="divide-y text-sm">{todayPays.map((p) => (
          <div key={p.id} className="py-1.5 flex justify-between gap-2"><span>{data.customers.find((c) => c.id === p.customerId)?.shop}{p.atSale ? <span className="text-xs text-stone-500"> (مع فاتورة)</span> : ""}</span><b className="tabular-nums">{money(p.amount)}</b></div>))}</div>
      </div>}
      {modal?.pay && <CollectModal c={modal.pay} data={data} act={act} onClose={() => setModal(null)} />}
      {modal?.st && <StatementModal title={`كشف حساب: ${modal.st.shop}`} sys="ar" party={modal.st.id} data={data} helpers={helpers} onClose={() => setModal(null)} />}
    </div>
  );
}
