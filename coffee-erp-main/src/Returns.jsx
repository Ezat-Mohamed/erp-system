/* =====================================================================
   مرتجعات المبيعات: العميل يرجّع جزء من فاتورة
   البضاعة السليمة بترجع العربية، والتالفة بتتسجل خسارة.
   الفلوس: يا تتخصم من حسابه (وتنزل من فاتورته الجاية)، يا ترجعله كاش.
   ===================================================================== */
import { useState } from "react";
import { Undo2, CheckCircle, RotateCcw, Download, Share2, AlertTriangle, Search } from "lucide-react";
import { card, inp, inpAuto, btnP, btnS, th, td, h2, Field, Modal, Empty, Spin, ErrBox, N, sum, nf, money, dt, downloadCSV, isoDay, datePreset } from "./App.jsx";
import { balLabel } from "./Accounting.jsx";

const fracOkP = (p, units) => Math.abs(N(units) * p.pieces - Math.round(N(units) * p.pieces)) < 0.0001;
const fmtU = (p, pieces) => {
  if (!p) return nf(pieces);
  const u = Math.floor(pieces / p.pieces), r = pieces % p.pieces;
  return u && r ? `${nf(u)} ${p.unit} + ${nf(r)} ${p.piece}` : u ? `${nf(u)} ${p.unit}` : `${nf(r)} ${p.piece}`;
};
// اللي اترجع قبل كده من كل صنف في الفاتورة (بالقطع)
export const returnedOf = (data, invoiceId) => {
  const m = {};
  (data.returns || []).filter((r) => r.invoiceId === invoiceId && !r.voided).forEach((r) => r.items.forEach((x) => { m[x.pid] = N(m[x.pid]) + N(x.pieces); }));
  return m;
};

