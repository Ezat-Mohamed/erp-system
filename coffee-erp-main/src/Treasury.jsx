/* =====================================================================
   الخزنة والمصروفات • فودافون كاش وإنستاباي • الموظفين والسلف والمرتبات • الفروع
   كل حركة بتتسجل من دالة في قاعدة البيانات وبتعمل قيد متوازن، والشاشات هنا بتعرض وبتنادي الدوال دي.
   ===================================================================== */
import { useState, useMemo } from "react";
import {
  Wallet, Landmark, Smartphone, ArrowDownCircle, ArrowUpCircle, ArrowLeftRight, Plus, Pencil, Download, RotateCcw, Users,
  Building2, Banknote, Save, Settings2, Car, HandCoins, FileText, CheckCircle, Search, CalendarCheck,
} from "lucide-react";
import {
  card, inp, inpAuto, btnP, btnS, th, td, h2, Field, Modal, Empty, Spin, ErrBox, Stat, N, sum, nf, money, dt, downloadCSV,
} from "./App.jsx";
import { useAccHelpers, useAsync, rpcData, AccountSelect, PeriodPicker, StatementModal, today, BEGIN } from "./Accounting.jsx";
import { AttendanceView } from "./Daily.jsx";

const KIND_ICON = { cash: Wallet, bank: Landmark, wallet: Smartphone };
const KIND_NAME = { cash: "خزنة نقدية", bank: "بنك", wallet: "محفظة" };
const ADV_KIND = { cash: "سلفة نقدية", vodafone: "سلفة فودافون كاش", in_kind: "سلفة عينية", shortage: "تسوية عجز", other: "سلفة" };
const monthStart = (d = today()) => d.slice(0, 7) + "-01";
const monthLabel = (m) => new Date(m + "T12:00:00").toLocaleDateString("ar-EG-u-nu-latn", { month: "long", year: "numeric" });
const bName = (data, id) => (data.tr?.branches || []).find((b) => b.id === id)?.name || "—";

const NotReady = () => <div className={card}><ErrBox text="الخزنة والمرتبات محتاجين تحديث لقاعدة البيانات: شغّل ملف 10_treasury.sql في Supabase → SQL Editor مرة واحدة، وبعدين ارجع هنا." /></div>;

// اختيار الفرع (بيظهر بس لو في أكتر من فرع)
function BranchChips({ data, value, onChange }) {
  const list = (data.tr?.branches || []).filter((b) => b.active);
  if (list.length < 2) return null;
  return (
    <div className="flex flex-wrap gap-2">
      {[["", "كل الفروع"], ...list.map((b) => [b.id, b.name])].map(([k, l]) => (
        <button key={k || "all"} onClick={() => onChange(k)}
          className={"px-3 py-1 rounded-full border text-sm " + (value === k ? "bg-brand-700 text-white border-brand-700" : "border-stone-300 hover:bg-stone-50")}>{l}</button>))}
    </div>
  );
}
function BoxSelect({ boxes, value, onChange, id }) {
  return <select id={id} className={inp} value={value || ""} onChange={(e) => onChange(e.target.value)}>
    <option value="">— اختار الخزنة —</option>
    {boxes.map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}
  </select>;
}
function CategorySelect({ cats, kind, value, onChange, id }) {
  const list = cats.filter((c) => c.kind === kind && (c.active || c.id === value));
  const groups = [...new Set(list.map((c) => c.grp))];
  return <select id={id} className={inp} value={value || ""} onChange={(e) => onChange(e.target.value)}>
    <option value="">— اختار البند —</option>
    {groups.map((g) => <optgroup key={g} label={g}>{list.filter((c) => c.grp === g).map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}</optgroup>)}
  </select>;
}
// أرصدة كل الخزن لحد النهارده
function useBoxBalances(data) {
  const r = useAsync(() => rpcData("account_balances", { p_from: today(), p_to: today() }), [data]);
  const bal = useMemo(() => Object.fromEntries((r.data || []).map((x) => [x.account_id, N(x.opening) + N(x.debit) - N(x.credit)])), [r.data]);
  return { ...r, bal };
}

/* =====================================================================
   المركز — view بيتحدد من القائمة الجانبية
   ===================================================================== */
export function TreasuryHub({ data, act, view = "boxes", go }) {
  const helpers = useAccHelpers(data);
  if (!data.acc?.ready || !data.tr?.ready) return <NotReady />;
  const p = { data, act, helpers, go };
  if (view === "moves") return <Moves {...p} />;
  if (view === "expenses") return <ExpenseReport {...p} />;
  if (view === "staff") return <Staff {...p} />;
  if (view === "payroll") return <Payroll {...p} />;
  if (view === "branches") return <Branches {...p} />;
  if (view === "attendance") return <AttendanceView data={data} act={act} />;
  return <Boxes {...p} />;
}

/* ---------------- الخزن ---------------- */
function Boxes({ data, act, helpers, go }) {
  const [branch, setBranch] = useState("");
  const [modal, setModal] = useState(null);
  const { bal, loading } = useBoxBalances(data);
  const boxes = helpers.boxes.filter((b) => !branch || b.branch_id === branch);
  const todayTx = data.tr.tx.filter((t) => t.date === today() && !t.voided && (!branch || t.branchId === branch));
  const tin = sum(todayTx.filter((t) => t.kind === "in"), (t) => t.amount), tout = sum(todayTx.filter((t) => t.kind === "out"), (t) => t.amount);
  const multi = data.tr.branches.filter((b) => b.active).length > 1;
  const groups = multi && !branch ? [...data.tr.branches.filter((b) => boxes.some((x) => x.branch_id === b.id)),
    ...(boxes.some((x) => !data.tr.branches.some((b) => b.id === x.branch_id)) ? [{ id: "none", name: "من غير فرع" }] : [])] : [null];
  const inGroup = (b, g) => !g || (g.id === "none" ? !data.tr.branches.some((x) => x.id === b.branch_id) : b.branch_id === g.id);
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap gap-2 justify-between items-center">
        <BranchChips data={data} value={branch} onChange={setBranch} />
        <div className="flex flex-wrap gap-2">
          <button className={btnP} onClick={() => setModal({ t: "cash", kind: "out" })}><ArrowUpCircle size={18} />منصرف</button>
          <button className={btnS} onClick={() => setModal({ t: "cash", kind: "in" })}><ArrowDownCircle size={18} className="text-emerald-700" />وارد</button>
          <button className={btnS} onClick={() => setModal({ t: "transfer" })}><ArrowLeftRight size={18} />تحويل بين الخزن</button>
        </div>
      </div>
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
        <Stat icon={Wallet} label="إجمالي النقدية" value={loading ? "…" : money(sum(boxes, (b) => bal[b.id]))} color="green" />
        <Stat icon={ArrowDownCircle} label="وارد النهارده (من الخزنة)" value={money(tin)} color="blue" />
        <Stat icon={ArrowUpCircle} label="منصرف النهارده" value={money(tout)} color="red" />
        <Stat icon={HandCoins} label="عهدة مع المناديب" value={money(sum(Object.values(data.acc.repBal), (r) => r.custody))} sub="بتدخل الخزنة لما المندوب يورّد" color="stone" />
      </div>
      {groups.map((g) => (
        <div key={g?.id || "all"} className="space-y-2">
          {g && <h3 className="font-bold text-stone-700 flex items-center gap-2"><Building2 size={18} className="text-brand-700" />{g.name}</h3>}
          <div className="grid sm:grid-cols-2 lg:grid-cols-3 gap-3">
            {boxes.filter((b) => inGroup(b, g)).map((b) => { const I = KIND_ICON[b.kind] || Wallet; return (
              <div key={b.id} className={card + " flex flex-col gap-2"}>
                <div className="flex items-center gap-2"><span className="rounded-xl bg-brand-50 text-brand-700 p-2"><I size={20} /></span>
                  <div className="min-w-0"><div className="font-bold truncate">{b.name}</div><div className="text-xs text-stone-500">{KIND_NAME[b.kind]}{multi ? ` • ${bName(data, b.branch_id)}` : ""}</div></div></div>
                <div className={"text-2xl font-bold tabular-nums " + (N(bal[b.id]) < 0 ? "text-rose-700" : "text-stone-800")}>{loading ? "…" : money(bal[b.id])}</div>
                <div className="flex flex-wrap gap-1.5">
                  <button className={btnS + " !py-1 !px-2 text-sm"} onClick={() => setModal({ t: "cash", kind: "out", box: b.id })}><ArrowUpCircle size={15} />منصرف</button>
                  <button className={btnS + " !py-1 !px-2 text-sm"} onClick={() => setModal({ t: "cash", kind: "in", box: b.id })}><ArrowDownCircle size={15} />وارد</button>
                  <button className={btnS + " !py-1 !px-2 text-sm"} onClick={() => setModal({ t: "transfer", from: b.id })}><ArrowLeftRight size={15} />تحويل</button>
                  <button className={btnS + " !py-1 !px-2 text-sm"} onClick={() => setModal({ t: "book", box: b })}><FileText size={15} />الدفتر</button>
                </div>
              </div>); })}
          </div>
        </div>))}
      <div className="flex flex-wrap gap-2">
        <button className={btnS} onClick={() => setModal({ t: "box" })}><Plus size={16} />خزنة أو محفظة جديدة</button>
        <button className={btnS} onClick={() => setModal({ t: "cats" })}><Settings2 size={16} />أبواب الصرف والإيراد</button>
        <button className={btnS} onClick={() => go?.("tr_moves")}>كل الحركات</button>
      </div>
      <div className={card}>
        <h2 className={h2}><FileText size={20} className="text-brand-700" />حركات النهارده</h2>
        <TxTable data={data} act={act} helpers={helpers} rows={todayTx} />
      </div>
      {modal?.t === "cash" && <CashModal data={data} act={act} helpers={helpers} kind={modal.kind} box={modal.box} bal={bal} onClose={() => setModal(null)} />}
      {modal?.t === "transfer" && <TransferModal data={data} act={act} helpers={helpers} from={modal.from} bal={bal} onClose={() => setModal(null)} />}
      {modal?.t === "book" && <StatementModal title={`دفتر ${modal.box.name}`} accountId={modal.box.id} data={data} helpers={helpers} onClose={() => setModal(null)} />}
      {modal?.t === "box" && <BoxForm data={data} act={act} onClose={() => setModal(null)} />}
      {modal?.t === "cats" && <CategoriesModal data={data} act={act} helpers={helpers} onClose={() => setModal(null)} />}
    </div>
  );
}

