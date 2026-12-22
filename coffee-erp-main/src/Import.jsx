/* =====================================================================
   استيراد العملاء والأصناف من Excel أو CSV
   الخطوات: ارفع الملف ← اختار الشيت وصف العناوين ← طابق الأعمدة ← راجع ← استورد
   ===================================================================== */
import { useState, useMemo } from "react";
import readXlsxFile from "read-excel-file/browser";
import { Upload, FileSpreadsheet, Users, Package, CheckCircle, AlertTriangle, ArrowRight, Download, Loader2 } from "lucide-react";
import { card, inp, inpAuto, btnP, btnS, th, td, h2, Field, ErrBox, N, nf, money, downloadCSV } from "./App.jsx";

const clean = (v) => (v == null ? "" : v instanceof Date ? v.toISOString().slice(0, 10) : String(v).replace(/\s+/g, " ").trim());
const norm = (s) => clean(s).toLowerCase().replace(/[أإآ]/g, "ا").replace(/ة/g, "ه").replace(/ى/g, "ي").replace(/[\s_\-.:/]/g, "");

// الحقول وأسماء الأعمدة اللي ممكن تيجي بيها في الشيت
const FIELDS = {
  customers: [
    ["shop", "اسم المحل / العميل", true, ["اسم المحل", "المحل", "اسم العميل", "العميل", "الاسم", "اسم النشاط", "customer", "name", "shop"]],
    ["code", "كود العميل", false, ["الكود", "كود", "كود العميل", "رقم العميل", "code", "id"]],
    ["contact", "صاحب المحل / المسؤول", false, ["صاحب المحل", "المسئول", "المسؤول", "اسم المسئول", "contact", "owner"]],
    ["phone", "التليفون", false, ["التليفون", "تليفون", "الموبايل", "موبايل", "رقم التليفون", "رقم الموبايل", "phone", "mobile", "تلفون", "رقم"]],
    ["phone2", "تليفون تاني", false, ["تليفون 2", "موبايل 2", "تليفون اخر", "رقم اخر", "phone2"]],
    ["route", "خط السير", false, ["خط السير", "الخط", "خط", "route", "الفرع"]],
    ["area", "المنطقة", false, ["المنطقه", "المنطقة", "منطقة", "الحي", "area"]],
    ["address", "العنوان", false, ["العنوان", "عنوان", "address", "الشارع"]],
    ["shop_type", "نوع المحل", false, ["نوع المحل", "النوع", "النشاط", "type"]],
    ["notes", "ملاحظات", false, ["ملاحظات", "ملاحظه", "notes"]],
    ["balance", "الرصيد (عليه + / ليه −)", false, ["الرصيد", "رصيد", "المديونية", "المديونيه", "عليه", "balance"]],
  ],
  products: [
    ["name", "اسم الصنف", true, ["اسم الصنف", "الصنف", "الاسم", "المنتج", "item", "product", "name"]],
    ["code", "كود الصنف", false, ["الكود", "كود", "كود الصنف", "code", "sku", "باركود"]],
    ["short", "اسم مختصر", false, ["اسم مختصر", "مختصر", "short"]],
    ["category", "المجموعة", false, ["المجموعة", "المجموعه", "الفئة", "التصنيف", "category"]],
    ["unit", "الوحدة (كرتونة...)", false, ["الوحدة", "الوحده", "unit"]],
    ["piece", "القطعة (علبة...)", false, ["القطعة", "القطعه", "piece"]],
    ["pieces", "عدد القطع في الوحدة", false, ["عدد القطع", "العبوة", "العبوه", "قطع", "pieces"]],
    ["price", "سعر البيع للوحدة", true, ["سعر البيع", "السعر", "سعر", "price"]],
    ["cost", "التكلفة للوحدة", false, ["التكلفة", "التكلفه", "سعر الشراء", "cost"]],
  ],
};
// بيدوّر على العمود: الأول تطابق كامل، وبعدين اسم العمود فيه الكلمة (وده للعناوين 3 حروف أو أكتر بس)
const guess = (headers, syn, used = new Set()) => {
  const H = headers.map(norm);
  for (const s of syn.map(norm)) { const i = H.findIndex((h, j) => h === s && !used.has(j)); if (i >= 0) return i; }
  for (const s of syn.map(norm)) { if (s.length < 3) continue; const i = H.findIndex((h, j) => !used.has(j) && h.length >= 3 && (h.includes(s) || s.includes(h))); if (i >= 0) return i; }
  return -1;
};
// كل عمود يتربط بحقل واحد بس: التطابق الكامل الأول لكل الحقول، وبعدين الجزئي
const mapFields = (fields, hdrs) => {
  const H = hdrs.map(norm); const used = new Set(); const m = {};
  fields.forEach(([k, , , syn]) => { const i = H.findIndex((h, j) => !used.has(j) && syn.map(norm).includes(h)); if (i >= 0) { m[k] = i; used.add(i); } });
  fields.forEach(([k, , , syn]) => { if (m[k] != null) return; const i = guess(hdrs, syn, used); m[k] = i; if (i >= 0) used.add(i); });
  return m;
};
// CSV بسيط بيدعم العلامات "..." (والعربي من Excel أحياناً بيبقى windows-1256)
const parseCSV = (text) => {
  const rows = []; let row = [], f = "", q = false;
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (q) { if (c === '"') { if (text[i + 1] === '"') { f += '"'; i++; } else q = false; } else f += c; }
    else if (c === '"') q = true;
    else if (c === "," || c === ";" || c === "\t") { row.push(f); f = ""; }
    else if (c === "\n" || c === "\r") { if (c === "\r" && text[i + 1] === "\n") i++; row.push(f); rows.push(row); row = []; f = ""; }
    else f += c;
  }
  if (f || row.length) { row.push(f); rows.push(row); }
  return rows;
};
async function readFile(file) {
  if (/\.csv$/i.test(file.name)) {
    const buf = await file.arrayBuffer();
    let text = new TextDecoder("utf-8").decode(buf);
    if (text.includes("�")) text = new TextDecoder("windows-1256").decode(buf);
    return [{ sheet: file.name, data: parseCSV(text.replace(/^﻿/, "")) }];
  }
  if (/\.xls$/i.test(file.name)) throw new Error("الملف بصيغة .xls القديمة. افتحه في Excel واحفظه Save As بصيغة .xlsx وارفعه تاني");
  return readXlsxFile(file);
}