/* ---------------- نافذة عمل مرتجع ---------------- */
export function ReturnModal({ data, act, customer, invoiceId = "", onClose }) {
  const isRep = data.me?.role === "rep";
  const pmap = Object.fromEntries((data.allProducts || data.products).map((p) => [p.id, p]));
  const invs = data.invoices.filter((i) => i.customerId === customer.id && !i.preAcc && (!isRep || i.repId === data.me.id)
    && i.items.some((x) => x.kind === "sale" && x.qty > 0)).sort((a, b) => b.date.localeCompare(a.date)).slice(0, 30);
  const [inv, setInv] = useState(invoiceId || invs[0]?.id || "");
  const [qty, setQty] = useState({});
  const [bad, setBad] = useState({});
  const [mode, setMode] = useState("credit"); // credit | cash
  const [refund, setRefund] = useState("");
  const [box, setBox] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const [done, setDone] = useState(null);
  const I = data.invoices.find((i) => i.id === inv);
  const ret = I ? returnedOf(data, I.id) : {};
  const ratio = I && I.gross > 0 ? I.total / I.gross : 1;
  const lines = I ? Object.values(I.items.filter((x) => x.kind === "sale" && x.qty > 0).reduce((m, x) => {
    const p = pmap[x.pid]; const pieces = Math.round(x.qty * (p?.pieces || 1));
    m[x.pid] = m[x.pid] ? { ...m[x.pid], sold: m[x.pid].sold + pieces } : { pid: x.pid, name: x.name, p, price: x.price, sold: pieces };
    return m;
  }, {})).map((l) => ({ ...l, left: l.sold - N(ret[l.pid]) })) : [];
  const pcs = (l) => Math.round(N(qty[l.pid]) * (l.p?.pieces || 1));
  const val = (l) => Math.round(pcs(l) * (l.price / (l.p?.pieces || 1)) * ratio * 100) / 100;
  const total = sum(lines, val);
  const balNow = N(data.acc?.custBal?.[customer.id]);
  const balAfter = balNow - total;
  const maxCash = Math.max(0, -balAfter);
  const custody = isRep ? N(data.acc?.repBal?.[data.me.id]?.custody) : Infinity;
  const boxes = (data.acc?.accounts || []).filter((a) => a.kind && a.active && !a.is_group);
  const tooMuch = lines.find((l) => pcs(l) > l.left);
  const badFr = lines.find((l) => N(qty[l.pid]) > 0 && l.p && !fracOkP(l.p, qty[l.pid]));
  const cash = mode === "cash" ? N(refund) : 0;
  const save = async () => {
    setErr("");
    if (badFr) return setErr(`كمية ${badFr.name} لازم تبقى عدد صحيح من ال${badFr.p.piece} (ال${badFr.p.unit} = ${badFr.p.pieces} ${badFr.p.piece})`);
    if (tooMuch) return setErr(`${tooMuch.name}: المرتجع أكبر من اللي اتباع (الباقي ${fmtU(tooMuch.p, tooMuch.left)})`);
    if (cash > maxCash + 0.004) return setErr(`أقصى مبلغ ترجّعه كاش ${money(maxCash)}. الباقي اتخصم من الفلوس اللي عليه`);
    if (cash > custody + 0.004) return setErr(`العهدة اللي معاك ${money(custody)} بس`);
    if (cash > 0 && !isRep && !box) return setErr("اختار الخزنة اللي هترجّع منها الفلوس");
    setBusy(true);
    const r = await act.createReturn(I.id, lines.filter((l) => pcs(l) > 0).map((l) => ({ pid: l.pid, qty: N(qty[l.pid]), damaged: !!bad[l.pid] })), cash, !isRep && cash > 0 ? box : null, note);
    setBusy(false);
    if (!r.ok) return setErr(r.error);
    setDone(r.data);
  };
  if (done) {
    const text = `مرتجع رقم ${done.no} من فاتورة #${done.invoiceNo}\n${customer.shop}\n` + done.items.map((x) => `• ${x.name}: ${fmtU(pmap[x.pid], x.pieces)}${x.damaged ? " (تالف)" : ""} = ${money(x.value)}`).join("\n")
      + `\nقيمة المرتجع: ${money(done.total)}` + (done.refund > 0 ? `\nاترجع كاش: ${money(done.refund)}` : "") + `\nرصيدك دلوقتي: ${balLabel(done.balance)}`;
    return (
      <Modal title="اتسجل المرتجع ✔" onClose={onClose}>
        <div className="space-y-2 text-sm">
          <div className="bg-emerald-50 text-emerald-900 rounded-lg p-3 flex items-center gap-2"><CheckCircle size={20} />مرتجع رقم {done.no} — {money(done.total)}</div>
          {done.items.map((x) => <div key={x.pid} className="flex justify-between border-b py-1"><span>{x.name} — {fmtU(pmap[x.pid], x.pieces)}{x.damaged && <span className="text-rose-700"> (تالف)</span>}</span><b>{money(x.value)}</b></div>)}
          {done.refund > 0 && <div className="flex justify-between"><span>اترجع للعميل كاش</span><b>{money(done.refund)}</b></div>}
          <div className="flex justify-between font-bold"><span>رصيد العميل دلوقتي</span><span>{balLabel(done.balance)}</span></div>
          {done.balance < -0.005 && <div className="text-xs bg-brand-50 rounded p-2">الرصيد اللي ليه هيتخصم لوحده من أول فاتورة جديدة ليه.</div>}
        </div>
        <div className="flex gap-2 mt-4">
          <a className={btnS + " flex-1"} target="_blank" rel="noreferrer" href={`https://wa.me/${(customer.phone || "").replace(/\D/g, "").replace(/^0/, "20")}?text=${encodeURIComponent(text)}`}><Share2 size={16} />ابعته واتساب</a>
          <button className={btnP + " flex-1"} onClick={onClose}>تمام</button>
        </div>
      </Modal>
    );
  }
  return (
    <Modal title={`مرتجع — ${customer.shop}`} onClose={onClose} wide>
      {invs.length === 0 ? <Empty text="مفيش فواتير للعميل ده ينفع يترجع منها" /> : <>
        <Field label="من فاتورة رقم">
          <select id="ret-invoice" className={inp} value={inv} onChange={(e) => { setInv(e.target.value); setQty({}); setBad({}); setErr(""); }}>
            {invs.map((i) => <option key={i.id} value={i.id}>#{i.no} — {dt(i.date)} — {money(i.total)}</option>)}
          </select>
        </Field>
        {I && I.discount > 0 && <div className="text-xs text-stone-500 -mt-2 mb-3">الفاتورة عليها خصم {money(I.discount)}، فسعر المرتجع بيتحسب بعد الخصم.</div>}
        <div className="space-y-2 mb-3">
          {lines.map((l) => (
            <div key={l.pid} className={"border rounded-xl p-2.5 " + (pcs(l) > 0 ? "border-brand-400 bg-brand-50/40" : "border-stone-200")}>
              <div className="flex justify-between items-start gap-2 flex-wrap">
                <div><div className="font-semibold">{l.name}</div>
                  <div className="text-xs text-stone-500">اتباع {fmtU(l.p, l.sold)}{N(ret[l.pid]) > 0 && ` • رجع قبل كده ${fmtU(l.p, ret[l.pid])}`} • {money(l.price)} لل{l.p?.unit || "وحدة"}</div></div>
                {l.left <= 0 ? <span className="text-xs bg-stone-200 rounded px-2 py-1">رجع كله</span> : (
                  <div className="flex items-center gap-1">
                    <input type="number" min="0" step="0.5" inputMode="decimal" aria-label={`كمية مرتجع ${l.name}`} className="w-20 border border-stone-300 rounded-lg px-2 py-1.5 text-center"
                      value={qty[l.pid] ?? ""} placeholder="0" onChange={(e) => { setErr(""); setQty({ ...qty, [l.pid]: e.target.value }); }} />
                    <span className="text-sm text-stone-600">{l.p?.unit}</span>
                    <button className="text-xs text-brand-800 underline mr-1" onClick={() => setQty({ ...qty, [l.pid]: l.left / (l.p?.pieces || 1) })}>الكل</button>
                  </div>)}
              </div>
              {pcs(l) > 0 && <div className="flex justify-between items-center mt-2 text-sm flex-wrap gap-2">
                <label className="flex items-center gap-1.5"><input type="checkbox" checked={!!bad[l.pid]} onChange={(e) => setBad({ ...bad, [l.pid]: e.target.checked })} />تالف (مش هيرجع العربية)</label>
                <b className={pcs(l) > l.left ? "text-rose-700" : ""}>{money(val(l))}</b>
              </div>}
            </div>))}
        </div>
        {total > 0 && <div className="bg-stone-50 rounded-xl p-3 space-y-2 mb-3">
          <div className="flex justify-between font-bold text-lg"><span>قيمة المرتجع</span><span className="text-brand-800">{money(total)}</span></div>
          {data.acc?.ready && <>
            <div className="text-sm flex justify-between"><span>رصيد العميل دلوقتي</span><span>{balLabel(balNow)}</span></div>
            <div className="text-sm flex justify-between"><span>بعد المرتجع</span><b>{balLabel(balAfter - cash)}</b></div>
            {maxCash > 0.004 ? <>
              <div className="text-sm font-semibold mt-1">العميل هيبقى ليه {money(maxCash)}، تعمل فيهم إيه؟</div>
              <div className="flex flex-wrap gap-2">
                <button className={"px-3 py-1.5 rounded-lg border text-sm " + (mode === "credit" ? "bg-emerald-600 text-white border-emerald-600" : "border-stone-300")} onClick={() => setMode("credit")}>تتخصم من فاتورته الجاية</button>
                <button className={"px-3 py-1.5 rounded-lg border text-sm " + (mode === "cash" ? "bg-brand-600 text-white border-brand-600" : "border-stone-300")} onClick={() => { setMode("cash"); setRefund(String(Math.round(Math.min(maxCash, custody) * 100) / 100)); }}>أرجّعله كاش</button>
              </div>
              {mode === "cash" && <div className="flex flex-wrap gap-2 items-end">
                <Field label="المبلغ اللي هيرجع كاش"><input id="ret-refund" type="number" min="0" step="0.5" inputMode="decimal" className={inpAuto} value={refund} onChange={(e) => setRefund(e.target.value)} /></Field>
                {!isRep && <Field label="من خزنة"><select id="ret-box" className={inpAuto} value={box} onChange={(e) => setBox(e.target.value)}><option value="">— اختار —</option>{boxes.map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}</select></Field>}
                {isRep && <div className="text-xs text-stone-500 mb-4">هيتخصم من العهدة اللي معاك ({money(custody)})</div>}
              </div>}
            </> : <div className="text-xs text-stone-600">العميل عليه فلوس، فقيمة المرتجع هتتخصم من اللي عليه.</div>}
          </>}
        </div>}
        <Field label="ملاحظات"><input id="ret-note" className={inp} value={note} onChange={(e) => setNote(e.target.value)} placeholder="مثال: الكمية كانت كتير عليه" /></Field>
        {err && <div className="mb-3"><ErrBox text={err} /></div>}
        <button className={btnP + " w-full"} disabled={busy || !I || total <= 0} onClick={save}>{busy ? <Spin /> : <Undo2 size={18} />}تسجيل المرتجع</button>
      </>}
    </Modal>
  );
}

/* ---------------- سجل المرتجعات ---------------- */
export function ReturnsList({ data, act, admin = false, rows: given, compact = false }) {
  const [range, setRange] = useState(() => datePreset("month"));
  const [q, setQ] = useState("");
  const [voiding, setVoiding] = useState(null);
  const pmap = Object.fromEntries((data.allProducts || data.products).map((p) => [p.id, p]));
  const day = (iso) => isoDay(new Date(iso));
  const rows = given || (data.returns || []).filter((r) => day(r.date) >= range[0] && day(r.date) <= range[1] && (!q || [r.customerName, r.byName, r.invoiceNo].join(" ").includes(q.trim())));
  const live = rows.filter((r) => !r.voided);
  const exportCSV = () => downloadCSV("المرتجعات", ["رقم", "التاريخ", "فاتورة", "العميل", "سجّله", "الأصناف", "القيمة", "اترجع كاش", "ملغي"],
    rows.map((r) => [r.no, day(r.date), r.invoiceNo, r.customerName, r.byName, r.items.map((x) => `${x.name} ${fmtU(pmap[x.pid], x.pieces)}${x.damaged ? " تالف" : ""}`).join(" / "), r.total, r.refund, r.voided ? "نعم" : ""]));
  return (
    <div className="space-y-3">
      {!compact && <div className={card + " flex flex-wrap gap-2 items-center"}>
        <span className="text-sm text-stone-500 flex items-center gap-1">من <input type="date" className={inpAuto + " !py-1.5 text-sm"} value={range[0]} onChange={(e) => setRange([e.target.value, range[1]])} /></span>
        <span className="text-sm text-stone-500 flex items-center gap-1">إلى <input type="date" className={inpAuto + " !py-1.5 text-sm"} value={range[1]} onChange={(e) => setRange([range[0], e.target.value])} /></span>
        <div className="relative"><Search size={16} className="absolute right-3 top-2.5 text-stone-400" /><input className={inpAuto + " !py-1.5 pr-9"} placeholder="بحث بالعميل أو المندوب" value={q} onChange={(e) => setQ(e.target.value)} /></div>
        <span className="text-sm mr-auto">{nf(live.length)} مرتجع • <b>{money(sum(live, (r) => r.total))}</b></span>
        <button className={btnS + " !py-1.5"} onClick={exportCSV}><Download size={16} />Excel</button>
      </div>}
      {rows.length === 0 ? <Empty text="مفيش مرتجعات" /> : (
        <div className={(compact ? "" : card + " ") + "overflow-x-auto"}>
          <table className="w-full text-sm">
            <thead><tr>{["#", "التاريخ", "فاتورة", ...(compact ? [] : ["العميل", "سجّله"]), "الأصناف", "القيمة", "كاش", ...(admin ? [""] : [])].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
            <tbody>{rows.map((r) => (
              <tr key={r.id} className={"border-t " + (r.voided ? "opacity-50" : "")}>
                <td className={td + " font-mono text-xs"}>{r.no}</td><td className={td}>{dt(r.date)}</td><td className={td}>#{r.invoiceNo}</td>
                {!compact && <><td className={td}>{r.customerName}</td><td className={td}>{r.byName}</td></>}
                <td className={td + " !whitespace-normal min-w-[180px]"}>{r.items.map((x) => <div key={x.pid}>{x.name} {fmtU(pmap[x.pid], x.pieces)}{x.damaged && <span className="text-rose-700 text-xs"> (تالف)</span>}</div>)}
                  {r.note && <div className="text-xs text-stone-500">{r.note}</div>}{r.voided && <div className="text-xs text-rose-700">اتلغى: {r.voidReason}</div>}</td>
                <td className={td + " font-semibold tabular-nums" + (r.voided ? " line-through" : "")}>{money(r.total)}</td>
                <td className={td + " tabular-nums"}>{r.refund ? money(r.refund) : "—"}</td>
                {admin && <td className={td}>{!r.voided && <button className="text-stone-400 hover:text-rose-600" title="إلغاء المرتجع" aria-label="إلغاء المرتجع" onClick={() => setVoiding(r)}><RotateCcw size={16} /></button>}</td>}
              </tr>))}</tbody>
          </table>
        </div>)}
      {voiding && <VoidReturn r={voiding} act={act} onClose={() => setVoiding(null)} />}
    </div>
  );
}
function VoidReturn({ r, act, onClose }) {
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  return (
    <Modal title={`إلغاء مرتجع #${r.no}`} onClose={onClose}>
      <p className="text-sm text-stone-600 mb-3 flex gap-2"><AlertTriangle size={18} className="text-amber-600 shrink-0" />البضاعة السليمة هتطلع من عربية المندوب تاني، والفلوس هترجع على حساب العميل.</p>
      <Field label="سبب الإلغاء"><input id="void-ret-reason" className={inp} value={reason} onChange={(e) => setReason(e.target.value)} /></Field>
      <button className={btnP + " w-full !bg-rose-600 hover:!bg-rose-700"} disabled={busy || !reason.trim()} onClick={async () => { setBusy(true); const x = await act.voidReturn(r.id, reason.trim()); setBusy(false); if (x.ok) onClose(); }}>{busy ? <Spin /> : <RotateCcw size={18} />}إلغاء المرتجع</button>
    </Modal>
  );
}