function CashModal({ data, act, helpers, kind, box = "", bal, onClose }) {
  const out = kind === "out";
  const [f, setF] = useState({ date: today(), box: box || helpers.bySys.cash_main?.id || "", cat: "", amount: "", payee: "", note: "", rep: "" });
  const [busy, setBusy] = useState(false);
  const set = (k) => (v) => setF((o) => ({ ...o, [k]: v?.target ? v.target.value : v }));
  const cat = data.tr.cats.find((c) => c.id === f.cat);
  const over = out && helpers.byId[f.box]?.kind !== "bank" && N(f.amount) > N(bal[f.box]) + 0.004;
  const ok = f.box && f.cat && N(f.amount) > 0 && (!cat?.needsRep || f.rep) && !over;
  const save = async () => {
    setBusy(true);
    const r = await act.accRpc("record_cash", { p_kind: kind, p_date: f.date, p_box: f.box, p_category: f.cat, p_amount: N(f.amount),
      p_payee: f.payee || null, p_note: f.note || null, p_rep: cat?.needsRep ? f.rep : null }, out ? "اتسجل المنصرف ✔" : "اتسجل الوارد ✔");
    setBusy(false); if (r.ok) onClose();
  };
  return (
    <Modal title={out ? "منصرف من الخزنة" : "وارد للخزنة"} onClose={onClose}>
      <div className="grid grid-cols-2 gap-x-3">
        <Field label="التاريخ"><input id="cash-date" type="date" className={inp} value={f.date} onChange={set("date")} /></Field>
        <Field label={out ? "اتصرف من" : "دخل في"}><BoxSelect id="cash-box" boxes={helpers.boxes} value={f.box} onChange={set("box")} /></Field>
      </div>
      {f.box && <div className="text-xs text-stone-500 -mt-2 mb-3">الرصيد دلوقتي: {money(bal[f.box])}</div>}
      <Field label="البند"><CategorySelect id="cash-cat" cats={data.tr.cats} kind={kind} value={f.cat} onChange={set("cat")} /></Field>
      {cat?.needsRep && <Field label="العربية (المندوب)"><select id="cash-rep" className={inp} value={f.rep} onChange={set("rep")}>
        <option value="">— اختار —</option>{data.reps.map((r) => <option key={r.id} value={r.id}>{r.name}</option>)}</select></Field>}
      <Field label="المبلغ"><input id="cash-amount" type="number" min="0" step="0.5" inputMode="decimal" className={inp + " text-lg font-bold"} value={f.amount} onChange={set("amount")} /></Field>
      {over && <div className="text-sm text-rose-700 -mt-2 mb-3">المبلغ أكبر من رصيد الخزنة. لو الخزنة ليها رصيد قديم سجّله الأول «وارد ← رصيد أول المدة».</div>}
      <div className="grid grid-cols-2 gap-x-3">
        <Field label={out ? "اتصرف لمين" : "من مين"}><input id="cash-payee" className={inp} value={f.payee} onChange={set("payee")} placeholder="اختياري" /></Field>
        <Field label="ملاحظات"><input id="cash-note" className={inp} value={f.note} onChange={set("note")} placeholder="مثال: فاتورة رقم 5" /></Field>
      </div>
      <button className={btnP + " w-full"} disabled={busy || !ok} onClick={save}>{busy ? <Spin /> : <Save size={18} />}تسجيل</button>
    </Modal>
  );
}

function TransferModal({ data, act, helpers, from = "", bal, onClose }) {
  const [f, setF] = useState({ date: today(), from: from || "", to: "", amount: "", fee: "", note: "" });
  const [busy, setBusy] = useState(false);
  const set = (k) => (v) => setF((o) => ({ ...o, [k]: v?.target ? v.target.value : v }));
  const total = N(f.amount) + N(f.fee);
  const over = f.from && helpers.byId[f.from]?.kind !== "bank" && total > N(bal[f.from]) + 0.004;
  const ok = f.from && f.to && f.from !== f.to && N(f.amount) > 0 && !over;
  const save = async () => {
    setBusy(true);
    const r = await act.accRpc("transfer_cash", { p_date: f.date, p_from: f.from, p_to: f.to, p_amount: N(f.amount), p_fee: N(f.fee), p_note: f.note || null }, "اتسجل التحويل ✔");
    setBusy(false); if (r.ok) onClose();
  };
  return (
    <Modal title="تحويل بين الخزن" onClose={onClose}>
      <p className="text-sm text-stone-600 mb-3">مثلاً: تسليم نقدية الفرع للإدارة، أو تحويل من الخزنة لفودافون كاش، أو سحب من البنك.</p>
      <Field label="التاريخ"><input id="tr-date" type="date" className={inp} value={f.date} onChange={set("date")} /></Field>
      <div className="grid grid-cols-2 gap-x-3">
        <Field label="من"><BoxSelect id="tr-from" boxes={helpers.boxes} value={f.from} onChange={set("from")} /></Field>
        <Field label="إلى"><BoxSelect id="tr-to" boxes={helpers.boxes.filter((b) => b.id !== f.from)} value={f.to} onChange={set("to")} /></Field>
      </div>
      {f.from && <div className="text-xs text-stone-500 -mt-2 mb-3">رصيد «{helpers.byId[f.from]?.name}»: {money(bal[f.from])}</div>}
      <div className="grid grid-cols-2 gap-x-3">
        <Field label="المبلغ"><input id="tr-amount" type="number" min="0" step="0.5" inputMode="decimal" className={inp + " text-lg font-bold"} value={f.amount} onChange={set("amount")} /></Field>
        <Field label="عمولة التحويل (لو فيه)"><input id="tr-fee" type="number" min="0" step="0.5" inputMode="decimal" className={inp} value={f.fee} onChange={set("fee")} placeholder="0" /></Field>
      </div>
      {over && <div className="text-sm text-rose-700 -mt-2 mb-3">المبلغ والعمولة أكبر من رصيد الخزنة.</div>}
      <Field label="ملاحظات"><input id="tr-note" className={inp} value={f.note} onChange={set("note")} placeholder="مثال: تسليم صافي نقدية الهرم" /></Field>
      <button className={btnP + " w-full"} disabled={busy || !ok} onClick={save}>{busy ? <Spin /> : <ArrowLeftRight size={18} />}تسجيل التحويل</button>
    </Modal>
  );
}