export function ImportCenter({ data, act }) {
  const [kind, setKind] = useState("customers");
  const [sheets, setSheets] = useState(null);
  const [fileName, setFileName] = useState("");
  const [si, setSi] = useState(0);
  const [hr, setHr] = useState(0);
  const [map, setMap] = useState({});
  const [routeMap, setRouteMap] = useState({});
  const [oneRoute, setOneRoute] = useState("");
  const [mode, setMode] = useState("skip");
  const [err, setErr] = useState("");
  const [busy, setBusy] = useState(false);
  const [prog, setProg] = useState(0);
  const [result, setResult] = useState(null);
  const routes = (data.settings.routes || []).map((r) => r.name);
  const fields = FIELDS[kind];

  const rows = sheets?.[si]?.data || [];
  const headers = (rows[hr] || []).map(clean);
  const body = rows.slice(hr + 1).filter((r) => r.some((v) => clean(v)));

  const autoMap = (hdrs) => mapFields(FIELDS[kind], hdrs);
  // صف العناوين = الصف (من أول 15) اللي فيه أكتر أعمدة متعرفة للنوع ده
  const score = (r) => { const m = mapFields(FIELDS[kind], (r || []).map(clean)); return Object.values(m).filter((i) => i >= 0).length + (FIELDS[kind].every(([k, , req]) => !req || m[k] >= 0) ? 3 : 0); };
  const pickHeaderRow = (data) => { let best = 0, bs = -1; data.slice(0, 15).forEach((r, i) => { const sc = score(r); if (sc > bs) { bs = sc; best = i; } }); return best; };
  const onFile = async (f) => {
    setErr(""); setResult(null); setSheets(null);
    if (!f) return;
    try {
      const sh = (await readFile(f)).filter((s) => s.data?.length);
      if (!sh.length) throw new Error("الملف فاضي");
      // اختار الشيت اللي عناوينه أقرب للعملاء/الأصناف، ولو اتساووا الأكبر
      const rank = (s) => Math.max(...s.data.slice(0, 15).map(score)) * 100000 + s.data.length;
      const best = sh.reduce((b, s, i) => (rank(s) > rank(sh[b]) ? i : b), 0);
      const h = pickHeaderRow(sh[best].data);
      setSheets(sh); setSi(best); setHr(h); setFileName(f.name);
      setMap(autoMap((sh[best].data[h] || []).map(clean))); setRouteMap({});
    } catch (e) { setErr(e.message || "مقدرتش أقرا الملف"); }
  };
  const changeSheet = (i) => { const h = pickHeaderRow(sheets[i].data); setSi(i); setHr(h); setMap(autoMap((sheets[i].data[h] || []).map(clean))); setRouteMap({}); };
  const changeHeader = (h) => { setHr(h); setMap(autoMap((rows[h] || []).map(clean))); setRouteMap({}); };

  // Excel بيشيل الصفر من أول الموبايل (1012345678 ← 01012345678)
  const fixPhone = (v) => (/^1[0125]\d{8}$/.test(v.replace(/\D/g, "")) ? "0" + v.replace(/\D/g, "") : v);
  const val = (r, k) => { const v = map[k] >= 0 ? clean(r[map[k]]) : ""; return k === "phone" || k === "phone2" ? fixPhone(v) : v; };
  // قيم خط السير اللي في الملف ومقابلها في السيستم
  const fileRoutes = useMemo(() => (kind === "customers" && map.route >= 0 ? [...new Set(body.map((r) => val(r, "route")).filter(Boolean))] : []), [kind, map.route, si, hr, sheets]); // eslint-disable-line
  const routeFor = (r) => {
    if (kind !== "customers") return null;
    if (map.route >= 0) {
      const v = val(r, "route");
      if (routeMap[v] !== undefined) return routeMap[v];
      return routes.find((x) => norm(x) === norm(v)) || routes.find((x) => v && (norm(x).includes(norm(v)) || norm(v).includes(norm(x)))) || oneRoute || "";
    }
    return oneRoute;
  };
  const out = body.map((r, i) => {
    const o = { _row: hr + i + 2 };
    fields.forEach(([k]) => { if (map[k] >= 0) o[k] = val(r, k); });
    if (kind === "customers") o.route = routeFor(r);
    return o;
  });
  const missing = fields.filter(([k, , req]) => req && !(map[k] >= 0)).map(([, l]) => l);
  const noRoute = kind === "customers" ? out.filter((o) => !o.route).length : 0;
  const ready = sheets && !missing.length && out.length - noRoute > 0;

  const run = async () => {
    setBusy(true); setErr(""); setProg(0);
    const tot = { inserted: 0, updated: 0, skipped: 0, balances: 0, errors: [] };
    const send = out.filter((o) => kind !== "customers" || o.route);
    const B = 300;
    for (let i = 0; i < send.length; i += B) {
      const { data: r, error } = await act.rawRpc(kind === "customers" ? "import_customers" : "import_products", { p_rows: send.slice(i, i + B), p_mode: mode });
      if (error) { setErr(/import_/.test(error.message) && /not find|does not exist/.test(error.message) ? "شغّل ملف 13_import.sql في Supabase الأول" : error.message); break; }
      ["inserted", "updated", "skipped", "balances"].forEach((k) => { tot[k] += N(r?.[k]); });
      tot.errors.push(...(r?.errors || []));
      setProg(Math.min(send.length, i + B) / send.length);
    }
    const skippedNoRoute = out.length - send.length;
    if (skippedNoRoute) tot.errors.unshift({ row: "—", shop: `${nf(skippedNoRoute)} صف`, error: "مالهمش خط سير، فاتسابوا" });
    setResult(tot); setBusy(false);
    await act.reload();
  };

  const template = () => downloadCSV(kind === "customers" ? "نموذج العملاء" : "نموذج الأصناف", fields.map(([, l]) => l),
    kind === "customers" ? [["ماركت النور", "", "أبو أحمد", "01000000000", "", routes[0] || "", "شارع النيل", "", "ماركت", "", "0"]]
      : [["شاي 100 فتلة", "T100", "شاي", "شاي", "كرتونة", "علبة", "24", "1800", "1500"]]);

  return (
    <div className="space-y-4 max-w-5xl">
      <div className={card}>
        <h2 className={h2}><FileSpreadsheet size={22} className="text-brand-700" />استيراد من Excel</h2>
        <div className="flex flex-wrap gap-2 mb-3">
          {[["customers", "العملاء", Users], ["products", "الأصناف", Package]].map(([k, l, I]) => (
            <button key={k} className={(kind === k ? btnP : btnS) + " !py-1.5"} onClick={() => { setKind(k); setSheets(null); setResult(null); setErr(""); }}><I size={16} />{l}</button>))}
          <button className={btnS + " !py-1.5 mr-auto text-sm"} onClick={template}><Download size={16} />نموذج فاضي</button>
        </div>
        <label className="flex flex-col items-center justify-center gap-2 border-2 border-dashed border-stone-300 rounded-xl p-6 cursor-pointer hover:bg-stone-50 text-center">
          <Upload className="text-brand-700" />
          <span className="font-semibold">{fileName || "اختار ملف Excel (.xlsx) أو CSV"}</span>
          <span className="text-xs text-stone-500">مش لازم الأعمدة تبقى بترتيب معين، هتطابقها في الخطوة الجاية</span>
          <input type="file" accept=".xlsx,.csv,.xls" className="sr-only" onChange={(e) => onFile(e.target.files?.[0])} />
        </label>
        {err && <div className="mt-3"><ErrBox text={err} /></div>}
      </div>

      {sheets && !result && <>
        <div className={card}>
          <h3 className="font-bold mb-3">1. الشيت وصف العناوين</h3>
          <div className="flex flex-wrap gap-3">
            {sheets.length > 1 && <Field label="الشيت"><select className={inpAuto} value={si} onChange={(e) => changeSheet(+e.target.value)}>{sheets.map((s, i) => <option key={i} value={i}>{s.sheet} ({nf(s.data.length)} صف)</option>)}</select></Field>}
            <Field label="صف العناوين رقم"><select className={inpAuto} value={hr} onChange={(e) => changeHeader(+e.target.value)}>
              {rows.slice(0, 15).map((r, i) => <option key={i} value={i}>{i + 1}: {r.map(clean).filter(Boolean).slice(0, 4).join(" • ").slice(0, 60)}</option>)}</select></Field>
          </div>
          <div className="text-sm text-stone-600">{nf(body.length)} صف بيانات</div>
        </div>

        <div className={card}>
          <h3 className="font-bold mb-3">2. طابق الأعمدة</h3>
          <div className="grid sm:grid-cols-2 lg:grid-cols-3 gap-x-4">
            {fields.map(([k, l, req]) => (
              <Field key={k} label={<span>{l}{req && <span className="text-rose-600"> *</span>}</span>}>
                <select className={inp + (map[k] >= 0 ? " border-emerald-400" : "")} value={map[k] ?? -1} onChange={(e) => setMap({ ...map, [k]: +e.target.value })}>
                  <option value={-1}>— مش موجود —</option>
                  {headers.map((h, i) => <option key={i} value={i}>{h || `عمود ${i + 1}`}</option>)}
                </select>
              </Field>))}
          </div>
          {missing.length > 0 && <div className="text-sm text-rose-700">لازم تختار: {missing.join("، ")}</div>}
        </div>

        {kind === "customers" && <div className={card}>
          <h3 className="font-bold mb-3">3. خطوط السير</h3>
          {routes.length === 0 ? <ErrBox text="مفيش خطوط سير. ضيفها الأول من «إعدادات الشركة»" /> : map.route >= 0 ? <>
            <p className="text-sm text-stone-600 mb-2">كل قيمة في الملف تروح أنهي خط في السيستم؟</p>
            <div className="grid sm:grid-cols-2 gap-2">
              {fileRoutes.map((v) => { const cur = routeMap[v] ?? (routes.find((x) => norm(x) === norm(v)) || routes.find((x) => norm(x).includes(norm(v)) || norm(v).includes(norm(x))) || oneRoute || ""); return (
                <div key={v} className="flex items-center gap-2 text-sm"><span className="flex-1 truncate font-semibold">{v}</span><ArrowRight size={14} className="rotate-180 text-stone-400" />
                  <select className={inpAuto + " !py-1.5 " + (cur ? "" : "border-rose-400")} value={cur} onChange={(e) => setRouteMap({ ...routeMap, [v]: e.target.value })}>
                    <option value="">— يتساب —</option>{routes.map((x) => <option key={x}>{x}</option>)}</select></div>); })}
            </div>
            <Field label="الصفوف اللي خط سيرها فاضي تروح"><select className={inpAuto} value={oneRoute} onChange={(e) => setOneRoute(e.target.value)}><option value="">— تتساب —</option>{routes.map((x) => <option key={x}>{x}</option>)}</select></Field>
          </> : <Field label="كل العملاء دول على خط"><select className={inpAuto} value={oneRoute} onChange={(e) => setOneRoute(e.target.value)}><option value="">— اختار —</option>{routes.map((x) => <option key={x}>{x}</option>)}</select></Field>}
          {noRoute > 0 && <div className="text-sm text-brand-800 mt-2">{nf(noRoute)} عميل من غير خط سير وهيتسابوا.</div>}
        </div>}

        <div className={card}>
          <h3 className="font-bold mb-3">{kind === "customers" ? "4" : "3"}. راجع واستورد</h3>
          <div className="overflow-x-auto mb-3"><table className="w-full text-sm">
            <thead><tr><th className={th}>صف</th>{fields.filter(([k]) => map[k] >= 0 || k === "route").map(([k, l]) => <th key={k} className={th}>{l}</th>)}</tr></thead>
            <tbody>{out.slice(0, 8).map((o) => (
              <tr key={o._row} className="border-t"><td className={td + " text-xs text-stone-500"}>{o._row}</td>
                {fields.filter(([k]) => map[k] >= 0 || k === "route").map(([k]) => <td key={k} className={td + (k === "route" && !o.route ? " text-rose-600" : "")}>{o[k] || (k === "route" ? "—" : "")}</td>)}</tr>))}</tbody>
          </table></div>
          {out.length > 8 && <div className="text-xs text-stone-500 mb-3">وكمان {nf(out.length - 8)} صف…</div>}
          <div className="text-sm font-semibold mb-1">لو {kind === "customers" ? "العميل موجود قبل كده (نفس الكود أو التليفون)" : "الصنف موجود قبل كده (نفس الكود أو الاسم)"}:</div>
          <div className="flex flex-wrap gap-2 mb-3">
            <button className={(mode === "skip" ? btnP : btnS) + " !py-1.5 text-sm"} onClick={() => setMode("skip")}>سيبه زي ما هو</button>
            <button className={(mode === "update" ? btnP : btnS) + " !py-1.5 text-sm"} onClick={() => setMode("update")}>حدّث بياناته من الملف</button>
          </div>
          {kind === "customers" && map.balance >= 0 && <p className="text-xs text-stone-600 mb-3 bg-brand-50 rounded p-2">الرصيد بيتسجل «رصيد افتتاحي» للعميل اللي ملوش أي حركات قبل كده بس، عشان مايتكررش لو استوردت الملف مرتين.</p>}
          <button className={btnP + " w-full sm:w-auto"} disabled={!ready || busy} onClick={run}>
            {busy ? <><Loader2 size={18} className="animate-spin" />بيستورد… {Math.round(prog * 100)}%</> : <><Upload size={18} />استورد {nf(out.length - noRoute)} {kind === "customers" ? "عميل" : "صنف"}</>}</button>
        </div>
      </>}

      {result && <div className={card}>
        <h2 className={h2}><CheckCircle size={22} className="text-emerald-600" />خلص الاستيراد</h2>
        <div className="grid grid-cols-2 sm:grid-cols-4 gap-3 mb-3 text-center">
          <div className="bg-emerald-50 rounded-xl p-3"><div className="text-2xl font-bold text-emerald-700">{nf(result.inserted)}</div><div className="text-xs">جديد</div></div>
          <div className="bg-sky-50 rounded-xl p-3"><div className="text-2xl font-bold text-sky-700">{nf(result.updated)}</div><div className="text-xs">اتحدث</div></div>
          <div className="bg-stone-100 rounded-xl p-3"><div className="text-2xl font-bold">{nf(result.skipped)}</div><div className="text-xs">موجود واتساب</div></div>
          <div className="bg-rose-50 rounded-xl p-3"><div className="text-2xl font-bold text-rose-700">{nf(result.errors.length)}</div><div className="text-xs">فيه مشكلة</div></div>
        </div>
        {kind === "customers" && result.balances > 0 && <p className="text-sm mb-3">اتسجل رصيد افتتاحي لـ {nf(result.balances)} عميل.</p>}
        {result.errors.length > 0 && <>
          <div className="flex items-center gap-2 mb-2 text-sm font-semibold text-rose-800"><AlertTriangle size={16} />الصفوف دي ماتستوردتش:
            <button className={btnS + " !py-1 text-xs mr-auto"} onClick={() => downloadCSV("صفوف فيها مشاكل", ["صف", "الاسم", "المشكلة"], result.errors.map((e) => [e.row, e.shop, e.error]))}><Download size={14} />نزّلهم</button></div>
          <div className="max-h-64 overflow-y-auto border rounded-lg"><table className="w-full text-sm"><tbody>{result.errors.slice(0, 200).map((e, i) => (
            <tr key={i} className="border-t"><td className={td + " text-xs"}>{e.row}</td><td className={td}>{e.shop}</td><td className={td + " text-rose-700 !whitespace-normal"}>{e.error}</td></tr>))}</tbody></table></div>
        </>}
        <button className={btnS + " mt-3"} onClick={() => { setResult(null); setSheets(null); setFileName(""); }}>استورد ملف تاني</button>
      </div>}
    </div>
  );
}