function BoxForm({ data, act, onClose }) {
  const [f, setF] = useState({ name: "", kind: "cash", branch: data.tr.branches.find((b) => b.active)?.id || "" });
  const [busy, setBusy] = useState(false);
  return (
    <Modal title="خزنة أو محفظة جديدة" onClose={onClose}>
      <Field label="الاسم"><input id="box-name" className={inp} value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} placeholder="مثال: خزنة حلوان، فودافون كاش 2" /></Field>
      <Field label="النوع"><select id="box-kind" className={inp} value={f.kind} onChange={(e) => setF({ ...f, kind: e.target.value })}>
        <option value="cash">خزنة نقدية</option><option value="wallet">محفظة (فودافون كاش / إنستاباي)</option><option value="bank">حساب بنكي</option></select></Field>
      {data.tr.branches.length > 1 && <Field label="الفرع"><select id="box-branch" className={inp} value={f.branch} onChange={(e) => setF({ ...f, branch: e.target.value })}>
        {data.tr.branches.filter((b) => b.active).map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}</select></Field>}
      <button className={btnP + " w-full"} disabled={busy || !f.name.trim()} onClick={async () => { setBusy(true); const r = await act.accRpc("add_box", { p_name: f.name.trim(), p_kind: f.kind, p_branch: f.branch || null }, "اتضافت الخزنة ✔"); setBusy(false); if (r.ok) onClose(); }}>{busy ? <Spin /> : <Plus size={18} />}إضافة</button>
    </Modal>
  );
}

function CategoriesModal({ data, act, helpers, onClose }) {
  const [edit, setEdit] = useState(null);
  const [kind, setKind] = useState("out");
  const list = data.tr.cats.filter((c) => c.kind === kind);
  const groups = [...new Set(list.map((c) => c.grp))];
  return (
    <Modal title="أبواب الصرف والإيراد" onClose={onClose} wide>
      <p className="text-sm text-stone-600 mb-3">كل بند مربوط بحساب في دليل الحسابات، فالمصروف بيظهر في قائمة الدخل في مكانه الصح.</p>
      <div className="flex gap-2 mb-3">
        {[["out", "أبواب الصرف"], ["in", "أبواب الإيراد"]].map(([k, l]) => <button key={k} className={(kind === k ? btnP : btnS) + " !py-1.5"} onClick={() => setKind(k)}>{l}</button>)}
        <button className={btnS + " !py-1.5 mr-auto"} onClick={() => setEdit({ kind, grp: groups[0] || "", name: "", account_id: "", needs_rep: false, active: true })}><Plus size={16} />بند جديد</button>
      </div>
      {groups.map((g) => (
        <div key={g} className="mb-3">
          <div className="font-semibold text-stone-700 mb-1">{g}</div>
          <div className="flex flex-wrap gap-1.5">{list.filter((c) => c.grp === g).map((c) => (
            <button key={c.id} onClick={() => setEdit({ id: c.id, kind: c.kind, grp: c.grp, name: c.name, account_id: c.accountId, needs_rep: c.needsRep, active: c.active })}
              className={"px-2.5 py-1 rounded-full border text-sm flex items-center gap-1 " + (c.active ? "border-stone-300 hover:bg-stone-50" : "border-dashed border-stone-300 text-stone-400 line-through")}>
              {c.needsRep && <Car size={13} />}{c.name}<span className="text-[10px] text-stone-400">{helpers.byId[c.accountId]?.code}</span></button>))}</div>
        </div>))}
      {edit && <CategoryForm c={edit} groups={groups} act={act} helpers={helpers} onClose={() => setEdit(null)} />}
    </Modal>
  );
}
function CategoryForm({ c, groups, act, helpers, onClose }) {
  const [f, setF] = useState(c);
  const [busy, setBusy] = useState(false);
  const type = f.kind === "out" ? ["expense", "equity", "asset", "liability"] : ["revenue", "equity", "liability", "asset"];
  const ok = f.grp.trim() && f.name.trim() && f.account_id;
  return (
    <Modal title={c.id ? "تعديل بند" : "بند جديد"} onClose={onClose}>
      <Field label="المجموعة"><input id="cat-grp" list="cat-groups" className={inp} value={f.grp} onChange={(e) => setF({ ...f, grp: e.target.value })} placeholder="مثال: مصروفات سيارات" />
        <datalist id="cat-groups">{groups.map((g) => <option key={g} value={g} />)}</datalist></Field>
      <Field label="اسم البند"><input id="cat-name" className={inp} value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} placeholder="مثال: بنزين" /></Field>
      <Field label="يتقيّد على حساب"><AccountSelect id="cat-acc" helpers={helpers} value={f.account_id} onChange={(v) => setF({ ...f, account_id: v })}
        filter={(a) => !a.kind && !a.party && type.includes(a.type)} /></Field>
      {f.kind === "out" && <label className="flex items-center gap-2 mb-3 text-sm"><input type="checkbox" checked={f.needs_rep} onChange={(e) => setF({ ...f, needs_rep: e.target.checked })} />لازم أختار العربية (مصروفات العربيات)</label>}
      {c.id && <label className="flex items-center gap-2 mb-3 text-sm"><input type="checkbox" checked={f.active} onChange={(e) => setF({ ...f, active: e.target.checked })} />البند شغال</label>}
      <button className={btnP + " w-full"} disabled={busy || !ok} onClick={async () => {
        setBusy(true);
        const r = await act.accSave("cash_categories", { ...(c.id ? { id: c.id } : {}), kind: f.kind, grp: f.grp.trim(), name: f.name.trim(), account_id: f.account_id, needs_rep: !!f.needs_rep, active: !!f.active }, "اتحفظ البند ✔");
        setBusy(false); if (r.ok) onClose();
      }}>{busy ? <Spin /> : <Save size={18} />}حفظ</button>
    </Modal>
  );
}

/* ---------------- جدول الحركات ---------------- */
function TxTable({ data, act, helpers, rows }) {
  const [voiding, setVoiding] = useState(null);
  const cat = (id) => data.tr.cats.find((c) => c.id === id);
  if (!rows.length) return <Empty text="مفيش حركات" />;
  return (
    <div className="overflow-x-auto">
      <table className="w-full text-sm">
        <thead><tr>{["#", "التاريخ", "الخزنة", "البند / البيان", "وارد", "منصرف", ""].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
        <tbody>{rows.map((t) => { const c = cat(t.categoryId); return (
          <tr key={t.id} className={"border-t " + (t.voided ? "opacity-50 line-through" : "")}>
            <td className={td + " font-mono text-xs"}>{t.no}</td>
            <td className={td}>{t.date}</td>
            <td className={td}>{helpers.byId[t.boxId]?.name}{t.kind === "transfer" && <> ← {helpers.byId[t.boxTo]?.name}</>}</td>
            <td className={td + " !whitespace-normal min-w-[200px]"}>
              {t.kind === "transfer" ? <b>تحويل</b> : <><b>{c?.grp}</b> — {c?.name}</>}
              {t.repId && <span className="text-xs text-stone-500"> • {data.reps.find((r) => r.id === t.repId)?.name}</span>}
              {t.payee && <span className="text-xs text-stone-500"> • {t.payee}</span>}
              {t.note && <div className="text-xs text-stone-500">{t.note}</div>}
              {t.fee > 0 && <div className="text-xs text-stone-500">عمولة تحويل {money(t.fee)}</div>}
              {t.voided && <div className="text-xs text-rose-700 no-underline">اتلغت: {t.voidReason}</div>}
            </td>
            <td className={td + " text-emerald-700 tabular-nums"}>{t.kind === "in" ? money(t.amount) : t.kind === "transfer" ? money(t.amount) : ""}</td>
            <td className={td + " text-rose-700 tabular-nums"}>{t.kind === "out" ? money(t.amount) : t.kind === "transfer" ? money(t.amount + t.fee) : ""}</td>
            <td className={td}>{!t.voided && <button className="text-stone-400 hover:text-rose-600" title="إلغاء الحركة" aria-label="إلغاء الحركة" onClick={() => setVoiding(t)}><RotateCcw size={16} /></button>}</td>
          </tr>); })}</tbody>
      </table>
      {voiding && <VoidModal title={`إلغاء حركة #${voiding.no}`} onClose={() => setVoiding(null)}
        onVoid={(reason) => act.accRpc("void_cash", { p_id: voiding.id, p_reason: reason }, "اتلغت الحركة بقيد عكسي")} />}
    </div>
  );
}
function VoidModal({ title, onVoid, onClose }) {
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  return (
    <Modal title={title} onClose={onClose}>
      <p className="text-sm text-stone-600 mb-3">الحركة مش بتتمسح: بيتعمل قيد عكسي، والاتنين بيفضلوا ظاهرين في الدفتر.</p>
      <Field label="سبب الإلغاء"><input id="void-reason" className={inp} value={reason} onChange={(e) => setReason(e.target.value)} /></Field>
      <button className={btnP + " w-full !bg-rose-600 hover:!bg-rose-700"} disabled={busy || !reason.trim()} onClick={async () => { setBusy(true); const r = await onVoid(reason.trim()); setBusy(false); if (r.ok) onClose(); }}>{busy ? <Spin /> : <RotateCcw size={18} />}إلغاء</button>
    </Modal>
  );
}

/* ---------------- كل الحركات ---------------- */
function Moves({ data, act, helpers }) {
  const [range, setRange] = useState([monthStart(), today()]);
  const [branch, setBranch] = useState("");
  const [box, setBox] = useState("");
  const [kind, setKind] = useState("");
  const [q, setQ] = useState("");
  const cat = (id) => data.tr.cats.find((c) => c.id === id);
  const rows = data.tr.tx.filter((t) => t.date >= range[0] && t.date <= range[1] && (!branch || t.branchId === branch)
    && (!box || t.boxId === box || t.boxTo === box) && (!kind || t.kind === kind)
    && (!q || [cat(t.categoryId)?.grp, cat(t.categoryId)?.name, t.payee, t.note].join(" ").includes(q.trim())));
  const live = rows.filter((t) => !t.voided);
  const exportCSV = () => downloadCSV("حركة الخزنة", ["#", "التاريخ", "النوع", "الخزنة", "إلى", "المجموعة", "البند", "العربية", "لمين/من مين", "ملاحظات", "المبلغ", "عمولة", "ملغية"],
    rows.map((t) => [t.no, t.date, { in: "وارد", out: "منصرف", transfer: "تحويل" }[t.kind], helpers.byId[t.boxId]?.name, helpers.byId[t.boxTo]?.name || "", cat(t.categoryId)?.grp || "",
      cat(t.categoryId)?.name || "", data.reps.find((r) => r.id === t.repId)?.name || "", t.payee, t.note, t.amount, t.fee, t.voided ? "نعم" : ""]));
  return (
    <div className="space-y-4">
      <div className={card + " space-y-3"}>
        <PeriodPicker from={range[0]} to={range[1]} onChange={(a, b) => setRange([a, b])} />
        <BranchChips data={data} value={branch} onChange={setBranch} />
        <div className="flex flex-wrap gap-2 items-center">
          <select className={inpAuto} value={box} onChange={(e) => setBox(e.target.value)} aria-label="الخزنة"><option value="">كل الخزن</option>{helpers.boxes.map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}</select>
          <select className={inpAuto} value={kind} onChange={(e) => setKind(e.target.value)} aria-label="النوع"><option value="">وارد ومنصرف وتحويل</option><option value="in">وارد</option><option value="out">منصرف</option><option value="transfer">تحويلات</option></select>
          <div className="relative"><Search size={16} className="absolute right-3 top-3 text-stone-400" /><input className={inpAuto + " pr-9"} placeholder="بحث في البند أو الملاحظات" value={q} onChange={(e) => setQ(e.target.value)} /></div>
          <button className={btnS + " mr-auto"} onClick={exportCSV}><Download size={16} />Excel</button>
        </div>
      </div>
      <div className="grid grid-cols-3 gap-3">
        <Stat icon={ArrowDownCircle} label="وارد" value={money(sum(live.filter((t) => t.kind === "in"), (t) => t.amount))} color="green" />
        <Stat icon={ArrowUpCircle} label="منصرف" value={money(sum(live.filter((t) => t.kind === "out"), (t) => t.amount))} color="red" />
        <Stat icon={ArrowLeftRight} label="تحويلات" value={money(sum(live.filter((t) => t.kind === "transfer"), (t) => t.amount))} color="stone" />
      </div>
      <div className={card}><TxTable data={data} act={act} helpers={helpers} rows={rows} /></div>
      <p className="text-xs text-stone-500">التحصيل من العملاء وتوريد المناديب والسلف والمرتبات بتظهر في «الدفتر» بتاع كل خزنة.</p>
    </div>
  );
}

/* ---------------- تقرير المصروفات ---------------- */
function ExpenseReport({ data, helpers }) {
  const [range, setRange] = useState([monthStart(), today()]);
  const [branch, setBranch] = useState("");
  const rows = data.tr.tx.filter((t) => t.kind === "out" && !t.voided && t.date >= range[0] && t.date <= range[1] && (!branch || t.branchId === branch));
  const cats = data.tr.cats;
  const byCat = {}; rows.forEach((t) => { byCat[t.categoryId] = N(byCat[t.categoryId]) + t.amount; });
  const groups = [...new Set(cats.filter((c) => byCat[c.id]).map((c) => c.grp))].map((g) => ({ g, items: cats.filter((c) => c.grp === g && byCat[c.id]), total: sum(cats.filter((c) => c.grp === g), (c) => byCat[c.id]) })).sort((a, b) => b.total - a.total);
  const total = sum(rows, (t) => t.amount);
  // مصروفات العربيات لكل مندوب
  const carCats = cats.filter((c) => c.needsRep);
  const cars = data.reps.map((r) => ({ r, by: Object.fromEntries(carCats.map((c) => [c.id, sum(rows.filter((t) => t.repId === r.id && t.categoryId === c.id), (t) => t.amount)])) }))
    .map((x) => ({ ...x, total: sum(Object.values(x.by), (v) => v) })).filter((x) => x.total > 0).sort((a, b) => b.total - a.total);
  const usedCarCats = carCats.filter((c) => cars.some((x) => x.by[c.id] > 0));
  const exportCSV = () => downloadCSV("تقرير المصروفات", ["المجموعة", "البند", "المبلغ", "النسبة"],
    groups.flatMap((g) => g.items.map((c) => [g.g, c.name, byCat[c.id], total ? Math.round((byCat[c.id] / total) * 1000) / 10 + "%" : ""])));
  return (
    <div className="space-y-4">
      <div className={card + " space-y-3"}>
        <PeriodPicker from={range[0]} to={range[1]} onChange={(a, b) => setRange([a, b])} />
        <div className="flex flex-wrap gap-2 justify-between"><BranchChips data={data} value={branch} onChange={setBranch} /><button className={btnS} onClick={exportCSV}><Download size={16} />Excel</button></div>
      </div>
      <div className="grid lg:grid-cols-2 gap-4">
        <div className={card}>
          <h2 className={h2}><Banknote size={20} className="text-brand-700" />المصروفات بالبنود<span className="mr-auto text-base tabular-nums">{money(total)}</span></h2>
          {groups.length === 0 ? <Empty text="مفيش مصروفات في الفترة دي" /> : groups.map(({ g, items, total: gt }) => (
            <div key={g} className="mb-3">
              <div className="flex justify-between font-semibold border-b pb-1 mb-1"><span>{g}</span><span className="tabular-nums">{money(gt)} <span className="text-xs text-stone-500">({nf(total ? (gt / total) * 100 : 0, 1)}%)</span></span></div>
              {items.map((c) => (
                <div key={c.id} className="flex items-center gap-2 py-0.5 text-sm">
                  <span className="w-28 shrink-0 truncate">{c.name}</span>
                  <div className="flex-1 bg-stone-100 rounded h-2"><div className="bg-brand-600 h-2 rounded" style={{ width: `${Math.max(2, (byCat[c.id] / gt) * 100)}%` }} /></div>
                  <span className="tabular-nums w-28 text-left">{money(byCat[c.id])}</span>
                </div>))}
            </div>))}
          <p className="text-xs text-stone-500">ده المصروف المدفوع من الخزن. المرتبات والعمولات وتكلفة البضاعة بتظهر في «القوائم المالية».</p>
        </div>
        <div className={card}>
          <h2 className={h2}><Car size={20} className="text-brand-700" />مصروفات العربيات</h2>
          {cars.length === 0 ? <Empty text="مفيش مصروفات عربيات في الفترة دي" /> : (
            <div className="overflow-x-auto"><table className="w-full text-sm">
              <thead><tr><th className={th}>العربية</th>{usedCarCats.map((c) => <th key={c.id} className={th}>{c.name}</th>)}<th className={th}>الإجمالي</th></tr></thead>
              <tbody>{cars.map(({ r, by, total: t }) => (
                <tr key={r.id} className="border-t"><td className={td + " font-semibold"}>{r.name}</td>{usedCarCats.map((c) => <td key={c.id} className={td + " tabular-nums"}>{by[c.id] ? money(by[c.id]) : "—"}</td>)}<td className={td + " font-bold tabular-nums"}>{money(t)}</td></tr>))}</tbody>
            </table></div>)}
        </div>
      </div>
    </div>
  );
}

/* ---------------- الموظفين والسلف ---------------- */
function Staff({ data, act, helpers }) {
  const [branch, setBranch] = useState("");
  const [modal, setModal] = useState(null);
  const [showOff, setShowOff] = useState(false);
  const emps = data.tr.employees.filter((e) => (showOff || e.active) && (!branch || e.branchId === branch));
  const bal = (e) => data.tr.empBal[e.id] || { adv: 0, comm: 0 };
  const advRows = data.tr.advances.slice(0, 60);
  const exportCSV = () => downloadCSV("الموظفين", ["الاسم", "الوظيفة", "الفرع", "المرتب", "السلف اللي عليه", "عمولة مستحقة"],
    emps.map((e) => [e.name, e.job, bName(data, e.branchId), e.salary, bal(e).adv, bal(e).comm]));
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap gap-2 justify-between items-center">
        <BranchChips data={data} value={branch} onChange={setBranch} />
        <div className="flex flex-wrap gap-2">
          <button className={btnP} onClick={() => setModal({ t: "adv" })}><HandCoins size={18} />سلفة</button>
          <button className={btnS} onClick={() => setModal({ t: "emp", e: null })}><Plus size={16} />موظف جديد</button>
          <button className={btnS} onClick={exportCSV}><Download size={16} />Excel</button>
        </div>
      </div>
      <div className="grid grid-cols-2 lg:grid-cols-3 gap-3">
        <Stat icon={Users} label="الموظفين" value={nf(emps.filter((e) => e.active).length)} color="stone" />
        <Stat icon={Banknote} label="إجمالي المرتبات الشهرية" value={money(sum(emps.filter((e) => e.active), (e) => e.salary))} color="amber" />
        <Stat icon={HandCoins} label="سلف على الموظفين" value={money(sum(emps, (e) => bal(e).adv))} color="red" />
      </div>
      <div className={card}>
        <div className="overflow-x-auto"><table className="w-full text-sm">
          <thead><tr>{["الاسم", "الوظيفة", ...(data.tr.branches.length > 1 ? ["الفرع"] : []), "المرتب", "السلف اللي عليه", "عمولة مستحقة", ""].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
          <tbody>{emps.map((e) => (
            <tr key={e.id} className={"border-t " + (e.active ? "" : "opacity-50")}>
              <td className={td + " font-semibold"}>{e.name}{e.profileId && <span className="text-[10px] bg-sky-100 text-sky-800 rounded px-1.5 mr-1">ليه حساب</span>}</td>
              <td className={td}>{e.job || "—"}</td>
              {data.tr.branches.length > 1 && <td className={td}>{bName(data, e.branchId)}</td>}
              <td className={td + " tabular-nums"}>{e.salary ? money(e.salary) : <span className="text-brand-700 text-xs">اكتب المرتب</span>}</td>
              <td className={td + " tabular-nums " + (bal(e).adv > 0 ? "text-rose-700 font-semibold" : "")}>{bal(e).adv ? money(bal(e).adv) : "—"}</td>
              <td className={td + " tabular-nums"}>{bal(e).comm ? money(bal(e).comm) : "—"}</td>
              <td className={td}><div className="flex gap-1">
                <button className={btnS + " !py-1 !px-2 text-sm"} onClick={() => setModal({ t: "adv", emp: e.id })}><HandCoins size={15} />سلفة</button>
                <button className={btnS + " !py-1 !px-2 text-sm"} onClick={() => setModal({ t: "st", e })}><FileText size={15} />كشف</button>
                <button className={btnS + " !py-1 !px-2 text-sm"} aria-label="تعديل" title="تعديل" onClick={() => setModal({ t: "emp", e })}><Pencil size={15} /></button>
              </div></td>
            </tr>))}</tbody>
        </table></div>
        {emps.length === 0 && <Empty text="مفيش موظفين" />}
        <label className="flex items-center gap-2 mt-3 text-sm text-stone-600"><input type="checkbox" checked={showOff} onChange={(e) => setShowOff(e.target.checked)} />اعرض الموظفين اللي سابوا الشغل</label>
      </div>
      <div className={card}>
        <h2 className={h2}><HandCoins size={20} className="text-brand-700" />آخر السلف</h2>
        {advRows.length === 0 ? <Empty text="مفيش سلف" /> : <div className="overflow-x-auto"><table className="w-full text-sm">
          <thead><tr>{["#", "التاريخ", "الموظف", "النوع", "من", "المبلغ", "ملاحظات", ""].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
          <tbody>{advRows.map((a) => (
            <tr key={a.id} className={"border-t " + (a.voided ? "opacity-50 line-through" : "")}>
              <td className={td + " font-mono text-xs"}>{a.no}</td><td className={td}>{a.date}</td>
              <td className={td}>{data.tr.employees.find((e) => e.id === a.employeeId)?.name}</td>
              <td className={td}>{ADV_KIND[a.kind]}</td>
              <td className={td}>{a.boxId ? helpers.byId[a.boxId]?.name : "عهدة المندوب"}</td>
              <td className={td + " tabular-nums font-semibold"}>{money(a.amount)}</td>
              <td className={td + " !whitespace-normal"}>{a.note}{a.voided && <div className="text-xs text-rose-700">اتلغت: {a.voidReason}</div>}</td>
              <td className={td}>{!a.voided && <button className="text-stone-400 hover:text-rose-600" title="إلغاء السلفة" aria-label="إلغاء السلفة" onClick={() => setModal({ t: "voidAdv", a })}><RotateCcw size={16} /></button>}</td>
            </tr>))}</tbody>
        </table></div>}
      </div>
      {modal?.t === "adv" && <AdvanceModal data={data} act={act} helpers={helpers} emp={modal.emp} onClose={() => setModal(null)} />}
      {modal?.t === "emp" && <EmployeeForm data={data} act={act} e={modal.e} onClose={() => setModal(null)} />}
      {modal?.t === "st" && <StatementModal title={`كشف سلف ${modal.e.name}`} sys="emp_adv" accountId={helpers.bySys.emp_adv?.id} party={modal.e.id} data={data} helpers={helpers} onClose={() => setModal(null)} />}
      {modal?.t === "voidAdv" && <VoidModal title={`إلغاء سلفة #${modal.a.no}`} onClose={() => setModal(null)} onVoid={(r) => act.accRpc("void_advance", { p_id: modal.a.id, p_reason: r }, "اتلغت السلفة")} />}
    </div>
  );
}

function EmployeeForm({ data, act, e, onClose }) {
  const [f, setF] = useState({ name: e?.name || "", job: e?.job || "", phone: e?.phone || "", branch: e?.branchId || data.tr.branches.find((b) => b.active)?.id || "",
    salary: e?.salary || "", active: e ? e.active : true, notes: e?.notes || "" });
  const [busy, setBusy] = useState(false);
  const set = (k) => (v) => setF((o) => ({ ...o, [k]: v?.target ? (v.target.type === "checkbox" ? v.target.checked : v.target.value) : v }));
  const linked = !!e?.profileId;
  return (
    <Modal title={e ? `تعديل ${e.name}` : "موظف جديد"} onClose={onClose}>
      {linked && <p className="text-sm text-stone-600 mb-3">الموظف ده ليه حساب دخول، فاسمه وحالته بيتغيروا من شاشة «الموظفين» في الإعدادات. هنا بتظبط المرتب والوظيفة والفرع.</p>}
      <Field label="الاسم"><input id="emp-name" className={inp} value={f.name} onChange={set("name")} disabled={linked} /></Field>
      <div className="grid grid-cols-2 gap-x-3">
        <Field label="الوظيفة"><input id="emp-job" className={inp} value={f.job} onChange={set("job")} placeholder="مثال: سواق" /></Field>
        <Field label="الموبايل"><input id="emp-phone" className={inp} dir="ltr" value={f.phone} onChange={set("phone")} /></Field>
        <Field label="المرتب الشهري"><input id="emp-salary" type="number" min="0" step="50" inputMode="decimal" className={inp} value={f.salary} onChange={set("salary")} /></Field>
        {data.tr.branches.length > 1 ? <Field label="الفرع"><select id="emp-branch" className={inp} value={f.branch} onChange={set("branch")}>
          {data.tr.branches.filter((b) => b.active || b.id === f.branch).map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}</select></Field> : <div />}
      </div>
      <Field label="ملاحظات"><input id="emp-notes" className={inp} value={f.notes} onChange={set("notes")} /></Field>
      {!linked && e && <label className="flex items-center gap-2 mb-3 text-sm"><input type="checkbox" checked={f.active} onChange={set("active")} />لسه شغال</label>}
      <button className={btnP + " w-full"} disabled={busy || !f.name.trim()} onClick={async () => {
        setBusy(true);
        const r = await act.accRpc("save_employee", { p_id: e?.id || null, p_name: f.name.trim(), p_job: f.job, p_phone: f.phone, p_branch: f.branch || null, p_salary: N(f.salary), p_active: f.active, p_notes: f.notes }, "اتحفظ ✔");
        setBusy(false); if (r.ok) onClose();
      }}>{busy ? <Spin /> : <Save size={18} />}حفظ</button>
    </Modal>
  );
}

function AdvanceModal({ data, act, helpers, emp = "", onClose }) {
  const voda = helpers.bySys.vodafone?.id;
  const [f, setF] = useState({ emp, kind: "cash", box: helpers.bySys.cash_main?.id || "", amount: "", date: today(), note: "" });
  const [busy, setBusy] = useState(false);
  const e = data.tr.employees.find((x) => x.id === f.emp);
  const isRep = e?.profileId && data.reps.some((r) => r.id === e.profileId);
  const fromCustody = f.kind === "in_kind" || f.kind === "shortage";
  const custody = isRep ? N(data.acc.repBal[e.profileId]?.custody) : 0;
  const pickKind = (k) => setF((o) => ({ ...o, kind: k, box: k === "vodafone" && voda ? voda : k === "cash" ? helpers.bySys.cash_main?.id || o.box : o.box }));
  const ok = f.emp && N(f.amount) > 0 && (fromCustody ? isRep && N(f.amount) <= custody + 0.004 : f.box);
  const save = async () => {
    setBusy(true);
    const r = await act.accRpc("give_advance", { p_emp: f.emp, p_amount: N(f.amount), p_kind: f.kind, p_box: fromCustody ? null : f.box, p_date: f.date, p_note: f.note || null }, "اتسجلت السلفة ✔");
    setBusy(false); if (r.ok) onClose();
  };
  const kinds = [["cash", "نقدي من الخزنة"], ["vodafone", "فودافون كاش"], ...(isRep ? [["in_kind", "عينية (من عهدته)"], ["shortage", "تسوية عجز"]] : [])];
  return (
    <Modal title="سلفة لموظف" onClose={onClose}>
      <Field label="الموظف"><select id="adv-emp" className={inp} value={f.emp} onChange={(x) => setF({ ...f, emp: x.target.value, kind: "cash" })}>
        <option value="">— اختار الموظف —</option>{data.tr.employees.filter((x) => x.active).map((x) => <option key={x.id} value={x.id}>{x.name}{x.job ? ` — ${x.job}` : ""}</option>)}</select></Field>
      {e && <div className="text-xs text-stone-500 -mt-2 mb-3">عليه سلف دلوقتي: {money(data.tr.empBal[e.id]?.adv)}{e.salary ? ` • مرتبه ${money(e.salary)}` : ""}</div>}
      <div className="flex flex-wrap gap-2 mb-3">{kinds.map(([k, l]) => <button key={k} className={(f.kind === k ? btnP : btnS) + " !py-1.5 text-sm"} onClick={() => pickKind(k)}>{l}</button>)}</div>
      {fromCustody
        ? <p className="text-sm bg-brand-50 rounded-lg p-2 mb-3">{f.kind === "in_kind" ? "المندوب أخد بضاعة أو فلوس من اللي معاه:" : "العجز اللي على المندوب بيتحول لسلفة تتخصم من مرتبه:"} المبلغ بيتخصم من عهدته ({money(custody)}) ويتسجل سلفة عليه.</p>
        : <Field label="اتصرفت من"><BoxSelect id="adv-box" boxes={helpers.boxes} value={f.box} onChange={(v) => setF({ ...f, box: v })} /></Field>}
      <div className="grid grid-cols-2 gap-x-3">
        <Field label="المبلغ"><input id="adv-amount" type="number" min="0" step="50" inputMode="decimal" className={inp + " text-lg font-bold"} value={f.amount} onChange={(x) => setF({ ...f, amount: x.target.value })} /></Field>
        <Field label="التاريخ"><input id="adv-date" type="date" className={inp} value={f.date} onChange={(x) => setF({ ...f, date: x.target.value })} /></Field>
      </div>
      <Field label="ملاحظات"><input id="adv-note" className={inp} value={f.note} onChange={(x) => setF({ ...f, note: x.target.value })} /></Field>
      <button className={btnP + " w-full"} disabled={busy || !ok} onClick={save}>{busy ? <Spin /> : <Save size={18} />}تسجيل السلفة</button>
    </Modal>
  );
}

/* ---------------- المرتبات ---------------- */
function Payroll({ data, act, helpers }) {
  const [month, setMonth] = useState(monthStart().slice(0, 7));
  const [branch, setBranch] = useState("");
  const [box, setBox] = useState(helpers.bySys.cash_main?.id || "");
  const [edits, setEdits] = useState({});
  const [busy, setBusy] = useState("");
  const [voiding, setVoiding] = useState(null);
  const m = month + "-01";
  // خصم الغياب والتأخير من الحضور (لو ملف 15 اتشغل)
  const att = useAsync(() => (data.dailyReady ? rpcData("attendance_summary", { p_month: m }) : Promise.resolve([])), [m, data.dailyReady]);
  const attBy = Object.fromEntries((att.data || []).map((r) => [r.employee_id, r]));
  const paid = Object.fromEntries(data.tr.payroll.filter((p) => p.month === m && !p.voided).map((p) => [p.employeeId, p]));
  const emps = data.tr.employees.filter((e) => (e.active || paid[e.id]) && (!branch || e.branchId === branch));
  const row = (e) => {
    const b = data.tr.empBal[e.id] || { adv: 0, comm: 0 };
    const d = { gross: e.salary, bonus: 0, commission: b.comm, adv: Math.min(b.adv, e.salary + b.comm), penalty: N(attBy[e.id]?.deduction), ...edits[e.id] };
    return { ...d, net: N(d.gross) + N(d.bonus) + N(d.commission) - N(d.adv) - N(d.penalty), b };
  };
  const setE = (id, k, v) => setEdits((o) => ({ ...o, [id]: { ...o[id], [k]: v } }));
  const pay = async (e) => {
    const r = row(e); setBusy(e.id);
    const res = await act.accRpc("pay_salary", { p_emp: e.id, p_month: m, p_gross: N(r.gross), p_bonus: N(r.bonus), p_commission: N(r.commission),
      p_adv_deduct: N(r.adv), p_penalty: N(r.penalty), p_box: box || null, p_date: today(), p_note: null }, `اتصرف مرتب ${e.name} ✔`);
    setBusy(""); if (res.ok) setEdits((o) => { const x = { ...o }; delete x[e.id]; return x; });
  };
  const unpaid = emps.filter((e) => !paid[e.id]);
  const totals = { net: sum(unpaid, (e) => row(e).net), paid: sum(Object.values(paid).filter((p) => emps.some((e) => e.id === p.employeeId)), (p) => p.net) };
  const exportCSV = () => downloadCSV(`مرتبات ${month}`, ["الاسم", "الوظيفة", "المرتب", "مكافأة", "عمولة", "خصم سلف", "جزاءات", "الصافي", "الحالة"],
    emps.map((e) => { const p = paid[e.id]; const r = p ? { gross: p.gross, bonus: p.bonus, commission: p.commission, adv: p.advDeduct, penalty: p.penalty, net: p.net } : row(e);
      return [e.name, e.job, r.gross, r.bonus, r.commission, r.adv, r.penalty, r.net, p ? "اتصرف" : "لسه"]; }));
  const num = (e, k, v) => <input type="number" min="0" step="50" inputMode="decimal" aria-label={k} className="w-24 border border-stone-300 rounded px-2 py-1 tabular-nums" value={v} onChange={(x) => setE(e.id, k, x.target.value)} />;
  return (
    <div className="space-y-4">
      <div className={card + " flex flex-wrap gap-3 items-end"}>
        <Field label="الشهر"><input id="pay-month" type="month" className={inpAuto} value={month} onChange={(e) => e.target.value && setMonth(e.target.value)} /></Field>
        <Field label="هتصرف من"><BoxSelect id="pay-box" boxes={helpers.boxes} value={box} onChange={setBox} /></Field>
        <div className="mb-3"><BranchChips data={data} value={branch} onChange={setBranch} /></div>
        <button className={btnS + " mb-3 mr-auto"} onClick={exportCSV}><Download size={16} />Excel</button>
      </div>
      <div className="grid grid-cols-2 gap-3">
        <Stat icon={Banknote} label={`لسه هيتصرف — ${monthLabel(m)}`} value={money(totals.net)} sub={`${nf(unpaid.length)} موظف`} color="amber" />
        <Stat icon={CheckCircle} label="اتصرف" value={money(totals.paid)} sub={`${nf(emps.length - unpaid.length)} موظف`} color="green" />
      </div>
      <div className={card}>
        <div className="overflow-x-auto"><table className="w-full text-sm">
          <thead><tr>{["الموظف", "المرتب", "مكافأة", "عمولة", "خصم سلف", "جزاءات", "الصافي", ""].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
          <tbody>{emps.map((e) => { const p = paid[e.id]; const r = row(e); return p ? (
            <tr key={e.id} className="border-t bg-emerald-50/50">
              <td className={td + " font-semibold"}>{e.name}<div className="text-xs text-stone-500">{e.job}</div></td>
              <td className={td}>{money(p.gross)}</td><td className={td}>{p.bonus ? money(p.bonus) : "—"}</td><td className={td}>{p.commission ? money(p.commission) : "—"}</td>
              <td className={td}>{p.advDeduct ? money(p.advDeduct) : "—"}</td><td className={td}>{p.penalty ? money(p.penalty) : "—"}</td>
              <td className={td + " font-bold"}>{money(p.net)}</td>
              <td className={td}><span className="text-emerald-700 text-xs font-semibold flex items-center gap-1"><CheckCircle size={14} />اتصرف {p.date}</span>
                <button className="text-xs text-stone-500 hover:text-rose-600 underline" onClick={() => setVoiding(p)}>إلغاء</button></td>
            </tr>) : (
            <tr key={e.id} className="border-t">
              <td className={td + " font-semibold"}>{e.name}<div className="text-xs text-stone-500">{e.job}{r.b.adv > 0 ? ` • سلف ${money(r.b.adv)}` : ""}</div>
                {attBy[e.id] && (attBy[e.id].absent > 0 || attBy[e.id].late_days > 0) && <div className="text-[11px] text-rose-700 font-normal">غياب {nf(attBy[e.id].absent)} • تأخير {nf(attBy[e.id].late_days)} يوم</div>}</td>
              <td className={td}>{num(e, "gross", r.gross)}</td><td className={td}>{num(e, "bonus", r.bonus)}</td>
              <td className={td}>{r.b.comm > 0 || N(r.commission) > 0 ? num(e, "commission", r.commission) : "—"}</td>
              <td className={td}>{r.b.adv > 0 || N(r.adv) > 0 ? num(e, "adv", r.adv) : "—"}</td><td className={td}>{num(e, "penalty", r.penalty)}</td>
              <td className={td + " font-bold tabular-nums " + (r.net < 0 ? "text-rose-700" : "")}>{money(r.net)}</td>
              <td className={td}><button className={btnP + " !py-1 !px-3 text-sm"} disabled={busy === e.id || r.net < 0 || N(r.gross) + N(r.bonus) + N(r.commission) <= 0 || (r.net > 0 && !box)} onClick={() => pay(e)}>
                {busy === e.id ? <Spin /> : <Banknote size={15} />}صرف</button></td>
            </tr>); })}</tbody>
        </table></div>
        {emps.length === 0 && <Empty text="مفيش موظفين. ضيف الموظفين ومرتباتهم من «الموظفين والسلف»" />}
        <p className="text-xs text-stone-500 mt-3">خصم السلف بيتحط تلقائي بكل السلف اللي على الموظف، وتقدر تغيّره. العمولة هي عمولة المندوب المستحقة لحد النهارده.</p>
      </div>
      {voiding && <VoidModal title={`إلغاء مرتب ${data.tr.employees.find((e) => e.id === voiding.employeeId)?.name}`} onClose={() => setVoiding(null)}
        onVoid={(r) => act.accRpc("void_salary", { p_id: voiding.id, p_reason: r }, "اتلغى المرتب")} />}
    </div>
  );
}

/* ---------------- الفروع ---------------- */
function Branches({ data, act, helpers }) {
  const [range, setRange] = useState([monthStart(), today()]);
  const [modal, setModal] = useState(null);
  const s = useAsync(() => rpcData("branch_summary", { p_from: range[0], p_to: range[1] }), [data, range[0], range[1]]);
  const isAdmin = data.me?.role === "admin";
  const sm = Object.fromEntries((s.data || []).map((r) => [r.branch_id, r]));
  const brs = data.tr.branches;
  const assign = (kind, id, branch) => act.accRpc("set_branch", { p_kind: kind, p_id: id, p_branch: branch }, "اتنقل ✔");
  const Pick = ({ kind, id, value }) => (
    <select className="border border-stone-300 rounded px-2 py-1 text-sm" value={value || ""} disabled={!isAdmin} onChange={(e) => assign(kind, id, e.target.value)} aria-label="الفرع">
      {!value && <option value="">—</option>}{brs.filter((b) => b.active || b.id === value).map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}</select>);
  const staff = [...data.reps, ...(data.keepers || []), ...(data.accountants || []), ...(data.callcenters || [])];
  return (
    <div className="space-y-4">
      <div className={card + " space-y-3"}>
        <div className="flex flex-wrap gap-2 justify-between items-center">
          <PeriodPicker from={range[0]} to={range[1]} onChange={(a, b) => setRange([a, b])} />
          {isAdmin && <button className={btnP} onClick={() => setModal({ id: null, name: "", active: true })}><Plus size={18} />فرع جديد</button>}
        </div>
      </div>
      {s.error && <ErrBox text={s.error} />}
      <div className="grid md:grid-cols-2 gap-4">
        {brs.map((b) => { const r = sm[b.id] || {}; const profit = N(r.sales) - N(r.cogs) - N(r.expenses) + N(r.other_income); return (
          <div key={b.id} className={card + (b.active ? "" : " opacity-60")}>
            <h2 className={h2}><Building2 size={20} className="text-brand-700" />{b.name}{!b.active && <span className="text-xs bg-stone-200 rounded px-2">مقفول</span>}
              {isAdmin && <button className="mr-auto text-stone-400 hover:text-stone-700" aria-label="تعديل الفرع" title="تعديل الفرع" onClick={() => setModal({ id: b.id, name: b.name, active: b.active })}><Pencil size={16} /></button>}</h2>
            {s.loading ? <Spin /> : <div className="grid grid-cols-[1fr_auto] gap-x-4 gap-y-1 text-sm">
              <span>المبيعات (صافي بعد الخصم)</span><b className="tabular-nums">{money(r.sales)}</b>
              <span>عدد الفواتير</span><b>{nf(r.invoices)}</b>
              <span>التحصيل</span><b className="tabular-nums">{money(r.collected)}</b>
              <span>تكلفة البضاعة</span><b className="tabular-nums">{money(r.cogs)}</b>
              <span>المصروفات (شاملة المرتبات والعمولات)</span><b className="tabular-nums">{money(r.expenses)}</b>
              {N(r.other_income) !== 0 && <><span>إيرادات أخرى</span><b className="tabular-nums">{money(r.other_income)}</b></>}
              <span className="font-semibold border-t pt-1">صافي الربح</span><b className={"border-t pt-1 tabular-nums " + (profit >= 0 ? "text-emerald-700" : "text-rose-700")}>{money(profit)}</b>
              <span>النقدية في خزن الفرع</span><b className="tabular-nums">{money(r.cash)}</b>
            </div>}
            <div className="text-xs text-stone-500 mt-2">{nf(staff.filter((x) => x.branchId === b.id).length)} موظف بحساب • {nf(data.warehouses.filter((w) => w.branchId === b.id).length)} مخزن • {nf(helpers.boxes.filter((x) => x.branch_id === b.id).length)} خزنة</div>
          </div>); })}
      </div>
      <div className={card}>
        <h2 className={h2}><Users size={20} className="text-brand-700" />توزيع الشغل على الفروع</h2>
        {!isAdmin && <p className="text-sm text-stone-500 mb-2">النقل بين الفروع من حساب الأدمن بس.</p>}
        <div className="grid lg:grid-cols-3 gap-4">
          <div><div className="font-semibold mb-1">الموظفين</div>{staff.map((x) => <div key={x.id} className="flex justify-between items-center py-1 border-b last:border-0 gap-2"><span className="truncate">{x.name}</span><Pick kind="user" id={x.id} value={x.branchId} /></div>)}</div>
          <div><div className="font-semibold mb-1">المخازن</div>{data.warehouses.filter((w) => w.active).map((w) => <div key={w.id} className="flex justify-between items-center py-1 border-b last:border-0 gap-2"><span className="truncate">{w.name}</span><Pick kind="warehouse" id={w.id} value={w.branchId} /></div>)}</div>
          <div><div className="font-semibold mb-1">الخزن</div>{helpers.boxes.map((x) => <div key={x.id} className="flex justify-between items-center py-1 border-b last:border-0 gap-2"><span className="truncate">{x.name}</span><Pick kind="box" id={x.id} value={x.branch_id} /></div>)}</div>
        </div>
        <p className="text-xs text-stone-500 mt-3">مبيعات وتحصيل كل مندوب بتتحسب على فرعه. الفواتير القديمة بتفضل على الفرع اللي اتسجلت عليه.</p>
      </div>
      {modal && <BranchForm b={modal} act={act} onClose={() => setModal(null)} />}
    </div>
  );
}
function BranchForm({ b, act, onClose }) {
  const [f, setF] = useState(b);
  const [busy, setBusy] = useState(false);
  return (
    <Modal title={b.id ? "تعديل الفرع" : "فرع جديد"} onClose={onClose}>
      <Field label="اسم الفرع"><input id="br-name" className={inp} value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} placeholder="مثال: حلوان" /></Field>
      {b.id && <label className="flex items-center gap-2 mb-3 text-sm"><input type="checkbox" checked={f.active} onChange={(e) => setF({ ...f, active: e.target.checked })} />الفرع شغال</label>}
      {!b.id && <p className="text-sm text-stone-600 mb-3">بعد ما تضيف الفرع: اعمله خزنة من «الخزن»، ومخزن من «المخازن»، وانقل المناديب بتوعه من «توزيع الشغل على الفروع».</p>}
      <button className={btnP + " w-full"} disabled={busy || !f.name.trim()} onClick={async () => { setBusy(true); const r = await act.accRpc("save_branch", { p_id: b.id, p_name: f.name.trim(), p_active: f.active }, "اتحفظ الفرع ✔"); setBusy(false); if (r.ok) onClose(); }}>{busy ? <Spin /> : <Save size={18} />}حفظ</button>
    </Modal>
  );
}

export const trNavGroup = (data) => ({
  label: "الخزنة والمرتبات", items: [
    ["tr_boxes", "الخزن", Wallet],
    ["tr_moves", "حركة الخزنة", FileText],
    ["tr_expenses", "تقرير المصروفات", Banknote],
    ["tr_staff", "الموظفين والسلف", Users],
    ["tr_payroll", "المرتبات", HandCoins],
    ...(data.dailyReady ? [["tr_attendance", "الحضور والانصراف", CalendarCheck]] : []),
    ["tr_branches", "الفروع", Building2],
  ],
});
