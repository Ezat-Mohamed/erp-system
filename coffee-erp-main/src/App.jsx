/* =====================================================================
   نظام إدارة بن التلقيمة (الأظرف الفردية) بالجملة — نسخة Supabase
   React + Tailwind CSS + lucide-react — عربي RTL
   البيانات في Supabase وبتتحدث لحظياً عند كل الأجهزة (Realtime)
   ===================================================================== */
import { HacketErpLogo, HacketH, PoweredBy } from "./HacketLogo.jsx";
import React, { useState, useEffect, useMemo, useRef, useCallback, lazy, Suspense } from "react";
import {
  Coffee, LayoutDashboard, Calculator, Package, Users, UserCog, Receipt, LogOut,
  Download, RotateCcw, Plus, Minus, Search, Edit, Trash2, X, ShoppingCart,
  CheckCircle, AlertTriangle, Target, Wallet, TrendingUp, MapPin, Phone, Lock,
  Store, Home, History, Boxes, Scale, Factory, Ban, KeyRound, Save, Loader2, Wifi, WifiOff,
  Share2, MessageCircle, FileImage, Eye, SlidersHorizontal, FilePen, Clock, XCircle, ArrowLeft, ArrowLeftRight, Headset,
  Map as MapIcon, Navigation, LocateFixed, MapPinOff, List as ListIcon,
  Truck, Warehouse, ClipboardList, Gift, Play, Square, Camera, StickyNote, Timer, BarChart3, UserRound, Wrench,
  Building2, Upload, Hourglass, ShieldCheck, Route as RouteIcon,
  Menu, PhoneCall, PhoneMissed, ListChecks, BookOpen, HandCoins, FolderTree, Landmark, FileText, MoreVertical, ChevronLeft, ChevronDown, BadgePercent, ClipboardCheck, Undo2, Tags, Bell, FileSpreadsheet, CalendarCheck, Clock3,
} from "lucide-react";
import { supabase, configured, toEmail } from "./supabase.js";
import { isNetErr, newRef, saveProfile, cachedProfile, saveSnapshot, loadSnapshot, clearSnapshot, getOutbox, setOutbox, applyOutbox, markOffReady, isOffReady, withTimeout } from "./offline.js";
import { renderInvoice, shareInvoice, downloadBlob, invoiceFileName, waLink, waNumber, LOGO_URL, setInvoiceConfig } from "./invoice.js";
import { distanceKm, fmtDistance, directionsLink, placeLink, parseCoords, getPosition, useTracking, GEO_MSG } from "./geo.js";
import MapView, { esc } from "./MapView.jsx";
import { AccountingHub, RepCashCard, CustomerAccountBox, RepCollections, balLabel } from "./Accounting.jsx";
import { CallCenterHub, RepVisitsCard, CustomerCalls, CallForm } from "./CallCenter.jsx";
import { TreasuryHub, trNavGroup } from "./Treasury.jsx";
import { HRHub, hrNavGroup, MyHR } from "./HR.jsx";
import { ReturnModal, ReturnsList } from "./Returns.jsx";
import { ClosingCard, ClosingsView, AuditView, BackupCard, SetupChecklist, StatementWhatsApp } from "./Daily.jsx";
const ImportCenter = lazy(() => import("./Import.jsx").then((m) => ({ default: m.ImportCenter })));

/* ======================= الثوابت ======================= */
// القيم دي بتتظبط من «إعدادات الشركة» في الداشبورد (applyConfig). اللي هنا قيم افتراضية بس.
let SACHETS = 50; // عدد القطع الافتراضي للصنف الجديد
// وحدة كل صنف: عدد القطع واسم الوحدة واسم القطعة (بيتملي من loadData)
let PMAP = {};
// لما نفتح من النسخة المحفوظة على الجهاز لازم نرجّع إعدادات الشركة والأصناف
const restoreGlobals = (d) => { try { if (d?._cfg) applyConfig(d._cfg); if (d?._pmap) PMAP = d._pmap; } catch (e) { /* */ } };
const PPU = (pid) => N(PMAP[pid]?.pieces) || SACHETS;
const UNIT = (pid) => PMAP[pid]?.unit || "باكتة";
const PIECE = (pid) => PMAP[pid]?.piece || "ظرف";
// كمية بالوحدة ممكن تبقى بكسور (2.5 كيلو)، والتحقق إنها عدد صحيح من القطع
const fracOk = (pid, v) => Math.abs(N(v) * PPU(pid) - Math.round(N(v) * PPU(pid))) < 1e-6;
const nfU = (v) => nf(v, 3);
let ROUTES = ["العجوزة", "الدقي", "شارع القصر العيني", "الطوابق"];
let ROUTE_DEFS = ROUTES.map((name) => ({ name, code: "", areas: [] }));
let BRAND = { name: "Hacket ERP", tagline: "نظام المبيعات والمخزون والعملاء", phone: "", address: "", footer: "شكراً لتعاملكم معنا", logo: "" };
function applyConfig(st) {
  if (!st) return;
  if (st.packSize > 0) SACHETS = st.packSize;
  if (st.routes?.length) {
    ROUTE_DEFS = st.routes;
    ROUTES = st.routes.map((r) => r.name);
    AREAS = Object.fromEntries(st.routes.map((r) => [r.name, r.areas || []]));
  }
  BRAND = { ...BRAND, ...Object.fromEntries(Object.entries(st.brand || {}).filter(([, v]) => v != null)) };
  setInvoiceConfig({ brand: BRAND, packSize: SACHETS, products: st.productNames || {} });
  try { document.title = BRAND.name; } catch (e) { /* */ }
}
const SHOW_DEMO = import.meta.env.VITE_SHOW_DEMO === "true";

const DEMO_ACCOUNTS = [
  { name: "مدير النظام (أدمن)", username: "admin", password: "admin123", routes: ["كل الصلاحيات"] },
  { name: "أحمد محمود", username: "rep1", password: "123456", routes: ["العجوزة", "الدقي"] },
  { name: "محمود سعيد", username: "rep2", password: "123456", routes: ["شارع القصر العيني"] },
  { name: "كريم عادل", username: "rep3", password: "123456", routes: ["الطوابق"] },
];

/* ======================= أدوات مساعدة ======================= */
const N = (v) => Number(v) || 0;
const sum = (arr, f) => arr.reduce((s, x) => s + N(f(x)), 0);
const nf = (n, d = 0) => N(n).toLocaleString("ar-EG-u-nu-latn", { maximumFractionDigits: d, minimumFractionDigits: 0 });
const money = (n) => nf(n, 2) + " ج.م";
const pct = (n) => nf(n, 1) + "%";
const unitCost = (p) => N(p.raw) + N(p.pack) * (N(p.pieces) || SACHETS);
// بنود التكلفة: [{ name, amount, per: "pack" | "unit" }] — على الباكتة أو على الظرف
const itemsCost = (items, pieces = SACHETS) => sum(items || [], (x) => (x.per === "unit" ? N(x.amount) * pieces : N(x.amount)));
const PER_LABEL = { pack: "على الوحدة", unit: "على القطعة" };
const defaultCostItems = (c) => {
  if (Array.isArray(c?.items) && c.items.length) return c.items.map((x) => ({ name: x.name || "", amount: N(x.amount), per: x.per === "unit" ? "unit" : "pack" }));
  const out = [{ name: "تكلفة الوحدة", amount: N(c?.raw), per: "pack" }];
  if (N(c?.pack)) out.push({ name: "تكلفة على الظرف", amount: N(c.pack), per: "unit" });
  return out;
};
const dt = (iso) => new Date(iso).toLocaleString("ar-EG-u-nu-latn", { dateStyle: "medium", timeStyle: "short" });
const thisMonth = () => new Date().toISOString().slice(0, 7);
const errMsg = (e) => {
  const m = e?.message || String(e);
  if (/Invalid login credentials/i.test(m)) return "اسم المستخدم أو كلمة المرور غير صحيحة";
  if (isNetErr(e)) return "مفيش اتصال بالإنترنت، حاول تاني";
  if (/violates foreign key/i.test(m)) return "لا يمكن الحذف لوجود فواتير مرتبطة";
  return m;
};

// قراءة كل الصفوف حتى لو أكتر من 1000 (حد Supabase في الطلب الواحد)
async function fetchAll(build) {
  const out = [];
  for (let from = 0; ; from += 1000) {
    const { data, error } = await build().range(from, from + 999);
    if (error) throw error;
    out.push(...data);
    if (data.length < 1000) break;
  }
  return out;
}

/* تحميل كل البيانات حسب صلاحية المستخدم (RLS في Supabase بيفلتر تلقائياً) */
const HISTORY_DAYS = 400; // الشغل اللي بيتحمّل: آخر 400 يوم بس (الأقدم في التقارير والكشوفات من الداتا بيز)
async function loadData(profile) {
  const isAdmin = profile.role === "admin", isKeeper = profile.role === "keeper", isAcc = profile.role === "accountant";
  const seeAll = isAdmin || isAcc; // المحاسب بيشوف المبيعات والتكاليف قراءة بس
  const daysAgo = (n) => new Date(Date.now() - n * 86400000).toISOString();
  const isCC = profile.role === "callcenter";
  // كل الطلبات بتطلع مع بعض مرة واحدة (بدل ما كل طلب يستنى اللي قبله)
  const E = (p) => { Promise.resolve(p).catch(() => {}); return p; };
  const pre = {
    requests: isKeeper ? null : E(fetchAll(() => supabase.from("invoice_edit_requests").select("*").gte("created_at", daysAgo(HISTORY_DAYS)).order("created_at", { ascending: false }))),
    loc: E(supabase.from("rep_locations").select("rep_id").limit(1)),
    wh: E(supabase.from("warehouses").select("id").limit(1)),
    off: profile.role === "rep" && !isOffReady(profile.id) ? E(supabase.from("invoices").select("client_ref").limit(1)) : null,
    lic: E(supabase.from("license").select("*").maybeSingle()),
    offers: isKeeper ? null : E(supabase.from("offers").select("*").order("sort").order("created_at")),
    sc: profile.role === "rep" || isCC ? null : E(supabase.from("stock_counts").select("*").order("created_at", { ascending: false }).limit(200)),
    calls: isKeeper ? null : E(supabase.from("calls").select("*").gte("created_at", daysAgo(180)).order("created_at", { ascending: false }).limit(5000)),
    activity: isAdmin || isCC || isAcc ? E(supabase.rpc("customer_activity")) : null,
    whAll: E(Promise.all([
      supabase.from("app_settings").select("*").maybeSingle().then((r) => r.data),
      fetchAll(() => supabase.from("warehouses").select("*").order("created_at")),
      isAdmin || isKeeper || isAcc ? fetchAll(() => supabase.from("warehouse_stock").select("*")) : Promise.resolve([]),
      fetchAll(() => supabase.from("van_stock").select("*")),
      fetchAll(() => supabase.from("load_requests").select("*").gte("created_at", daysAgo(120)).order("created_at", { ascending: false })),
      isKeeper ? Promise.resolve([]) : fetchAll(() => supabase.from("shifts").select("*").gte("started_at", daysAgo(HISTORY_DAYS)).order("started_at", { ascending: false })),
      isKeeper ? supabase.rpc("list_reps").then((r) => r.data || []) : Promise.resolve([]),
    ])),
    accounts: isKeeper ? null : E(supabase.from("accounts").select("*").order("code")),
    accAll: isKeeper ? null : E(Promise.all([
      supabase.rpc("customer_balances").then((r) => r.data || []),
      supabase.rpc("rep_balances").then((r) => r.data || []),
      fetchAll(() => supabase.from("customer_payments").select("*").gte("created_at", daysAgo(HISTORY_DAYS)).order("created_at", { ascending: false })),
      fetchAll(() => supabase.from("cash_handovers").select("*").gte("created_at", daysAgo(HISTORY_DAYS)).order("created_at", { ascending: false })),
      seeAll ? fetchAll(() => supabase.from("suppliers").select("*").order("name")) : Promise.resolve([]),
    ])),
    br: E(supabase.from("branches").select("*").order("sort").order("created_at")),
    trAll: !seeAll ? null : E(Promise.all([
      fetchAll(() => supabase.from("cash_categories").select("*").order("sort")),
      fetchAll(() => supabase.from("treasury_tx").select("*").gte("date", isoDay(Date.now() - HISTORY_DAYS * DAY)).order("no", { ascending: false })),
      fetchAll(() => supabase.from("employees").select("*").order("name")),
      fetchAll(() => supabase.from("emp_advances").select("*").gte("date", isoDay(Date.now() - HISTORY_DAYS * DAY)).order("no", { ascending: false })),
      fetchAll(() => supabase.from("payroll").select("*").gte("month", isoDay(Date.now() - HISTORY_DAYS * DAY)).order("created_at", { ascending: false })),
      supabase.rpc("employee_balances").then((r) => r.data || []),
    ])),
    closings: isKeeper || isCC ? null : E(supabase.from("day_closings").select("*").gte("day", isoDay(Date.now() - 60 * DAY)).order("day", { ascending: false }).order("created_at", { ascending: false })),
    transfers: isAdmin || isKeeper || isAcc ? E(supabase.from("wh_transfers").select("*").gte("created_at", daysAgo(120)).order("created_at", { ascending: false })) : null,
    hr: E(supabase.from("work_shifts").select("id").limit(1)),
    hrPend: isAdmin || isAcc || profile.role === "hr" ? E(supabase.from("leave_requests").select("id", { count: "exact", head: true }).eq("status", "pending")) : null,
    returns: isKeeper ? null : E(fetchAll(() => supabase.from("sales_returns").select("*").gte("created_at", daysAgo(HISTORY_DAYS)).order("created_at", { ascending: false })).then((d) => ({ d }), (e) => ({ e }))),
  };
  const [products, costs, profiles, customers, invoices, batches] = await Promise.all([
    fetchAll(() => supabase.from("products").select("*").order("id", { ascending: false })),
    seeAll ? fetchAll(() => supabase.from("product_costs").select("*")) : Promise.resolve([]),
    fetchAll(() => supabase.from("profiles").select("*").order("created_at")),
    isKeeper ? Promise.resolve([]) : fetchAll(() => supabase.from("customers").select("*").order("created_at")),
    isKeeper ? Promise.resolve([]) : fetchAll(() => supabase.from("invoices")
      .select(seeAll ? "*, invoice_items(*), invoice_costs(cost)" : "*, invoice_items(*)")
      .gte("created_at", daysAgo(HISTORY_DAYS)).order("created_at", { ascending: false })),
    seeAll ? fetchAll(() => supabase.from("batches").select("*").order("created_at", { ascending: false })) : Promise.resolve([]),
  ]);
  // الميزات اللي محتاجة ملفات SQL إضافية (لو ماتشغلتش، التطبيق يكمل من غيرها)
  let requests = [], editsReady = true;
  if (!isKeeper) {
    try { requests = await pre.requests; }
    catch (e) { editsReady = false; }
  }
  const locReady = !(await pre.loc).error;
  const whReady = !(await pre.wh).error;
  let offReady = false;
  if (profile.role === "rep") {
    offReady = isOffReady(profile.id) || !(await pre.off).error;
    if (offReady) markOffReady(profile.id);
  }
  let settings = null, warehouses = [], whRows = [], vanRows = [], loadReqs = [], shifts = [], repsBasic = [];
  const lic = await pre.lic;
  const offersRes = isKeeper ? { data: [] } : await pre.offers;
  const offers = offersRes.error ? [] : (offersRes.data || []);
  const scRes = profile.role === "rep" || isCC ? { data: [] } : await pre.sc;
  const callsRes = isKeeper ? { data: [], error: { m: 1 } } : await pre.calls;
  const features = lic.data?.features || {};
  const ccReady = !callsRes.error && features.callcenter !== false;
  const calls = (callsRes.data || []).map((c) => ({ id: c.id, at: c.created_at, byName: c.by_name || "", customerId: c.customer_id, phone: c.phone || "", result: c.result, buyStatus: c.buy_status,
    needsVisit: c.needs_visit, repId: c.rep_id, next: c.next_follow, notes: c.notes || "", fixes: c.fixes, visitStatus: c.visit_status, visitAt: c.visit_at, visitNote: c.visit_note || "" }));
  const activity = {};
  if (ccReady && (isAdmin || isCC || isAcc)) {
    const ar = await pre.activity;
    (ar.data || []).forEach((r) => { activity[r.customer_id] = { last: r.last_invoice, n30: N(r.n30), n90: N(r.n90) }; });
  }
  const stockCountsRows = scRes.error ? [] : (scRes.data || []);
  const license = lic.error || !lic.data ? null : lic.data;
  if (whReady) {
    [settings, warehouses, whRows, vanRows, loadReqs, shifts, repsBasic] = await pre.whAll;
  }
  // الحسابات (لو ملف 07 اتشغل)
  const acc = { ready: false, accounts: [], suppliers: [], custBal: {}, repBal: {}, payments: [], handovers: [], lockedUntil: settings?.books_locked_until || null };
  if (!isKeeper) {
    const a = await pre.accounts;
    if (!a.error) {
      acc.ready = true;
      acc.accounts = a.data || [];
      const [cb, rb, pays, hos, sups] = await pre.accAll;
      cb.forEach((r) => { acc.custBal[r.customer_id] = N(r.balance); });
      rb.forEach((r) => { acc.repBal[r.rep_id] = { custody: N(r.custody), commission: N(r.commission_due) }; });
      acc.payments = pays.map((x) => ({ id: x.id, no: x.no, date: x.date, at: x.created_at, customerId: x.customer_id, amount: N(x.amount), repId: x.rep_id, accountId: x.account_id, invoiceId: x.invoice_id, atSale: x.at_sale, note: x.note || "", voided: x.voided }));
      acc.handovers = hos.map((h) => ({ id: h.id, no: h.no, date: h.created_at, repId: h.rep_id, amount: N(h.amount), note: h.note || "", status: h.status, received: h.received == null ? null : N(h.received), accountId: h.account_id, decisionNote: h.decision_note || "", decidedAt: h.decided_at }));
      acc.suppliers = sups;
    }
  }
  // الخزنة والمرتبات والفروع (لو ملف 10 اتشغل)
  const tr = { ready: false, branches: [], cats: [], tx: [], employees: [], advances: [], payroll: [], empBal: {} };
  const brRes = await pre.br;
  if (!brRes.error) {
    tr.branches = brRes.data || [];
    if (seeAll && acc.ready && features.treasury !== false) {
      const [cats, txs, emps, advs, pays, eb] = await pre.trAll;
      tr.ready = true;
      tr.cats = cats.map((c) => ({ id: c.id, kind: c.kind, grp: c.grp, name: c.name, accountId: c.account_id, needsRep: !!c.needs_rep, active: c.active, sort: N(c.sort) }));
      tr.tx = txs.map((t) => ({ id: t.id, no: t.no, date: t.date, kind: t.kind, boxId: t.box_id, boxTo: t.box_to, categoryId: t.category_id, amount: N(t.amount), fee: N(t.fee),
        payee: t.payee || "", note: t.note || "", repId: t.rep_id, branchId: t.branch_id, voided: t.voided, voidReason: t.void_reason || "", at: t.created_at }));
      tr.employees = emps.map((e) => ({ id: e.id, name: e.name, job: e.job || "", phone: e.phone || "", branchId: e.branch_id, profileId: e.profile_id, salary: N(e.salary), active: e.active, notes: e.notes || "" }));
      tr.advances = advs.map((a) => ({ id: a.id, no: a.no, date: a.date, employeeId: a.employee_id, amount: N(a.amount), kind: a.kind, boxId: a.box_id, note: a.note || "", voided: a.voided, voidReason: a.void_reason || "" }));
      tr.payroll = pays.map((x) => ({ id: x.id, month: x.month, date: x.date, employeeId: x.employee_id, gross: N(x.gross), bonus: N(x.bonus), commission: N(x.commission),
        advDeduct: N(x.adv_deduct), penalty: N(x.penalty), net: N(x.net), boxId: x.box_id, voided: x.voided }));
      eb.forEach((r) => { tr.empBal[r.employee_id] = { adv: N(r.advances), comm: N(r.commission_due) }; });
    }
  }
  // التقفيل اليومي (لو ملف 15 اتشغل)
  let dailyReady = false, closingsRows = [];
  if (!isKeeper && profile.role !== "callcenter") {
    const cr = await pre.closings;
    if (!cr.error) { dailyReady = true; closingsRows = cr.data || []; }
  }
  // التحويل بين المخازن (لو ملف 16 اتشغل)
  let trReady = false, transfersRows = [];
  if (whReady && (isAdmin || isKeeper || isAcc)) {
    const t = await pre.transfers;
    if (!t.error) { trReady = true; transfersRows = t.data || []; }
  }
  // المرتجعات (لو ملف 11 اتشغل)
  let retReady = false, returnsRows = [];
  if (!isKeeper) {
    const rr = await pre.returns;
    if (rr.d) { retReady = features.returns !== false; returnsRows = rr.d; }
  }
  // الموارد البشرية (لو ملف 21 اتشغل)
  const hrReady = !(await pre.hr).error;
  const hrPending = pre.hrPend ? N((await pre.hrPend).count) : 0;
  const paidAtSale = {};
  acc.payments.forEach((x) => { if (x.invoiceId && x.atSale && !x.voided) paidAtSale[x.invoiceId] = N(paidAtSale[x.invoiceId]) + x.amount; });
  const mapItems = (arr) => (arr || []).map((x) => ({ pid: x.pid, name: x.name, qty: N(x.qty), price: N(x.price) }));
  const costMap = Object.fromEntries(costs.map((c) => [c.product_id, c]));
  const whStock = {}, vans = {};
  whRows.forEach((r) => { (whStock[r.warehouse_id] = whStock[r.warehouse_id] || {})[r.product_id] = N(r.qty); });
  vanRows.forEach((r) => { (vans[r.rep_id] = vans[r.rep_id] || {})[r.product_id] = N(r.qty); });
  const sumStock = (obj, pid) => Object.values(obj).reduce((s, m) => s + N(m[pid]), 0);
  const companyReady = !!settings && "company_name" in settings;
  const sortedProducts = [...products].sort((a, b) => N(a.sort) - N(b.sort));
  const catalogReady = !!settings && "max_discount_pct" in settings;
  const cfg = companyReady ? {
    packSize: N(settings.pack_size) || 50,
    routes: (Array.isArray(settings.routes) ? settings.routes : []).map((r) => ({ name: r.name, code: r.code || "", areas: r.areas || [] })),
    brand: { name: settings.company_name, tagline: settings.company_tagline || "", phone: settings.company_phone || "", address: settings.company_address || "", footer: settings.invoice_footer || "", logo: settings.logo_url || "" },
  } : {};
  const cfgAll = { ...cfg, productNames: Object.fromEntries(products.map((p) => [p.id, { name: p.name, pieces: N(p.pieces) || N(cfg.packSize) || 50, unit: p.unit_name || "باكتة", piece: p.piece_name || "ظرف" }])) };
  applyConfig(cfgAll);
  PMAP = Object.fromEntries(products.map((p) => [p.id, { pieces: N(p.pieces) || SACHETS, unit: p.unit_name || "باكتة", piece: p.piece_name || "ظرف" }]));
  const mapProduct = (p) => {
    const wh = sumStock(whStock, p.id), van = sumStock(vans, p.id);
    // stock = كل البضاعة بالباكتة (المخازن + العربيات)، وعند المندوب = عربيته بس
    const pieces = N(p.pieces) || SACHETS;
    const stockSachets = !whReady ? N(p.stock) * pieces : profile.role === "rep" ? N(vans[profile.id]?.[p.id]) : wh + van;
    return { ...p, pieces, unit: p.unit_name || "باكتة", piece: p.piece_name || "ظرف", code: p.code || "", category: p.category || "", isGift: !!p.is_gift,
      active: p.active !== false, sort: N(p.sort), price: N(p.price), stock: stockSachets / pieces, wh, van, raw: N(costMap[p.id]?.raw), pack: N(costMap[p.id]?.pack), costItems: defaultCostItems(costMap[p.id]) };
  };
  const staff = isKeeper
    ? repsBasic.map((p) => ({ id: p.id, name: p.name, role: "rep", warehouseId: p.warehouse_id, active: p.active, routes: [], target: 0, commission: 0 }))
    : profiles.filter((p) => p.role !== "admin").map((p) => ({
      id: p.id, name: p.name, phone: p.phone || "", username: p.username, role: p.role, target: N(p.target),
      commission: N(p.commission), routes: p.routes || [], active: p.active, warehouseId: p.warehouse_id || null, branchId: p.branch_id || null,
    }));
  return {
    me: profile, _cfg: cfgAll, _pmap: PMAP,
    products: sortedProducts.filter((p) => p.active !== false).map(mapProduct),
    allProducts: sortedProducts.map(mapProduct),
    ccReady, calls, activity, callcenters: staff.filter((s) => s.role === "callcenter"),
    companyReady, catalogReady, offers, stockCounts: stockCountsRows, license: licenseInfo(license),
    categories: [...new Set(sortedProducts.map((p) => p.category).filter(Boolean))],
    reps: staff.filter((s) => s.role === "rep"),
    keepers: staff.filter((s) => s.role === "keeper"),
    accountants: staff.filter((s) => s.role === "accountant"),
    hrs: staff.filter((s) => s.role === "hr"), hrReady, hrPending,
    acc, tr, retReady, offReady, dailyReady, trReady,
    transfers: transfersRows.map((t) => ({ id: t.id, no: t.no, date: t.created_at, from: t.from_wh, to: t.to_wh, items: (t.items || []).map((x) => ({ pid: x.pid, name: x.name, packets: N(x.packets) })),
      sent: (t.sent_items || []).map((x) => ({ pid: x.pid, name: x.name, pieces: N(x.pieces) })), note: t.note || "", keeperNote: t.keeper_note || "", status: t.status, updatedAt: t.updated_at })),
    closings: closingsRows.map((c) => ({ id: c.id, repId: c.rep_id, day: c.day, summary: c.summary || {}, note: c.note || "", status: c.status, reviewNote: c.review_note || "", at: c.created_at })),
    // أجزاء الباقة اللي المزوّد مفعّلها (الافتراضي: كله شغال)
    feat: { accounting: features.accounting !== false, offers: features.offers !== false, map: features.map !== false, hr: hrReady && features.hr !== false },
    returns: returnsRows.map((r) => ({ id: r.id, no: r.no, date: r.created_at, invoiceId: r.invoice_id, invoiceNo: r.invoice_no, customerId: r.customer_id, customerName: r.customer_name,
      repId: r.rep_id, byName: r.by_name || "", items: Array.isArray(r.items) ? r.items : [], total: N(r.total), cost: N(r.cost), commission: N(r.commission), refund: N(r.refund),
      note: r.note || "", voided: r.voided, voidReason: r.void_reason || "" })),
    customers: customers.map((c) => ({
      id: c.id, code: c.code, shop: c.shop, contact: c.contact || "", route: c.route,
      address: c.address || "", phone: c.phone || "", createdBy: c.created_by, notes: c.notes || "", createdAt: c.created_at,
      lat: c.lat ?? null, lng: c.lng ?? null, locationAt: c.location_at || null, locationBy: c.location_by || null,
      creditLimit: c.credit_limit == null ? null : N(c.credit_limit),
      phone2: c.phone2 || "", phone3: c.phone3 || "", shopType: c.shop_type || "", area: c.area || "", status: c.status || null,
    })),
    invoices: invoices.map((i) => {
      const c = Array.isArray(i.invoice_costs) ? i.invoice_costs[0] : i.invoice_costs;
      const cost = N(c?.cost);
      return {
        id: i.id, no: i.no, date: i.created_at, repId: i.rep_id, repName: i.rep_name,
        customerId: i.customer_id, customerName: i.customer_name, route: i.route,
        items: (i.invoice_items || []).map((x) => ({ pid: x.product_id, name: x.name, qty: N(x.qty), price: N(x.price), bonus: N(x.bonus), kind: x.kind || "sale" }))
          .sort((a, b) => (a.kind === "sale" ? 0 : 1) - (b.kind === "sale" ? 0 : 1)),
        gross: i.gross == null ? N(i.total) : N(i.gross), discount: N(i.discount), discounts: Array.isArray(i.discounts) ? i.discounts : [], offers: Array.isArray(i.offers) ? i.offers : [],
        total: N(i.total), cost, profit: N(i.total) - cost, commission: N(i.commission), commRate: N(i.comm_rate),
        bonusSachets: N(i.bonus_sachets), bonusValue: N(i.bonus_value),
        // المدفوع وقت البيعة (الفواتير اللي قبل الحسابات بتتعتبر مدفوعة)
        paid: !acc.ready || i.pre_acc ? N(i.total) : Math.min(N(i.total), N(paidAtSale[i.id])), preAcc: !acc.ready || !!i.pre_acc,
      };
    }),
    batches: batches.map((b) => ({
      id: b.id, date: b.created_at, pid: b.product_id, kilos: N(b.kilos), packets: N(b.packets),
      tier: b.tier, pack: N(b.pack), rawKg: N(b.raw_kg), cost: N(b.cost), note: b.note, warehouseId: b.warehouse_id, doc: b.doc_no || "",
      items: Array.isArray(b.items) ? b.items : null, unitCost: b.unit_cost != null ? N(b.unit_cost) : (N(b.packets) ? N(b.cost) / N(b.packets) : 0),
    })),
    editsReady, locReady, whReady,
    settings: {
      maxBonusPct: N(settings?.max_bonus_pct ?? 10), weeklyOff: settings?.weekly_off || [5],
      workStart: settings?.work_start ? String(settings.work_start).slice(0, 5) : "09:00", lateGrace: N(settings?.late_grace ?? 15), latePenalty: N(settings?.late_penalty), workDaysMonth: N(settings?.work_days_month || 26),
      maintenance: !!settings?.maintenance, maintenanceMessage: settings?.maintenance_message || "",
      maintenancePhone: settings?.maintenance_phone || "", maintenanceUntil: settings?.maintenance_until || null,
      maintenanceReady: settings ? "maintenance" in settings : false,
      packSize: SACHETS, routes: ROUTE_DEFS, brand: { ...BRAND },
      maxDiscountPct: N(settings?.max_discount_pct), discountTypes: Array.isArray(settings?.discount_types) ? settings.discount_types : [],
    },
    warehouses: warehouses.map((w) => ({ id: w.id, name: w.name, active: w.active, branchId: w.branch_id || null, parentId: w.parent_id || null })),
    whStock, vans,
    loadReqs: loadReqs.map((r) => ({
      id: r.id, date: r.created_at, repId: r.rep_id, repName: r.rep_name, warehouseId: r.warehouse_id,
      items: (r.items || []).map((x) => ({ pid: x.pid, name: x.name, packets: N(x.packets) })),
      loaded: (r.loaded_items || []).map((x) => ({ pid: x.pid, name: x.name, sachets: N(x.sachets) })),
      note: r.note || "", status: r.status, keeperNote: r.keeper_note || "", updatedAt: r.updated_at,
    })),
    shifts: shifts.map((s) => ({ id: s.id, repId: s.rep_id, start: s.started_at, end: s.ended_at })),
    requests: requests.map((r) => ({
      id: r.id, date: r.created_at, invoiceId: r.invoice_id, invoiceNo: r.invoice_no, repId: r.rep_id, repName: r.rep_name,
      customerName: r.customer_name, reason: r.reason, oldItems: mapItems(r.old_items), newItems: mapItems(r.new_items),
      oldTotal: N(r.old_total), newTotal: N(r.new_total), status: r.status, note: r.admin_note || "", decidedAt: r.decided_at,
    })),
  };
}

/* الكمية بالباكتة والظرف: 1525 ← "30 باكتة + 25 ظرف" */
function fmtQ(s, pid) {
  s = Math.round(N(s));
  if (!s) return "0";
  const per = PPU(pid), u = UNIT(pid), pc = PIECE(pid);
  const neg = s < 0 ? "-" : "", a = Math.abs(s), p = Math.floor(a / per), r = a % per;
  if (per === 1 || !r) return `${neg}${nf(per === 1 ? a : p)} ${u}`;
  if (!p) return `${neg}${nf(r)} ${pc}`;
  return `${neg}${nf(p)} ${u} + ${nf(r)} ${pc}`;
}
const KIND_LABEL = { tasting: "تذوق", gift: "هدية", offer: "عرض" };
const itemsText = (items) => items.filter((x) => x.qty > 0 || x.bonus > 0).map((x) => (x.kind && x.kind !== "sale")
  ? `${x.name} ${fmtQ(x.bonus, x.pid)} (${KIND_LABEL[x.kind]})`
  : `${x.name} × ${nfU(x.qty)}${x.bonus ? ` + ${fmtQ(x.bonus, x.pid)} بونص` : ""}`).join(" • ");
const bonusOf = (inv) => sum(inv.items, (x) => x.bonus);
const PHOTOS = "customer-photos";

/* تصغير الصورة قبل الرفع (أسرع وأوفر في المساحة) */
async function compressImage(file, max = 1280, q = 0.8) {
  try {
    const bmp = await createImageBitmap(file);
    const r = Math.min(1, max / Math.max(bmp.width, bmp.height));
    const c = document.createElement("canvas");
    c.width = Math.round(bmp.width * r); c.height = Math.round(bmp.height * r);
    c.getContext("2d").drawImage(bmp, 0, 0, c.width, c.height);
    const enc = (type) => new Promise((res) => c.toBlob((b) => res(b), type, q));
    // WebP أصغر بكتير؛ لو المتصفح مابيعرفش يعمله نرجع لـ JPEG
    const webp = await enc("image/webp");
    if (webp && webp.type === "image/webp" && webp.size < file.size) return webp;
    const jpg = await enc("image/jpeg");
    return jpg && jpg.size < file.size ? jpg : file;
  } catch (e) { return file; }
}
const extOf = (b) => ({ "image/webp": "webp", "image/jpeg": "jpg", "image/png": "png" }[b.type] || "jpg");

/* تصدير CSV مع BOM ليفتح Excel العربية بشكل صحيح + حماية من حقن الصيغ */
function csvCell(v) {
  if (typeof v === "number") return String(Math.round(v * 100) / 100);
  let s = v == null ? "" : String(v);
  if (/^[=+\-@\t\r\n＝＋－＠]/.test(s)) s = "'" + s;
  return '"' + s.replace(/"/g, '""') + '"';
}
function downloadCSV(name, headers, rows) {
  const csv = "﻿" + [headers, ...rows].map((r) => r.map(csvCell).join(",")).join("\r\n");
  const blob = new Blob([csv], { type: "text/csv;charset=utf-8;" });
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = `${name}_${new Date().toISOString().slice(0, 10)}.csv`;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1500);
}
const qtyOf = (inv, pid) => sum(inv.items.filter((x) => x.pid === pid && (x.kind || "sale") === "sale"), (x) => x.qty);
const PCOLS = (d) => d.products.map((p) => `${p.short} (${p.unit})`);
const EXPORTS = {
  customers: (d) => downloadCSV("العملاء",
    ["الكود", "اسم المحل", "المتعامل", "خط السير", "العنوان", "التليفون", "عدد الفواتير", "إجمالي الباكتات", "إجمالي المسحوبات"],
    d.customers.map((c) => {
      const iv = d.invoices.filter((i) => i.customerId === c.id);
      return [c.code, c.shop, c.contact, c.route, c.address, c.phone, iv.length, sum(iv, (i) => sum(i.items, (x) => x.qty)), sum(iv, (i) => i.total)];
    })),
  invoices: (d) => downloadCSV("الفواتير",
    ["رقم الفاتورة", "التاريخ", "المندوب", "العميل", "خط السير", ...PCOLS(d), "هدية (ظرف)", "قيمة الهدية", "قيمة الفاتورة", "التكلفة", "الربح", "العمولة", "صافي بعد العمولة"],
    d.invoices.map((i) => [i.no, dt(i.date), i.repName, i.customerName, i.route, ...d.products.map((p) => qtyOf(i, p.id)), bonusOf(i), i.bonusValue, i.total, i.cost, i.profit, i.commission, i.profit - i.commission])),
  reps: (d) => downloadCSV("المناديب",
    ["الاسم", "اسم المستخدم", "التليفون", "خطوط السير", "التارجت الشهري", "العمولة %", "مبيعات الشهر", "إجمالي المبيعات", "إجمالي العمولة", "الحالة"],
    d.reps.map((r) => { const s = repStats(r, d.invoices); return [r.name, r.username, r.phone, r.routes.join(" + "), r.target, r.commission, s.mTotal, s.total, s.comm, r.active ? "نشط" : "موقوف"]; })),
  inventory: (d) => downloadCSV("المخزون",
    ["الصنف", "المخزون (بالوحدة)", "المخزون (بالقطعة)", "بنود التكلفة", "تكلفة الوحدة", "سعر البيع", "رأس المال بالمخزون", "القيمة البيعية"],
    d.products.map((p) => [p.name, p.stock, p.stock * p.pieces, p.costItems.map((x) => `${x.name}: ${x.amount} ${PER_LABEL[x.per]}`).join(" + "), unitCost(p), p.price, p.stock * unitCost(p), p.stock * p.price])),
};

function repStats(rep, invoices) {
  const mine = invoices.filter((i) => i.repId === rep.id);
  const month = mine.filter((i) => i.date.slice(0, 7) === thisMonth());
  const mTotal = sum(month, (i) => i.total);
  return {
    count: mine.length, total: sum(mine, (i) => i.total), comm: sum(mine, (i) => i.commission),
    mTotal, mComm: sum(month, (i) => i.commission), mCount: month.length,
    pk: sum(mine, (i) => sum(i.items, (x) => x.qty)),
    progress: rep.target > 0 ? (mTotal / rep.target) * 100 : 0,
  };
}

/* ======================= عناصر واجهة مشتركة ======================= */
const card = "bg-white rounded-2xl shadow-sm border border-stone-200 p-4";
const inp = "w-full border border-stone-300 rounded-lg px-3 py-2 bg-white text-stone-800 focus:outline-none focus:ring-2 focus:ring-brand-500";
const inpAuto = inp.replace("w-full ", "") + " max-w-full";
const btnP = "inline-flex items-center justify-center gap-2 bg-brand-700 hover:bg-brand-800 text-white font-semibold rounded-lg px-4 py-2 disabled:opacity-50";
const btnS = "inline-flex items-center justify-center gap-2 bg-stone-100 hover:bg-stone-200 text-stone-800 rounded-lg px-3 py-2 disabled:opacity-50";
const th = "text-right font-semibold text-stone-600 bg-stone-50 px-3 py-2 whitespace-nowrap";
const td = "px-3 py-2 whitespace-nowrap";
const h2 = "font-bold text-lg text-stone-800 mb-3 flex items-center gap-2";

function Stat({ icon: I, label, value, sub, color = "amber" }) {
  const c = { amber: "bg-brand-100 text-brand-700", green: "bg-emerald-100 text-emerald-700", blue: "bg-sky-100 text-sky-700", red: "bg-rose-100 text-rose-700", stone: "bg-stone-200 text-stone-700" }[color];
  return (
    <div className={card + " flex items-start gap-3"}>
      <div className={"p-2 rounded-xl shrink-0 " + c}><I size={22} /></div>
      <div className="min-w-0">
        <div className="text-xs text-stone-500">{label}</div>
        <div className="text-lg font-bold text-stone-800 break-words tabular-nums">{value}</div>
        {sub && <div className="text-xs text-stone-500 mt-0.5">{sub}</div>}
      </div>
    </div>
  );
}
function Bar({ value, color = "bg-brand-600" }) {
  const v = Math.max(0, Math.min(100, value || 0));
  return <div className="w-full h-3 bg-stone-200 rounded-full overflow-hidden"><div className={"h-full rounded-full transition-all " + (value >= 100 ? "bg-emerald-600" : color)} style={{ width: v + "%" }} /></div>;
}
function Modal({ title, onClose, children, wide }) {
  return (
    <div className="fixed inset-0 z-50 bg-black/40 flex items-end sm:items-center justify-center sm:p-4" onClick={onClose}>
      <div className={"bg-white w-full rounded-t-2xl sm:rounded-2xl max-h-[92vh] overflow-y-auto p-5 " + (wide ? "sm:max-w-3xl" : "sm:max-w-lg")} onClick={(e) => e.stopPropagation()}>
        <div className="flex justify-between items-center mb-4">
          <h3 className="font-bold text-lg">{title}</h3>
          <button onClick={onClose} className="p-1 rounded hover:bg-stone-100" aria-label="إغلاق"><X size={20} /></button>
        </div>
        {children}
      </div>
    </div>
  );
}
const Field = ({ label, children }) => (
  <label className="block mb-3"><span className="block text-sm text-stone-600 mb-1">{label}</span>{children}</label>
);
const Empty = ({ text }) => <div className="text-center text-stone-400 py-8">{text}</div>;
const Spin = ({ size = 18 }) => <Loader2 size={size} className="animate-spin" />;
/* عرض الليستة الطويلة على دفعات (أسرع بكتير من رسم آلاف الصفوف مرة واحدة) */
function useMore(list, step = 50) {
  const [n, setN] = useState(step);
  useEffect(() => { setN(step); }, [list.length, step]);
  const more = list.length > n ? <button type="button" onClick={() => setN((x) => x + step * 2)} className="w-full py-2.5 text-sm font-semibold text-brand-800 hover:bg-brand-50 rounded-lg">عرض أكتر ({nf(list.length - n)} كمان)</button> : null;
  return [list.length > n ? list.slice(0, n) : list, more];
}
/* لوجو الشركة: بيظهر لو فيه public/logo.png، وإلا أيقونة القهوة */
/* بيدعم اللوجو المربع والعريض. onLight: لو اللوجو فاتح وهيتحط على خلفية فاتحة، بيتحط في كارت غامق */
function licenseInfo(l) {
  if (!l) return { plan: "active", locked: false, daysLeft: null, features: {} };
  const until = l.trial_until || l.trialUntil || null;
  const left = until ? (new Date(until).getTime() - Date.now()) / 86400000 : null;
  // الاشتراك المدفوع: بيخلص في paid_until، وبعده أيام سماح وبعدين النظام بيقف
  const paidUntil = l.paid_until || l.paidUntil || null;
  const grace = N(l.grace_days ?? l.graceDays ?? 3);
  const paidLeft = paidUntil ? (new Date(paidUntil).getTime() - Date.now()) / 86400000 : null;
  const overdue = l.plan === "active" && paidLeft != null && paidLeft < 0;
  const roMode = (l.overdue_action || l.overdueAction) === "readonly";
  const locked = l.locked === true || l.plan === "suspended" || (l.plan === "trial" && until != null && left <= 0) || (overdue && !roMode && paidLeft + grace < 0);
  const readOnly = !locked && (l.plan === "readonly" || l.readOnly === true || (overdue && roMode && paidLeft + grace < 0));
  return { plan: l.plan, until, locked, readOnly, daysLeft: left == null ? null : Math.max(0, Math.ceil(left)),
    paidUntil, overdue, paidDaysLeft: paidLeft == null ? null : Math.ceil(paidLeft), graceLeft: overdue ? Math.max(0, Math.ceil(paidLeft + grace)) : null,
    maxUsers: l.max_users ?? l.maxUsers ?? null, features: l.features || {}, notice: l.notice || "", suspendMessage: l.suspend_message || l.suspendMessage || "",
    vendorName: l.vendor_name || l.vendorName || "", vendorPhone: l.vendor_phone || l.vendorPhone || "", clientName: l.client_name || l.clientName || "" };
}
// compact: في الهيدر والسايدبار بنعرض حرف H بس لو مفيش لوجو خاص بالشركة (عشان المساحة)
function Logo({ compact = false, ...props }) {
  if (compact && !BRAND.logo) return <span className={"inline-flex items-center justify-center shrink-0 rounded-lg bg-white/5 ring-1 ring-white/10 " + (props.className || "")} style={{ width: props.size + 6, height: props.size + 6 }} title="Hacket ERP"><HacketH size={Math.round(props.size * 0.62)} color="#7FCDC0" /></span>;
  const src = BRAND.logo || LOGO_URL; return <LogoImg key={src} src={src} {...props} />;
}
function LogoImg({ src, size = 30, className = "", maxWidth = 110, onLight = false }) {
  const [ok, setOk] = useState(true);
  if (!ok) { const H = <HacketH size={size} className={className} />; return onLight ? <div className="p-3 rounded-2xl bg-brand-100 text-brand-800">{H}</div> : H; }
  const img = <img src={src} alt="اللوجو" onError={() => setOk(false)} className="object-contain shrink-0" style={{ height: size, width: "auto", maxWidth }} />;
  return onLight ? <div className="rounded-2xl bg-brand-900 px-3 py-2 shrink-0">{img}</div> : img;
}
const ErrBox = ({ text }) => text ? <div className="mb-3 text-sm bg-rose-50 text-rose-700 border border-rose-200 rounded-lg p-2 flex gap-2 items-center"><AlertTriangle size={16} className="shrink-0" />{text}</div> : null;

/* Skeleton: شكل الصفحة بيظهر فوراً لحد ما البيانات توصل (بدل شاشة تحميل فاضية) */
function SkeletonApp() {
  const B = ({ c = "" }) => <div className={"bg-stone-200 rounded-lg animate-pulse " + c} />;
  return (
    <div dir="rtl" className="min-h-screen bg-stone-100" aria-busy="true" aria-label="جاري التحميل">
      <div className="h-14 bg-white border-b border-stone-200 flex items-center gap-3 px-4"><B c="w-9 h-9 !rounded-full" /><B c="w-40 h-4" /><div className="mr-auto" /><B c="w-20 h-8" /></div>
      <div className="flex">
        <div className="hidden md:block w-56 shrink-0 p-3 space-y-2">{[...Array(8)].map((_, i) => <B key={i} c="h-9" />)}</div>
        <div className="flex-1 p-4 space-y-4 max-w-5xl">
          <div className="grid grid-cols-2 md:grid-cols-4 gap-3">{[...Array(4)].map((_, i) => <div key={i} className="bg-white rounded-2xl p-4 space-y-3 border border-stone-200"><B c="w-20 h-3" /><B c="w-28 h-6" /></div>)}</div>
          <div className="bg-white rounded-2xl p-4 border border-stone-200 space-y-3"><B c="w-32 h-4" />{[...Array(6)].map((_, i) => <div key={i} className="flex items-center gap-3"><B c="w-10 h-10 !rounded-full" /><div className="flex-1 space-y-2"><B c="w-1/2 h-3" /><B c="w-1/3 h-3" /></div><B c="w-16 h-4" /></div>)}</div>
        </div>
      </div>
    </div>
  );
}
function FullScreen({ children }) {
  return <div dir="rtl" className="min-h-screen flex flex-col bg-gradient-to-br from-stone-900 via-brand-950 to-stone-800 text-stone-800"><div className="flex-1 flex items-center justify-center p-4">{children}</div><PoweredBy dark /></div>;
}

/* لو حصل أي خطأ في الشاشة، تظهر رسالة بدل صفحة بيضا */
class ErrorBoundary extends React.Component {
  constructor(p) { super(p); this.state = { err: null }; }
  static getDerivedStateFromError(err) { return { err }; }
  componentDidCatch(err, info) { console.error(err, info); }
  render() {
    if (!this.state.err) return this.props.children;
    return (
      <div dir="rtl" className="min-h-screen flex items-center justify-center p-4 bg-stone-100">
        <div className="bg-white rounded-2xl p-6 max-w-md text-center shadow">
          <AlertTriangle className="mx-auto text-amber-600 mb-2" size={36} />
          <div className="font-bold mb-1">حصلت مشكلة في الشاشة دي</div>
          <div className="text-sm text-stone-500 mb-4">بياناتك محفوظة. ابعت الرسالة دي للدعم: <span dir="ltr" className="font-mono">{String(this.state.err?.message || this.state.err)}</span></div>
          <button className={btnP} onClick={() => location.reload()}>إعادة تحميل الصفحة</button>
        </div>
      </div>
    );
  }
}

/* ======================= التطبيق الرئيسي ======================= */
export default function App() {
  return <ErrorBoundary><MainApp /></ErrorBoundary>;
}

function MainApp() {
  const [session, setSession] = useState(undefined); // undefined = جاري التحقق
  const [profile, setProfile] = useState(null);
  const [serverData, setData] = useState(null);
  const [loadErr, setLoadErr] = useState("");
  // شغل من غير نت (للمندوب)
  const [online, setOnline] = useState(() => (typeof navigator === "undefined" ? true : navigator.onLine !== false));
  const [outbox, setOutboxState] = useState([]);
  const [offlineData, setOfflineData] = useState(false);
  const [stale, setStale] = useState(false); // البيانات معروضة من النسخة المحفوظة ولسه بتتحدث
  const lastSnap = useRef(0);
  const syncing = useRef(false);
  const isRep = profile?.role === "rep";
  const pending = outbox.filter((o) => o.status !== "failed");
  const data = useMemo(() => (serverData && isRep ? { ...applyOutbox(serverData, profile.id, outbox), offline: offlineData || !online } : serverData), [serverData, outbox, isRep, offlineData, online]); // eslint-disable-line
  const [live, setLive] = useState(false);
  const [ask, setAsk] = useState(null);
  const [toast, setToast] = useState(null);
  const reloadTimer = useRef(null);
  const prevReqs = useRef(null);
  const prevLoads = useRef(null);

  // دخول الدعم الفني (مزوّد النظام) برابط بيشتغل مرة واحدة: #support=<token>
  useEffect(() => {
    if (!configured) return;
    const m = /^#support=([a-f0-9]{48})$/.exec(window.location.hash || "");
    if (!m) return;
    window.history.replaceState(null, "", window.location.pathname + window.location.search);
    const bad = "رابط الدعم الفني انتهى أو اتستخدم قبل كده. اطلب رابط جديد من لوحة المزوّد.";
    (async () => {
      await supabase.auth.signOut().catch(() => {});
      const { error } = await supabase.auth.signInWithPassword({ email: toEmail("support"), password: m[1] });
      if (error) { setLoadErr(bad); return; }
      const r = await supabase.rpc("support_burn");
      if (r.data !== "ok") { await supabase.auth.signOut(); setLoadErr(bad); }
    })();
  }, []);

  // متابعة حالة الدخول
  useEffect(() => {
    if (!configured) return;
    const offlineSession = () => { const p = cachedProfile(); return p ? { user: { id: p.id }, offline: true } : null; };
    supabase.auth.getSession().then(({ data: { session } }) => setSession(session || (navigator.onLine === false ? offlineSession() : null)))
      .catch(() => setSession(offlineSession()));
    const up = () => { setOnline(true); supabase.auth.getSession().then(({ data: { session } }) => { if (session) setSession((s) => (s?.offline || !s ? session : s)); }); };
    const down = () => setOnline(false);
    window.addEventListener("online", up); window.addEventListener("offline", down);
    const { data: sub } = supabase.auth.onAuthStateChange((_e, s) => setSession(s));
    return () => { sub.subscription.unsubscribe(); window.removeEventListener("online", up); window.removeEventListener("offline", down); };
  }, []);

  // تحميل الملف الشخصي (أدمن ولا مندوب)
  useEffect(() => {
    if (!session) { setProfile(null); setData(null); return; }
    let off = false;
    supabase.from("profiles").select("*").eq("id", session.user.id).maybeSingle().then(({ data: p, error }) => {
      if (off) return;
      if ((error && isNetErr(error)) || session.offline) {
        const c = cachedProfile();
        if (c && c.id === session.user.id && c.role === "rep") { setProfile(c); return; }
      }
      if (error || !p) { setLoadErr("الحساب غير مسجل كموظف"); supabase.auth.signOut(); return; }
      if (p.role === "rep") saveProfile(p);
      if (!p.active) { setLoadErr("هذا الحساب موقوف، تواصل مع الإدارة"); supabase.auth.signOut(); return; }
      setLoadErr(""); setProfile(p);
    });
    return () => { off = true; };
  }, [session?.user?.id]);

  const reload = useCallback(async () => {
    if (!profile) return;
    try {
      const d = await loadData(profile);
      // لو الأدمن أوقف حساب المندوب وهو فاتح، نخرجه فوراً
      if (profile.role === "rep" && d.reps.find((r) => r.id === profile.id)?.active === false) {
        setLoadErr("هذا الحساب موقوف، تواصل مع الإدارة"); await supabase.auth.signOut(); return;
      }
      // تنبيه لحظي: الأدمن يعرف بالطلب الجديد، والمندوب يعرف بالقرار
      const prev = prevReqs.current;
      if (prev) {
        d.requests.forEach((r) => {
          const old = prev[r.id];
          if (profile.role === "admin" && !old && r.status === "pending") setToast({ msg: `طلب تعديل جديد من ${r.repName} على فاتورة #${r.invoiceNo}`, type: "ok" });
          if (profile.role === "rep" && old === "pending" && r.status !== "pending")
            setToast(r.status === "approved" ? { msg: `الإدارة وافقت على تعديل فاتورة #${r.invoiceNo}`, type: "ok" } : { msg: `الإدارة رفضت تعديل فاتورة #${r.invoiceNo}${r.note ? ": " + r.note : ""}`, type: "err" });
        });
      }
      prevReqs.current = Object.fromEntries(d.requests.map((r) => [r.id, r.status]));
      const prevL = prevLoads.current;
      if (prevL) {
        d.loadReqs.forEach((r) => {
          const old = prevL[r.id];
          if (profile.role === "keeper" && !old && r.status === "pending") setToast({ msg: `طلب تحميل جديد من ${r.repName}`, type: "ok" });
          if (profile.role === "rep" && old && old !== r.status) {
            if (r.status === "preparing") setToast({ msg: "مسؤول المخزن بيجهز طلب التحميل بتاعك", type: "ok" });
            if (r.status === "loaded") setToast({ msg: "اتحمّلت العربية ✔ شوف «عربيتي»", type: "ok" });
            if (r.status === "rejected") setToast({ msg: `اترفض طلب التحميل${r.keeperNote ? ": " + r.keeperNote : ""}`, type: "err" });
          }
        });
      }
      prevLoads.current = Object.fromEntries(d.loadReqs.map((r) => [r.id, r.status]));
      setData(d); setLoadErr(""); setOfflineData(false); setStale(false);
      // نسخة على الجهاز: المندوب عشان الأوفلاين، والباقي عشان الفتح يبقى فوري المرة الجاية
      if (profile.username !== "support" && (profile.role === "rep" || Date.now() - lastSnap.current > 60000)) { lastSnap.current = Date.now(); saveSnapshot(profile.id, d); }
    } catch (e) {
      // النت فاصل: المندوب يكمّل على آخر نسخة محفوظة
      if (profile.role === "rep" && isNetErr(e)) {
        const snap = loadSnapshot(profile.id);
        if (snap?.d) { restoreGlobals(snap.d); setData((cur) => cur || snap.d); setOfflineData(true); setLoadErr(""); return; }
      }
      setLoadErr(errMsg(e));
    }
  }, [profile]);

  // صندوق الصادر: الفواتير اللي اتعملت والنت فاصل
  useEffect(() => { if (profile?.role === "rep") setOutboxState(getOutbox(profile.id)); else setOutboxState([]); }, [profile?.id]);
  const saveOutbox = useCallback((fn) => setOutboxState((cur) => { const n = fn(cur); if (profile) setOutbox(profile.id, n); return n; }), [profile]);
  const syncOutbox = useCallback(async () => {
    if (!profile || profile.role !== "rep" || syncing.current || navigator.onLine === false) return;
    const list = getOutbox(profile.id).filter((o) => o.status !== "failed");
    if (!list.length) return;
    syncing.current = true;
    let sent = 0;
    for (const o of list) {
      let res;
      try { res = await supabase.rpc("sell_ref", { ...o.args, p_ref: o.ref, p_at: o.at }); } catch (e) { res = { error: e }; }
      if (res.error) {
        if (isNetErr(res.error)) break;
        const m = errMsg(res.error);
        saveOutbox((cur) => cur.map((x) => (x.ref === o.ref ? { ...x, status: "failed", error: m } : x)));
        continue;
      }
      sent++;
      saveOutbox((cur) => cur.filter((x) => x.ref !== o.ref));
    }
    syncing.current = false;
    if (sent) { setToast({ msg: `اتبعتت ${sent} فاتورة كانت محفوظة على الموبايل ✔`, type: "ok" }); reload(); }
  }, [profile, reload, saveOutbox]);
  useEffect(() => {
    if (!profile || profile.role !== "rep") return;
    syncOutbox();
    const t = setInterval(syncOutbox, 20000);
    window.addEventListener("online", syncOutbox);
    return () => { clearInterval(t); window.removeEventListener("online", syncOutbox); };
  }, [profile, syncOutbox]);
  useEffect(() => { if (online && profile?.role === "rep") { syncOutbox(); reload(); } }, [online]); // eslint-disable-line

  // أول تحميل + الاشتراك في التحديث اللحظي
  useEffect(() => {
    if (!profile) return;
    // Cache: نعرض آخر نسخة محفوظة فوراً، والجديدة بتنزل في الخلفية وتحل محلها
    const snap = loadSnapshot(profile.id);
    if (snap?.d && Date.now() - snap.at < 7 * 864e5) { restoreGlobals(snap.d); setData((cur) => cur || snap.d); setStale(true); }
    reload();
    const ch = supabase.channel("db-changes")
      .on("postgres_changes", { event: "*", schema: "public" }, (payload) => {
        if (payload?.table === "rep_locations") return; // الخريطة بتحدّث نفسها
        clearTimeout(reloadTimer.current);
        reloadTimer.current = setTimeout(reload, 1200); // تغييرات كتير ورا بعض = تحميل واحد
      })
      .subscribe((status) => setLive(status === "SUBSCRIBED"));
    const onFocus = () => reload();
    window.addEventListener("focus", onFocus);
    return () => { supabase.removeChannel(ch); window.removeEventListener("focus", onFocus); clearTimeout(reloadTimer.current); };
  }, [profile, reload]);

  useEffect(() => { if (!toast) return; const t = setTimeout(() => setToast(null), 3200); return () => clearTimeout(t); }, [toast]);

  const notify = (msg, type = "ok") => setToast({ msg, type });
  // تنفيذ عملية على قاعدة البيانات ثم إعادة التحميل؛ بيرجع {ok, data, error}
  const run = async (fn, okMsg) => {
    try {
      const res = await fn();
      if (res?.error) throw res.error;
      if (okMsg) notify(okMsg);
      await reload();
      return { ok: true, data: res?.data };
    } catch (e) {
      const m = errMsg(e);
      notify(m, "err");
      return { ok: false, error: m };
    }
  };
  const rpc = (name, args) => supabase.rpc(name, args);

  const act = {
    notify,
    reload: () => reload(),
    saveSettingsRaw: (patch, msg) => run(() => supabase.from("app_settings").update(patch).eq("id", 1), msg),
    rawRpc: (name, args) => supabase.rpc(name, args),
    confirm: (msg, onYes) => setAsk({ msg, onYes }),
    saveProduct: (p) => run(() => supabase.from("products").update({ price: N(p.price) }).eq("id", p.id), "تم حفظ السعر"),
    saveCostItems: (pid, items) => run(() => {
      const clean = items.filter((x) => x.name.trim() && N(x.amount) >= 0).map((x) => ({ name: x.name.trim(), amount: N(x.amount), per: x.per }));
      const raw = sum(clean.filter((x) => x.per !== "unit"), (x) => x.amount), pack = sum(clean.filter((x) => x.per === "unit"), (x) => x.amount);
      return supabase.from("product_costs").upsert({ product_id: pid, items: clean, raw: Math.round(raw * 100) / 100, pack: Math.round(pack * 1000) / 1000 });
    }, "تم حفظ بنود التكلفة"),
    addPurchase: (b) => run(() => rpc("add_purchase", {
      p_product: b.pid, p_packets: N(b.packets), p_note: b.note || null, p_update_cost: b.updateCost, p_warehouse: b.warehouseId || null,
      ...(data?.catalogReady ? { p_doc: b.doc || null } : {}),
      p_items: b.items.filter((x) => x.name.trim()).map((x) => ({ name: x.name.trim(), amount: N(x.amount), per: x.per })),
      ...(data?.acc?.ready ? { p_pay_account: b.payAccount || null, p_supplier: b.supplier || null } : {}),
    }), `تمت إضافة ${nfU(b.packets)} ${UNIT(b.pid)} للمخزن`),
    // ---- المخازن والعربيات ----
    saveMaintenance: (m) => run(() => supabase.from("app_settings").update({
      maintenance: m.on, maintenance_message: m.message?.trim() || null, maintenance_phone: m.phone?.trim() || null,
      maintenance_until: m.until || null, updated_at: new Date().toISOString(),
    }).eq("id", 1), m.on ? "التطبيق اتقفل للصيانة" : "التطبيق اتفتح للموظفين ✔"),
    saveSettings: (st) => run(() => supabase.from("app_settings").update({ max_bonus_pct: N(st.maxBonusPct), weekly_off: st.weeklyOff,
      ...(st.maxDiscountPct != null ? { max_discount_pct: N(st.maxDiscountPct), discount_types: st.discountTypes } : {}), updated_at: new Date().toISOString() }).eq("id", 1), "تم حفظ الإعدادات"),
    saveWarehouse: (w) => run(() => { const par = data?.trReady && "parentId" in w ? { parent_id: w.parentId || null } : {};
      return w.id ? supabase.from("warehouses").update({ name: w.name.trim(), active: w.active, ...par }).eq("id", w.id)
        : supabase.from("warehouses").insert({ name: w.name.trim(), ...par }); }, w.id ? "تم حفظ المخزن" : "تمت إضافة المخزن"),
    requestTransfer: (items, note, to) => run(() => rpc("request_transfer", { p_items: items, p_note: note || null, p_to: to || null }), "اتبعت الطلب للمخزن الرئيسي"),
    sendTransfer: (from, to, items, reqId, note) => run(() => rpc("send_transfer", { p_from: from || null, p_to: to || null, p_items: items, p_request: reqId || null, p_note: note || null }), "اتبعتت البضاعة ودخلت المخزن الفرعي ✔"),
    closeTransfer: (id, status, note) => run(() => rpc("close_transfer", { p_id: id, p_status: status, p_note: note || null }), status === "rejected" ? "اترفض الطلب" : "اتلغى الطلب"),
    receiveStock: (wh, items, note, doc) => run(() => rpc("receive_stock", { p_warehouse: wh, p_items: items, p_note: note || null, ...(data?.catalogReady ? { p_doc: doc || null } : {}) }), "اتضافت البضاعة للمخزن ✔"),
    requestLoad: (wh, items, note) => run(() => rpc("request_load", { p_warehouse: wh, p_items: items, p_note: note || null }), "اتبعت طلب التحميل لمسؤول المخزن"),
    cancelLoadRequest: (id) => run(() => rpc("cancel_load_request", { p_id: id }), "اتلغى طلب التحميل"),
    setLoadStatus: (id, status, note) => run(() => rpc("set_load_status", { p_id: id, p_status: status, p_note: note || null }), status === "preparing" ? "المندوب هيعرف إن طلبه بيتجهز" : "اترفض طلب التحميل"),
    loadVan: (rep, wh, items, requestId, note, doc) => run(() => rpc("load_van", { p_rep: rep, p_warehouse: wh, p_items: items, p_request: requestId || null, p_note: note || null, ...(data?.catalogReady ? { p_doc: doc || null } : {}) }), "اتحمّلت العربية ✔"),
    stockCount: (kind, id, items, note, chargeRep) => run(() => rpc("stock_count", { p_kind: kind, p_id: id, p_items: items, p_note: note || null, p_charge_rep: !!chargeRep }), "اتسجل الجرد ✔"),
    returnPurchase: (r) => run(() => rpc("return_purchase", { p_warehouse: r.wh, p_items: r.items, p_supplier: r.supplier || null, p_refund_account: r.refund || null, p_note: r.note || null, p_doc: r.doc || null }), "اتسجل مرتجع المشتريات ✔"),
    saveOffer: (o) => run(() => (o.id ? supabase.from("offers").update(o).eq("id", o.id) : supabase.from("offers").insert(o)), "اتحفظ العرض"),
    deleteOffer: (id) => run(() => supabase.from("offers").delete().eq("id", id), "اتمسح العرض"),
    unloadVan: (rep, wh, items, note) => run(() => rpc("unload_van", { p_rep: rep, p_warehouse: wh, p_items: items, p_note: note || null }), items ? "اتنزلت البضاعة للمخزن" : "اتصفرت العربية ورجعت البضاعة للمخزن"),
    stockReport: async (kind, id, from, to) => {
      const { data: d, error } = await rpc("stock_report", { p_kind: kind, p_id: id, p_from: from, p_to: to });
      if (error) { notify(errMsg(error), "err"); return null; }
      return (d || []).map((r) => ({ pid: r.product_id, opening: N(r.opening), inflow: N(r.inflow), outflow: N(r.outflow), closing: N(r.closing), details: r.details || {} }));
    },
    startShift: async () => {
      let p = null; try { p = await Promise.race([getPosition(), new Promise((_, rj) => setTimeout(() => rj("timeout"), 8000))]); } catch (e) { /* يبدأ من غير مكان */ }
      return run(() => rpc("start_shift", { p_lat: p?.lat ?? null, p_lng: p?.lng ?? null }), "بداية موفقة! الشغل بدأ ✔");
    },
    endShift: async () => {
      let p = null; try { p = await Promise.race([getPosition(), new Promise((_, rj) => setTimeout(() => rj("timeout"), 8000))]); } catch (e) { /* */ }
      return run(() => rpc("end_shift", { p_lat: p?.lat ?? null, p_lng: p?.lng ?? null }), "اتسجل إنهاء الشغل. يعطيك العافية");
    },
    // ---- العملاء: ملاحظات وصور ----
    saveNotes: (id, notes) => run(() => supabase.from("customers").update({ notes: notes || null }).eq("id", id), "اتحفظت الملاحظات"),
    listPhotos: async (cid) => {
      const { data: files, error } = await supabase.storage.from(PHOTOS).list(cid, { limit: 60, sortBy: { column: "created_at", order: "desc" } });
      if (error || !files?.length) return [];
      const list = files.filter((f) => f.name && !f.name.startsWith("."));
      if (!list.length) return [];
      const paths = list.map((f) => `${cid}/${f.name}`);
      const { data: urls } = await supabase.storage.from(PHOTOS).createSignedUrls(paths, 3600);
      return (urls || []).map((u, i) => ({ path: paths[i], url: u.signedUrl, at: list[i].created_at })).filter((x) => x.url);
    },
    uploadPhoto: async (cid, file) => {
      try {
        const blob = await compressImage(file);
        const { error } = await supabase.storage.from(PHOTOS).upload(`${cid}/${Date.now()}-${Math.random().toString(36).slice(2, 6)}.${extOf(blob)}`, blob, { contentType: blob.type || "image/jpeg" });
        if (error) throw error;
        notify("اترفعت الصورة ✔"); return true;
      } catch (e) { notify(/bucket|not found/i.test(errMsg(e)) ? "مكان الصور مش متجهز. شغّل ملف 04_warehouses_vans.sql" : errMsg(e), "err"); return false; }
    },
    deletePhoto: async (path) => { const { error } = await supabase.storage.from(PHOTOS).remove([path]); if (error) notify(errMsg(error), "err"); else notify("اتمسحت الصورة"); return !error; },
    upsertCustomer: (c, mine = false) => run(() => {
      const row = { shop: c.shop, contact: c.contact || null, phone: c.phone || null, route: c.route, address: c.address || null, code: c.code || null };
      if (c.loc !== undefined) Object.assign(row, c.loc
        ? { lat: c.loc.lat, lng: c.loc.lng, location_at: new Date().toISOString(), location_by: session.user.id }
        : { lat: null, lng: null, location_at: null, location_by: null });
      if (c.id) return supabase.from("customers").update(row).eq("id", c.id).select().single();
      return supabase.from("customers").insert({ ...row, created_by: mine ? session.user.id : null }).select().single();
    }, c.id ? "تم حفظ بيانات العميل" : "تمت إضافة العميل"),
    setCustomerLocation: (id, lat, lng) => run(() => rpc("set_customer_location", { p_customer: id, p_lat: lat, p_lng: lng }), "اتسجل مكان العميل ✔"),
    reportLocation: (p) => { rpc("report_location", { p_lat: p.lat, p_lng: p.lng, p_accuracy: p.accuracy ?? null }).then(() => {}, () => {}); },
    deleteCustomer: (id) => run(() => supabase.from("customers").delete().eq("id", id), "تم حذف العميل"),
    upsertRep: (r) => {
      const extra = data?.whReady ? { p_role: r.role || "rep", p_warehouse: r.warehouseId || null } : {};
      return run(() => r.id
        ? rpc("admin_update_user", { p_id: r.id, p_username: r.username, p_password: r.password || null, p_name: r.name, p_phone: r.phone || null, p_target: N(r.target), p_commission: N(r.commission), p_routes: r.routes, p_active: r.active, ...extra })
        : rpc("admin_create_user", { p_username: r.username, p_password: r.password, p_name: r.name, p_phone: r.phone || null, p_target: N(r.target), p_commission: N(r.commission), p_routes: r.routes, p_active: r.active, ...extra }),
      "تم حفظ بيانات الموظف");
    },
    deleteRep: (id) => run(() => rpc("admin_delete_user", { p_id: id }), "تم تحديث فريق المبيعات"),
    cancelInvoice: (id) => run(() => rpc("cancel_invoice", { p_id: id }), "تم إلغاء الفاتورة وإرجاع الكمية للمخزون"),
    requestEdit: (invoiceId, qtyMap, reason) => run(() => rpc("request_invoice_edit", {
      p_invoice: invoiceId, p_reason: reason,
      p_items: Object.entries(qtyMap).map(([pid, qty]) => ({ pid, qty: Math.max(0, N(qty)) })),
    }), "اتبعت طلب التعديل للإدارة، والفاتورة هتتعدل بعد الموافقة"),
    decideEdit: (id, approve, note) => run(() => rpc("decide_invoice_edit", { p_request: id, p_approve: approve, p_note: note || null }),
      approve ? "تمت الموافقة واتعدلت الفاتورة والمخزون" : "تم رفض طلب التعديل"),
    // lines: [{pid, qty, bonus, tasting, gift}] • discounts: [{type, amount}]
    createInvoice: async (customerId, lines, paid = null, discounts = [], meta = {}) => {
      const args = {
        ...(data?.acc?.ready ? { p_paid: paid == null ? null : N(paid) } : {}),
        ...(data?.catalogReady ? { p_discounts: discounts.filter((d) => N(d.amount) > 0).map((d) => ({ type: d.type, amount: N(d.amount) })) } : {}),
        p_customer: customerId,
        p_items: lines.map((x) => ({ pid: x.pid, qty: N(x.qty), bonus: Math.floor(N(x.bonus)), tasting: Math.floor(N(x.tasting)), gift: Math.floor(N(x.gift)) }))
          .filter((x) => x.qty > 0 || x.bonus > 0 || x.tasting > 0 || x.gift > 0),
      };
      // المندوب: كل فاتورة ليها رقم مرجعي، ولو النت فاصل بتتحفظ على الموبايل
      const canQueue = profile?.role === "rep" && (data?.offReady || isOffReady(profile.id));
      const ref = newRef();
      const queue = () => {
        const item = { ref, at: new Date().toISOString(), args, status: "pending", customerName: meta.customerName || "", total: N(meta.total) };
        saveOutbox((cur) => [...cur, item]);
        return { ok: true, data: { offline: true, ref, total: N(meta.total) } };
      };
      if (canQueue && (navigator.onLine === false || !online || offlineData)) return queue();
      try {
        const res = canQueue ? await withTimeout(rpc("sell_ref", { ...args, p_ref: ref })) : await rpc(data?.acc?.ready ? "sell" : "create_invoice", args);
        if (res.error) throw res.error;
        await reload();
        return { ok: true, data: res.data };
      } catch (e) {
        if (canQueue && isNetErr(e)) return queue();
        const m = errMsg(e); notify(m, "err"); return { ok: false, error: m };
      }
    },
    retryOutbox: (ref) => { saveOutbox((cur) => cur.map((x) => (x.ref === ref ? { ...x, status: "pending", error: "" } : x))); setTimeout(syncOutbox, 50); },
    dropOutbox: (ref) => saveOutbox((cur) => cur.filter((x) => x.ref !== ref)),
    syncOutbox: () => syncOutbox(),
    reset: () => setAsk({
      msg: "سيتم حذف كل الفواتير ودفعات الإنتاج وحركة المخازن، وتفريغ كل العربيات، وإرجاع المخزون (المخزن الرئيسي) والأسعار للقيم الافتتاحية. العملاء والموظفين مش هيتمسحوا. متأكد؟",
      onYes: () => run(() => rpc("reset_demo"), "تم تصفير المبيعات والمخزون"),
    }),
    changePassword: (pw) => run(() => supabase.auth.updateUser({ password: pw }), "تم تغيير كلمة المرور"),
    // ---- الحسابات ----
    accRpc: (name, args, okMsg) => run(() => rpc(name, args), okMsg),
    createReturn: (invoiceId, items, refund, box, note) => run(() => rpc("create_return", { p_invoice: invoiceId, p_items: items, p_refund: N(refund), p_box: box || null, p_note: note || null }), "اتسجل المرتجع ✔"),
    voidReturn: (id, reason) => run(() => rpc("void_return", { p_id: id, p_reason: reason }), "اتلغى المرتجع"),
    logCall: (c) => run(() => rpc("log_call", { p_customer: c.customer, p_phone: c.phone || null, p_result: c.result, p_buy_status: c.buy, p_needs_visit: !!c.visit, p_rep: c.visit ? c.rep : null,
      p_next: c.next, p_notes: c.notes || null, p_fix: c.fix }), c.visit ? "اتسجلت المكالمة واتبعتت زيارة للمندوب ✔" : "اتسجلت المكالمة ✔"),
    closeVisit: (id, status, note) => run(() => rpc("close_visit", { p_call: id, p_status: status, p_note: note || null }), status === "done" ? "اتسجلت الزيارة ✔" : "اتلغت الزيارة"),
    accSave: (table, row, okMsg) => run(() => (row.id ? supabase.from(table).update(row).eq("id", row.id) : supabase.from(table).insert(row)), okMsg),
    accDelete: (table, id, okMsg) => run(() => supabase.from(table).delete().eq("id", id), okMsg),
    // ---- إعدادات الشركة ----
    saveCompany: (c) => run(() => supabase.from("app_settings").update({
      company_name: c.name.trim(), company_tagline: c.tagline.trim(), company_phone: c.phone.trim() || null,
      company_address: c.address.trim() || null, invoice_footer: c.footer.trim(), updated_at: new Date().toISOString(),
    }).eq("id", 1), "تم حفظ بيانات الشركة"),
    uploadLogo: (file) => run(async () => {
      const img = await compressImage(file, 600, 0.9); // WebP بيحافظ على الخلفية الشفافة
      const path = `logo-${Date.now()}.${extOf(img)}`;
      const up = await supabase.storage.from("branding").upload(path, img, { upsert: false, contentType: img.type || "image/png" });
      if (up.error) return up;
      const url = supabase.storage.from("branding").getPublicUrl(path).data.publicUrl;
      return supabase.from("app_settings").update({ logo_url: url, updated_at: new Date().toISOString() }).eq("id", 1);
    }, "اللوجو اتغير ✔"),
    removeLogo: () => run(() => supabase.from("app_settings").update({ logo_url: null }).eq("id", 1), "رجعنا للوجو الافتراضي"),
    savePackSize: (n) => run(() => supabase.from("app_settings").update({ pack_size: Math.floor(N(n)) }).eq("id", 1), "تم حفظ عدد الأظرف في الباكتة"),
    saveProductInfo: (p) => run(() => {
      const ext = data?.catalogReady ? { code: (p.code || "").trim() || null, category: (p.category || "").trim(), unit_name: (p.unit || "باكتة").trim(),
        piece_name: (p.piece || "ظرف").trim(), pieces: Math.max(1, Math.floor(N(p.pieces) || 1)), is_gift: !!p.isGift } : {};
      return p.isNew
      ? (async () => {
        const id = "p_" + Date.now().toString(36);
        const a = await supabase.from("products").insert({ id, name: p.name.trim(), short: p.short.trim(), price: N(p.price), sort: N(p.sort), active: true, ...ext });
        if (a.error) return a;
        return supabase.from("product_costs").upsert({ product_id: id, raw: N(p.cost), pack: 0, items: [{ name: "تكلفة الوحدة", amount: N(p.cost), per: "pack" }] });
      })()
      : supabase.from("products").update({ name: p.name.trim(), short: p.short.trim(), sort: N(p.sort), active: p.active, ...(p.price != null ? { price: N(p.price) } : {}), ...ext }).eq("id", p.id); },
    p.isNew ? "اتضاف الصنف ✔" : "تم حفظ الصنف"),
    saveRoutes: (routes, renames) => run(() => rpc("save_routes", { p_routes: routes, p_renames: renames }), "تم حفظ خطوط السير"),
    startFresh: (word, delCustomers, delStaff) => run(() => rpc("start_fresh", { p_confirm: word, p_delete_customers: delCustomers, p_delete_staff: delStaff }), "تم مسح البيانات. السيستم جاهز تبدأ عليه من جديد"),
    logout: () => { if (profile && profile.role !== "rep") clearSnapshot(profile.id); return supabase.auth.signOut(); },
  };

  let screen;
  if (!configured) screen = <NotConfigured />;
  else if (session && !profile && !loadErr) screen = <SkeletonApp />;
  else if (session === undefined) screen = <FullScreen><div className="text-white flex items-center gap-2"><Spin size={24} />جاري التحميل...</div></FullScreen>;
  else if (!session || !profile) screen = <Login initialErr={loadErr} />;
  else if (!data && !loadErr) screen = <SkeletonApp />;
  else if (!data) screen = <FullScreen><div className="bg-white rounded-2xl p-6 text-center">{loadErr ? <><ErrBox text={loadErr} /><button className={btnP} onClick={reload}>إعادة المحاولة</button></> : <div className="flex items-center gap-2"><Spin />جاري تحميل البيانات...</div>}</div></FullScreen>;
  else if (data.license.locked) screen = <LicenseLocked lic={data.license} onLogout={act.logout} onRetry={reload} />;
  else if (!data.whReady && profile.role !== "admin") screen = <FullScreen><div className="bg-white rounded-2xl p-6 max-w-md text-center"><AlertTriangle className="mx-auto text-amber-600 mb-2" size={32} /><div className="font-bold mb-1">النظام بيتحدّث</div><p className="text-sm text-stone-600 mb-4">الإدارة لازم تشغّل ملف التحديث الجديد في قاعدة البيانات. جرّب كمان شوية.</p><button className={btnS} onClick={act.logout}><LogOut size={16} />خروج</button></div></FullScreen>;
  else if (data.settings.maintenance && profile.role !== "admin") screen = <MaintenancePage info={{ message: data.settings.maintenanceMessage, phone: data.settings.maintenancePhone, until: data.settings.maintenanceUntil }} onLogout={act.logout} />;
  else if (profile.role === "admin") screen = <Admin data={data} act={act} live={live && online} />;
  else if (profile.role === "hr") screen = <HRPortal data={data} act={act} live={live && online} />;
  else if (profile.role === "keeper") screen = <KeeperPortal data={data} act={act} live={live && online} />;
  else if (profile.role === "accountant") screen = <AccountantPortal data={data} act={act} live={live && online} />;
  else if (profile.role === "callcenter") screen = <CallCenterPortal data={data} act={act} live={live && online} />;
  else {
    const rep = data.reps.find((r) => r.id === profile.id) || {
      id: profile.id, name: profile.name, username: profile.username, target: N(profile.target),
      commission: N(profile.commission), routes: profile.routes || [], active: profile.active, warehouseId: profile.warehouse_id || null,
    };
    screen = <RepPortal data={data} rep={rep} act={act} live={live && online} />;
  }

  return (
    <div dir="rtl" lang="ar" className="min-h-screen bg-stone-100 text-stone-800">
      {data && stale && <div role="status" className="fixed top-2 left-1/2 -translate-x-1/2 z-[70] flex items-center gap-1.5 bg-white/95 border border-stone-200 shadow text-xs text-stone-600 rounded-full px-3 py-1"><Spin size={12} />بيتحدث…</div>}
      {data && profile.role === "rep" && <OfflineBar online={online && !offlineData} outbox={outbox} act={act} />}
      {profile?.username === "support" && data && (
        <div className="fixed bottom-3 left-3 z-[60] flex items-center gap-2 bg-sky-800 text-white text-sm rounded-full pl-1.5 pr-3 py-1.5 shadow-lg">
          <Headset size={16} />إنت داخل كدعم فني
          <button className="bg-white/15 hover:bg-white/25 rounded-full px-3 py-1" onClick={act.logout}>خروج</button>
        </div>)}
      {screen}
      {ask && (
        <Modal title="تأكيد" onClose={() => setAsk(null)}>
          <div className="flex gap-3 items-start mb-5"><AlertTriangle className="text-amber-600 shrink-0" /><p>{ask.msg}</p></div>
          <div className="flex gap-2 justify-end">
            <button className={btnS} onClick={() => setAsk(null)}>إلغاء</button>
            <button className={btnP + " !bg-rose-600 hover:!bg-rose-700"} onClick={() => { ask.onYes(); setAsk(null); }}>نعم، تأكيد</button>
          </div>
        </Modal>
      )}
      {toast && (
        <div className={"fixed bottom-20 md:bottom-6 inset-x-4 mx-auto w-fit max-w-[90vw] z-[60] text-white px-4 py-2 rounded-xl shadow-lg flex items-center gap-2 " + (toast.type === "err" ? "bg-rose-700" : "bg-stone-900")}>
          {toast.type === "err" ? <AlertTriangle size={18} className="shrink-0" /> : <CheckCircle size={18} className="text-emerald-400 shrink-0" />}{toast.msg}
        </div>
      )}
    </div>
  );
}

function NotConfigured() {
  return (
    <FullScreen>
      <div className="bg-white rounded-2xl p-6 max-w-lg">
        <h1 className="font-bold text-lg mb-2 flex items-center gap-2"><AlertTriangle className="text-amber-600" />التطبيق مش متوصل بـ Supabase</h1>
        <p className="text-sm text-stone-600 leading-7">ضيف المتغيرين <code dir="ltr" className="bg-stone-100 px-1 rounded">VITE_SUPABASE_URL</code> و <code dir="ltr" className="bg-stone-100 px-1 rounded">VITE_SUPABASE_ANON_KEY</code> في ملف <code dir="ltr">.env.local</code> على جهازك، أو في Vercel → Settings → Environment Variables، وبعدين اعمل Redeploy.</p>
      </div>
    </FullScreen>
  );
}

/* ======================= وضع الصيانة ======================= */
function MaintenancePage({ info, onLogout, onAdminLogin, onRetry }) {
  const phone = (info?.phone || "").trim();
  const wa = waNumber(phone);
  const until = info?.until ? new Date(info.until) : null;
  return (
    <FullScreen>
      <div className="bg-white rounded-2xl shadow-xl p-6 max-w-md w-full text-center space-y-4">
        <div className="flex justify-center"><div className="p-4 rounded-full bg-amber-100 text-amber-800"><Wrench size={40} /></div></div>
        <div>
          <h1 className="text-2xl font-bold">التطبيق في الصيانة</h1>
          <p className="text-stone-600 mt-2 leading-7 whitespace-pre-line">{info?.message?.trim() || "بنعمل تحديثات عشان نخدمكم أحسن. هنرجع قريب إن شاء الله."}</p>
          {until && until > new Date() && <p className="text-sm text-brand-800 mt-2">متوقع نرجع: <b>{until.toLocaleString("ar-EG-u-nu-latn", { weekday: "long", hour: "numeric", minute: "2-digit" })}</b></p>}
        </div>
        {phone && (
          <div className="bg-stone-50 rounded-xl p-3 space-y-2">
            <div className="text-sm text-stone-600">للتواصل</div>
            <div className="text-2xl font-bold tabular-nums select-all" dir="ltr">{phone}</div>
            <div className="flex gap-2 justify-center flex-wrap">
              <a href={"tel:" + phone.replace(/[^\d+]/g, "")} className={btnP}><Phone size={18} />اتصال</a>
              {wa && <a href={`https://wa.me/${wa}`} target="_blank" rel="noopener noreferrer" className={btnP + " !bg-emerald-600 hover:!bg-emerald-700"}><MessageCircle size={18} />واتساب</a>}
            </div>
          </div>
        )}
        <div className="flex gap-2 justify-center flex-wrap text-sm">
          {onRetry && <button className={btnS} onClick={onRetry}><RotateCcw size={16} />جرّب تاني</button>}
          {onLogout && <button className={btnS} onClick={onLogout}><LogOut size={16} />خروج</button>}
          {onAdminLogin && <button className="text-stone-400 hover:text-stone-700 underline px-2" onClick={onAdminLogin}>دخول الإدارة</button>}
        </div>
      </div>
    </FullScreen>
  );
}

/* الأدمن: تشغيل وإيقاف الصيانة */
function MaintenanceModal({ data, act, onClose }) {
  const st = data.settings;
  const [msg, setMsg] = useState(st.maintenanceMessage || "");
  const [phone, setPhone] = useState(st.maintenancePhone || "");
  const [until, setUntil] = useState(st.maintenanceUntil ? isoLocal(st.maintenanceUntil) : "");
  const [busy, setBusy] = useState(false);
  const save = async (on) => {
    setBusy(true);
    const r = await act.saveMaintenance({ on, message: msg, phone, until: until ? new Date(until).toISOString() : null });
    setBusy(false);
    if (r.ok) onClose();
  };
  return (
    <Modal title="وضع الصيانة" onClose={onClose}>
      <div className={"rounded-xl p-3 mb-4 text-sm flex items-center gap-2 " + (st.maintenance ? "bg-rose-50 text-rose-800" : "bg-emerald-50 text-emerald-800")}>
        <span className={"w-2.5 h-2.5 rounded-full " + (st.maintenance ? "bg-rose-600" : "bg-emerald-600")} />
        {st.maintenance ? "التطبيق مقفول على المناديب ومسؤولين المخازن دلوقتي" : "التطبيق شغال عادي دلوقتي"}
      </div>
      <Field label="رسالة تظهر للموظفين"><textarea id="mt-msg" rows={3} className={inp} value={msg} onChange={(e) => setMsg(e.target.value)} placeholder="بنعمل تحديثات عشان نخدمكم أحسن. هنرجع قريب إن شاء الله." /></Field>
      <Field label="رقم للتواصل"><input id="mt-phone" className={inp} dir="ltr" inputMode="tel" value={phone} onChange={(e) => setPhone(e.target.value)} placeholder="01xxxxxxxxx" /></Field>
      <Field label="متوقع يرجع إمتى؟ (اختياري)"><input id="mt-until" type="datetime-local" className={inp} value={until} onChange={(e) => setUntil(e.target.value)} /></Field>
      <p className="text-xs text-stone-500 mb-3">إنت كأدمن هتفضل داخل عادي. الموظفين اللي فاتحين التطبيق هتظهرلهم صفحة الصيانة على طول، ومش هيقدروا يبيعوا لحد ما تفتحه.</p>
      <div className="flex gap-2 flex-wrap">
        {st.maintenance ? (
          <>
            <button className={btnP + " !bg-emerald-600 hover:!bg-emerald-700 flex-1"} disabled={busy} onClick={() => save(false)}>{busy ? <Spin /> : <Play size={18} />}افتح التطبيق</button>
            <button className={btnS} disabled={busy} onClick={() => save(true)}><Save size={18} />حفظ الرسالة بس</button>
          </>
        ) : (
          <button className={btnP + " !bg-rose-600 hover:!bg-rose-700 flex-1"} disabled={busy} onClick={() => save(true)}>{busy ? <Spin /> : <Wrench size={18} />}قفل التطبيق للصيانة</button>
        )}
      </div>
    </Modal>
  );
}
const isoLocal = (iso) => { const d = new Date(iso); d.setMinutes(d.getMinutes() - d.getTimezoneOffset()); return d.toISOString().slice(0, 16); };

/* ======================= شاشة الدخول ======================= */
function Login({ initialErr }) {
  const [maint, setMaint] = useState(null);
  const [lic, setLic] = useState(null);
  const [, setTick] = useState(0);
  const [adminLogin, setAdminLogin] = useState(false);
  const checkMaint = useCallback(() => {
    supabase.rpc("get_public_info").then(({ data: d, error }) => {
      if (error || !d) { supabase.rpc("get_maintenance").then(({ data: m }) => setMaint(m && m.on ? m : null), () => {}); return; }
      applyConfig({ brand: { name: d.company, tagline: d.tagline, logo: d.logo || "" } });
      setMaint(d.maintenance?.on ? d.maintenance : null);
      setLic(licenseInfo(d.license));
      setTick((t) => t + 1);
    }, () => {});
  }, []);
  useEffect(() => { checkMaint(); const t = setInterval(checkMaint, 30000); return () => clearInterval(t); }, [checkMaint]);
  if (lic?.locked) return <LicenseLocked lic={lic} onRetry={checkMaint} />;
  if (maint && !adminLogin) return <MaintenancePage info={maint} onRetry={checkMaint} onAdminLogin={() => setAdminLogin(true)} />;
  return <LoginForm initialErr={initialErr} />;
}

/* صفحة انتهاء الفترة التجريبية / الاشتراك الموقوف (بتظهر للكل حتى الأدمن) */
function LicenseLocked({ lic, onLogout, onRetry }) {
  const phone = (lic?.vendorPhone || "").trim();
  const wa = waNumber(phone);
  return (
    <FullScreen>
      <div className="bg-white rounded-2xl shadow-xl p-6 max-w-md w-full text-center space-y-4">
        <div className="flex justify-center"><div className="p-4 rounded-full bg-amber-100 text-amber-800"><Hourglass size={40} /></div></div>
        <div>
          <h1 className="text-2xl font-bold">{lic?.plan === "suspended" ? "الاشتراك موقوف مؤقتاً" : lic?.plan === "trial" ? "الفترة التجريبية خلصت" : "الاشتراك انتهى"}</h1>
          {lic?.suspendMessage && <p className="mt-3 bg-amber-50 border border-amber-200 rounded-xl p-3 text-amber-900 font-semibold leading-7 whitespace-pre-line">{lic.suspendMessage}</p>}
          <p className="text-stone-600 mt-2 leading-7">بياناتك كلها محفوظة ومش هتضيع. فعّل الاشتراك وكمّل شغلك من نفس المكان اللي وقفت عنده.</p>
        </div>
        {phone && (
          <div className="bg-stone-50 rounded-xl p-3 space-y-2">
            <div className="text-sm text-stone-600">للتفعيل تواصل مع {lic.vendorName || "مزوّد النظام"}</div>
            <div className="text-2xl font-bold tabular-nums select-all" dir="ltr">{phone}</div>
            <div className="flex gap-2 justify-center flex-wrap">
              <a href={"tel:" + phone.replace(/[^\d+]/g, "")} className={btnP}><Phone size={18} />اتصال</a>
              {wa && <a href={`https://wa.me/${wa}?text=${encodeURIComponent("عايز أفعّل اشتراك نظام " + BRAND.name)}`} target="_blank" rel="noopener noreferrer" className={btnP + " !bg-emerald-600 hover:!bg-emerald-700"}><MessageCircle size={18} />واتساب</a>}
            </div>
          </div>
        )}
        <div className="flex gap-2 justify-center flex-wrap text-sm">
          {onRetry && <button className={btnS} onClick={onRetry}><RotateCcw size={16} />اتفعّل؟ جرّب تاني</button>}
          {onLogout && <button className={btnS} onClick={onLogout}><LogOut size={16} />خروج</button>}
        </div>
      </div>
    </FullScreen>
  );
}

/* شريط النت للمندوب: مفيش نت / فواتير مستنية تتبعت / فواتير اترفضت */
function OfflineBar({ online, outbox, act }) {
  const [open, setOpen] = useState(false);
  const pend = outbox.filter((o) => o.status !== "failed"), failed = outbox.filter((o) => o.status === "failed");
  if (online && !outbox.length) return null;
  return (
    <div className={"w-full text-sm px-4 py-2 " + (failed.length ? "bg-rose-600 text-white" : online ? "bg-sky-600 text-white" : "bg-stone-800 text-white")}>
      <div className="flex items-center gap-2 flex-wrap justify-center">
        {online ? <Wifi size={16} /> : <WifiOff size={16} />}
        <span className="font-semibold">{online ? "النت رجع" : "مفيش نت — تقدر تبيع عادي والفواتير هتتحفظ على الموبايل"}</span>
        {pend.length > 0 && <span>• {nf(pend.length)} فاتورة مستنية تتبعت{online ? "…" : ""}</span>}
        {failed.length > 0 && <button className="underline font-semibold" onClick={() => setOpen(!open)}>• {nf(failed.length)} فاتورة اترفضت، شوفها</button>}
        {online && pend.length > 0 && <button className="underline" onClick={act.syncOutbox}>ابعت دلوقتي</button>}
      </div>
      {open && failed.length > 0 && <div className="mt-2 space-y-2 max-w-xl mx-auto">
        {failed.map((o) => (
          <div key={o.ref} className="bg-white text-stone-800 rounded-lg p-2">
            <div className="font-semibold">{o.customerName || "فاتورة"} — {money(o.total)} <span className="text-xs text-stone-500">{new Date(o.at).toLocaleString("ar-EG-u-nu-latn", { hour: "numeric", minute: "2-digit", day: "numeric", month: "short" })}</span></div>
            <div className="text-xs text-rose-700 my-1">{o.error}</div>
            <div className="flex gap-2"><button className={btnS + " !py-1 text-xs"} onClick={() => act.retryOutbox(o.ref)}>حاول تاني</button>
              <button className={btnS + " !py-1 text-xs !text-rose-700"} onClick={() => { if (window.confirm("تمسح الفاتورة دي؟ مش هتتسجل خالص")) act.dropOutbox(o.ref); }}>امسحها</button></div>
          </div>))}
      </div>}
    </div>
  );
}

/* رسالة المزوّد لكل المستخدمين + تذكير الاشتراك للأدمن */
function VendorNotice({ lic, admin = false }) {
  if (!lic || lic.locked) return null;
  const phone = lic.vendorPhone ? <a className="underline" href={"tel:" + lic.vendorPhone.replace(/[^\d+]/g, "")} dir="ltr">{lic.vendorPhone}</a> : null;
  return (
    <>
      {lic.readOnly && <div className="w-full text-sm font-semibold py-2 px-4 flex items-center justify-center gap-2 flex-wrap bg-rose-700 text-white text-center">
        <Lock size={16} className="shrink-0" />النظام في وضع «قراءة بس» لحد تجديد الاشتراك: تقدر تشوف بياناتك بس مش هينفع تسجّل حاجة جديدة.{lic.suspendMessage ? " " + lic.suspendMessage : ""} {phone}</div>}
      {lic.notice && <div className="w-full text-sm font-semibold py-2 px-4 flex items-center justify-center gap-2 flex-wrap bg-amber-100 text-amber-950 whitespace-pre-line text-center"><Bell size={16} className="shrink-0" />{lic.notice}</div>}
      {admin && lic.overdue && <div className="w-full text-sm font-semibold py-2 px-4 flex items-center justify-center gap-2 flex-wrap bg-rose-600 text-white">
        <AlertTriangle size={16} />الاشتراك انتهى. النظام هيقف {lic.graceLeft > 0 ? `بعد ${nf(lic.graceLeft)} يوم` : "النهارده"} لو ماتجددش، والبيانات محفوظة. {phone}</div>}
      {admin && !lic.overdue && lic.plan === "active" && lic.paidDaysLeft != null && lic.paidDaysLeft <= 5 && <div className="w-full text-sm font-semibold py-2 px-4 flex items-center justify-center gap-2 flex-wrap bg-sky-100 text-sky-900">
        <Hourglass size={16} />الاشتراك بيتجدد يوم {new Date(lic.paidUntil).toLocaleDateString("ar-EG-u-nu-latn", { day: "numeric", month: "long" })} (باقي {nf(lic.paidDaysLeft)} يوم). {phone}</div>}
    </>
  );
}

/* شريط الفترة التجريبية للأدمن */
function TrialBanner({ lic }) {
  if (!lic || lic.plan !== "trial" || lic.locked) return null;
  const d = lic.daysLeft;
  return (
    <div className={"w-full text-sm font-semibold py-2 px-4 flex items-center justify-center gap-2 flex-wrap " + (d <= 3 ? "bg-rose-600 text-white" : "bg-sky-100 text-sky-900")}>
      <Hourglass size={16} />نسخة تجريبية: باقي {nf(d)} {d === 1 ? "يوم" : "يوم"} (لحد {new Date(lic.until).toLocaleDateString("ar-EG-u-nu-latn", { day: "numeric", month: "long" })}). بعدها النظام هيقف لحد التفعيل، والبيانات محفوظة.
      {lic.vendorPhone && <a className="underline" href={"tel:" + lic.vendorPhone.replace(/[^\d+]/g, "")} dir="ltr">{lic.vendorPhone}</a>}
    </div>
  );
}

function LoginForm({ initialErr }) {
  const [u, setU] = useState("");
  const [p, setP] = useState("");
  const [err, setErr] = useState(initialErr || "");
  const [busy, setBusy] = useState(false);
  useEffect(() => { if (initialErr) setErr(initialErr); }, [initialErr]);
  const submit = async (uu = u, pp = p) => {
    if (!uu.trim() || !pp) return setErr("اكتب اسم المستخدم وكلمة المرور");
    setErr(""); setBusy(true);
    const { error } = await supabase.auth.signInWithPassword({ email: toEmail(uu), password: pp });
    setBusy(false);
    if (error) setErr(errMsg(error));
  };
  return (
    <FullScreen>
      <div className={"w-full grid gap-4 " + (SHOW_DEMO ? "max-w-4xl md:grid-cols-2" : "max-w-md")}>
        <form className="bg-white rounded-2xl shadow-xl p-6" onSubmit={(e) => { e.preventDefault(); submit(); }}>
          <div className="flex items-center gap-3 mb-6">
            <Logo size={44} maxWidth={150} onLight />
            <div><h1 className="text-xl font-bold">{BRAND.name}</h1><p className="text-sm text-stone-500">{BRAND.tagline}</p></div>
          </div>
          <Field label="اسم المستخدم"><input id="login-user" className={inp} dir="ltr" value={u} onChange={(e) => setU(e.target.value)} autoComplete="username" autoCapitalize="none" /></Field>
          <Field label="كلمة المرور"><input id="login-pass" type="password" className={inp} dir="ltr" value={p} onChange={(e) => setP(e.target.value)} autoComplete="current-password" /></Field>
          <ErrBox text={err} />
          <button type="submit" className={btnP + " w-full"} disabled={busy}>{busy ? <Spin /> : <Lock size={18} />}تسجيل الدخول</button>
        </form>
        {SHOW_DEMO && (
          <div className="bg-white/95 rounded-2xl shadow-xl p-6">
            <h2 className={h2}><KeyRound size={20} className="text-brand-700" />حسابات تجريبية (اضغط للدخول)</h2>
            <div className="space-y-2">
              {DEMO_ACCOUNTS.map((d) => (
                <button key={d.username} disabled={busy} onClick={() => { setU(d.username); setP(d.password); submit(d.username, d.password); }} className="w-full text-right border border-stone-200 hover:border-brand-500 hover:bg-brand-50 rounded-xl p-3 transition">
                  <div className="flex justify-between items-center gap-2"><span className="font-semibold">{d.name}</span><span className="text-xs bg-stone-100 rounded px-2 py-0.5 font-mono" dir="ltr">{d.username} / {d.password}</span></div>
                  <div className="text-xs text-stone-500 mt-1 flex items-center gap-1"><MapPin size={12} />{d.routes.join(" + ")}</div>
                </button>
              ))}
            </div>
            <p className="text-xs text-rose-700 mt-3">اقفل الأزرار دي (VITE_SHOW_DEMO=false) وغيّر كلمات المرور قبل ما توزّع الرابط.</p>
          </div>
        )}
      </div>
    </FullScreen>
  );
}

function LiveBadge({ live }) {
  return (
    <span className={"inline-flex items-center gap-1 text-xs rounded-full px-2 py-1 " + (live ? "bg-emerald-600/20 text-emerald-300" : "bg-rose-600/30 text-rose-200")} title={live ? "التحديث اللحظي شغال" : "التحديث اللحظي مفصول"}>
      {live ? <Wifi size={12} /> : <WifiOff size={12} />}{live ? "لحظي" : "غير متصل"}
    </span>
  );
}

function PasswordModal({ act, onClose }) {
  const [a, setA] = useState("");
  const [b, setB] = useState("");
  const [err, setErr] = useState("");
  const [busy, setBusy] = useState(false);
  const save = async () => {
    if (a.length < 6) return setErr("كلمة المرور لازم تكون 6 حروف أو أرقام على الأقل");
    if (a !== b) return setErr("كلمتا المرور غير متطابقتين");
    setBusy(true);
    const r = await act.changePassword(a);
    setBusy(false);
    if (r.ok) onClose(); else setErr(r.error);
  };
  return (
    <Modal title="تغيير كلمة المرور" onClose={onClose}>
      <Field label="كلمة المرور الجديدة"><input id="pw-new" type="password" dir="ltr" className={inp} value={a} onChange={(e) => setA(e.target.value)} autoComplete="new-password" /></Field>
      <Field label="تأكيد كلمة المرور"><input id="pw-confirm" type="password" dir="ltr" className={inp} value={b} onChange={(e) => setB(e.target.value)} autoComplete="new-password" /></Field>
      <ErrBox text={err} />
      <button className={btnP + " w-full"} onClick={save} disabled={busy}>{busy ? <Spin /> : <Save size={18} />}حفظ</button>
    </Modal>
  );
}

/* ======================= لوحة الأدمن ======================= */
/* ======================= هيكل الشاشة: قائمة جانبية مجمّعة (كمبيوتر) + قائمة منسدلة (موبايل) ======================= */
function useStoredTab(key, def, valid) {
  const [tab, setTabState] = useState(() => { try { const v = localStorage.getItem(key); return v && valid.includes(v) ? v : def; } catch (e) { return def; } });
  const setTab = useCallback((v) => { setTabState(v); try { localStorage.setItem(key, v); } catch (e) { /* */ } try { window.scrollTo({ top: 0 }); } catch (e) { /* */ } }, [key]);
  useEffect(() => { if (!valid.includes(tab)) setTabState(def); }, [valid.join(","), tab, def]);
  return [tab, setTab];
}
const ccNavGroup = (data) => ({
  label: "الكول سنتر", items: [
    ["cc_queue", "قايمة الاتصال", PhoneCall],
    ["cc_recall", "إعادة الاتصال والمتابعة", PhoneMissed],
    ["cc_visits", "الزيارات المطلوبة", ListChecks, (data.calls || []).filter((c) => c.needsVisit && c.visitStatus === "pending").length],
    ["cc_report", "التقرير اليومي", BarChart3],
    ["cc_log", "سجل المكالمات", History],
  ],
});
const accNavGroup = (data) => ({
  label: "الحسابات", items: [
    ["acc_overview", "نظرة عامة", Landmark, data.acc?.ready ? data.acc.handovers.filter((h) => h.status === "pending").length : 0],
    ["acc_vouchers", "السندات واليومية", BookOpen],
    ["acc_customers", "أرصدة العملاء", Wallet],
    ...(data.dailyReady ? [["acc_aging", "أعمار الديون", Clock3]] : []),
    ["acc_reps", "عهد المناديب", HandCoins],
    ["acc_suppliers", "الموردين", Truck],
    ["acc_reports", "القوائم المالية", FileText],
    ["acc_chart", "دليل الحسابات", FolderTree],
  ],
});

function ShellMenu({ items, onClose, up = false }) {
  return (
    <>
      <div className="fixed inset-0 z-40" onClick={onClose} />
      <div className={"absolute z-50 w-60 bg-white text-stone-800 rounded-xl shadow-xl border border-stone-200 py-1 overflow-hidden " + (up ? "bottom-full mb-2 right-2" : "top-full mt-2 left-2")}>
        {items.map((m, i) => m.sep ? <div key={i} className="my-1 border-t border-stone-100" /> : m.title ? <div key={i} className="px-3 pt-2 pb-1 text-[11px] font-semibold text-stone-400">{m.title}</div> : (
          <button key={i} onClick={() => { onClose(); m.onClick(); }} className={"w-full text-right px-3 py-2 text-sm flex items-center gap-2 hover:bg-stone-50 " + (m.tone === "danger" ? "text-rose-700" : m.tone === "warn" ? "text-amber-700 font-semibold" : "")}>
            <m.icon size={16} className="shrink-0" />{m.label}
          </button>))}
      </div>
    </>
  );
}

function AppShell({ data, live, subtitle, groups, tab, setTab, menu, banners, children }) {
  const [drawer, setDrawer] = useState(false);
  const [menuOpen, setMenuOpen] = useState(null); // "side" | "top"
  const cur = groups.flatMap((g) => g.items).find((x) => x[0] === tab);
  const totalBadges = sum(groups.flatMap((g) => g.items), (x) => N(x[3]));
  // كل مجموعة = زرار واحد في القايمة، وجوّاها تابات فوق الصفحة (بدل قايمة طويلة)
  const curGroup = groups.find((g) => g.items.some((x) => x[0] === tab));
  const [last, setLast] = useState(() => { try { return JSON.parse(localStorage.getItem("nav_last") || "{}"); } catch { return {}; } });
  useEffect(() => { if (curGroup?.label) setLast((m) => { if (m[curGroup.label] === tab) return m; const n = { ...m, [curGroup.label]: tab }; try { localStorage.setItem("nav_last", JSON.stringify(n)); } catch {} return n; }); }, [tab]); // eslint-disable-line
  const openGroup = (g) => setTab(g.items.some((x) => x[0] === last[g.label]) ? last[g.label] : g.items[0][0]);
  const navBtn = (key, label, I, badge, active, onClick) => (
    <button key={key} onClick={onClick} aria-current={active ? "page" : undefined}
      className={"w-full flex items-center gap-2.5 px-3 py-2.5 rounded-lg text-sm text-right transition-colors " + (active ? "bg-brand-700 text-white font-semibold" : "text-stone-300 hover:bg-stone-800 hover:text-white")}>
      <I size={18} className="shrink-0" /><span className="flex-1 truncate">{label}</span>
      {N(badge) > 0 && <span className="bg-rose-600 text-white text-[11px] rounded-full min-w-5 h-5 px-1.5 inline-flex items-center justify-center">{badge}</span>}
    </button>);
  const navList = (onPick) => <div className="space-y-0.5">{groups.flatMap((g, gi) => (g.label
    ? [navBtn("g" + gi, g.label, g.icon || g.items[0][2], sum(g.items, (x) => N(x[3])), g === curGroup, () => { openGroup(g); onPick?.(); })]
    : g.items.map(([k, l, I, b]) => navBtn(k, l, I, b, tab === k, () => { setTab(k); onPick?.(); }))))}</div>;
  const subTabs = curGroup?.label && curGroup.items.length > 1 && (
    <div className="-mx-4 px-4 mb-4 overflow-x-auto"><div role="tablist" aria-label={curGroup.label} className="flex gap-1 border-b border-stone-200 min-w-max">
      {curGroup.items.map(([k, l, I, b]) => (
        <button key={k} role="tab" aria-selected={tab === k} onClick={() => setTab(k)}
          className={"flex items-center gap-1.5 px-3 py-2.5 text-sm whitespace-nowrap border-b-2 -mb-px transition-colors " + (tab === k ? "border-brand-700 text-brand-800 font-semibold" : "border-transparent text-stone-500 hover:text-stone-800")}>
          <I size={16} />{l}{N(b) > 0 && <span className="bg-rose-600 text-white text-[10px] rounded-full min-w-4 h-4 px-1 inline-flex items-center justify-center">{b}</span>}
        </button>))}
    </div></div>);
  const brand = (
    <div className="flex items-center gap-2 min-w-0"><Logo compact size={30} maxWidth={96} className="text-brand-400 shrink-0" />
      <div className="min-w-0"><div className="font-bold truncate">{BRAND.name}</div><div className="text-xs text-stone-400 flex items-center gap-1.5">{subtitle} <LiveBadge live={live} /></div></div></div>
  );
  return (
    <div className="min-h-screen lg:pr-64">
      <aside className="hidden lg:flex fixed inset-y-0 right-0 w-64 bg-stone-900 text-white flex-col z-30">
        <div className="p-4 border-b border-stone-800">{brand}</div>
        <nav className="flex-1 overflow-y-auto p-2" aria-label="القائمة الرئيسية">{navList()}</nav>
        <div className="p-2 border-t border-stone-800 relative">
          <button onClick={() => setMenuOpen(menuOpen === "side" ? null : "side")} className="w-full flex items-center gap-2 px-3 py-2 rounded-lg hover:bg-stone-800 text-sm">
            <UserRound size={18} className="shrink-0 text-stone-400" /><span className="flex-1 text-right truncate">{data.me.name || data.me.username}</span><MoreVertical size={16} className="text-stone-400" />
          </button>
          {menuOpen === "side" && <ShellMenu items={menu} up onClose={() => setMenuOpen(null)} />}
        </div>
      </aside>
      <header className="lg:hidden sticky top-0 z-30 bg-stone-900 text-white shadow">
        <div className="px-2 py-2 flex items-center gap-2 relative">
          <button aria-label="القائمة" onClick={() => setDrawer(true)} className="relative p-2 rounded-lg hover:bg-stone-800"><Menu size={22} />{totalBadges > 0 && <span className="absolute top-1 left-1 w-2.5 h-2.5 rounded-full bg-rose-500" />}</button>
          <Logo compact size={26} maxWidth={70} className="text-brand-400 shrink-0" />
          <div className="min-w-0 flex-1"><div className="font-bold text-sm truncate">{curGroup?.label || cur?.[1] || BRAND.name}</div><div className="text-[11px] text-stone-400 truncate">{BRAND.name}</div></div>
          <LiveBadge live={live} />
          <button aria-label="المزيد" onClick={() => setMenuOpen(menuOpen === "top" ? null : "top")} className="p-2 rounded-lg hover:bg-stone-800"><MoreVertical size={20} /></button>
          {menuOpen === "top" && <ShellMenu items={menu} onClose={() => setMenuOpen(null)} />}
        </div>
      </header>
      {drawer && (
        <div className="lg:hidden fixed inset-0 z-50 bg-black/50" onClick={() => setDrawer(false)}>
          <aside className="absolute inset-y-0 right-0 w-72 max-w-[85vw] bg-stone-900 text-white flex flex-col shadow-2xl" onClick={(e) => e.stopPropagation()}>
            <div className="p-4 border-b border-stone-800 flex items-center justify-between gap-2">{brand}<button aria-label="إغلاق" onClick={() => setDrawer(false)} className="p-1.5 rounded hover:bg-stone-800"><X size={20} /></button></div>
            <nav className="flex-1 overflow-y-auto p-2">{navList(() => setDrawer(false))}</nav>
          </aside>
        </div>
      )}
      {banners}
      <main className="max-w-7xl mx-auto p-4">{subTabs}{children}</main>
      <PoweredBy className="pb-8" />
    </div>
  );
}

function Admin({ data, act, live }) {
  const [pw, setPw] = useState(false);
  const [maint, setMaint] = useState(false);
  const pending = data.requests.filter((r) => r.status === "pending").length;
  const openLoads = data.loadReqs.filter((r) => r.status === "pending" || r.status === "preparing").length;
  const trG = data.tr?.ready ? trNavGroup(data) : null;
  const STAFF_TR = ["tr_staff", "tr_payroll", "tr_attendance"];
  const groups = [
    { items: [["dash", "الرئيسية", LayoutDashboard]] },
    { label: "المبيعات", icon: Receipt, items: [["sales", "سجل الفواتير", Receipt], ["edits", "طلبات التعديل", FilePen, pending], ...(data.retReady ? [["returns", "المرتجعات", Undo2]] : []), ...(data.dailyReady ? [["closings", "تقفيل المناديب", ListChecks, data.closings.filter((c) => c.status === "submitted").length]] : []), ["reports", "تقارير المبيعات", BarChart3]] },
    { label: "العملاء", icon: Users, items: [["crm", "العملاء", Users], ...(data.feat.map ? [["map", "الخريطة", MapIcon]] : [])] },
    data.feat.hr ? { items: [["reps", "المستخدمين والمناديب", UserCog]] } : { label: "الموظفين", icon: UserCog, items: [["reps", "الموظفين والمناديب", UserCog], ...(trG ? trG.items.filter((x) => STAFF_TR.includes(x[0])) : [])] },
    ...(data.feat.hr ? [hrNavGroup(data)] : []),
    { items: [["wh", "المخازن والعربيات", Warehouse, openLoads]] },
    ...(trG ? [{ label: "الخزنة والمصروفات", icon: Wallet, items: trG.items.filter((x) => !STAFF_TR.includes(x[0])) }] : []),
    ...(data.feat.accounting ? [{ ...accNavGroup(data), icon: Landmark }] : []),
    ...(data.ccReady ? [{ ...ccNavGroup(data), icon: PhoneCall }] : []),
    { label: "الإعدادات", icon: Building2, items: [["pricing", "التكاليف والأسعار", Calculator], ["company", "إعدادات الشركة", Building2], ["import", "استيراد من Excel", FileSpreadsheet], ...(data.dailyReady ? [["audit", "سجل التعديلات", History]] : [])] },
  ];
  const keys = groups.flatMap((g) => g.items.map((i) => i[0]));
  const [tab, setTab] = useStoredTab("tab_admin", "dash", keys);
  const menu = [
    { title: "تصدير Excel" },
    ...[["customers", "العملاء"], ["invoices", "الفواتير"], ["reps", "المناديب"], ["inventory", "المخزون"]].map(([k, l]) => ({ label: `تصدير ${l}`, icon: Download, onClick: () => EXPORTS[k](data) })),
    { sep: true },
    ...(data.settings.maintenanceReady ? [{ label: data.settings.maintenance ? "التطبيق في الصيانة: افتحه" : "وضع الصيانة", icon: Wrench, onClick: () => setMaint(true), tone: data.settings.maintenance ? "warn" : "" }] : []),
    { label: "تغيير كلمة المرور", icon: KeyRound, onClick: () => setPw(true) },
    { label: "تصفير المبيعات (للتجربة)", icon: RotateCcw, onClick: act.reset, tone: "danger" },
    { sep: true },
    { label: "خروج", icon: LogOut, onClick: act.logout },
  ];
  const banners = (
    <>
      <TrialBanner lic={data.license} />
      <VendorNotice lic={data.license} admin />
      {data.settings.maintenance && (
        <button onClick={() => setMaint(true)} className="w-full bg-amber-400 text-stone-900 text-sm font-semibold py-2 px-4 flex items-center justify-center gap-2 flex-wrap">
          <Wrench size={16} />التطبيق في وضع الصيانة: المناديب ومسؤولين المخازن مش قادرين يدخلوا.<span className="underline">افتح التطبيق</span>
        </button>
      )}
    </>
  );
  return (
    <AppShell data={data} live={live} subtitle="لوحة تحكم الأدمن" groups={groups} tab={tab} setTab={setTab} menu={menu} banners={banners}>
      {tab === "dash" && !data.whReady && <div className="mb-4"><ErrBox text="فيه تحديث جديد لقاعدة البيانات: شغّل ملف 04_warehouses_vans.sql في Supabase → SQL Editor عشان المخازن والعربيات والبونص يشتغلوا. لحد ما تشغّله، المناديب مش هيقدروا يدخلوا." /></div>}
      {tab === "dash" && <div className="space-y-4"><SetupChecklist data={data} go={setTab} /><Dashboard data={data} go={setTab} /></div>}
      {tab === "closings" && <ClosingsView data={data} act={act} />}
      {tab === "audit" && <AuditView data={data} />}
      {tab === "pricing" && <div className="space-y-4"><Pricing data={data} act={act} /><SettingsCard data={data} act={act} /></div>}
      {tab === "wh" && <AdminWarehouses data={data} act={act} />}
      {tab === "company" && <div className="space-y-4"><CompanySettings data={data} act={act} />{data.dailyReady && <BackupCard data={data} />}</div>}
      {tab === "reports" && <SalesReport data={data} admin />}
      {tab === "crm" && <CRM data={data} act={act} />}
      {tab === "reps" && <Reps data={data} act={act} />}
      {tab === "sales" && <Sales data={data} act={act} />}
      {tab === "edits" && <EditRequests data={data} act={act} />}
      {tab === "returns" && <ReturnsList data={data} act={act} admin />}
      {tab === "map" && <AdminMap data={data} />}
      {tab === "import" && <Suspense fallback={<Spin />}><ImportCenter data={data} act={act} /></Suspense>}
      {tab.startsWith("acc_") && <AccountingHub data={data} act={act} view={tab.slice(4)} go={setTab} />}
      {tab.startsWith("cc_") && <CallCenterHub data={data} act={act} view={tab.slice(3)} go={setTab} />}
      {tab.startsWith("tr_") && <TreasuryHub data={data} act={act} view={tab.slice(3)} go={setTab} />}
      {tab.startsWith("hr_") && <HRHub data={data} act={act} view={tab.slice(3)} go={setTab} />}
      {pw && <PasswordModal act={act} onClose={() => setPw(false)} />}
      {maint && <MaintenanceModal data={data} act={act} onClose={() => setMaint(false)} />}
    </AppShell>
  );
}

/* ======================= بوابة موظف الاتصال ======================= */
function CallCenterPortal({ data, act, live }) {
  const [pw, setPw] = useState(false);
  const groups = [ccNavGroup(data)];
  const keys = groups.flatMap((g) => g.items.map((i) => i[0]));
  const [tab, setTab] = useStoredTab("tab_cc", "cc_queue", keys);
  const [me, setMe] = useState(false);
  const menu = [...(data.feat.hr ? [{ label: "حسابي (الحضور والإجازات)", icon: UserRound, onClick: () => setMe(true) }] : []), { label: "تغيير كلمة المرور", icon: KeyRound, onClick: () => setPw(true) }, { label: "خروج", icon: LogOut, onClick: act.logout }];
  return (
    <AppShell data={data} live={live} subtitle="الكول سنتر" groups={groups} tab={tab} setTab={setTab} menu={menu}>
      <CallCenterHub data={data} act={act} view={tab.slice(3)} go={setTab} />
      {pw && <PasswordModal act={act} onClose={() => setPw(false)} />}
      {me && <MyHR data={data} act={act} onClose={() => setMe(false)} />}
    </AppShell>
  );
}

/* ======================= بوابة المحاسب ======================= */
function AccountantPortal({ data, act, live }) {
  const [pw, setPw] = useState(false);
  const groups = [
    ...(data.feat.accounting ? [accNavGroup(data)] : []),
    ...(data.tr?.ready ? [data.feat.hr ? { ...trNavGroup(data), label: "الخزنة", items: trNavGroup(data).items.filter((x) => !["tr_staff", "tr_payroll", "tr_attendance"].includes(x[0])) } : trNavGroup(data)] : []),
    ...(data.feat.hr ? [hrNavGroup(data)] : []),
    { label: "المبيعات (عرض بس)", items: [["sales", "سجل الفواتير", Receipt], ...(data.retReady ? [["returns", "المرتجعات", Undo2]] : []), ...(data.dailyReady ? [["closings", "تقفيل المناديب", ListChecks, data.closings.filter((c) => c.status === "submitted").length]] : []), ["reports", "تقارير المبيعات", BarChart3]] },
  ];
  const keys = groups.flatMap((g) => g.items.map((i) => i[0]));
  const [tab, setTab] = useStoredTab("tab_accountant", keys[0], keys);
  const [me, setMe] = useState(false);
  const menu = [
    { title: "تصدير Excel" },
    ...[["customers", "العملاء"], ["invoices", "الفواتير"]].map(([k, l]) => ({ label: `تصدير ${l}`, icon: Download, onClick: () => EXPORTS[k](data) })),
    { sep: true },
    ...(data.feat.hr ? [{ label: "حسابي (الحضور والإجازات)", icon: UserRound, onClick: () => setMe(true) }] : []),
    { label: "تغيير كلمة المرور", icon: KeyRound, onClick: () => setPw(true) },
    { label: "خروج", icon: LogOut, onClick: act.logout },
  ];
  return (
    <AppShell data={data} live={live} subtitle="المحاسب" groups={groups} tab={tab} setTab={setTab} menu={menu} banners={<><TrialBanner lic={data.license} /><VendorNotice lic={data.license} admin /></>}>
      {tab.startsWith("acc_") && <AccountingHub data={data} act={act} view={tab.slice(4)} go={setTab} />}
      {tab.startsWith("tr_") && <TreasuryHub data={data} act={act} view={tab.slice(3)} go={setTab} />}
      {tab === "sales" && <Sales data={data} act={act} readOnly />}
      {tab === "returns" && <ReturnsList data={data} act={act} />}
      {tab === "closings" && <ClosingsView data={data} act={act} />}
      {tab === "reports" && <SalesReport data={data} admin />}
      {tab.startsWith("hr_") && <HRHub data={data} act={act} view={tab.slice(3)} go={setTab} />}
      {pw && <PasswordModal act={act} onClose={() => setPw(false)} />}
      {me && <MyHR data={data} act={act} onClose={() => setMe(false)} />}
    </AppShell>
  );
}

/* ======================= بوابة الموارد البشرية ======================= */
function HRPortal({ data, act, live }) {
  const [pw, setPw] = useState(false);
  const [me, setMe] = useState(false);
  const groups = data.feat.hr ? [hrNavGroup(data)] : [{ items: [["hr_dash", "الموارد البشرية", UserCog]] }];
  const keys = groups.flatMap((g) => g.items.map((i) => i[0]));
  const [tab, setTab] = useStoredTab("tab_hr", "hr_dash", keys);
  const menu = [
    { label: "حسابي (الحضور والإجازات)", icon: UserRound, onClick: () => setMe(true) },
    { label: "تغيير كلمة المرور", icon: KeyRound, onClick: () => setPw(true) },
    { label: "خروج", icon: LogOut, onClick: act.logout },
  ];
  return (
    <AppShell data={data} live={live} subtitle="الموارد البشرية" groups={groups} tab={tab} setTab={setTab} menu={menu} banners={<><TrialBanner lic={data.license} /><VendorNotice lic={data.license} /></>}>
      {data.feat.hr ? <HRHub data={data} act={act} view={tab.slice(3)} go={setTab} />
        : <div className={card}><ErrBox text={data.hrReady ? "مديول الموارد البشرية مش مفعّل في باقتك. كلّم مزوّد النظام." : "مديول الـ HR محتاج ملف 21_hr.sql يتشغل في Supabase"} /></div>}
      {pw && <PasswordModal act={act} onClose={() => setPw(false)} />}
      {me && <MyHR data={data} act={act} onClose={() => setMe(false)} />}
    </AppShell>
  );
}

/* ---------- بنود التكلفة (محرر مشترك) ---------- */
function CostItemsEditor({ items, setItems, idPrefix = "ci" }) {
  const upd = (i, k, v) => setItems(items.map((x, j) => (j === i ? { ...x, [k]: v } : x)));
  return (
    <div className="space-y-2">
      {items.map((x, i) => (
        <div key={i} className="grid grid-cols-[1fr_96px_118px_auto] gap-2 items-center">
          <input id={`${idPrefix}-name-${i}`} aria-label="اسم البند" className={inp + " !py-1.5"} value={x.name} onChange={(e) => upd(i, "name", e.target.value)} placeholder="مثال: سعر الشراء" />
          <input id={`${idPrefix}-amt-${i}`} aria-label="المبلغ" type="number" min="0" step="0.01" className={inp + " !py-1.5"} value={x.amount} onChange={(e) => upd(i, "amount", e.target.value)} />
          <select id={`${idPrefix}-per-${i}`} aria-label="على إيه" className={inp + " !py-1.5 !px-2 text-sm"} value={x.per} onChange={(e) => upd(i, "per", e.target.value)}>
            <option value="pack">على الوحدة</option><option value="unit">على القطعة</option>
          </select>
          <button className={btnS + " !px-2 !py-1.5 !text-rose-700"} aria-label="شيل البند" onClick={() => setItems(items.filter((_, j) => j !== i))}><Trash2 size={16} /></button>
        </div>
      ))}
      <button className={btnS + " !py-1.5 text-sm"} onClick={() => setItems([...items, { name: "", amount: "", per: "pack" }])}><Plus size={16} />بند تكلفة</button>
    </div>
  );
}

function CostItemsModal({ p, act, onClose }) {
  const [items, setItems] = useState(p.costItems.map((x) => ({ ...x })));
  const [busy, setBusy] = useState(false);
  const c = itemsCost(items, p.pieces), pr = p.price - c;
  return (
    <Modal title={`بنود تكلفة ${p.short}`} onClose={onClose}>
      <p className="text-sm text-stone-600 mb-3">اكتب كل حاجة بتصرفها على الصنف: سعر الشراء أو الخامات، التغليف، النقل، العمالة... وحدد كل بند محسوب على الباكتة ولا على الظرف الواحد.</p>
      <CostItemsEditor items={items} setItems={setItems} />
      <div className="bg-brand-50 border border-brand-200 rounded-xl p-3 text-sm grid grid-cols-2 gap-1 my-3">
        <span>تكلفة ال{p.unit}:</span><b>{money(c)}</b>
        <span>تكلفة ال{p.piece}:</span><b>{money(c / p.pieces)}</b>
        <span>سعر البيع الحالي:</span><b>{money(p.price)}</b>
        <span>ربح ال{p.unit}:</span><b className={pr >= 0 ? "text-emerald-700" : "text-rose-700"}>{money(pr)} ({pct(p.price ? (pr / p.price) * 100 : 0)})</b>
      </div>
      <p className="text-xs text-stone-500 mb-3">التكلفة الجديدة بتتحسب على الفواتير الجديدة بس. الفواتير القديمة محتفظة بتكلفتها وقت البيع.</p>
      <button className={btnP + " w-full"} disabled={busy || items.some((x) => x.name.trim() && N(x.amount) < 0)} onClick={async () => { setBusy(true); const r = await act.saveCostItems(p.id, items); setBusy(false); if (r.ok) onClose(); }}>{busy ? <Spin /> : <Save size={18} />}حفظ بنود التكلفة</button>
    </Modal>
  );
}

/* ---------- جدول التكاليف والأسعار ---------- */
function PriceRow({ p, act, onCost }) {
  const [price, setPrice] = useState(p.price);
  const [busy, setBusy] = useState(false);
  useEffect(() => { setPrice(p.price); }, [p.price]);
  const c = unitCost(p), pr = N(price) - c;
  return (
    <tr className="border-t align-top">
      <td className={td + " font-semibold"}>{p.short}<div className="text-xs text-stone-500 font-normal">{p.unit}{p.pieces > 1 ? ` = ${nf(p.pieces)} ${p.piece}` : ""}</div></td>
      <td className={td}>
        <button className="text-right hover:bg-brand-50 rounded-lg px-2 py-1 -mx-2 border border-dashed border-stone-300" onClick={onCost}>
          <b>{money(c)}</b> <Edit size={13} className="inline text-brand-700" />
          <div className="text-xs text-stone-500 max-w-[260px] whitespace-normal">{p.costItems.map((x) => `${x.name} ${money(x.amount)}${x.per === "unit" ? "/ظرف" : ""}`).join(" + ")}</div>
        </button>
      </td>
      <td className={td}>{p.pieces > 1 ? money(c / p.pieces) : "—"}</td>
      <td className={td}><input id={"price-" + p.id} type="number" step="0.5" min="0" className={inp + " !py-1 w-24"} value={price} onChange={(e) => setPrice(e.target.value)} /></td>
      <td className={td}>{p.pieces > 1 ? money(N(price) / p.pieces) : "—"}</td>
      <td className={td + (pr >= 0 ? " text-emerald-700" : " text-rose-700") + " font-semibold"}>{money(pr)}</td>
      <td className={td}>{pct(N(price) ? (pr / N(price)) * 100 : 0)}</td><td className={td}>{pct(c ? (pr / c) * 100 : 0)}</td>
      <td className={td}><button className={btnP + " !px-3 !py-1"} disabled={N(price) === p.price || busy} onClick={async () => { setBusy(true); await act.saveProduct({ id: p.id, price }); setBusy(false); }}>{busy ? <Spin size={16} /> : <Save size={16} />}حفظ</button></td>
    </tr>
  );
}

function Pricing({ data, act }) {
  const P = data.products;
  const [costOf, setCostOf] = useState(null);
  const [chg, setChg] = useState(0);        // تغيّر التكلفة %
  const [margin, setMargin] = useState(25); // الهامش المطلوب %
  const editing = costOf && data.products.find((p) => p.id === costOf);
  return (
    <div className="space-y-4">
      <div className={card}>
        <h2 className={h2}><Calculator size={20} className="text-brand-700" />التكاليف وأسعار البيع</h2>
        <div className="overflow-x-auto"><table className="w-full text-sm">
          <thead><tr>{["الصنف", "تكلفة الوحدة (اضغط للتفاصيل)", "تكلفة القطعة", "سعر بيع الوحدة", "سعر القطعة", "ربح الوحدة", "هامش الربح", "العائد", ""].map((h, i) => <th key={i} className={th}>{h}</th>)}</tr></thead>
          <tbody>{P.map((p) => <PriceRow key={p.id} p={p} act={act} onCost={() => setCostOf(p.id)} />)}</tbody>
        </table></div>
        <p className="text-xs text-stone-500 mt-2">السعر الجديد بيظهر للمناديب فوراً، وبيتطبق على الفواتير الجديدة بس. هامش الربح = الربح ÷ سعر البيع، والعائد = الربح ÷ التكلفة.</p>
      </div>

      <div className={card}>
        <h2 className={h2}><Scale size={20} className="text-brand-700" />حاسبة التسعير</h2>
        <div className="grid md:grid-cols-2 gap-4 mb-4">
          <div>
            <div className="text-sm mb-1">لو التكلفة اتغيرت بنسبة: <b className={chg > 0 ? "text-rose-700" : chg < 0 ? "text-emerald-700" : ""}>{chg > 0 ? "+" : ""}{nf(chg)}%</b></div>
            <input id="calc-chg" type="range" min="-30" max="50" step="1" value={chg} onChange={(e) => setChg(Number(e.target.value))} className="w-full accent-brand-700" aria-label="تغير التكلفة" />
          </div>
          <div>
            <div className="text-sm mb-1">هامش الربح اللي عايزه: <b>{nf(margin)}%</b></div>
            <input id="calc-margin" type="range" min="0" max="70" step="1" value={margin} onChange={(e) => setMargin(Number(e.target.value))} className="w-full accent-brand-700" aria-label="الهامش المطلوب" />
          </div>
        </div>
        <div className="grid md:grid-cols-2 gap-3">
          {P.map((p) => {
            const c0 = unitCost(p), c = c0 * (1 + chg / 100), pr = p.price - c, diff = pr - (p.price - c0);
            const suggested = margin < 100 ? Math.ceil((c / (1 - margin / 100)) * 2) / 2 : 0;
            return (
              <div key={p.id} className="border border-brand-200 bg-brand-50 rounded-xl p-3">
                <div className="font-bold mb-2">{p.name}</div>
                <div className="grid grid-cols-2 gap-1 text-sm">
                  <span>التكلفة:</span><b>{money(c)}{chg ? <span className="text-xs text-stone-500 font-normal"> (حالياً {money(c0)})</span> : null}</b>
                  <span>الربح بالسعر الحالي:</span><b className={pr >= 0 ? "text-emerald-700" : "text-rose-700"}>{money(pr)} ({pct(p.price ? (pr / p.price) * 100 : 0)})</b>
                  {chg !== 0 && <><span>الفرق في الربح:</span><b className={diff >= 0 ? "text-emerald-700" : "text-rose-700"}>{diff >= 0 ? "+" : ""}{money(diff)} / {p.unit} • {money(diff * p.stock)} على المخزون</b></>}
                  <span>السعر المقترح لهامش {nf(margin)}%:</span><b className="text-brand-800">{money(suggested)}</b>
                </div>
                {Math.abs(suggested - p.price) >= 0.5 && <button className={btnS + " mt-2 !py-1 text-sm"} onClick={() => act.confirm(`تغيير سعر ${p.short} من ${money(p.price)} لـ ${money(suggested)}؟ هيظهر للمناديب فوراً.`, () => act.saveProduct({ id: p.id, price: suggested }))}><Save size={14} />اعتمد السعر المقترح</button>}
              </div>);
          })}
        </div>
      </div>
      {editing && <CostItemsModal p={editing} act={act} onClose={() => setCostOf(null)} />}
    </div>
  );
}

/* ---------- دفعة شراء / إنتاج بالتكلفة (الأدمن) ---------- */
function BatchForm({ data, act, onClose }) {
  const [pid, setPid] = useState(data.products[0]?.id);
  const prod = data.products.find((p) => p.id === pid);
  const [packets, setPackets] = useState(100);
  const [items, setItems] = useState(() => (prod?.costItems || []).map((x) => ({ ...x })));
  const [updateCost, setUpdateCost] = useState(true);
  const [note, setNote] = useState("");
  const [err, setErr] = useState("");
  const [busy, setBusy] = useState(false);
  const [wh, setWh] = useState(data.warehouses.filter((w) => w.active)[0]?.id || "");
  const boxes = (data.acc?.accounts || []).filter((a) => a.kind && a.active && !a.is_group);
  const [pay, setPay] = useState(boxes[0] ? "box:" + boxes[0].id : "grni"); // box:<id> | sup:<id> | grni
  const unit = itemsCost(items, prod?.pieces || SACHETS), cost = N(packets) * unit;
  const [doc, setDoc] = useState("");
  const save = async () => {
    if (!(N(packets) > 0)) return setErr("اكتب كمية صحيحة");
    if (!fracOk(pid, packets)) return setErr(`الكمية لازم تبقى بعدد صحيح من ال${prod.piece} (${prod.unit} = ${prod.pieces} ${prod.piece})`);
    setBusy(true);
    const r = await act.addPurchase({ pid, packets, items, note, doc, updateCost, warehouseId: wh,
      payAccount: pay.startsWith("box:") ? pay.slice(4) : null, supplier: pay.startsWith("sup:") ? pay.slice(4) : null });
    setBusy(false);
    if (r.ok) onClose(); else setErr(r.error);
  };
  return (
    <Modal title="دفعة شراء / إنتاج جديدة" onClose={onClose}>
      <div className="grid grid-cols-2 gap-3">
        <Field label="الصنف"><select id="batch-product" className={inp} value={pid} onChange={(e) => { setPid(e.target.value); setItems((data.products.find((p) => p.id === e.target.value)?.costItems || []).map((x) => ({ ...x }))); }}>{data.products.map((p) => <option key={p.id} value={p.id}>{p.code ? p.code + " — " : ""}{p.short} ({p.unit})</option>)}</select></Field>
        <Field label={`الكمية (${prod?.unit || "وحدة"})`}><input id="batch-packets" type="number" min="0" step="any" className={inp} value={packets} onChange={(e) => setPackets(e.target.value)} /></Field>
      </div>
      <div className="text-sm text-stone-600 mb-2">تكلفة الدفعة دي (عدّل الأرقام حسب الفاتورة اللي معاك):</div>
      <CostItemsEditor items={items} setItems={setItems} idPrefix="bi" />
      <div className="mt-3">
        {data.whReady && <Field label="يدخل مخزن"><select id="batch-wh" className={inp} value={wh} onChange={(e) => setWh(e.target.value)}>{data.warehouses.filter((w) => w.active).map((w) => <option key={w.id} value={w.id}>{w.name}</option>)}</select></Field>}
        <div className="grid grid-cols-2 gap-x-3">
          <Field label="رقم المستند / فاتورة المورد"><input id="batch-doc" className={inp} value={doc} onChange={(e) => setDoc(e.target.value)} placeholder="مثال: 216" /></Field>
          <Field label="ملاحظة"><input id="batch-note" className={inp} value={note} onChange={(e) => setNote(e.target.value)} /></Field>
        </div>
        {data.acc?.ready && <Field label="اتدفعت إزاي؟ (للحسابات)"><select id="batch-pay" className={inp} value={pay} onChange={(e) => setPay(e.target.value)}>
          <optgroup label="اتدفعت كاش من">{boxes.map((a) => <option key={a.id} value={"box:" + a.id}>{a.name}</option>)}</optgroup>
          {data.acc.suppliers.filter((x) => x.active).length > 0 && <optgroup label="آجل على المورد">{data.acc.suppliers.filter((x) => x.active).map((x) => <option key={x.id} value={"sup:" + x.id}>{x.name}</option>)}</optgroup>}
          <option value="grni">لسه هتتسجل (فاتورة المورد بعدين)</option>
        </select></Field>}
      </div>
      <label className="flex items-center gap-2 text-sm mb-3"><input type="checkbox" checked={updateCost} onChange={(e) => setUpdateCost(e.target.checked)} />حدّث تكلفة الصنف بمتوسط مرجّح (المخزون القديم + الدفعة الجديدة)</label>
      <div className="bg-brand-50 border border-brand-200 rounded-xl p-3 text-sm grid grid-cols-2 gap-1 mb-3">
        {prod?.pieces > 1 && <><span>عدد ال{prod.piece}:</span><b>{nf(Math.round(N(packets) * prod.pieces))}</b></>}
        <span>تكلفة ال{prod?.unit || "وحدة"}:</span><b>{money(unit)}</b><span>إجمالي تكلفة الدفعة:</span><b>{money(cost)}</b>
      </div>
      <ErrBox text={err} />
      <button className={btnP + " w-full"} onClick={save} disabled={busy}>{busy ? <Spin /> : <Plus size={18} />}إضافة للمخزون</button>
    </Modal>
  );
}

/* ---------- فورم إضافة / تعديل عميل ---------- */
function CustomerForm({ init, routes, onSave, onClose, admin = false, locReady = false, gpsOn = false }) {
  const [f, setF] = useState(init ? { ...init, code: init.code || "" } : { shop: "", contact: "", phone: "", route: routes[0] || ROUTES[0], address: "", code: "" });
  const [coords, setCoords] = useState(init && init.lat != null ? `${init.lat}, ${init.lng}` : "");
  const [useMine, setUseMine] = useState(!admin && !init?.id && locReady && gpsOn);
  const [err, setErr] = useState("");
  const [busy, setBusy] = useState(false);
  const set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  const save = async () => {
    if (!f.shop.trim()) return setErr("اسم المحل / الكشك مطلوب");
    if (f.phone && !/^[0-9+\s/\-]{6,}$/.test(f.phone.trim())) return setErr("رقم التليفون غير صحيح");
    let loc;
    if (admin && locReady) {
      if (coords.trim()) { loc = parseCoords(coords); if (!loc) return setErr("الإحداثيات مش مفهومة. الصق رابط خرائط جوجل أو اكتبها كده: 30.0571, 31.2100"); }
      else if (init?.lat != null) loc = null;
    }
    setBusy(true);
    if (useMine && !init?.id) {
      try { const p = await getPosition(); loc = { lat: p.lat, lng: p.lng }; }
      catch (e) { setBusy(false); return setErr((GEO_MSG[e] || GEO_MSG.error) + " أو شيل علامة «سجّل مكاني» واحفظ."); }
    }
    const r = await onSave({ ...f, shop: f.shop.trim(), phone: (f.phone || "").trim(), ...(loc !== undefined ? { loc } : {}) });
    setBusy(false);
    if (r && !r.ok) setErr(r.error);
  };
  const routeList = routes.includes(f.route) ? routes : [f.route, ...routes];
  return (
    <Modal title={init?.id ? "تعديل بيانات عميل" : "إضافة عميل جديد"} onClose={onClose}>
      <Field label="اسم المحل / الكشك *"><input id="cust-shop" className={inp} value={f.shop} onChange={set("shop")} /></Field>
      <div className="grid grid-cols-2 gap-3">
        <Field label="اسم المتعامل"><input id="cust-contact" className={inp} value={f.contact || ""} onChange={set("contact")} /></Field>
        <Field label="رقم التليفون"><input id="cust-phone" className={inp} dir="ltr" inputMode="tel" value={f.phone || ""} onChange={set("phone")} /></Field>
        <Field label="خط السير"><select id="cust-route" className={inp} value={f.route} onChange={set("route")}>{routeList.map((r) => <option key={r}>{r}</option>)}</select></Field>
        <Field label="الكود (اختياري)"><input id="cust-code" className={inp} dir="ltr" value={f.code} onChange={set("code")} placeholder="تلقائي" /></Field>
      </div>
      <Field label="العنوان"><input id="cust-address" className={inp} value={f.address || ""} onChange={set("address")} placeholder="مثال: شارع كعبيش فيصل" /></Field>
      {admin && locReady && <Field label="المكان على الخريطة (اختياري)"><input id="cust-coords" className={inp} dir="ltr" value={coords} onChange={(e) => setCoords(e.target.value)} placeholder="الصق رابط خرائط جوجل أو 30.0571, 31.2100" /></Field>}
      {!admin && !init?.id && locReady && <label className="flex items-start gap-2 text-sm mb-3 bg-sky-50 text-sky-900 rounded-lg p-2"><input type="checkbox" className="mt-1" checked={useMine} onChange={(e) => setUseMine(e.target.checked)} /><span>سجّل مكاني الحالي كمكان المحل<span className="block text-xs text-sky-700">خليها متعلّمة لو إنت واقف عند المحل دلوقتي</span></span></label>}
      <ErrBox text={err} />
      <button className={btnP + " w-full"} onClick={save} disabled={busy}>{busy ? <Spin /> : <CheckCircle size={18} />}حفظ</button>
    </Modal>
  );
}

/* ---------- فلاتر العملاء (مشتركة بين الأدمن والمندوب) ---------- */
// المناطق الفرعية داخل كل خط سير، بتتعرف من كلمات في العنوان
let AREAS = {
  "العجوزة": ["الشاذلي", "النواش", "أبو المحاسن", "شهري", "محكمة الأسرة", "المهندسين", "سفنكس"],
  "الدقي": ["مساكن الجامعة", "المبعوثين", "التحرير", "الأنصار", "نادي الصيد", "ميشيل باخوم", "المشتل", "الرسايات", "جامعة القاهرة", "أولاد علام", "شارع الدقي"],
  "شارع القصر العيني": ["أمام القصر", "الشيخ علي يوسف", "معهد الدراسات"],
  "الطوابق": ["كعبيش", "الشهيد", "المنشية", "نبيل طه", "مريوطية", "أول الطوابق"],
};
const OTHER_AREA = "__other";
const areaOf = (c) => (AREAS[c.route] || []).find((k) => (c.address || "").includes(k)) || OTHER_AREA;
const DAY = 86400000;
const daysSince = (iso) => Math.floor((Date.now() - new Date(iso).getTime()) / DAY);
const LAST_OPTS = [
  ["", "آخر تعامل: الكل"],
  ["7", "اتعامل آخر 7 أيام"],
  ["30", "اتعامل آخر 30 يوم"],
  ["late14", "متأخر أكتر من 14 يوم"],
  ["late30", "متأخر أكتر من 30 يوم"],
  ["late60", "متأخر أكتر من 60 يوم"],
  ["never", "لم يتعامل أبداً"],
];
const SORT_OPTS = [
  ["route", "ترتيب: خط السير"],
  ["top", "الأعلى سحوبات"],
  ["recent", "الأحدث تعاملاً"],
  ["oldest", "الأقدم تعاملاً (محتاج زيارة)"],
  ["name", "الاسم أ-ي"],
];

function customerStats(invoices) {
  const m = {};
  invoices.forEach((i) => {
    const s = m[i.customerId] || (m[i.customerId] = { n: 0, pk: 0, total: 0, last: null, reps: new Set() });
    s.n++; s.pk += sum(i.items, (x) => x.qty); s.total += i.total; s.reps.add(i.repId);
    if (!s.last || i.date > s.last) s.last = i.date;
  });
  return m;
}

function useCustomerFilters(customers, invoices, { reps = [], myPos = null, locReady = false } = {}) {
  const [f, setF] = useState({ q: "", route: "", area: "", last: "", rep: "", phone: "", loc: "", sort: "route" });
  const stats = useMemo(() => customerStats(invoices), [invoices]);
  const set = (k) => (e) => setF((o) => ({ ...o, [k]: e.target.value, ...(k === "route" ? { area: "" } : {}) }));
  const reset = () => setF((o) => ({ q: "", route: "", area: "", last: "", rep: "", phone: "", loc: "", sort: o.sort }));
  const active = ["q", "route", "area", "last", "rep", "phone", "loc"].filter((k) => f[k]).length;
  const empty = { n: 0, pk: 0, total: 0, last: null, reps: new Set() };

  const areaCounts = useMemo(() => {
    const m = {};
    customers.filter((c) => !f.route || c.route === f.route).forEach((c) => { const a = areaOf(c); m[a] = (m[a] || 0) + 1; });
    return m;
  }, [customers, f.route]);

  const list = useMemo(() => {
    const out = customers.filter((c) => {
      const s = stats[c.id] || empty;
      if (f.route && c.route !== f.route) return false;
      if (f.area && areaOf(c) !== f.area) return false;
      if (f.q && ![c.shop, c.contact, c.phone, c.code, c.address].join(" ").includes(f.q.trim())) return false;
      if (f.phone === "yes" && !c.phone) return false;
      if (f.phone === "no" && c.phone) return false;
      if (f.loc === "yes" && !hasLoc(c)) return false;
      if (f.loc === "no" && hasLoc(c)) return false;
      if (f.rep && !(s.reps.has(f.rep) || c.createdBy === f.rep)) return false;
      if (f.last) {
        const d = s.last ? daysSince(s.last) : null;
        if (f.last === "never" && d !== null) return false;
        if (f.last === "7" && !(d !== null && d <= 7)) return false;
        if (f.last === "30" && !(d !== null && d <= 30)) return false;
        if (f.last.startsWith("late")) { const lim = Number(f.last.slice(4)); if (!(d === null || d > lim)) return false; }
      }
      return true;
    });
    const st = (c) => stats[c.id] || empty;
    const by = {
      route: (a, b) => ROUTES.indexOf(a.route) - ROUTES.indexOf(b.route) || String(a.code).localeCompare(String(b.code), "ar", { numeric: true }),
      top: (a, b) => st(b).total - st(a).total,
      recent: (a, b) => String(st(b).last || "").localeCompare(String(st(a).last || "")),
      oldest: (a, b) => String(st(a).last || "").localeCompare(String(st(b).last || "")),
      name: (a, b) => a.shop.localeCompare(b.shop, "ar"),
      near: (a, b) => (distanceKm(myPos, a) ?? 1e9) - (distanceKm(myPos, b) ?? 1e9),
    }[f.sort === "near" && !myPos ? "route" : f.sort];
    return out.sort(by);
  }, [customers, stats, f, f.sort === "near" ? myPos : null]);

  const sel = inpAuto + " !py-1.5 text-sm";
  const ui = (
    <div className="space-y-2">
      <div className="flex flex-wrap gap-2">
        <div className="relative flex-1 min-w-[200px]"><Search size={16} className="absolute top-3 right-3 text-stone-400" /><input id="cf-search" className={inp + " pr-9"} placeholder="بحث بالاسم أو التليفون أو الكود أو العنوان..." value={f.q} onChange={set("q")} /></div>
        <select id="cf-sort" className={inpAuto} value={f.sort} onChange={set("sort")}>{SORT_OPTS.map(([v, l]) => <option key={v} value={v}>{l}</option>)}{myPos && <option value="near">الأقرب ليا دلوقتي</option>}</select>
      </div>
      <div className="flex flex-wrap gap-2 items-center">
        <SlidersHorizontal size={16} className="text-stone-500" />
        <select id="cf-route" className={sel} value={f.route} onChange={set("route")}><option value="">كل خطوط السير</option>{ROUTES.filter((r) => customers.some((c) => c.route === r)).map((r) => <option key={r}>{r}</option>)}</select>
        <select id="cf-area" className={sel} value={f.area} onChange={set("area")}>
          <option value="">كل المناطق</option>
          {(f.route ? [f.route] : ROUTES).flatMap((r) => AREAS[r]).filter((a, i, arr) => areaCounts[a] && arr.indexOf(a) === i).map((a) => <option key={a} value={a}>{a} ({nf(areaCounts[a])})</option>)}
          {areaCounts[OTHER_AREA] ? <option value={OTHER_AREA}>مناطق أخرى ({nf(areaCounts[OTHER_AREA])})</option> : null}
        </select>
        <select id="cf-last" className={sel} value={f.last} onChange={set("last")}>{LAST_OPTS.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select>
        {reps.length > 0 && <select id="cf-rep" className={sel} value={f.rep} onChange={set("rep")}><option value="">كل المناديب</option>{reps.map((r) => <option key={r.id} value={r.id}>{r.name}</option>)}</select>}
        <select id="cf-phone" className={sel} value={f.phone} onChange={set("phone")}><option value="">التليفون: الكل</option><option value="yes">عنده رقم</option><option value="no">بدون رقم</option></select>
        {locReady && <select id="cf-loc" className={sel} value={f.loc} onChange={set("loc")}><option value="">المكان: الكل</option><option value="yes">مكانه متسجل</option><option value="no">مكانه مش متسجل</option></select>}
        {active > 0 && <button className="text-sm text-rose-700 hover:underline px-1" onClick={reset}>مسح الفلاتر ({nf(active)})</button>}
      </div>
    </div>
  );
  return { ui, list, stats, empty };
}

function LastBadge({ last }) {
  if (!last) return <span className="text-xs bg-stone-100 text-stone-500 rounded px-2 py-0.5">لم يتعامل</span>;
  const d = daysSince(last);
  const [cls, txt] = d <= 7 ? ["bg-emerald-100 text-emerald-800", d === 0 ? "النهارده" : `من ${nf(d)} يوم`]
    : d <= 30 ? ["bg-brand-100 text-brand-800", `من ${nf(d)} يوم`]
    : ["bg-rose-100 text-rose-800", `متأخر ${nf(d)} يوم`];
  return <span className={"text-xs rounded px-2 py-0.5 whitespace-nowrap " + cls}>{txt}</span>;
}

/* ---------- الموقع: مكونات مشتركة ---------- */
const lastColor = (last) => { if (!last) return "#A9BDBA"; const d = daysSince(last); return d <= 7 ? "#059669" : d <= 30 ? "#d97706" : "#e11d48"; };
function ago(iso) {
  if (!iso) return "";
  const m = Math.floor((Date.now() - new Date(iso).getTime()) / 60000);
  if (m < 1) return "دلوقتي";
  if (m < 60) return `من ${nf(m)} دقيقة`;
  if (m < 24 * 60) return `من ${nf(Math.floor(m / 60))} ساعة`;
  return dt(iso);
}
const hasLoc = (c) => c && c.lat != null && c.lng != null;

/* مكان العميل: المسافة + اتجاهات + تسجيل المكان من موبايل المندوب */
function CustomerLocation({ c, myPos, act, compact = false }) {
  const [busy, setBusy] = useState(false);
  const save = async () => {
    setBusy(true);
    try {
      const p = await getPosition();
      if (p.accuracy > 150) act.notify(`دقة الـ GPS ضعيفة (${nf(p.accuracy)} متر). اتسجل المكان، ويفضّل تعيد التحديد وإنت برا المحل.`, "err");
      await act.setCustomerLocation(c.id, p.lat, p.lng);
    } catch (e) { act.notify(GEO_MSG[e] || GEO_MSG.error, "err"); }
    setBusy(false);
  };
  const ask = () => hasLoc(c) ? act.confirm(`تحديث مكان "${c.shop}" بمكانك الحالي؟ استخدمه بس وإنت عند المحل.`, save) : save();
  const d = hasLoc(c) ? distanceKm(myPos, c) : null;
  return (
    <div className={"flex items-center gap-2 flex-wrap " + (compact ? "text-xs" : "text-sm")}>
      {hasLoc(c) ? (
        <>
          <a href={directionsLink(c.lat, c.lng)} target="_blank" rel="noopener noreferrer" className="inline-flex items-center gap-1 rounded-lg bg-sky-50 text-sky-800 px-2 py-1 hover:bg-sky-100"><Navigation size={compact ? 12 : 14} />اتجاهات{d != null && ` • ${fmtDistance(d)}`}</a>
          {act.setCustomerLocation && <button onClick={ask} disabled={busy} className="inline-flex items-center gap-1 text-stone-500 hover:text-stone-800 px-1">{busy ? <Spin size={12} /> : <LocateFixed size={compact ? 12 : 14} />}تحديث المكان</button>}
        </>
      ) : act.setCustomerLocation ? (
        <button onClick={ask} disabled={busy} className="inline-flex items-center gap-1 rounded-lg bg-brand-100 text-brand-900 px-2 py-1 hover:bg-brand-200 font-semibold">{busy ? <Spin size={14} /> : <LocateFixed size={compact ? 12 : 14} />}أنا عند المحل: سجّل مكانه</button>
      ) : <span className="inline-flex items-center gap-1 text-stone-400"><MapPinOff size={compact ? 12 : 14} />مكانه مش متسجل</span>}
    </div>
  );
}

function customerPopup(c, s) {
  return `<b>${esc(c.shop)}</b> <span style="color:#4A5F5D">(${esc(c.code)})</span><br>${esc(c.route)}${c.address ? " — " + esc(c.address) : ""}`
    + (c.phone ? `<br><span dir="ltr">${esc(c.phone)}</span>` : "")
    + `<br>${s?.last ? "آخر تعامل: " + esc(ago(s.last)) : "لم يتعامل"}${s?.total ? " • " + esc(money(s.total)) : ""}`
    + `<br><a href="${directionsLink(c.lat, c.lng)}" target="_blank" rel="noopener">اتجاهات في خرائط جوجل</a>`;
}

/* ---------- خريطة المناديب والعملاء (الأدمن) ---------- */
function AdminMap({ data }) {
  const [locs, setLocs] = useState([]);
  const [sel, setSel] = useState("");
  const [path, setPath] = useState(null);
  const [showCust, setShowCust] = useState(true);
  const [focus, setFocus] = useState(null);
  const [, tick] = useState(0);
  const load = useCallback(async () => { const { data: d, error } = await supabase.from("rep_locations").select("*"); if (!error) setLocs(d || []); }, []);
  useEffect(() => {
    load();
    const ch = supabase.channel("rep-locations").on("postgres_changes", { event: "*", schema: "public", table: "rep_locations" }, load).subscribe();
    const t = setInterval(() => tick((x) => x + 1), 30000);
    return () => { supabase.removeChannel(ch); clearInterval(t); };
  }, [load]);
  useEffect(() => {
    if (!sel) { setPath(null); return; }
    const start = new Date(); start.setHours(0, 0, 0, 0);
    supabase.from("rep_location_log").select("lat,lng,created_at").eq("rep_id", sel).gte("created_at", start.toISOString()).order("created_at").limit(3000)
      .then(({ data: d }) => setPath((d || []).map((p) => [p.lat, p.lng])));
  }, [sel, locs]);
  const stats = useMemo(() => customerStats(data.invoices), [data.invoices]);
  const freshColor = (iso) => { const m = (Date.now() - new Date(iso).getTime()) / 60000; return m <= 5 ? "#059669" : m <= 60 ? "#d97706" : "#4A5F5D"; };
  const repName = (id) => data.reps.find((r) => r.id === id)?.name || "مندوب";
  const located = data.customers.filter(hasLoc);
  const markers = [
    ...(showCust ? located.map((c) => ({ id: c.id, kind: "customer", lat: c.lat, lng: c.lng, color: lastColor(stats[c.id]?.last), popup: customerPopup(c, stats[c.id]) })) : []),
    ...locs.filter((l) => !sel || l.rep_id === sel).map((l) => ({ id: l.rep_id, kind: "rep", lat: l.lat, lng: l.lng, color: freshColor(l.updated_at), label: repName(l.rep_id),
      popup: `<b>${esc(repName(l.rep_id))}</b><br>آخر تحديث: ${esc(ago(l.updated_at))}${l.accuracy ? `<br>الدقة: ${Math.round(l.accuracy)} متر` : ""}<br><a href="${placeLink(l.lat, l.lng)}" target="_blank" rel="noopener">فتح في خرائط جوجل</a>` })),
  ];
  if (!data.locReady) return <div className={card}><ErrBox text="ميزة الخريطة محتاجة تشغّل ملف 03_locations.sql مرة واحدة في Supabase → SQL Editor." /></div>;
  return (
    <div className="space-y-4">
      <div className="flex justify-between items-center flex-wrap gap-2">
        <h2 className="font-bold text-xl flex items-center gap-2"><MapIcon className="text-brand-700" />خريطة المناديب والعملاء</h2>
        <label className="flex items-center gap-2 text-sm"><input type="checkbox" checked={showCust} onChange={(e) => setShowCust(e.target.checked)} />إظهار العملاء ({nf(located.length)} من {nf(data.customers.length)} مكانهم متسجل)</label>
      </div>
      <div className="grid lg:grid-cols-[280px_1fr] gap-4">
        <div className={card + " space-y-2 h-fit"}>
          <div className="text-sm font-semibold">المناديب</div>
          {data.reps.filter((r) => r.active).map((r) => { const l = locs.find((x) => x.rep_id === r.id); return (
            <div key={r.id} className={"rounded-xl border p-2 " + (sel === r.id ? "border-brand-500 bg-brand-50" : "border-stone-200")}>
              <button className="w-full text-right flex items-center justify-between gap-2" disabled={!l} onClick={() => setFocus(l ? { lat: l.lat, lng: l.lng, zoom: 16, t: Date.now() } : null)}>
                <span className="font-semibold flex items-center gap-2"><span className="w-2.5 h-2.5 rounded-full shrink-0" style={{ background: l ? freshColor(l.updated_at) : "#C2D1CE" }} />{r.name}</span>
                <span className="text-xs text-stone-500">{l ? ago(l.updated_at) : "مفيش موقع"}</span>
              </button>
              {l && <button className="text-xs text-brand-800 hover:underline mt-1" onClick={() => { setFocus(null); setSel(sel === r.id ? "" : r.id); }}>{sel === r.id ? "إظهار الكل" : "خط سيره النهارده"}</button>}
            </div>); })}
          <div className="text-xs text-stone-500 leading-6 pt-1 border-t">
            <div className="flex items-center gap-2"><span className="w-2.5 h-2.5 rounded-full bg-emerald-600" />مندوب: آخر 5 دقايق • عميل: اتعامل آخر 7 أيام</div>
            <div className="flex items-center gap-2"><span className="w-2.5 h-2.5 rounded-full bg-brand-600" />مندوب: آخر ساعة • عميل: آخر 30 يوم</div>
            <div className="flex items-center gap-2"><span className="w-2.5 h-2.5 rounded-full bg-rose-600" />عميل متأخر أكتر من 30 يوم</div>
            <div className="mt-1">المكان بيتحدث بس والمندوب فاتح التطبيق.</div>
          </div>
        </div>
        <MapView markers={markers} path={sel ? path : null} focus={focus} height={560} fitKey={sel + "|" + (showCust ? 1 : 0) + "|" + (locs.length > 0 ? 1 : 0)} />
      </div>
    </div>
  );
}

/* ======================= المخازن والعربيات ======================= */
const LOAD_STATUS = {
  pending: ["bg-brand-100 text-brand-800", "مستني"],
  preparing: ["bg-sky-100 text-sky-800", "بيتجهز"],
  loaded: ["bg-emerald-100 text-emerald-800", "اتحمّل"],
  rejected: ["bg-rose-100 text-rose-800", "مرفوض"],
  cancelled: ["bg-stone-100 text-stone-500", "اتلغى"],
};
const LoadBadge = ({ status }) => { const [c, t] = LOAD_STATUS[status] || LOAD_STATUS.pending; return <span className={"text-xs rounded px-2 py-0.5 whitespace-nowrap " + c}>{t}</span>; };
const MOVE_LABEL = { transfer: "تحويل بين المخازن", opening: "رصيد افتتاحي", receipt: "وارد", load: "تحميل عربية", unload: "تنزيل من عربية", sale: "مبيعات", bonus: "بونص", tasting: "تذوق", gift: "هدايا", offer: "عروض",
  return: "مرتجع", count_short: "عجز جرد", count_over: "زيادة جرد", purchase_return: "مرتجع مشتريات" };
const whName = (data, id) => data.warehouses.find((w) => w.id === id)?.name || "—";
const repNameOf = (data, id) => data.reps.find((r) => r.id === id)?.name || "مندوب";
const isBranchWh = (data, id) => !!(data.trReady && data.warehouses.find((w) => w.id === id)?.parentId);
/* المخازن اللي المستخدم يقدر يديرها */
const myWarehouses = (data) => {
  const act = data.warehouses.filter((w) => w.active);
  if (data.me.role === "keeper" && data.me.warehouse_id) return act.filter((w) => w.id === data.me.warehouse_id);
  return act;
};

/* فلتر الأصناف (بحث + تصنيف) لما الكتالوج يكبر */
function useProductFilter(products, { hideGifts = false } = {}) {
  const [q, setQ] = useState("");
  const [cat, setCat] = useState("");
  const cats = [...new Set(products.map((p) => p.category).filter(Boolean))];
  const list = products.filter((p) => (!hideGifts || !p.isGift) && (!cat || p.category === cat) && (!q || `${p.code} ${p.name} ${p.short}`.includes(q.trim())));
  const ui = products.length > 6 ? (
    <div className="space-y-2 mb-2">
      <div className="relative"><Search size={16} className="absolute top-2.5 right-3 text-stone-400" /><input className={inp + " pr-9 !py-1.5"} placeholder="بحث بالكود أو الاسم..." value={q} onChange={(e) => setQ(e.target.value)} /></div>
      {cats.length > 1 && <div className="flex gap-1 overflow-x-auto pb-1">{[["", "الكل"], ...cats.map((c) => [c, c])].map(([k, l]) => (
        <button key={k || "all"} type="button" onClick={() => setCat(k)} className={"shrink-0 px-3 py-1 rounded-full border text-xs " + (cat === k ? "bg-brand-700 text-white border-brand-700" : "border-stone-300 bg-white")}>{l}</button>))}</div>}
    </div>) : null;
  return { list, ui };
}

/* إدخال كمية بوحدة كل صنف (ممكن بكسور) */
function PacketInputs({ products, value, onChange, limit, idPrefix }) {
  const { list, ui } = useProductFilter(products);
  return (
    <div>{ui}<div className="space-y-2 max-h-[50vh] overflow-y-auto">{list.map((p) => { const v = value[p.id] ?? ""; const n = N(v); const max = limit ? N(limit[p.id]) / p.pieces : null; const bad = n > 0 && !fracOk(p.id, n); return (
      <div key={p.id} className="flex items-center gap-2 flex-wrap">
        <div className="flex-1 min-w-[140px]"><div className="font-semibold text-sm">{p.code && <span className="text-xs text-stone-400 font-mono ml-1">{p.code}</span>}{p.name}</div>{limit && <div className="text-xs text-stone-500">المتاح: {fmtQ(limit[p.id], p.id)}</div>}</div>
        <div className="flex items-center gap-1">
          <button type="button" className={btnS + " !px-2"} aria-label="نقص" onClick={() => onChange({ ...value, [p.id]: Math.max(0, n - 1) })}><Minus size={16} /></button>
          <input id={idPrefix + p.id} type="number" min="0" step="any" inputMode="decimal" className={inp + " !w-24 text-center font-bold"} value={v === 0 ? "" : v} placeholder="0" onChange={(e) => onChange({ ...value, [p.id]: e.target.value })} />
          <button type="button" className={btnS + " !px-2"} aria-label="زود" onClick={() => onChange({ ...value, [p.id]: n + 1 })}><Plus size={16} /></button>
          <span className="text-xs text-stone-500 w-14">{p.unit}</span>
        </div>
        {n > 0 && p.pieces > 1 && !bad && <div className="w-full text-xs text-stone-500">= {fmtQ(Math.round(n * p.pieces), p.id)}</div>}
        {bad && <div className="w-full text-xs text-rose-700">لازم تبقى عدد صحيح من ال{p.piece} (ال{p.unit} = {p.pieces} {p.piece})</div>}
        {max !== null && n > max + 1e-9 && <div className="w-full text-xs text-rose-700">أكبر من المتاح</div>}
      </div>); })}{list.length === 0 && <Empty text="مفيش أصناف مطابقة" />}</div></div>
  );
}
const toItems = (m) => Object.entries(m).filter(([, v]) => N(v) > 0).map(([pid, v]) => ({ pid, packets: N(v) }));
const badFrac = (m) => Object.entries(m).find(([pid, v]) => N(v) > 0 && !fracOk(pid, v));

/* إضافة بضاعة للمخزن (بالكمية بس) */
function ReceiveForm({ data, act, onClose, whId }) {
  const whs = myWarehouses(data).filter((w) => !isBranchWh(data, w.id));
  const [doc, setDoc] = useState("");
  const [wh, setWh] = useState(whId || whs[0]?.id || "");
  const [q, setQ] = useState({});
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const save = async () => {
    const items = toItems(q);
    if (!wh) return setErr("اختار المخزن");
    if (!items.length) return setErr("اكتب الكمية اللي دخلت");
    if (badFrac(q)) return setErr("فيه كمية مش بعدد صحيح من القطع");
    setBusy(true); const r = await act.receiveStock(wh, items, note, doc); setBusy(false);
    if (r.ok) onClose(); else setErr(r.error);
  };
  return (
    <Modal title="إضافة بضاعة للمخزن" onClose={onClose}>
      <Field label="المخزن"><select id="rcv-wh" className={inp} value={wh} onChange={(e) => setWh(e.target.value)}>{whs.map((w) => <option key={w.id} value={w.id}>{w.name}</option>)}</select></Field>
      <div className="text-sm text-stone-600 mb-2">الكمية اللي دخلت المخزن:</div>
      <PacketInputs products={data.products} value={q} onChange={setQ} idPrefix="rcv-" />
      <div className="mt-3 grid grid-cols-2 gap-x-3">
        <Field label="رقم المستند (اختياري)"><input id="rcv-doc" className={inp} value={doc} onChange={(e) => setDoc(e.target.value)} placeholder="مثال: 216" /></Field>
        <Field label="ملاحظة (اختياري)"><input id="rcv-note" className={inp} value={note} onChange={(e) => setNote(e.target.value)} placeholder="مثال: وارد من المحمصة" /></Field>
      </div>
      <ErrBox text={err} />
      <button className={btnP + " w-full"} onClick={save} disabled={busy}>{busy ? <Spin /> : <Plus size={18} />}إضافة للمخزن</button>
    </Modal>
  );
}

/* تحميل عربية مندوب (بطلب أو من غير طلب) */
function LoadForm({ data, act, onClose, request = null, repId = "" }) {
  const whs = myWarehouses(data);
  const [rep, setRep] = useState(request?.repId || repId || data.reps.filter((r) => r.active)[0]?.id || "");
  const repWh = (id) => data.reps.find((r) => r.id === id)?.warehouseId || null;
  const [wh, setWh] = useState(request?.warehouseId && whs.some((w) => w.id === request.warehouseId) ? request.warehouseId : (whs.some((w) => w.id === repWh(rep)) ? repWh(rep) : (whs[0]?.id || "")));
  useEffect(() => { const w = repWh(rep); if (w && whs.some((x) => x.id === w)) setWh(w); }, [rep]); // eslint-disable-line
  const whOpts = repWh(rep) ? whs.filter((w) => w.id === repWh(rep)) : whs;
  const [q, setQ] = useState(request ? Object.fromEntries(request.items.map((x) => [x.pid, x.packets])) : {});
  const [doc, setDoc] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const avail = data.whStock[wh] || {};
  const save = async () => {
    const items = toItems(q);
    if (!rep || !wh) return setErr(repWh(rep) && !whs.some((w) => w.id === repWh(rep)) ? `المندوب ده بيحمّل من «${whName(data, repWh(rep))}» بس` : "اختار المندوب والمخزن");
    if (!items.length) return setErr("اكتب الكمية اللي اتحمّلت");
    if (badFrac(q)) return setErr("فيه كمية مش بعدد صحيح من القطع");
    const short = items.find((x) => x.packets * PPU(x.pid) > N(avail[x.pid]));
    if (short) return setErr(`المخزن مش فيه كفاية من ${data.products.find((p) => p.id === short.pid)?.short}`);
    setBusy(true); const r = await act.loadVan(rep, wh, items, request?.id, note, doc); setBusy(false);
    if (r.ok) onClose(); else setErr(r.error);
  };
  return (
    <Modal title={request ? `تحميل طلب ${request.repName}` : "تحميل عربية مندوب"} onClose={onClose}>
      <div className="grid grid-cols-2 gap-3">
        <Field label="المندوب"><select id="load-rep" className={inp} value={rep} disabled={!!request} onChange={(e) => setRep(e.target.value)}>{data.reps.filter((r) => r.active || r.id === rep).map((r) => <option key={r.id} value={r.id}>{r.name}</option>)}</select></Field>
        <Field label="من مخزن"><select id="load-wh" className={inp} value={wh} onChange={(e) => setWh(e.target.value)}>{whOpts.map((w) => <option key={w.id} value={w.id}>{w.name}</option>)}</select></Field>
      </div>
      {request && <div className="text-sm bg-brand-50 rounded-lg p-2 mb-3">المطلوب: {request.items.map((x) => `${x.name} ${nfU(x.packets)} ${x.unit || UNIT(x.pid)}`).join(" • ")}{request.note && <div className="text-xs mt-1">ملاحظة المندوب: {request.note}</div>}</div>}
      <div className="text-sm text-stone-600 mb-2">الكمية اللي هتتحمّل فعلاً (تقدر تعدّلها):</div>
      <PacketInputs products={data.products} value={q} onChange={setQ} limit={avail} idPrefix="load-" />
      <div className="mt-3 grid grid-cols-2 gap-x-3">
        <Field label="رقم إذن التحميل (اختياري)"><input id="load-doc" className={inp} value={doc} onChange={(e) => setDoc(e.target.value)} placeholder="مثال: 154" /></Field>
        <Field label="ملاحظة للمندوب (اختياري)"><input id="load-note" className={inp} value={note} onChange={(e) => setNote(e.target.value)} /></Field>
      </div>
      <ErrBox text={err} />
      <button className={btnP + " w-full"} onClick={save} disabled={busy}>{busy ? <Spin /> : <Truck size={18} />}تأكيد التحميل</button>
    </Modal>
  );
}

/* تنزيل بضاعة من العربية أو تصفيرها */
function UnloadForm({ data, act, onClose, repId }) {
  const whs = myWarehouses(data);
  const rep = data.reps.find((r) => r.id === repId);
  const [wh, setWh] = useState(whs.some((w) => w.id === rep?.warehouseId) ? rep.warehouseId : (whs[0]?.id || ""));
  const [all, setAll] = useState(true);
  const [q, setQ] = useState({});
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const van = data.vans[repId] || {};
  const save = async () => {
    const items = all ? null : toItems(q);
    if (!all && !items.length) return setErr("اكتب الكمية اللي هتنزل");
    setBusy(true); const r = await act.unloadVan(repId, wh, items, null); setBusy(false);
    if (r.ok) onClose(); else setErr(r.error);
  };
  return (
    <Modal title={`تنزيل بضاعة من عربية ${rep?.name || ""}`} onClose={onClose}>
      <div className="text-sm bg-stone-50 rounded-lg p-2 mb-3">في العربية: {data.products.map((p) => `${p.short} ${fmtQ(van[p.id], p.id)}`).join(" • ")}</div>
      <Field label="ترجع لمخزن"><select id="unload-wh" className={inp} value={wh} onChange={(e) => setWh(e.target.value)}>{(rep?.warehouseId && whs.some((w) => w.id === rep.warehouseId) ? whs.filter((w) => w.id === rep.warehouseId) : whs).map((w) => <option key={w.id} value={w.id}>{w.name}</option>)}</select></Field>
      <div className="flex gap-2 mb-3">
        <button className={"flex-1 rounded-lg border p-2 text-sm " + (all ? "border-rose-500 bg-rose-50 text-rose-800 font-semibold" : "border-stone-300")} onClick={() => setAll(true)}>تصفير العربية كلها</button>
        <button className={"flex-1 rounded-lg border p-2 text-sm " + (!all ? "border-brand-500 bg-brand-50 font-semibold" : "border-stone-300")} onClick={() => setAll(false)}>تنزيل كمية معينة</button>
      </div>
      {!all && <PacketInputs products={data.products} value={q} onChange={setQ} limit={van} idPrefix="unload-" />}
      {all && <p className="text-sm text-stone-600">كل البضاعة اللي في العربية (بالأظرف الفكة) هترجع للمخزن، والعربية هتبقى صفر.</p>}
      <ErrBox text={err} />
      <button className={btnP + " w-full mt-3 " + (all ? "!bg-rose-600 hover:!bg-rose-700" : "")} onClick={save} disabled={busy}>{busy ? <Spin /> : <RotateCcw size={18} />}{all ? "تصفير العربية" : "تنزيل للمخزن"}</button>
    </Modal>
  );
}

/* رصيد المخازن */
function WarehouseStockPanel({ data, act }) {
  const [rcv, setRcv] = useState(null);
  const whs = myWarehouses(data);
  return (
    <div className="space-y-3">
      <div className="flex justify-between items-center gap-2 flex-wrap">
        <h3 className="font-bold text-lg flex items-center gap-2"><Warehouse className="text-brand-700" />رصيد المخازن</h3>
        {whs.some((w) => !isBranchWh(data, w.id)) && <button className={btnP} onClick={() => setRcv("")}><Plus size={18} />إضافة بضاعة للمخزن</button>}
      </div>
      <div className="grid md:grid-cols-2 xl:grid-cols-3 gap-3">{whs.map((w) => { const st = data.whStock[w.id] || {}; return (
        <div key={w.id} className={card}>
          <div className="flex justify-between items-center mb-2"><div><div className="font-bold">{w.name}</div>{data.trReady && <div className="text-xs text-stone-500">{w.parentId ? `فرعي • بياخد من ${whName(data, w.parentId)}` : "رئيسي"}</div>}</div>
            {isBranchWh(data, w.id) ? <span className="text-xs text-stone-500">بيطلب من «التحويلات»</span> : <button className="text-sm text-brand-800 hover:underline" onClick={() => setRcv(w.id)}>+ إضافة</button>}</div>
          <div className="space-y-2">{data.products.map((p) => (
            <div key={p.id} className="flex justify-between items-center bg-stone-50 rounded-lg p-2 text-sm">
              <span>{p.name}</span>
              <span className="text-left"><b className="tabular-nums">{fmtQ(st[p.id], p.id)}</b><div className="text-xs text-stone-500">{nf(N(st[p.id]))} {PIECE(p.id)}</div></span>
            </div>))}</div>
          {data.products.some((p) => !p.isGift && N(st[p.id]) < 20 * p.pieces) && <div className="text-xs text-rose-700 mt-2 flex items-center gap-1"><AlertTriangle size={12} />فيه صنف قرب يخلص (أقل من 20 وحدة)</div>}
        </div>); })}</div>
      {whs.length === 0 && <Empty text="مفيش مخازن متاحة ليك" />}
      {rcv !== null && <ReceiveForm data={data} act={act} whId={rcv} onClose={() => setRcv(null)} />}
    </div>
  );
}

/* عربيات المناديب */
function VansPanel({ data, act }) {
  const [load, setLoad] = useState(null);
  const [unload, setUnload] = useState(null);
  const reps = data.reps.filter((r) => r.active || Object.values(data.vans[r.id] || {}).some((v) => v > 0));
  const onShift = (id) => data.shifts.some((s) => s.repId === id && !s.end);
  return (
    <div className="space-y-3">
      <div className="flex justify-between items-center gap-2 flex-wrap">
        <h3 className="font-bold text-lg flex items-center gap-2"><Truck className="text-brand-700" />عربيات المناديب</h3>
        <button className={btnP} onClick={() => setLoad("")}><Truck size={18} />تحميل عربية</button>
      </div>
      <div className="grid md:grid-cols-2 xl:grid-cols-3 gap-3">{reps.map((r) => { const v = data.vans[r.id] || {}; const total = sum(data.products, (p) => N(v[p.id])); return (
        <div key={r.id} className={card}>
          <div className="flex justify-between items-start mb-2 gap-2">
            <div><div className="font-bold">{r.name}</div><div className="text-xs text-stone-500">{r.warehouseId ? "مخزنه: " + whName(data, r.warehouseId) : "بدون مخزن محدد"}{data.me.role === "admin" && (onShift(r.id) ? " • شغال دلوقتي" : "")}</div></div>
            {total === 0 && <span className="text-xs bg-stone-100 text-stone-500 rounded px-2 py-0.5">فاضية</span>}
          </div>
          <div className="space-y-2 mb-3">{data.products.map((p) => (
            <div key={p.id} className="flex justify-between bg-stone-50 rounded-lg p-2 text-sm"><span>{p.short}</span><b className="tabular-nums">{fmtQ(v[p.id], p.id)}</b></div>))}</div>
          <div className="flex gap-2">
            <button className={btnS + " flex-1"} onClick={() => setLoad(r.id)}><Truck size={16} />تحميل</button>
            <button className={btnS + " flex-1"} disabled={!total} onClick={() => setUnload(r.id)}><RotateCcw size={16} />تنزيل / تصفير</button>
          </div>
        </div>); })}</div>
      {reps.length === 0 && <Empty text="مفيش مناديب" />}
      {load !== null && <LoadForm data={data} act={act} repId={load} onClose={() => setLoad(null)} />}
      {unload && <UnloadForm data={data} act={act} repId={unload} onClose={() => setUnload(null)} />}
    </div>
  );
}

/* طلبات التحميل (مسؤول المخزن / الأدمن) */
function LoadRequestsPanel({ data, act }) {
  const [loading, setLoading] = useState(null);
  const [rejecting, setRejecting] = useState(null);
  const [note, setNote] = useState("");
  const mine = data.me.role === "keeper" && data.me.warehouse_id ? data.loadReqs.filter((r) => r.warehouseId === data.me.warehouse_id) : data.loadReqs;
  const open = mine.filter((r) => r.status === "pending" || r.status === "preparing");
  const done = mine.filter((r) => !(r.status === "pending" || r.status === "preparing")).slice(0, 40);
  return (
    <div className="space-y-3">
      <h3 className="font-bold text-lg flex items-center gap-2"><ClipboardList className="text-brand-700" />طلبات التحميل {open.length > 0 && <span className="bg-rose-600 text-white text-xs rounded-full px-2">{open.length}</span>}</h3>
      {open.length === 0 && <div className={card}><Empty text="مفيش طلبات تحميل مستنية" /></div>}
      {open.map((r) => { const st = data.whStock[r.warehouseId] || {}; const van = data.vans[r.repId] || {}; return (
        <div key={r.id} className={card + " space-y-3 " + (r.status === "pending" ? "border-brand-300" : "border-sky-300")}>
          <div className="flex justify-between items-start gap-2 flex-wrap">
            <div><div className="font-bold">{r.repName}</div><div className="text-xs text-stone-500">{dt(r.date)} • من {whName(data, r.warehouseId)}</div></div>
            <LoadBadge status={r.status} />
          </div>
          <div className="overflow-x-auto"><table className="w-full text-sm tabular-nums">
            <thead><tr>{["الصنف", "المطلوب", "في المخزن", "في عربيته"].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
            <tbody>{r.items.map((x) => { const ok = N(st[x.pid]) >= x.packets * PPU(x.pid); return (
              <tr key={x.pid} className="border-t">
                <td className={td}>{x.name}</td><td className={td + " font-bold"}>{nfU(x.packets)} {x.unit || UNIT(x.pid)}</td>
                <td className={td + (ok ? " text-emerald-700" : " text-rose-700 font-semibold")}>{fmtQ(st[x.pid], x.pid)}{!ok && " — مش كفاية"}</td>
                <td className={td}>{fmtQ(van[x.pid], x.pid)}</td>
              </tr>); })}</tbody>
          </table></div>
          {r.note && <div className="text-sm bg-stone-50 rounded-lg p-2">ملاحظة المندوب: {r.note}</div>}
          {rejecting === r.id ? (
            <div className="space-y-2">
              <Field label="سبب الرفض (هيظهر للمندوب)"><input id={"lr-note-" + r.id} className={inp} value={note} onChange={(e) => setNote(e.target.value)} /></Field>
              <div className="flex gap-2"><button className={btnP + " !bg-rose-600 hover:!bg-rose-700"} onClick={async () => { const x = await act.setLoadStatus(r.id, "rejected", note); if (x.ok) { setRejecting(null); setNote(""); } }}><XCircle size={18} />تأكيد الرفض</button><button className={btnS} onClick={() => setRejecting(null)}>رجوع</button></div>
            </div>
          ) : (
            <div className="flex gap-2 flex-wrap">
              <button className={btnP + " !bg-emerald-600 hover:!bg-emerald-700"} onClick={() => setLoading(r)}><Truck size={18} />تحميل العربية</button>
              {r.status === "pending" && <button className={btnS} onClick={() => act.setLoadStatus(r.id, "preparing", null)}><Clock size={18} />بجهّزه</button>}
              <button className={btnS} onClick={() => { setRejecting(r.id); setNote(""); }}><XCircle size={18} />رفض</button>
            </div>
          )}
        </div>); })}
      <div className={card}>
        <h4 className="font-bold mb-2 flex items-center gap-2"><History size={18} className="text-brand-700" />طلبات سابقة</h4>
        {done.length === 0 ? <Empty text="مفيش طلبات سابقة" /> : <div className="divide-y">{done.map((r) => (
          <div key={r.id} className="py-2 text-sm flex justify-between gap-2">
            <div className="min-w-0"><div className="font-semibold flex items-center gap-2 flex-wrap">{r.repName} <LoadBadge status={r.status} /></div>
              <div className="text-xs text-stone-500">{dt(r.date)} • طلب: {r.items.map((x) => `${x.name} ${nfU(x.packets)} ${x.unit || UNIT(x.pid)}`).join(" • ")}{r.loaded.length > 0 && ` • اتحمّل: ${r.loaded.map((x) => `${x.name} ${fmtQ(x.sachets, x.pid)}`).join(" • ")}`}{r.keeperNote && ` • ${r.keeperNote}`}</div></div>
          </div>))}</div>}
      </div>
      {loading && <LoadForm data={data} act={act} request={loading} onClose={() => setLoading(null)} />}
    </div>
  );
}

/* تقرير حركة مخزن أو عربية: رصيد أول المدة + الوارد + الصادر + رصيد آخر المدة */
function MovesReport({ data, act, fixedVan = null }) {
  const whs = myWarehouses(data);
  const [kind, setKind] = useState(fixedVan ? "van" : "warehouse");
  const [id, setId] = useState(fixedVan || whs[0]?.id || "");
  const [preset, setPreset] = useState(fixedVan ? "today" : "month");
  const [range, setRange] = useState(() => datePreset(fixedVan ? "today" : "month"));
  const [rows, setRows] = useState(null);
  const [busy, setBusy] = useState(false);
  const run = async () => {
    if (!id || !range[0] || !range[1]) return;
    setBusy(true);
    const from = new Date(range[0] + "T00:00:00").toISOString(), to = new Date(range[1] + "T23:59:59.999").toISOString();
    setRows(await act.stockReport(kind, id, from, to)); setBusy(false);
  };
  useEffect(() => { run(); }, [kind, id, range[0], range[1]]);
  const pName = (pid) => data.products.find((p) => p.id === pid)?.name || pid;
  const label = kind === "warehouse" ? whName(data, id) : repNameOf(data, id);
  const types = rows ? [...new Set(rows.flatMap((r) => Object.keys(r.details)))] : [];
  const exportIt = () => rows && downloadCSV(`حركة_${label}`, ["الصنف", "رصيد أول المدة (ظرف)", "وارد", "صادر", "رصيد آخر المدة", ...types.map((t) => MOVE_LABEL[t] || t)],
    rows.map((r) => [pName(r.pid), r.opening, r.inflow, r.outflow, r.closing, ...types.map((t) => N(r.details[t]))]));
  const sel = inpAuto + " !py-1.5 text-sm";
  const presets = [["today", "النهارده"], ["yesterday", "امبارح"], ["week", "آخر 7 أيام"], ["month", "الشهر ده"], ["lastmonth", "الشهر اللي فات"]];
  return (
    <div className="space-y-3">
      <h3 className="font-bold text-lg flex items-center gap-2"><History className="text-brand-700" />{fixedVan ? "حركة عربيتي" : "تقرير الحركة (أول المدة / وارد / صادر)"}</h3>
      <div className={card + " space-y-2"}>
        {!fixedVan && <div className="flex flex-wrap gap-2 items-center">
          <select id="mv-kind" className={sel} value={kind} onChange={(e) => { const k = e.target.value; setKind(k); setId(k === "warehouse" ? (whs[0]?.id || "") : (data.reps[0]?.id || "")); }}><option value="warehouse">مخزن</option><option value="van">عربية مندوب</option></select>
          <select id="mv-id" className={sel} value={id} onChange={(e) => setId(e.target.value)}>{(kind === "warehouse" ? whs : data.reps).map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}</select>
        </div>}
        <div className="flex flex-wrap gap-2 items-center">
          {presets.map(([k, l]) => <button key={k} onClick={() => { setPreset(k); setRange(datePreset(k)); }} className={"px-3 py-1 rounded-full border text-sm " + (preset === k ? "bg-brand-700 text-white border-brand-700" : "border-stone-300")}>{l}</button>)}
          <span className="text-sm text-stone-500 flex items-center gap-1">من <input id="mv-from" type="date" className={sel} value={range[0]} onChange={(e) => { setPreset(""); setRange([e.target.value, range[1]]); }} /></span>
          <span className="text-sm text-stone-500 flex items-center gap-1">إلى <input id="mv-to" type="date" className={sel} value={range[1]} onChange={(e) => { setPreset(""); setRange([range[0], e.target.value]); }} /></span>
          {rows && <button className={btnS + " !py-1.5 text-sm"} onClick={exportIt}><Download size={16} />Excel</button>}
        </div>
      </div>
      <div className={card + " !p-0 overflow-x-auto"}>
        {busy || !rows ? <div className="p-6 flex justify-center"><Spin /></div> : (
          <table className="w-full text-sm tabular-nums">
            <thead><tr>{["الصنف", "رصيد أول المدة", "+ وارد", "− صادر", "رصيد آخر المدة"].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
            <tbody>{rows.map((r) => (
              <tr key={r.pid} className="border-t align-top">
                <td className={td + " font-semibold"}>{pName(r.pid)}</td>
                <td className={td}>{fmtQ(r.opening, r.pid)}</td>
                <td className={td + " text-emerald-700"}>{fmtQ(r.inflow, r.pid)}</td>
                <td className={td + " text-rose-700"}>{fmtQ(r.outflow, r.pid)}</td>
                <td className={td + " font-bold"}>{fmtQ(r.closing, r.pid)}</td>
              </tr>))}</tbody>
          </table>)}
        {rows && types.length > 0 && <div className="p-3 border-t text-xs text-stone-600 space-y-1">{rows.filter((r) => Object.keys(r.details).length).map((r) => (
          <div key={r.pid}><b>{pName(r.pid)}:</b> {Object.entries(r.details).map(([t, q]) => `${MOVE_LABEL[t] || t} ${fmtQ(q, r.pid)}`).join(" • ")}</div>))}</div>}
      </div>
    </div>
  );
}

/* ======================= التحويل بين المخزن الرئيسي والفرعي ======================= */
const openTr = (data) => {
  const mine = data.me.role === "keeper" && data.me.warehouse_id ? (t) => t.from === data.me.warehouse_id || t.to === data.me.warehouse_id : () => true;
  return (data.transfers || []).filter((t) => t.status === "pending" && mine(t)).length;
};
const TR_ST = { pending: ["مستني", "bg-sky-100 text-sky-800"], sent: ["اتبعت", "bg-emerald-100 text-emerald-800"], rejected: ["اترفض", "bg-rose-100 text-rose-800"], cancelled: ["اتلغى", "bg-stone-200 text-stone-700"] };
function TransfersPanel({ data, act }) {
  const [form, setForm] = useState(null); // {mode: 'request'|'send', req?}
  const [rej, setRej] = useState(null);
  const [note, setNote] = useState("");
  const mineIds = myWarehouses(data).map((w) => w.id);
  const canFrom = (t) => mineIds.includes(t.from), canTo = (t) => mineIds.includes(t.to);
  const rows = (data.transfers || []).filter((t) => canFrom(t) || canTo(t) || data.me.role === "admin" || data.me.role === "accountant");
  const branches = myWarehouses(data).filter((w) => w.parentId);
  const mains = myWarehouses(data).filter((w) => !w.parentId && data.warehouses.some((b) => b.parentId === w.id && b.active));
  const ro = data.me.role === "accountant";
  return (
    <div className="space-y-3">
      <div className="flex justify-between items-center gap-2 flex-wrap">
        <h3 className="font-bold text-lg flex items-center gap-2"><ArrowLeftRight className="text-brand-700" />التحويل بين المخازن</h3>
        {!ro && <div className="flex gap-2 flex-wrap">
          {branches.length > 0 && <button className={btnP} onClick={() => setForm({ mode: "request" })}><ClipboardList size={18} />اطلب بضاعة من الرئيسي</button>}
          {mains.length > 0 && <button className={btnS} onClick={() => setForm({ mode: "send" })}><Truck size={18} />ابعت لمخزن فرعي</button>}
        </div>}
      </div>
      {rows.length === 0 ? <div className={card}><Empty text="مفيش تحويلات لسه. المخزن الفرعي بيطلب من هنا والرئيسي بيبعتله" /></div> : rows.map((t) => (
        <div key={t.id} className={card}>
          <div className="flex flex-wrap items-center gap-2">
            <b>#{t.no}</b><span className="text-sm">{whName(data, t.from)} ← {whName(data, t.to)}</span>
            <span className="text-xs text-stone-500">{dt(t.date)}</span>
            <span className={"text-xs rounded-full px-2 py-0.5 mr-auto " + TR_ST[t.status][1]}>{TR_ST[t.status][0]}</span>
          </div>
          {t.items.length > 0 && <div className="text-sm mt-1">المطلوب: {t.items.map((x) => `${x.name} ${nfU(x.packets)} ${UNIT(x.pid)}`).join(" • ")}</div>}
          {t.sent.length > 0 && <div className="text-sm text-emerald-800">اتبعت: {t.sent.map((x) => `${x.name} ${fmtQ(x.pieces, x.pid)}`).join(" • ")}</div>}
          {t.note && <div className="text-xs text-stone-600">ملاحظة الطلب: {t.note}</div>}
          {t.keeperNote && <div className="text-xs text-stone-600">رد المخزن الرئيسي: {t.keeperNote}</div>}
          {t.status === "pending" && !ro && <div className="mt-2 flex gap-2 flex-wrap">
            {canFrom(t) && <button className={btnP + " !py-1.5"} onClick={() => setForm({ mode: "send", req: t })}><Truck size={16} />جهّز وابعت</button>}
            {canFrom(t) && <button className={btnS + " !py-1.5 !text-rose-700"} onClick={() => { setRej(t); setNote(""); }}><XCircle size={16} />رفض</button>}
            {canTo(t) && !canFrom(t) && <button className={btnS + " !py-1.5"} onClick={() => act.confirm(`إلغاء الطلب #${t.no}؟`, () => act.closeTransfer(t.id, "cancelled"))}>إلغاء الطلب</button>}
          </div>}
        </div>))}
      {form && <TransferForm data={data} act={act} mode={form.mode} req={form.req} branches={branches} mains={mains} onClose={() => setForm(null)} />}
      {rej && <Modal title={`رفض طلب #${rej.no}`} onClose={() => setRej(null)}>
        <Field label="سبب الرفض"><input id="tr-rej" className={inp} value={note} onChange={(e) => setNote(e.target.value)} placeholder="مثال: الصنف خلصان عندنا" /></Field>
        <button className={btnP + " w-full"} disabled={!note.trim()} onClick={async () => { const r = await act.closeTransfer(rej.id, "rejected", note); if (r.ok) setRej(null); }}>رفض الطلب</button>
      </Modal>}
    </div>
  );
}
function TransferForm({ data, act, mode, req, branches, mains, onClose }) {
  const [to, setTo] = useState(req?.to || (mode === "request" ? branches[0]?.id : data.warehouses.find((w) => mains.some((m) => m.id === w.parentId) && w.active)?.id) || "");
  const from = req?.from || (mode === "request" ? data.warehouses.find((w) => w.id === to)?.parentId : data.warehouses.find((w) => w.id === to)?.parentId) || "";
  const [q, setQ] = useState(req ? Object.fromEntries(req.items.map((x) => [x.pid, x.packets])) : {});
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const avail = data.whStock[from] || {};
  const targets = mode === "request" ? branches : data.warehouses.filter((w) => w.active && mains.some((m) => m.id === w.parentId));
  const save = async () => {
    const items = toItems(q);
    if (!to) return setErr("اختار المخزن");
    if (!items.length) return setErr("اكتب الكمية");
    if (badFrac(q)) return setErr("فيه كمية مش بعدد صحيح من القطع");
    if (mode === "send") { const short = items.find((x) => x.packets * PPU(x.pid) > N(avail[x.pid])); if (short) return setErr(`المخزن الرئيسي مش فيه كفاية من ${data.products.find((p) => p.id === short.pid)?.short}`); }
    setBusy(true);
    const r = mode === "request" ? await act.requestTransfer(items, note, to) : await act.sendTransfer(from, to, items, req?.id, note);
    setBusy(false); if (r.ok) onClose(); else setErr(r.error);
  };
  return (
    <Modal title={mode === "request" ? "طلب بضاعة من المخزن الرئيسي" : req ? `تجهيز طلب #${req.no}` : "إرسال بضاعة لمخزن فرعي"} onClose={onClose}>
      {req ? <div className="text-sm bg-brand-50 rounded-lg p-2 mb-3">{whName(data, req.from)} ← {whName(data, req.to)}{req.note && <div className="text-xs mt-1">ملاحظة: {req.note}</div>}</div>
        : <Field label={mode === "request" ? "للمخزن" : "يروح لمخزن"}><select id="tr-to" className={inp} value={to} onChange={(e) => setTo(e.target.value)}>{targets.map((w) => <option key={w.id} value={w.id}>{w.name}</option>)}</select></Field>}
      {from && <div className="text-xs text-stone-500 mb-2">من: {whName(data, from)}</div>}
      <div className="text-sm text-stone-600 mb-2">{mode === "request" ? "محتاج كام من كل صنف؟" : "الكمية اللي هتتبعت فعلاً (تقدر تعدّلها):"}</div>
      <PacketInputs products={data.products} value={q} onChange={setQ} limit={mode === "send" ? avail : undefined} idPrefix="tr-" />
      <div className="mt-3"><Field label="ملاحظة (اختياري)"><input id="tr-note" className={inp} value={note} onChange={(e) => setNote(e.target.value)} /></Field></div>
      <ErrBox text={err} />
      <button className={btnP + " w-full"} onClick={save} disabled={busy}>{busy ? <Spin /> : mode === "request" ? <ClipboardList size={18} /> : <Truck size={18} />}{mode === "request" ? "ابعت الطلب" : "تأكيد الإرسال"}</button>
    </Modal>
  );
}

/* إدارة المخازن (الأدمن) */
function ManageWarehouses({ data, act }) {
  const [name, setName] = useState("");
  const [parent, setParent] = useState("");
  const [edit, setEdit] = useState(null);
  return (
    <div className={card + " space-y-3"}>
      <h3 className="font-bold text-lg flex items-center gap-2"><Warehouse className="text-brand-700" />المخازن</h3>
      {data.trReady && <p className="text-sm text-stone-600">المخزن <b>الرئيسي</b> بيستلم البضاعة من المورد أو المحمصة على طول. المخزن <b>الفرعي</b> بيطلب بضاعته من الرئيسي من «التحويلات». وكل مندوب بيحمّل من مخزن واحد بس بتحدده من شاشة الموظفين.</p>}
      <div className="divide-y">{data.warehouses.map((w) => (
        <div key={w.id} className="py-2 flex items-center justify-between gap-2 flex-wrap">
          {edit?.id === w.id ? (
            <div className="flex gap-2 flex-1 flex-wrap">
              <input id={"wh-name-" + w.id} className={inp + " flex-1 min-w-[160px]"} value={edit.name} onChange={(e) => setEdit({ ...edit, name: e.target.value })} />
              {data.trReady && <select aria-label="نوع المخزن" className={inpAuto} value={edit.parentId || ""} onChange={(e) => setEdit({ ...edit, parentId: e.target.value || null })}>
                <option value="">رئيسي (بيستلم من المورد)</option>
                {data.warehouses.filter((x) => x.id !== w.id && !x.parentId && x.active).map((x) => <option key={x.id} value={x.id}>فرعي • بياخد من {x.name}</option>)}</select>}
              <label className="flex items-center gap-1 text-sm"><input type="checkbox" checked={edit.active} onChange={(e) => setEdit({ ...edit, active: e.target.checked })} />شغال</label>
              <button className={btnP} onClick={async () => { if (edit.name.trim()) { const r = await act.saveWarehouse(edit); if (r.ok) setEdit(null); } }}><Save size={16} />حفظ</button>
              <button className={btnS} onClick={() => setEdit(null)}>رجوع</button>
            </div>
          ) : (
            <>
              <div><span className="font-semibold">{w.name}</span> {!w.active && <span className="text-xs bg-stone-100 rounded px-2">موقوف</span>}
                {data.trReady && <span className={"text-xs rounded px-2 mr-1 " + (w.parentId ? "bg-sky-100 text-sky-800" : "bg-brand-100 text-brand-900")}>{w.parentId ? `فرعي • من ${whName(data, w.parentId)}` : "رئيسي"}</span>}
                <div className="text-xs text-stone-500">{data.products.map((p) => `${p.short} ${fmtQ(data.whStock[w.id]?.[p.id], p.id)}`).join(" • ")} • مسؤول: {data.keepers.filter((k) => k.warehouseId === w.id).map((k) => k.name).join("، ") || "—"}</div></div>
              <button className="p-1.5 rounded hover:bg-sky-100" title="تعديل" onClick={() => setEdit({ ...w })}><Edit size={16} /></button>
            </>
          )}
        </div>))}</div>
      <div className="flex gap-2 flex-wrap">
        <input id="wh-new" className={inp + " flex-1 min-w-[180px]"} value={name} onChange={(e) => setName(e.target.value)} placeholder="اسم مخزن جديد، مثلاً: مخزن فيصل" />
        {data.trReady && <select id="wh-new-parent" aria-label="نوع المخزن الجديد" className={inpAuto} value={parent} onChange={(e) => setParent(e.target.value)}>
          <option value="">رئيسي</option>{data.warehouses.filter((x) => !x.parentId && x.active).map((x) => <option key={x.id} value={x.id}>فرعي • بياخد من {x.name}</option>)}</select>}
        <button className={btnP} disabled={!name.trim()} onClick={async () => { const r = await act.saveWarehouse({ name, ...(data.trReady ? { parentId: parent || null } : {}) }); if (r.ok) { setName(""); setParent(""); } }}><Plus size={18} />إضافة مخزن</button>
      </div>
    </div>
  );
}

/* تاب المخازن عند الأدمن */
function AdminWarehouses({ data, act }) {
  const [sub, setSub] = useState("stock");
  const [batch, setBatch] = useState(false);
  const [ret, setRet] = useState(false);
  if (!data.whReady) return <div className={card}><ErrBox text="المخازن والعربيات محتاجة تشغّل ملف 04_warehouses_vans.sql مرة واحدة في Supabase → SQL Editor." /></div>;
  const openReq = data.loadReqs.filter((r) => r.status === "pending" || r.status === "preparing").length;
  const subs = [["stock", "رصيد المخازن"], ["vans", "العربيات"], ["requests", `طلبات التحميل${openReq ? ` (${openReq})` : ""}`], ...(data.trReady && data.warehouses.some((w) => w.parentId) ? [["transfers", `التحويلات${openTr(data) ? ` (${openTr(data)})` : ""}`]] : []), ["moves", "تقرير الحركة"], ["batches", "دفعات الشراء والإنتاج"], ...(data.catalogReady ? [["counts", "الجرد"]] : []), ["manage", "إدارة المخازن"]];
  return (
    <div className="space-y-4">
      <div className="flex gap-1 flex-wrap">{subs.map(([k, l]) => <button key={k} onClick={() => setSub(k)} className={"px-3 py-1.5 rounded-full text-sm border " + (sub === k ? "bg-stone-800 text-white border-stone-800" : "bg-white border-stone-300")}>{l}</button>)}</div>
      {sub === "stock" && <WarehouseStockPanel data={data} act={act} />}
      {sub === "vans" && <VansPanel data={data} act={act} />}
      {sub === "requests" && <LoadRequestsPanel data={data} act={act} />}
      {sub === "transfers" && <TransfersPanel data={data} act={act} />}
      {sub === "moves" && <MovesReport data={data} act={act} />}
      {sub === "manage" && <ManageWarehouses data={data} act={act} />}
      {sub === "counts" && <StockCountsPanel data={data} act={act} />}
      {sub === "batches" && (
        <div className="space-y-3">
          <div className="flex justify-between items-center flex-wrap gap-2"><h3 className="font-bold text-lg flex items-center gap-2"><Factory className="text-brand-700" />دفعات الشراء والإنتاج بالتكلفة</h3><div className="flex gap-2">{data.catalogReady && <button className={btnS} onClick={() => setRet(true)}><Undo2 size={18} />مرتجع مشتريات</button>}<button className={btnP} onClick={() => setBatch(true)}><Factory size={18} />دفعة جديدة</button></div></div>
          <div className={card + " !p-0 overflow-x-auto"}><table className="w-full text-sm">
            <thead><tr>{["التاريخ", "الصنف", "المخزن", "الكمية", "بنود التكلفة", "تكلفة الوحدة", "تكلفة الدفعة", "مستند / ملاحظة"].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
            <tbody>{data.batches.map((b) => (
              <tr key={b.id} className="border-t">
                <td className={td}>{dt(b.date)}</td><td className={td}>{data.allProducts.find((p) => p.id === b.pid)?.short}</td><td className={td}>{b.warehouseId ? whName(data, b.warehouseId) : "—"}</td><td className={td}>{nf(b.packets)}</td>
                <td className={td + " text-xs text-stone-600"}>{b.items ? b.items.map((x) => `${x.name} ${money(x.amount)}${x.per === "unit" ? "/ظرف" : ""}`).join(" + ") : [b.tier, b.rawKg ? `خام ${money(b.rawKg)}/كجم` : "", b.pack ? `تغليف ${money(b.pack)}/ظرف` : ""].filter(Boolean).join(" • ")}</td>
                <td className={td}>{money(b.unitCost)}</td><td className={td + " font-semibold"}>{money(b.cost)}</td><td className={td}>{[b.doc && `مستند ${b.doc}`, b.note].filter(Boolean).join(" • ")}</td>
              </tr>))}</tbody>
          </table>{data.batches.length === 0 && <Empty text="لا توجد دفعات" />}</div>
          {batch && <BatchForm data={data} act={act} onClose={() => setBatch(false)} />}
          {ret && <PurchaseReturnForm data={data} act={act} onClose={() => setRet(false)} />}
        </div>
      )}
    </div>
  );
}

/* ======================= بوابة مسؤول المخزن ======================= */
function KeeperPortal({ data, act, live }) {
  const [tab, setTab] = useState("requests");
  const [pw, setPw] = useState(false);
  const [me, setMe] = useState(false);
  const mine = data.me.warehouse_id ? data.loadReqs.filter((r) => r.warehouseId === data.me.warehouse_id) : data.loadReqs;
  const open = mine.filter((r) => r.status === "pending" || r.status === "preparing").length;
  const tabs = [["requests", "الطلبات", ClipboardList, open], ["stock", "المخزن", Warehouse], ...(data.trReady && data.warehouses.some((w) => w.parentId) ? [["transfers", "التحويلات", ArrowLeftRight, openTr(data)]] : []), ["vans", "العربيات", Truck], ...(data.catalogReady ? [["counts", "الجرد", ClipboardCheck]] : []), ["moves", "الحركة", History]];
  return (
    <div className="min-h-screen pb-24 md:pb-6">
      <header className="bg-sky-900 text-white sticky top-0 z-30 shadow">
        <div className="max-w-6xl mx-auto px-4 py-3 flex justify-between items-center gap-2">
          <div className="flex items-center gap-2 min-w-0"><Logo compact size={30} maxWidth={90} className="text-sky-300 shrink-0" /><div className="min-w-0"><div className="font-bold flex items-center gap-2">{data.me.name} <LiveBadge live={live} /></div><div className="text-xs text-sky-200 truncate">مسؤول المخزن • {data.me.warehouse_id ? whName(data, data.me.warehouse_id) : "كل المخازن"}</div></div></div>
          <div className="flex gap-1 shrink-0">
            {data.feat.hr && <button onClick={() => setMe(true)} className="inline-flex items-center gap-1 bg-sky-800 hover:bg-sky-700 rounded-lg px-3 py-2 text-sm" title="حسابي: الحضور والإجازات"><UserRound size={16} /><span className="hidden sm:inline">حسابي</span></button>}
            <button onClick={() => setPw(true)} className="inline-flex items-center gap-1 bg-sky-800 hover:bg-sky-700 rounded-lg px-3 py-2 text-sm" title="تغيير كلمة المرور"><KeyRound size={16} /></button>
            <button onClick={act.logout} className="inline-flex items-center gap-1 bg-sky-800 hover:bg-sky-700 rounded-lg px-3 py-2 text-sm"><LogOut size={16} /><span className="hidden sm:inline">خروج</span></button>
          </div>
        </div>
        <nav className="hidden md:flex max-w-6xl mx-auto px-2 gap-1">{tabs.map(([k, l, I, b]) => (
          <button key={k} onClick={() => setTab(k)} className={"flex items-center gap-2 px-4 py-2 rounded-t-lg text-sm " + (tab === k ? "bg-stone-100 text-stone-900 font-bold" : "text-sky-100 hover:bg-sky-800")}><I size={16} />{l}{b > 0 && <span className="bg-rose-600 text-white text-xs rounded-full px-1.5">{b}</span>}</button>
        ))}</nav>
      </header>
      <main className="max-w-6xl mx-auto p-4">
        {tab === "requests" && <LoadRequestsPanel data={data} act={act} />}
        {tab === "stock" && <WarehouseStockPanel data={data} act={act} />}
        {tab === "transfers" && <TransfersPanel data={data} act={act} />}
        {tab === "vans" && <VansPanel data={data} act={act} />}
        {tab === "moves" && <MovesReport data={data} act={act} />}
        {tab === "counts" && <StockCountsPanel data={data} act={act} />}
      </main>
      <nav className={"md:hidden fixed bottom-0 inset-x-0 z-40 bg-white border-t border-stone-200 grid pb-[env(safe-area-inset-bottom)] " + (tabs.length >= 6 ? "grid-cols-6" : tabs.length === 5 ? "grid-cols-5" : "grid-cols-4")}>
        {tabs.map(([k, l, I, b]) => (
          <button key={k} onClick={() => setTab(k)} className={"relative flex flex-col items-center gap-1 py-2 text-xs " + (tab === k ? "text-sky-800 font-bold" : "text-stone-500")}><I size={22} />{l}{b > 0 && <span className="absolute top-1 left-1/2 ml-2 bg-rose-600 text-white text-[10px] rounded-full px-1.5">{b}</span>}</button>
        ))}
      </nav>
      {pw && <PasswordModal act={act} onClose={() => setPw(false)} />}
      {me && <MyHR data={data} act={act} onClose={() => setMe(false)} />}
      <PoweredBy className="pb-6" />
    </div>
  );
}

/* إعدادات البونص والإجازة (الأدمن) */
const DAY_NAMES = ["الأحد", "الاتنين", "التلات", "الأربع", "الخميس", "الجمعة", "السبت"];
/* ======================= إعدادات الشركة (عشان السيستم يتظبط لأي عميل) ======================= */
function CompanySettings({ data, act }) {
  if (!data.companyReady) return <div className={card}><ErrBox text="إعدادات الشركة محتاجة تحديث لقاعدة البيانات: شغّل ملف 06_company.sql في Supabase → SQL Editor مرة واحدة، وبعدين ارجع هنا." /></div>;
  return (
    <div className="space-y-4">
      <LicenseCard lic={data.license} />
      <CompanyInfoCard data={data} act={act} />
      <ProductsCard data={data} act={act} />
      {data.feat.offers && <OffersCard data={data} act={act} />}
      <RoutesCard data={data} act={act} />
      <PackSizeCard data={data} act={act} />
      <StartFreshCard act={act} />
    </div>
  );
}

function LicenseCard({ lic }) {
  const trial = lic.plan === "trial";
  return (
    <div className={card + " flex items-center gap-3 " + (trial ? "!bg-sky-50 !border-sky-200" : "")}>
      <div className={"p-3 rounded-xl " + (trial ? "bg-sky-100 text-sky-800" : "bg-emerald-100 text-emerald-800")}>{trial ? <Hourglass size={24} /> : <ShieldCheck size={24} />}</div>
      <div>
        <div className="font-bold">{trial ? "نسخة تجريبية" : lic.plan === "suspended" ? "الاشتراك موقوف" : "الاشتراك مفعّل"}</div>
        <div className="text-sm text-stone-600">{trial ? `باقي ${nf(lic.daysLeft)} يوم، لحد ${new Date(lic.until).toLocaleString("ar-EG-u-nu-latn", { dateStyle: "medium", timeStyle: "short" })}.` : "النظام شغال من غير حدود."}
          {lic.vendorPhone && <> للدعم والتفعيل: <span dir="ltr" className="font-semibold">{lic.vendorPhone}</span>{lic.vendorName ? ` (${lic.vendorName})` : ""}</>}</div>
      </div>
    </div>
  );
}

function CompanyInfoCard({ data, act }) {
  const b = data.settings.brand;
  const [f, setF] = useState({ name: b.name, tagline: b.tagline, phone: b.phone, address: b.address, footer: b.footer });
  const [busy, setBusy] = useState(false);
  const [up, setUp] = useState(false);
  const set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  const fileRef = useRef(null);
  const onFile = async (e) => {
    const file = e.target.files?.[0]; e.target.value = "";
    if (!file) return;
    if (file.size > 10 * 1024 * 1024) return act.notify("حجم اللوجو لازم يكون أقل من 10 ميجا", "err");
    setUp(true); await act.uploadLogo(file); setUp(false);
  };
  return (
    <div className={card}>
      <h2 className={h2}><Building2 size={20} className="text-brand-700" />بيانات الشركة</h2>
      <div className="grid md:grid-cols-[1fr_260px] gap-4">
        <div>
          <div className="grid sm:grid-cols-2 gap-x-3">
            <Field label="اسم الشركة (بيظهر فوق وفي الفاتورة)"><input id="co-name" className={inp} value={f.name} onChange={set("name")} /></Field>
            <Field label="سطر تحت الاسم في صفحة الدخول"><input id="co-tagline" className={inp} value={f.tagline} onChange={set("tagline")} /></Field>
            <Field label="تليفون الشركة (بيظهر في الفاتورة)"><input id="co-phone" className={inp} dir="ltr" inputMode="tel" value={f.phone} onChange={set("phone")} placeholder="01xxxxxxxxx" /></Field>
            <Field label="العنوان (بيظهر في الفاتورة)"><input id="co-address" className={inp} value={f.address} onChange={set("address")} /></Field>
          </div>
          <Field label="آخر سطر في الفاتورة"><input id="co-footer" className={inp} value={f.footer} onChange={set("footer")} /></Field>
          <button className={btnP} disabled={busy || !f.name.trim()} onClick={async () => { setBusy(true); await act.saveCompany(f); setBusy(false); }}>{busy ? <Spin /> : <Save size={18} />}حفظ بيانات الشركة</button>
        </div>
        <div className="bg-stone-50 rounded-xl p-3 text-center space-y-3">
          <div className="text-sm text-stone-600">اللوجو</div>
          <div className="flex justify-center items-center h-24 bg-stone-900 rounded-xl"><Logo size={60} maxWidth={200} className="text-brand-400" /></div>
          <input ref={fileRef} type="file" accept="image/png,image/jpeg,image/webp" className="hidden" onChange={onFile} />
          <div className="flex gap-2 justify-center flex-wrap">
            <button className={btnP} disabled={up} onClick={() => fileRef.current?.click()}>{up ? <Spin /> : <Upload size={18} />}ارفع لوجو</button>
            {b.logo && <button className={btnS} disabled={up} onClick={act.removeLogo}><Trash2 size={16} />شيله</button>}
          </div>
          <p className="text-xs text-stone-500">الأفضل PNG بخلفية شفافة ولون فاتح، لأنه بيتحط على خلفية غامقة.</p>
        </div>
      </div>
    </div>
  );
}

function ProductsCard({ data, act }) {
  const [edit, setEdit] = useState(null);
  const { list, ui } = useProductFilter(data.allProducts);
  const cat = data.catalogReady;
  return (
    <div className={card}>
      <div className="flex justify-between items-center gap-2 flex-wrap mb-2">
        <h2 className={h2 + " !mb-0"}><Package size={20} className="text-brand-700" />الأصناف ({nf(data.allProducts.length)})</h2>
        <button className={btnP} onClick={() => setEdit({ isNew: true, name: "", short: "", code: "", category: "", unit: "باكتة", piece: "ظرف", pieces: data.settings.packSize, price: "", cost: "", isGift: false, sort: data.allProducts.length + 1, active: true })}><Plus size={18} />صنف جديد</button>
      </div>
      {ui}
      <div className="overflow-x-auto"><table className="w-full text-sm">
        <thead><tr>{["الكود", "الصنف", "التصنيف", "الوحدة", "السعر", "الحالة", ""].map((h, i) => <th key={i} className={th}>{h}</th>)}</tr></thead>
        <tbody>{list.map((p) => (
          <tr key={p.id} className={"border-t " + (p.active ? "" : "opacity-50")}>
            <td className={td + " font-mono text-xs"}>{p.code || "—"}</td>
            <td className={td}><b>{p.short}</b><div className="text-xs text-stone-500">{p.name}</div></td>
            <td className={td + " text-xs"}>{p.category || "—"}{p.isGift && <span className="mr-1 bg-rose-100 text-rose-700 rounded px-1">هدية</span>}</td>
            <td className={td + " text-xs"}>{p.unit}{p.pieces > 1 ? ` = ${nf(p.pieces)} ${p.piece}` : ""}</td>
            <td className={td}>{money(p.price)}</td>
            <td className={td}><span className={"text-xs rounded-full px-2 py-0.5 " + (p.active ? "bg-emerald-100 text-emerald-800" : "bg-stone-200")}>{p.active ? "شغال" : "موقوف"}</span></td>
            <td className={td}><button className="p-1.5 rounded hover:bg-stone-100" aria-label="تعديل" onClick={() => setEdit({ ...p, isNew: false })}><Edit size={16} /></button></td>
          </tr>))}</tbody>
      </table></div>
      {!cat && <p className="text-xs text-brand-700 mt-2">الكود والتصنيف والوحدة لكل صنف محتاجين ملف 08_sales_stock.sql.</p>}
      <p className="text-xs text-stone-500 mt-2">الصنف الموقوف مش بيظهر في البيع. التكلفة بتتعدل من «التكاليف والأسعار».</p>
      {edit && <ProductForm p={edit} data={data} act={act} onClose={() => setEdit(null)} />}
    </div>
  );
}
function ProductForm({ p, data, act, onClose }) {
  const [f, setF] = useState({ ...p });
  const [busy, setBusy] = useState(false);
  const set = (k) => (e) => setF({ ...f, [k]: e.target.type === "checkbox" ? e.target.checked : e.target.value });
  const cat = data.catalogReady;
  const locked = !f.isNew && (N(p.wh) + N(p.van) > 0 || data.invoices.some((i) => i.items.some((x) => x.pid === p.id)));
  const ok = f.name.trim() && f.short.trim() && N(f.price) >= 0 && (!f.isNew || f.price !== "") && N(f.pieces) >= 1;
  return (
    <Modal title={f.isNew ? "صنف جديد" : `تعديل: ${p.short}`} onClose={onClose}>
      <div className="grid grid-cols-2 gap-x-3">
        {cat && <Field label="الكود"><input id="pf-code" className={inp} dir="ltr" value={f.code} onChange={set("code")} placeholder="801" /></Field>}
        {cat && <Field label="التصنيف"><input id="pf-cat" className={inp} list="pf-cats" value={f.category} onChange={set("category")} placeholder="تلقيمة / استاندات / هدايا" /><datalist id="pf-cats">{data.categories.map((c) => <option key={c} value={c} />)}</datalist></Field>}
      </div>
      <Field label="الاسم الكامل (في الفاتورة)"><input id="pf-name" className={inp} value={f.name} onChange={set("name")} placeholder="تلقيمة بن سادة 10 جرام" /></Field>
      <Field label="الاسم المختصر (للمندوب)"><input id="pf-short" className={inp} value={f.short} onChange={set("short")} placeholder="تلقيمة سادة" /></Field>
      {cat && <>
        <div className="grid grid-cols-3 gap-x-2">
          <Field label="الوحدة"><input id="pf-unit" className={inp} value={f.unit} onChange={set("unit")} placeholder="كيلو / استاند / شنطة" /></Field>
          <Field label="عدد القطع فيها"><input id="pf-pieces" type="number" min="1" step="1" className={inp} value={f.pieces} disabled={locked} onChange={set("pieces")} /></Field>
          <Field label="اسم القطعة"><input id="pf-piece" className={inp} value={f.piece} onChange={set("piece")} placeholder="ظرف / كيس" /></Field>
        </div>
        <p className="text-xs text-stone-500 -mt-2 mb-3">{locked ? "عدد القطع مقفول لأن الصنف ليه حركة." : "مثال: التلقيمة وحدتها «كيلو» فيه 100 «ظرف»، فالمندوب يقدر يبيع 0.5 كيلو أو يدي 5 أظرف بونص."}</p>
      </>}
      <div className="grid grid-cols-2 gap-x-3">
        <Field label={`سعر بيع ال${f.unit || "وحدة"}`}><input id="pf-price" type="number" min="0" step="0.5" className={inp} value={f.price} onChange={set("price")} /></Field>
        {f.isNew && <Field label={`تكلفة ال${f.unit || "وحدة"}`}><input id="pf-cost" type="number" min="0" step="0.01" className={inp} value={f.cost} onChange={set("cost")} /></Field>}
        {!f.isNew && <Field label="الترتيب"><input id="pf-sort" type="number" className={inp} value={f.sort} onChange={set("sort")} /></Field>}
      </div>
      {cat && <label className="flex items-center gap-2 text-sm mb-2"><input type="checkbox" checked={!!f.isGift} onChange={set("isGift")} />صنف هدية (كاتيل، كوب، استاند…): بيتدي مجاناً ومش بيتباع</label>}
      {!f.isNew && <label className="flex items-center gap-2 text-sm mb-3"><input type="checkbox" checked={!!f.active} onChange={set("active")} />الصنف شغال</label>}
      <button className={btnP + " w-full"} disabled={busy || !ok} onClick={async () => { setBusy(true); const r = await act.saveProductInfo(f); setBusy(false); if (r.ok) onClose(); }}>{busy ? <Spin /> : <Save size={18} />}حفظ</button>
    </Modal>
  );
}

/* ======================= العروض ======================= */
function OffersCard({ data, act }) {
  const [edit, setEdit] = useState(null);
  if (!data.catalogReady) return null;
  const pName = (pid) => data.allProducts.find((p) => p.id === pid)?.short || "صنف محذوف";
  const condText = (c) => `${nfU(c.min)} ${c.pid ? (data.allProducts.find((p) => p.id === c.pid)?.unit || "") + " " + pName(c.pid) : "من " + c.category}`;
  return (
    <div className={card}>
      <div className="flex justify-between items-center gap-2 flex-wrap mb-2">
        <h2 className={h2 + " !mb-0"}><Gift size={20} className="text-brand-700" />العروض التلقائية</h2>
        <button className={btnP} onClick={() => setEdit({ name: "", conditions: [{ category: data.categories[0] || "", min: 2 }], rewards: [{ pid: data.allProducts[0]?.id || "", pieces: 5 }], repeat: true, active: true })}><Plus size={18} />عرض جديد</button>
      </div>
      <p className="text-xs text-stone-500 mb-2">لما الفاتورة تحقق الشرط، المكافأة بتتضاف لوحدها من عربية المندوب ومش بتتحسب من حد البونص.</p>
      {data.offers.length === 0 ? <Empty text="مفيش عروض" /> : <div className="divide-y">{data.offers.map((o) => (
        <div key={o.id} className={"py-2 flex justify-between items-start gap-2 " + (o.active ? "" : "opacity-50")}>
          <div className="min-w-0"><div className="font-semibold">{o.name}</div>
            <div className="text-xs text-stone-600">لو اشترى {(o.conditions || []).map(condText).join(" و ")} ← {(o.rewards || []).map((r) => `${fmtQ(r.pieces, r.pid)} ${pName(r.pid)}`).join(" + ")}{o.repeat ? " (بيتكرر)" : " (مرة واحدة)"}</div></div>
          <div className="flex gap-1 shrink-0">
            <button className="p-1.5 rounded hover:bg-stone-100" aria-label="تعديل" onClick={() => setEdit(o)}><Edit size={16} /></button>
            <button className="p-1.5 rounded hover:bg-rose-100 text-rose-600" aria-label="حذف" onClick={() => act.confirm(`حذف العرض «${o.name}»؟`, () => act.deleteOffer(o.id))}><Trash2 size={16} /></button>
          </div>
        </div>))}</div>}
      {edit && <OfferForm o={edit} data={data} act={act} onClose={() => setEdit(null)} />}
    </div>
  );
}
function OfferForm({ o, data, act, onClose }) {
  const [f, setF] = useState({ ...o, conditions: (o.conditions || []).map((c) => ({ ...c, by: c.pid ? "pid" : "category" })), rewards: [...(o.rewards || [])] });
  const [busy, setBusy] = useState(false);
  const P = data.allProducts;
  const updC = (i, v) => setF({ ...f, conditions: f.conditions.map((c, j) => (j === i ? { ...c, ...v } : c)) });
  const updR = (i, v) => setF({ ...f, rewards: f.rewards.map((r, j) => (j === i ? { ...r, ...v } : r)) });
  const save = async () => {
    setBusy(true);
    const row = { name: f.name.trim(), repeat: !!f.repeat, active: !!f.active,
      conditions: f.conditions.map((c) => (c.by === "pid" ? { pid: c.pid, min: N(c.min) } : { category: c.category, min: N(c.min) })).filter((c) => (c.pid || c.category) && c.min > 0),
      rewards: f.rewards.map((r) => ({ pid: r.pid, pieces: Math.floor(N(r.pieces)) })).filter((r) => r.pid && r.pieces > 0), ...(o.id ? { id: o.id } : {}) };
    const r = await act.saveOffer(row); setBusy(false); if (r.ok) onClose();
  };
  return (
    <Modal title={o.id ? "تعديل عرض" : "عرض جديد"} onClose={onClose} wide>
      <Field label="اسم العرض"><input id="of-name" className={inp} value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} placeholder="مثال: كل 2 كيلو تلقيمة = 5 أظرف هدية" /></Field>
      <div className="text-sm font-semibold mb-1">الشرط (لازم كلهم يتحققوا)</div>
      <div className="space-y-2 mb-2">{f.conditions.map((c, i) => (
        <div key={i} className="grid grid-cols-[90px_1fr_90px_auto] gap-2 items-center">
          <select className={inp + " !py-1.5 text-sm"} value={c.by} onChange={(e) => updC(i, { by: e.target.value })}><option value="category">تصنيف</option><option value="pid">صنف</option></select>
          {c.by === "pid" ? <select className={inp + " !py-1.5 text-sm"} value={c.pid || ""} onChange={(e) => updC(i, { pid: e.target.value })}><option value="">— الصنف —</option>{P.map((p) => <option key={p.id} value={p.id}>{p.short}</option>)}</select>
            : <select className={inp + " !py-1.5 text-sm"} value={c.category || ""} onChange={(e) => updC(i, { category: e.target.value })}><option value="">— التصنيف —</option>{data.categories.map((x) => <option key={x}>{x}</option>)}</select>}
          <input type="number" min="0" step="any" className={inp + " !py-1.5"} value={c.min} onChange={(e) => updC(i, { min: e.target.value })} aria-label="الكمية" placeholder="الكمية" />
          <button className={btnS + " !px-2 !py-1.5 !text-rose-700"} aria-label="شيل" disabled={f.conditions.length <= 1} onClick={() => setF({ ...f, conditions: f.conditions.filter((_, j) => j !== i) })}><Trash2 size={16} /></button>
        </div>))}</div>
      <button className={btnS + " !py-1 text-sm mb-3"} onClick={() => setF({ ...f, conditions: [...f.conditions, { by: "pid", pid: "", min: 1 }] })}><Plus size={14} />شرط</button>
      <div className="text-sm font-semibold mb-1">المكافأة (بالقطعة)</div>
      <div className="space-y-2 mb-2">{f.rewards.map((r, i) => (
        <div key={i} className="grid grid-cols-[1fr_90px_auto] gap-2 items-center">
          <select className={inp + " !py-1.5 text-sm"} value={r.pid} onChange={(e) => updR(i, { pid: e.target.value })}><option value="">— الصنف —</option>{P.map((p) => <option key={p.id} value={p.id}>{p.short} ({p.piece})</option>)}</select>
          <input type="number" min="1" step="1" className={inp + " !py-1.5"} value={r.pieces} onChange={(e) => updR(i, { pieces: e.target.value })} aria-label="العدد" />
          <button className={btnS + " !px-2 !py-1.5 !text-rose-700"} aria-label="شيل" disabled={f.rewards.length <= 1} onClick={() => setF({ ...f, rewards: f.rewards.filter((_, j) => j !== i) })}><Trash2 size={16} /></button>
        </div>))}</div>
      <button className={btnS + " !py-1 text-sm mb-3"} onClick={() => setF({ ...f, rewards: [...f.rewards, { pid: "", pieces: 1 }] })}><Plus size={14} />مكافأة</button>
      <label className="flex items-center gap-2 text-sm mb-1"><input type="checkbox" checked={!!f.repeat} onChange={(e) => setF({ ...f, repeat: e.target.checked })} />بيتكرر (4 كيلو = المكافأة مرتين)</label>
      <label className="flex items-center gap-2 text-sm mb-3"><input type="checkbox" checked={!!f.active} onChange={(e) => setF({ ...f, active: e.target.checked })} />العرض شغال</label>
      <button className={btnP + " w-full"} disabled={busy || !f.name.trim()} onClick={save}>{busy ? <Spin /> : <Save size={18} />}حفظ العرض</button>
    </Modal>
  );
}

/* ======================= الجرد ======================= */
function StockCountForm({ data, act, kind, locId, onClose }) {
  const stock = kind === "warehouse" ? (data.whStock[locId] || {}) : (data.vans[locId] || {});
  const name = kind === "warehouse" ? whName(data, locId) : repNameOf(data, locId);
  const P = data.products.filter((p) => N(stock[p.id]) > 0 || !p.isGift);
  const [act2, setAct2] = useState({});
  const [note, setNote] = useState("");
  const [charge, setCharge] = useState(true);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const { list, ui } = useProductFilter(P);
  const counted = P.filter((p) => act2[p.id] !== undefined && act2[p.id] !== "");
  const diffOf = (p) => Math.round(N(act2[p.id]) * p.pieces) - N(stock[p.id]);
  const shortVal = sum(counted.filter((p) => diffOf(p) < 0), (p) => (-diffOf(p) * p.price) / p.pieces);
  const save = async () => {
    if (!counted.length) return setErr("اكتب الكمية الفعلية لصنف واحد على الأقل");
    const bad = counted.find((p) => !fracOk(p.id, act2[p.id]));
    if (bad) return setErr(`كمية ${bad.short} لازم تبقى عدد صحيح من ال${bad.piece}`);
    setBusy(true);
    const r = await act.stockCount(kind, locId, counted.map((p) => ({ pid: p.id, packets: N(act2[p.id]) })), note, kind === "van" && charge);
    setBusy(false); if (r.ok) onClose(); else setErr(r.error);
  };
  return (
    <Modal title={`جرد ${kind === "van" ? "عربية" : "مخزن"}: ${name}`} onClose={onClose} wide>
      <p className="text-sm text-stone-600 mb-2">اكتب الكمية اللي اتعدّت فعلاً. الأصناف اللي متكتبهاش مش بتتغير. الفرق بيتسجل عجز أو زيادة.</p>
      {ui}
      <div className="max-h-[45vh] overflow-y-auto"><table className="w-full text-sm">
        <thead><tr>{["الصنف", "في الدفاتر", "الفعلي", "الفرق"].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
        <tbody>{list.map((p) => { const has = act2[p.id] !== undefined && act2[p.id] !== ""; const d = has ? diffOf(p) : 0; return (
          <tr key={p.id} className="border-t">
            <td className={td}>{p.short}<div className="text-xs text-stone-500">{p.unit}</div></td>
            <td className={td}>{fmtQ(stock[p.id], p.id)}</td>
            <td className={td}><input id={"cnt-" + p.id} type="number" min="0" step="any" inputMode="decimal" className={inp + " !w-24 !py-1"} value={act2[p.id] ?? ""} placeholder={nfU(N(stock[p.id]) / p.pieces)} onChange={(e) => setAct2({ ...act2, [p.id]: e.target.value })} /></td>
            <td className={td + " font-semibold " + (d < 0 ? "text-rose-700" : d > 0 ? "text-emerald-700" : "text-stone-400")}>{has ? (d === 0 ? "مظبوط" : `${d > 0 ? "+" : "−"}${fmtQ(Math.abs(d), p.id)}`) : ""}</td>
          </tr>); })}</tbody>
      </table></div>
      {kind === "van" && <label className="flex items-center gap-2 text-sm mt-3"><input type="checkbox" checked={charge} onChange={(e) => setCharge(e.target.checked)} />حمّل العجز على المندوب بسعر البيع (بيتخصم من عهدته)</label>}
      {shortVal > 0 && <div className="text-sm bg-rose-50 text-rose-800 rounded-lg p-2 mt-2">قيمة العجز بسعر البيع: <b>{money(shortVal)}</b></div>}
      <div className="mt-3"><Field label="ملاحظة"><input id="cnt-note" className={inp} value={note} onChange={(e) => setNote(e.target.value)} placeholder="مثال: جرد آخر الشهر" /></Field></div>
      <ErrBox text={err} />
      <button className={btnP + " w-full"} disabled={busy} onClick={save}>{busy ? <Spin /> : <ClipboardCheck size={18} />}تسجيل الجرد</button>
    </Modal>
  );
}
function StockCountsPanel({ data, act }) {
  const [form, setForm] = useState(null);
  const [open, setOpen] = useState(null);
  const whs = myWarehouses(data);
  if (!data.catalogReady) return <div className={card}><ErrBox text="الجرد محتاج ملف 08_sales_stock.sql." /></div>;
  return (
    <div className="space-y-4">
      <div className={card}>
        <h2 className={h2}><ClipboardCheck size={20} className="text-brand-700" />جرد جديد</h2>
        <div className="flex flex-wrap gap-2">
          {whs.map((w) => <button key={w.id} className={btnS} onClick={() => setForm({ kind: "warehouse", id: w.id })}><Warehouse size={16} />{w.name}</button>)}
          {data.reps.filter((r) => r.active).map((r) => <button key={r.id} className={btnS} onClick={() => setForm({ kind: "van", id: r.id })}><Truck size={16} />عربية {r.name}</button>)}
        </div>
      </div>
      <div className={card + " !p-0"}>
        <div className="p-4 pb-2 font-bold">سجل الجرد</div>
        {data.stockCounts.length === 0 ? <Empty text="مفيش جرد لسه" /> : <div className="divide-y">{data.stockCounts.map((c) => (
          <div key={c.id}>
            <button className="w-full text-right px-4 py-2 flex justify-between gap-2 hover:bg-stone-50" onClick={() => setOpen(open === c.id ? null : c.id)}>
              <span><b>#{c.no}</b> {c.kind === "van" ? "عربية" : "مخزن"} {c.loc_name}<span className="text-xs text-stone-500"> • {dt(c.created_at)}{c.note ? ` • ${c.note}` : ""}</span></span>
              <span className="text-sm shrink-0">{N(c.short_price) > 0 ? <b className="text-rose-700">عجز {money(c.charge_rep ? c.short_price : c.short_cost)}{c.charge_rep ? " على المندوب" : ""}</b> : N(c.over_cost) > 0 ? <b className="text-emerald-700">زيادة {money(c.over_cost)}</b> : <span className="text-emerald-700">مظبوط</span>}</span>
            </button>
            {open === c.id && <div className="px-4 pb-3 text-sm"><table className="w-full"><thead><tr>{["الصنف", "الدفاتر", "الفعلي", "الفرق"].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
              <tbody>{(c.lines || []).map((l) => <tr key={l.pid} className="border-t"><td className={td}>{l.name}</td><td className={td}>{fmtQ(l.book, l.pid)}</td><td className={td}>{fmtQ(l.actual, l.pid)}</td>
                <td className={td + (l.diff < 0 ? " text-rose-700" : l.diff > 0 ? " text-emerald-700" : "")}>{l.diff === 0 ? "—" : `${l.diff > 0 ? "+" : "−"}${fmtQ(Math.abs(l.diff), l.pid)}`}</td></tr>)}</tbody></table></div>}
          </div>))}</div>}
      </div>
      {form && <StockCountForm data={data} act={act} kind={form.kind} locId={form.id} onClose={() => setForm(null)} />}
    </div>
  );
}

/* ======================= مرتجع المشتريات ======================= */
function PurchaseReturnForm({ data, act, onClose }) {
  const whs = myWarehouses(data);
  const [wh, setWh] = useState(whs[0]?.id || "");
  const [q, setQ] = useState({});
  const sups = (data.acc?.suppliers || []).filter((x) => x.active);
  const boxes = (data.acc?.accounts || []).filter((a) => a.kind && a.active && !a.is_group);
  const [to, setTo] = useState(sups[0] ? "sup:" + sups[0].id : "grni");
  const [doc, setDoc] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const save = async () => {
    const items = toItems(q);
    if (!items.length) return setErr("اكتب الكمية المرتجعة");
    if (badFrac(q)) return setErr("فيه كمية مش بعدد صحيح من القطع");
    setBusy(true);
    const r = await act.returnPurchase({ wh, items, supplier: to.startsWith("sup:") ? to.slice(4) : null, refund: to.startsWith("box:") ? to.slice(4) : null, note, doc });
    setBusy(false); if (r.ok) onClose(); else setErr(r.error);
  };
  return (
    <Modal title="مرتجع مشتريات (للمورد)" onClose={onClose}>
      <Field label="من مخزن"><select id="pr-wh" className={inp} value={wh} onChange={(e) => setWh(e.target.value)}>{whs.map((w) => <option key={w.id} value={w.id}>{w.name}</option>)}</select></Field>
      <PacketInputs products={data.products} value={q} onChange={setQ} limit={data.whStock[wh] || {}} idPrefix="pr-" />
      {data.acc?.ready && <div className="mt-3"><Field label="قيمته"><select id="pr-to" className={inp} value={to} onChange={(e) => setTo(e.target.value)}>
        {sups.length > 0 && <optgroup label="تتخصم من حساب المورد">{sups.map((x) => <option key={x.id} value={"sup:" + x.id}>{x.name}</option>)}</optgroup>}
        <optgroup label="رجعت فلوس كاش في">{boxes.map((a) => <option key={a.id} value={"box:" + a.id}>{a.name}</option>)}</optgroup>
        <option value="grni">لسه هتتسوى مع المورد</option>
      </select></Field></div>}
      <div className="grid grid-cols-2 gap-x-3">
        <Field label="رقم المستند"><input id="pr-doc" className={inp} value={doc} onChange={(e) => setDoc(e.target.value)} /></Field>
        <Field label="السبب / ملاحظة"><input id="pr-note" className={inp} value={note} onChange={(e) => setNote(e.target.value)} placeholder="مثال: تالف" /></Field>
      </div>
      <ErrBox text={err} />
      <button className={btnP + " w-full"} disabled={busy} onClick={save}>{busy ? <Spin /> : <Undo2 size={18} />}تسجيل المرتجع</button>
    </Modal>
  );
}

function RoutesCard({ data, act }) {
  const init = () => data.settings.routes.map((r) => ({ orig: r.name, name: r.name, code: r.code || "", areas: (r.areas || []).join("، ") }));
  const [rows, setRows] = useState(init);
  const [busy, setBusy] = useState(false);
  const key = JSON.stringify(data.settings.routes);
  useEffect(() => { setRows(init()); }, [key]);
  const upd = (i, k, v) => setRows(rows.map((r, j) => (j === i ? { ...r, [k]: v } : r)));
  const count = (name) => data.customers.filter((c) => c.route === name).length;
  const save = async () => {
    setBusy(true);
    const routes = rows.map((r) => ({ name: r.name.trim(), code: r.code.trim().toUpperCase(), areas: r.areas.split(/[،,\n]/).map((x) => x.trim()).filter(Boolean) }));
    const renames = rows.filter((r) => r.orig && r.orig !== r.name.trim()).map((r) => ({ from: r.orig, to: r.name.trim() }));
    await act.saveRoutes(routes, renames);
    setBusy(false);
  };
  return (
    <div className={card}>
      <h2 className={h2}><RouteIcon size={20} className="text-brand-700" />خطوط السير</h2>
      <div className="space-y-2">{rows.map((r, i) => (
        <div key={i} className="border border-stone-200 rounded-xl p-3 grid sm:grid-cols-[1fr_110px_2fr_auto] gap-2 items-end">
          <Field label={`الاسم${r.orig ? ` (${nf(count(r.orig))} عميل)` : ""}`}><input id={"rt-name-" + i} className={inp} value={r.name} onChange={(e) => upd(i, "name", e.target.value)} /></Field>
          <Field label="كود العميل"><input id={"rt-code-" + i} className={inp} dir="ltr" maxLength={4} value={r.code} onChange={(e) => upd(i, "code", e.target.value)} placeholder="AG" /></Field>
          <Field label="المناطق جواه (بفاصلة) — للفلتر"><input id={"rt-areas-" + i} className={inp} value={r.areas} onChange={(e) => upd(i, "areas", e.target.value)} placeholder="شارع كذا، ميدان كذا" /></Field>
          <button className={btnS + " mb-3 !text-rose-700"} aria-label="شيل خط السير" disabled={!!r.orig && count(r.orig) > 0} title={r.orig && count(r.orig) > 0 ? "فيه عملاء على الخط ده، انقلهم الأول" : "شيل"} onClick={() => setRows(rows.filter((_, j) => j !== i))}><Trash2 size={16} /></button>
        </div>
      ))}</div>
      <p className="text-xs text-stone-500 mt-2">لو غيّرت اسم خط سير، بيتغير لوحده عند العملاء والفواتير والمناديب. الكود بيتحط في أول كود العميل الجديد (مثلاً AG-N012).</p>
      <div className="flex gap-2 mt-3 flex-wrap">
        <button className={btnS} onClick={() => setRows([...rows, { orig: "", name: "", code: "", areas: "" }])}><Plus size={16} />خط سير جديد</button>
        <button className={btnP} disabled={busy || !rows.length || rows.some((r) => !r.name.trim())} onClick={save}>{busy ? <Spin /> : <Save size={18} />}حفظ خطوط السير</button>
      </div>
    </div>
  );
}

function PackSizeCard({ data, act }) {
  const [n, setN] = useState(data.settings.packSize);
  useEffect(() => { setN(data.settings.packSize); }, [data.settings.packSize]);
  return (
    <div className={card}>
      <h2 className={h2}><Boxes size={20} className="text-brand-700" />عدد القطع الافتراضي للصنف الجديد</h2>
      <div className="flex items-center gap-2 flex-wrap">
        <input id="co-pack" type="number" min="1" max="1000" className={inp + " !w-28"} value={n} onChange={(e) => setN(e.target.value)} />
        <span className="text-sm">قطعة في الوحدة</span>
        <button className={btnP} disabled={!(N(n) >= 1) || N(n) === data.settings.packSize} onClick={() => act.savePackSize(n)}><Save size={18} />حفظ</button>
      </div>
      <p className="text-xs text-stone-500 mt-2">{data.catalogReady ? "كل صنف ليه وحدته وعدد قطعه من «تعديل الصنف». الرقم ده بس للأصناف القديمة." : "ده بيتظبط مرة واحدة في الأول. بعد ما يبدأ فيه مخزون أو فواتير مش هينفع يتغير."}</p>
    </div>
  );
}

function StartFreshCard({ act }) {
  const [word, setWord] = useState("");
  const [cust, setCust] = useState(true);
  const [staff, setStaff] = useState(false);
  const [busy, setBusy] = useState(false);
  return (
    <div className={card + " !border-rose-200"}>
      <h2 className={h2}><RotateCcw size={20} className="text-rose-700" />ابدأ من جديد (مسح بيانات التجربة)</h2>
      <p className="text-sm text-stone-600 mb-3">بيمسح كل الفواتير والمخزون والعربيات والورديات والمواقع. إعدادات الشركة والأصناف والأسعار وحسابك إنت بيفضلوا. استخدمه لما العميل يخلص التجربة ويبدأ ببياناته الحقيقية.</p>
      <label className="flex items-center gap-2 text-sm mb-1"><input type="checkbox" checked={cust} onChange={(e) => setCust(e.target.checked)} />امسح العملاء كمان</label>
      <label className="flex items-center gap-2 text-sm mb-3"><input type="checkbox" checked={staff} onChange={(e) => setStaff(e.target.checked)} />امسح المناديب ومسؤولين المخازن (حسابات الدخول بتاعتهم)</label>
      <Field label="اكتب كلمة «امسح» للتأكيد"><input id="fresh-word" className={inp + " !w-48"} value={word} onChange={(e) => setWord(e.target.value)} /></Field>
      <button className={btnP + " !bg-rose-600 hover:!bg-rose-700"} disabled={busy || word.trim() !== "امسح"} onClick={async () => { setBusy(true); const r = await act.startFresh(word.trim(), cust, staff); setBusy(false); if (r.ok) setWord(""); }}>{busy ? <Spin /> : <Trash2 size={18} />}امسح وابدأ من جديد</button>
    </div>
  );
}

function SettingsCard({ data, act }) {
  const [pctB, setPctB] = useState(data.settings.maxBonusPct);
  const [pctD, setPctD] = useState(data.settings.maxDiscountPct);
  const [types, setTypes] = useState(() => (data.settings.discountTypes || []).map((t) => ({ ...t })));
  const [off, setOff] = useState(data.settings.weeklyOff);
  const [busy, setBusy] = useState(false);
  if (!data.whReady) return null;
  const cat = data.catalogReady;
  const save = async () => {
    setBusy(true);
    await act.saveSettings({ maxBonusPct: pctB, weeklyOff: off, ...(cat ? { maxDiscountPct: pctD, discountTypes: types.filter((t) => t.name.trim()).map((t, i) => ({ key: t.key || "t" + Date.now().toString(36) + i, name: t.name.trim() })) } : {}) });
    setBusy(false);
  };
  return (
    <div className={card + " space-y-3"}>
      <h2 className={h2}><SlidersHorizontal size={20} className="text-brand-700" />حدود المندوب والتارجت</h2>
      <div className="grid sm:grid-cols-2 gap-x-4">
        <Field label="أقصى بونص + تذوق + هدايا (% من الفاتورة)"><input id="set-bonus" type="number" min="0" max="100" step="0.5" className={inp + " !w-32"} value={pctB} onChange={(e) => setPctB(e.target.value)} /></Field>
        {cat && <Field label="أقصى خصم فلوس (% من الفاتورة)"><input id="set-disc" type="number" min="0" max="100" step="0.5" className={inp + " !w-32"} value={pctD} onChange={(e) => setPctD(e.target.value)} /></Field>}
      </div>
      <p className="text-xs text-stone-500 -mt-2">مثال: فاتورة بـ {money(1000)} ← أقصى بونص وهدايا {money(10 * N(pctB))}{cat ? ` وأقصى خصم ${money(10 * N(pctD))}` : ""}. العروض التلقائية مش بتتحسب من الحد ده.</p>
      {cat && <div>
        <div className="text-sm text-stone-600 mb-1">أنواع الخصم اللي المندوب يقدر يختار منها</div>
        <div className="space-y-1.5">{types.map((t, i) => (
          <div key={i} className="flex gap-2"><input className={inp + " !py-1.5"} value={t.name} onChange={(e) => setTypes(types.map((x, j) => (j === i ? { ...x, name: e.target.value } : x)))} />
            <button className={btnS + " !px-2 !py-1.5 !text-rose-700"} aria-label="شيل" onClick={() => setTypes(types.filter((_, j) => j !== i))}><Trash2 size={16} /></button></div>))}</div>
        <button className={btnS + " !py-1 text-sm mt-1.5"} onClick={() => setTypes([...types, { key: "", name: "" }])}><Plus size={14} />نوع خصم</button>
      </div>}
      <div><div className="text-sm text-stone-600 mb-1">أيام الإجازة الأسبوعية (مش بتتحسب في التارجت اليومي)</div>
        <div className="flex flex-wrap gap-2">{DAY_NAMES.map((d, i) => <button key={i} onClick={() => setOff(off.includes(i) ? off.filter((x) => x !== i) : [...off, i])} className={"px-3 py-1.5 rounded-full border text-sm " + (off.includes(i) ? "bg-brand-700 text-white border-brand-700" : "border-stone-300")}>{d}</button>)}</div></div>
      <button className={btnP} disabled={busy} onClick={save}>{busy ? <Spin /> : <Save size={18} />}حفظ الإعدادات</button>
    </div>
  );
}

/* ---------- قاعدة بيانات العملاء (CRM) ---------- */
function CRM({ data, act }) {
  const [edit, setEdit] = useState(null);
  const [prof, setProf] = useState(null);
  const [hist, setHist] = useState(null);
  const { ui, list, stats, empty } = useCustomerFilters(data.customers, data.invoices, { reps: data.reps, locReady: data.locReady });
  const [shownCust, moreCust] = useMore(list);
  const creator = (id) => data.reps.find((r) => r.id === id)?.name;
  const exportList = () => downloadCSV("العملاء_المفلترين",
    ["الكود", "اسم المحل", "المتعامل", "خط السير", "المنطقة", "العنوان", "التليفون", "عدد الفواتير", "إجمالي الباكتات", "إجمالي المسحوبات", "آخر تعامل", "أيام من آخر تعامل", "رابط المكان"],
    list.map((c) => { const s = stats[c.id] || empty; const a = areaOf(c); return [c.code, c.shop, c.contact, c.route, a === OTHER_AREA ? "" : a, c.address, c.phone, s.n, s.pk, s.total, s.last ? dt(s.last) : "", s.last ? daysSince(s.last) : "", hasLoc(c) ? placeLink(c.lat, c.lng) : ""]; }));
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap gap-2 items-center justify-between">
        <h2 className="font-bold text-xl flex items-center gap-2"><Users className="text-brand-700" />عملاء الجملة ({nf(list.length)} من {nf(data.customers.length)})</h2>
        <div className="flex gap-2">
          <button className={btnS} onClick={exportList}><Download size={18} />تصدير النتيجة</button>
          <button className={btnP} onClick={() => setEdit({})}><Plus size={18} />عميل جديد</button>
        </div>
      </div>
      <div className="grid grid-cols-2 md:grid-cols-4 gap-3">{ROUTES.map((r) => <Stat key={r} icon={MapPin} label={r} value={`${nf(data.customers.filter((c) => c.route === r).length)} عميل`} sub={money(sum(data.invoices.filter((i) => i.route === r), (i) => i.total))} color="stone" />)}</div>
      <div className={card}>{ui}</div>
      <div className={card + " !p-0 overflow-x-auto"}><table className="w-full text-sm">
        <thead><tr>{["الكود", "اسم المحل", "المتعامل", "خط السير / المنطقة", "التليفون", "الفواتير", "باكتات", "إجمالي السحوبات", "آخر تعامل", ""].map((h, i) => <th key={i} className={th}>{h}</th>)}</tr></thead>
        <tbody>{shownCust.map((c) => { const s = stats[c.id] || empty; const a = areaOf(c); return (
          <tr key={c.id} className="border-t hover:bg-stone-50">
            <td className={td + " font-mono text-xs"}>{c.code}</td>
            <td className={td + " font-semibold"}><button className="hover:text-brand-800 hover:underline text-right" onClick={() => setProf(c.id)}>{c.shop}</button>{c.createdBy && <div className="text-xs text-sky-700 font-normal">أضافه: {creator(c.createdBy) || "مندوب"}</div>}</td>
            <td className={td}>{c.contact || "—"}</td>
            <td className={td}><div className="flex items-center gap-1">{c.route}{hasLoc(c) && <a href={placeLink(c.lat, c.lng)} target="_blank" rel="noopener noreferrer" title={"المكان متسجل " + ago(c.locationAt)} className="text-sky-700"><MapPin size={14} /></a>}</div><div className="text-xs text-stone-500 max-w-[220px] truncate" title={c.address}>{a === OTHER_AREA ? c.address || "—" : a}</div></td>
            <td className={td} dir="ltr">{c.phone || "—"}</td>
            <td className={td}>{nf(s.n)}</td><td className={td}>{nf(s.pk)}</td><td className={td + " font-semibold"}>{money(s.total)}</td>
            <td className={td}><LastBadge last={s.last} /></td>
            <td className={td}><div className="flex gap-1">
              <button title="بروفايل العميل" className="p-1.5 rounded hover:bg-brand-100" onClick={() => setProf(c.id)}><UserRound size={16} /></button>
              <button title="الفواتير السابقة" className="p-1.5 rounded hover:bg-brand-100" onClick={() => setHist(c)}><History size={16} /></button>
              <button title="تعديل" className="p-1.5 rounded hover:bg-sky-100" onClick={() => setEdit(c)}><Edit size={16} /></button>
              <button title="حذف" className="p-1.5 rounded hover:bg-rose-100 text-rose-600" onClick={() => s.n ? act.notify("لا يمكن حذف عميل له فواتير مسجلة", "err") : act.confirm(`حذف العميل "${c.shop}"؟`, () => act.deleteCustomer(c.id))}><Trash2 size={16} /></button>
            </div></td>
          </tr>); })}</tbody>
      </table>{list.length === 0 && <Empty text="لا يوجد عملاء مطابقون للفلاتر" />}{moreCust}</div>
      {edit && <CustomerForm init={edit.id ? edit : null} routes={ROUTES} admin locReady={data.locReady} onClose={() => setEdit(null)} onSave={async (f) => { const r = await act.upsertCustomer(f); if (r.ok) setEdit(null); return r; }} />}
      {prof && <CustomerProfile c={data.customers.find((x) => x.id === prof)} data={data} act={act} admin onClose={() => setProf(null)} />}
      {hist && (
        <Modal title={`فواتير: ${hist.shop}`} onClose={() => setHist(null)} wide>
          <InvoiceList invoices={data.invoices.filter((i) => i.customerId === hist.id)} showProfit customers={data.customers} notify={act.notify} requests={data.requests} />
        </Modal>
      )}
    </div>
  );
}

/* حالة آخر طلب تعديل على الفاتورة */
const REQ_STYLE = {
  pending: ["bg-brand-100 text-brand-800", Clock, "تعديل مستني الموافقة"],
  approved: ["bg-emerald-100 text-emerald-800", CheckCircle, "اتقبل التعديل"],
  rejected: ["bg-rose-100 text-rose-800", XCircle, "اترفض التعديل"],
};
function RequestBadge({ req }) {
  if (!req) return null;
  const [cls, I, txt] = REQ_STYLE[req.status];
  return <span className={"inline-flex items-center gap-1 text-xs rounded px-2 py-0.5 whitespace-nowrap " + cls}><I size={12} />{txt}</span>;
}
const latestReq = (requests, invoiceId) => requests.find((r) => r.invoiceId === invoiceId); // مرتبة من الأحدث

/* معاينة الفاتورة + مشاركة / تحميل / واتساب للعميل + طلب تعديل (للمندوب) */
function InvoiceModal({ inv, cust, onClose, success, notify, req, onEdit }) {
  const [blob, setBlob] = useState(null);
  const [url, setUrl] = useState("");
  const [busy, setBusy] = useState(false);
  useEffect(() => {
    let off = false, u = "";
    renderInvoice(inv, cust).then((b) => { if (off) return; u = URL.createObjectURL(b); setBlob(b); setUrl(u); });
    return () => { off = true; if (u) URL.revokeObjectURL(u); };
  }, [inv.id, inv.total]);
  const wa = waLink(inv, cust);
  const share = async () => {
    if (!blob || busy) return;
    setBusy(true);
    const r = await shareInvoice(blob, inv, cust);
    setBusy(false);
    if (r === "downloaded") notify?.("المشاركة مش مدعومة هنا، فاتحمّلت صورة الفاتورة. ابعتها من واتساب.");
  };
  return (
    <Modal title={success ? "تم تأكيد البيعة ✔" : `فاتورة #${inv.no}`} onClose={onClose}>
      {success && <div className="flex items-center gap-2 bg-emerald-50 text-emerald-800 rounded-xl p-3 mb-3 text-sm"><CheckCircle size={20} />اتسجلت الفاتورة واتخصمت الكمية من المخزون. ابعتها للعميل.</div>}
      {!success && req?.status === "pending" && <div className="flex items-start gap-2 bg-brand-50 text-brand-900 rounded-xl p-3 mb-3 text-sm"><Clock size={18} className="shrink-0 mt-0.5" /><div>فيه طلب تعديل مستني موافقة الإدارة. الفاتورة اللي تحت هي النسخة الحالية لحد ما الإدارة توافق.<div className="text-xs mt-1">السبب: {req.reason}</div></div></div>}
      {!success && req?.status === "rejected" && <div className="flex items-start gap-2 bg-rose-50 text-rose-800 rounded-xl p-3 mb-3 text-sm"><XCircle size={18} className="shrink-0 mt-0.5" /><div>الإدارة رفضت آخر طلب تعديل{req.note ? `: ${req.note}` : "."}</div></div>}
      <div className="rounded-xl border border-stone-200 overflow-hidden bg-stone-50 mb-3 min-h-[200px] flex items-center justify-center">
        {url ? <img src={url} alt={`فاتورة ${inv.no}`} className="w-full" /> : <Spin size={28} />}
      </div>
      <div className="grid grid-cols-2 gap-2">
        <button className={btnP + " col-span-2 py-3 text-base"} disabled={!blob || busy} onClick={share}>{busy ? <Spin /> : <Share2 size={20} />}مشاركة الفاتورة</button>
        {wa
          ? <a className={btnS + " !bg-emerald-600 hover:!bg-emerald-700 !text-white"} href={wa} target="_blank" rel="noopener noreferrer"><MessageCircle size={18} />واتساب للعميل</a>
          : <button className={btnS} disabled title="العميل مالوش رقم موبايل صحيح"><MessageCircle size={18} />مفيش رقم واتساب</button>}
        <button className={btnS} disabled={!blob} onClick={() => downloadBlob(blob, invoiceFileName(inv))}><Download size={18} />تحميل صورة</button>
        {onEdit && !success && req?.status !== "pending" && <button className={btnS + " col-span-2 border border-stone-300"} onClick={onEdit}><FilePen size={18} />طلب تعديل الفاتورة</button>}
      </div>
      {success && <button className={btnS + " w-full mt-2"} onClick={onClose}><Plus size={18} />بيعة جديدة</button>}
    </Modal>
  );
}

/* فورم طلب التعديل: الكميات الجديدة + السبب (إجباري) */
function EditRequestForm({ inv, products, onSubmit, onClose }) {
  const start = Object.fromEntries(products.map((p) => [p.id, qtyOf(inv, p.id)]));
  const [qty, setQty] = useState(start);
  const [shown, setShown] = useState(() => products.filter((p) => start[p.id] > 0).map((p) => p.id));
  const [reason, setReason] = useState("");
  const [err, setErr] = useState("");
  const [busy, setBusy] = useState(false);
  const priceOf = (p) => inv.items.find((x) => x.pid === p.id && (x.kind || "sale") === "sale")?.price ?? p.price;
  const gross = sum(products, (p) => N(qty[p.id]) * priceOf(p));
  const newTotal = Math.max(0, gross - N(inv.discount));
  const changed = products.some((p) => N(qty[p.id]) !== start[p.id]);
  const allZero = products.every((p) => N(qty[p.id]) === 0);
  const setQ = (pid, v) => { setErr(""); setQty({ ...qty, [pid]: v === "" ? "" : Math.max(0, N(v)) }); };
  const submit = async () => {
    if (!changed) return setErr("غيّر الكمية الأول");
    const bad = products.find((p) => N(qty[p.id]) > 0 && !fracOk(p.id, qty[p.id]));
    if (bad) return setErr(`كمية ${bad.short} لازم تبقى عدد صحيح من ال${bad.piece}`);
    if (reason.trim().length < 3) return setErr("اكتب سبب التعديل عشان الإدارة توافق");
    setBusy(true);
    const r = await onSubmit(Object.fromEntries(products.map((p) => [p.id, N(qty[p.id])])), reason.trim());
    setBusy(false);
    if (r.ok) onClose(); else setErr(r.error);
  };
  const rows = products.filter((p) => shown.includes(p.id));
  const others = products.filter((p) => !shown.includes(p.id) && !p.isGift);
  return (
    <Modal title={`طلب تعديل فاتورة #${inv.no}`} onClose={onClose}>
      <p className="text-sm text-stone-600 mb-3">التعديل مش هيتنفذ غير لما الإدارة توافق عليه. البونص والهدايا والعروض والخصم بيفضلوا زي ما هم.</p>
      <div className="space-y-2 mb-3">{rows.map((p) => { const v = qty[p.id], was = start[p.id]; return (
        <div key={p.id} className={"rounded-xl border p-3 " + (N(v) !== was ? "border-brand-500 bg-brand-50" : "border-stone-200")}>
          <div className="flex justify-between items-center gap-2 mb-2"><span className="font-semibold">{p.name}</span><span className="text-xs text-stone-500">كان: {nfU(was)} {p.unit} • {money(priceOf(p))}</span></div>
          <div className="flex items-center gap-2">
            <button className={btnS + " !px-3"} aria-label="نقص" onClick={() => setQ(p.id, Math.max(0, N(v) - 1))}><Minus size={18} /></button>
            <input id={"edit-qty-" + p.id} type="number" min="0" step="any" inputMode="decimal" className={inp + " text-center text-lg font-bold"} value={v} onChange={(e) => setQ(p.id, e.target.value)} />
            <button className={btnS + " !px-3"} aria-label="زود" onClick={() => setQ(p.id, N(v) + 1)}><Plus size={18} /></button>
            <span className="text-xs text-stone-500">{p.unit}</span>
          </div>
        </div>); })}</div>
      {others.length > 0 && <select className={inp + " mb-3"} value="" onChange={(e) => e.target.value && setShown([...shown, e.target.value])}>
        <option value="">+ إضافة صنف للفاتورة</option>{others.map((p) => <option key={p.id} value={p.id}>{p.short}</option>)}</select>}
      <div className="bg-stone-50 rounded-xl p-3 text-sm flex justify-between items-center mb-3 tabular-nums">
        <span>الإجمالي: {money(inv.total)}</span><ArrowLeft size={16} className="text-stone-400" /><b className={newTotal < inv.total ? "text-rose-700" : "text-emerald-700"}>{money(newTotal)}</b>
      </div>
      {allZero && <div className="text-sm bg-rose-50 text-rose-800 rounded-lg p-2 mb-3">كل الكميات صفر: ده هيبقى طلب إلغاء الفاتورة بالكامل.</div>}
      <Field label="سبب التعديل *"><textarea id="edit-reason" rows={3} className={inp} value={reason} onChange={(e) => { setReason(e.target.value); setErr(""); }} placeholder="مثال: العميل رجّع نص كيلو سادة" /></Field>
      <ErrBox text={err} />
      <button className={btnP + " w-full"} onClick={submit} disabled={busy}>{busy ? <Spin /> : <FilePen size={18} />}إرسال الطلب للإدارة</button>
    </Modal>
  );
}

function PayBadge({ inv }) {
  if (inv.preAcc) return null;
  const rest = inv.total - inv.paid;
  if (rest <= 0.005) return <span className="text-xs bg-emerald-100 text-emerald-800 rounded px-2 py-0.5 whitespace-nowrap">كاش</span>;
  if (inv.paid > 0.005) return <span className="text-xs bg-brand-100 text-brand-800 rounded px-2 py-0.5 whitespace-nowrap">جزئي • باقي {money(rest)}</span>;
  return <span className="text-xs bg-rose-100 text-rose-700 rounded px-2 py-0.5 whitespace-nowrap">آجل</span>;
}

function InvoiceList({ invoices, showProfit, customers = [], notify, requests = [], products = [], onRequestEdit }) {
  const [openId, setOpenId] = useState(null);
  const [editing, setEditing] = useState(null);
  const [shownInv, moreInv] = useMore(invoices);
  if (!invoices.length) return <Empty text="لا توجد فواتير" />;
  const open = invoices.find((i) => i.id === openId);
  return (
    <>
      <div className="divide-y">{shownInv.map((i) => { const req = latestReq(requests, i.id); return (
        <button key={i.id} onClick={() => setOpenId(i.id)} className="w-full text-right py-2 flex justify-between gap-2 text-sm hover:bg-brand-50 rounded-lg px-1">
          <div className="min-w-0"><div className="font-semibold flex items-center gap-2 flex-wrap">فاتورة #{i.no} — {i.customerName} <PayBadge inv={i} /><RequestBadge req={req} /></div><div className="text-xs text-stone-500">{dt(i.date)} • {i.repName} • {itemsText(i.items)}</div></div>
          <div className="text-left shrink-0 flex items-center gap-2">
            <div><div className="font-bold">{money(i.total)}</div>{showProfit ? <div className="text-xs text-emerald-700">ربح {money(i.profit)}</div> : <div className="text-xs text-sky-700">عمولة {money(i.commission)}</div>}</div>
            <Share2 size={16} className="text-brand-700" />
          </div>
        </button>); })}</div>{moreInv}
      {open && !editing && <InvoiceModal inv={open} cust={customers.find((c) => c.id === open.customerId)} notify={notify} req={latestReq(requests, open.id)}
        onEdit={onRequestEdit ? () => setEditing(open) : null} onClose={() => setOpenId(null)} />}
      {editing && <EditRequestForm inv={editing} products={products} onClose={() => { setEditing(null); setOpenId(null); }}
        onSubmit={(qty, reason) => onRequestEdit(editing.id, qty, reason)} />}
    </>
  );
}

/* ---------- طلبات تعديل الفواتير (الأدمن) ---------- */
function EditRequests({ data, act }) {
  const [rejecting, setRejecting] = useState(null);
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState("");
  const [hist, setHist] = useState("all");
  if (!data.editsReady) return (
    <div className={card}><ErrBox text="ميزة طلبات التعديل محتاجة تشغّل ملف 02_invoice_edits.sql مرة واحدة في Supabase → SQL Editor." /></div>
  );
  const pending = data.requests.filter((r) => r.status === "pending");
  const done = data.requests.filter((r) => r.status !== "pending" && (hist === "all" || r.status === hist)).slice(0, 50);
  const prodOf = (pid) => data.products.find((p) => p.id === pid);
  const decide = async (r, approve, n) => { setBusy(r.id + approve); const res = await act.decideEdit(r.id, approve, n); setBusy(""); if (res.ok) { setRejecting(null); setNote(""); } };
  const Compare = ({ r }) => {
    const pids = [...new Set([...r.oldItems, ...r.newItems].map((x) => x.pid))];
    let costDelta = 0;
    const rows = pids.map((pid) => {
      const o = r.oldItems.find((x) => x.pid === pid), n = r.newItems.find((x) => x.pid === pid), p = prodOf(pid);
      const oq = o?.qty || 0, nq = n?.qty || 0, d = nq - oq;
      costDelta += d * unitCost(p || {});
      return { pid, name: (n || o)?.name || p?.short, oq, nq, d, short: r.status === "pending" && p && d > p.stock ? p.stock : null };
    });
    const profitDelta = r.newTotal - r.oldTotal - costDelta;
    const commDelta = ((r.newTotal - r.oldTotal) * (data.invoices.find((i) => i.id === r.invoiceId)?.commRate ?? 0)) / 100;
    return (
      <div className="space-y-2">
        <div className="overflow-x-auto"><table className="w-full text-sm tabular-nums">
          <thead><tr>{["الصنف", "قبل", "بعد", "الفرق"].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
          <tbody>{rows.map((x) => (
            <tr key={x.pid} className="border-t">
              <td className={td}>{x.name}</td><td className={td}>{nfU(x.oq)} {UNIT(x.pid)}</td><td className={td + " font-semibold"}>{nfU(x.nq)} {UNIT(x.pid)}</td>
              <td className={td + (x.d > 0 ? " text-emerald-700" : x.d < 0 ? " text-rose-700" : " text-stone-400")}>{x.d > 0 ? "+" : ""}{nf(x.d)}{x.short !== null && <div className="text-xs text-rose-700">المخزون {nf(x.short)} بس!</div>}</td>
            </tr>))}</tbody>
        </table></div>
        <div className="grid grid-cols-2 sm:grid-cols-4 gap-2 text-sm tabular-nums">
          <div className="bg-stone-50 rounded-lg p-2"><div className="text-xs text-stone-500">الإجمالي</div>{money(r.oldTotal)} ← <b>{money(r.newTotal)}</b></div>
          <div className="bg-stone-50 rounded-lg p-2"><div className="text-xs text-stone-500">فرق المبيعات</div><b className={r.newTotal >= r.oldTotal ? "text-emerald-700" : "text-rose-700"}>{r.newTotal >= r.oldTotal ? "+" : ""}{money(r.newTotal - r.oldTotal)}</b></div>
          <div className="bg-stone-50 rounded-lg p-2"><div className="text-xs text-stone-500">أثره على الربح (تقريبي)</div><b className={profitDelta >= 0 ? "text-emerald-700" : "text-rose-700"}>{profitDelta >= 0 ? "+" : ""}{money(profitDelta)}</b></div>
          <div className="bg-stone-50 rounded-lg p-2"><div className="text-xs text-stone-500">فرق العمولة</div><b>{commDelta >= 0 ? "+" : ""}{money(commDelta)}</b></div>
        </div>
        {r.newItems.length === 0 && <div className="text-sm bg-rose-50 text-rose-800 rounded-lg p-2">ده طلب إلغاء الفاتورة بالكامل، والكمية هترجع للمخزون.</div>}
      </div>
    );
  };
  return (
    <div className="space-y-4">
      <h2 className="font-bold text-xl flex items-center gap-2"><FilePen className="text-brand-700" />طلبات تعديل الفواتير</h2>
      {pending.length === 0 && <div className={card}><Empty text="مفيش طلبات تعديل مستنية موافقتك" /></div>}
      {pending.map((r) => (
        <div key={r.id} className={card + " border-brand-300 space-y-3"}>
          <div className="flex justify-between items-start gap-2 flex-wrap">
            <div><div className="font-bold">فاتورة #{r.invoiceNo} — {r.customerName}</div><div className="text-xs text-stone-500">طلب من {r.repName} • {dt(r.date)}</div></div>
            <RequestBadge req={r} />
          </div>
          <div className="bg-brand-50 border-r-4 border-brand-500 rounded-lg p-3 text-sm"><div className="text-xs text-brand-800 mb-1">سبب التعديل</div>{r.reason}</div>
          <Compare r={r} />
          {rejecting === r.id ? (
            <div className="space-y-2">
              <Field label="سبب الرفض (هيظهر للمندوب، اختياري)"><input id={"reject-note-" + r.id} className={inp} value={note} onChange={(e) => setNote(e.target.value)} /></Field>
              <div className="flex gap-2">
                <button className={btnP + " !bg-rose-600 hover:!bg-rose-700"} disabled={!!busy} onClick={() => decide(r, false, note)}>{busy === r.id + "false" ? <Spin /> : <XCircle size={18} />}تأكيد الرفض</button>
                <button className={btnS} onClick={() => { setRejecting(null); setNote(""); }}>رجوع</button>
              </div>
            </div>
          ) : (
            <div className="flex gap-2 flex-wrap">
              <button className={btnP + " !bg-emerald-600 hover:!bg-emerald-700"} disabled={!!busy} onClick={() => decide(r, true, "")}>{busy === r.id + "true" ? <Spin /> : <CheckCircle size={18} />}موافقة وتنفيذ التعديل</button>
              <button className={btnS} disabled={!!busy} onClick={() => { setRejecting(r.id); setNote(""); }}><XCircle size={18} />رفض</button>
            </div>
          )}
        </div>
      ))}
      <div className={card}>
        <div className="flex justify-between items-center gap-2 flex-wrap mb-2">
          <h3 className="font-bold flex items-center gap-2"><History size={18} className="text-brand-700" />سجل الطلبات السابقة</h3>
          <select id="edits-hist" className={inpAuto + " !py-1.5 text-sm"} value={hist} onChange={(e) => setHist(e.target.value)}><option value="all">الكل</option><option value="approved">المقبولة</option><option value="rejected">المرفوضة</option></select>
        </div>
        {done.length === 0 ? <Empty text="مفيش طلبات سابقة" /> : (
          <div className="divide-y">{done.map((r) => (
            <div key={r.id} className="py-2 text-sm flex justify-between gap-2">
              <div className="min-w-0"><div className="font-semibold flex items-center gap-2 flex-wrap">#{r.invoiceNo} — {r.customerName} <RequestBadge req={r} /></div><div className="text-xs text-stone-500">{r.repName} • {dt(r.date)} • السبب: {r.reason}{r.note ? ` • رد الإدارة: ${r.note}` : ""}</div></div>
              <div className="text-left shrink-0 tabular-nums">{money(r.oldTotal)} ← <b>{money(r.newTotal)}</b></div>
            </div>))}</div>
        )}
      </div>
    </div>
  );
}

/* ---------- إدارة الموظفين: مناديب ومسؤولين مخازن ---------- */
function RepForm({ init, data, onSave, onClose }) {
  const [f, setF] = useState(init ? { ...init, password: "", role: init.role || "rep" } : { name: "", phone: "", username: "", password: "", target: 20000, commission: 3, routes: [], active: true, role: "rep", warehouseId: data.warehouses.filter((w) => w.active).length === 1 ? data.warehouses.find((w) => w.active).id : null });
  const [err, setErr] = useState("");
  const [busy, setBusy] = useState(false);
  const set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  const toggle = (r) => setF({ ...f, routes: f.routes.includes(r) ? f.routes.filter((x) => x !== r) : [...f.routes, r] });
  const isRep = f.role === "rep";
  const save = async () => {
    const username = f.username.trim().toLowerCase();
    if (!f.name.trim() || !username) return setErr("الاسم واسم المستخدم مطلوبين");
    if (!/^[a-z0-9._-]{3,30}$/.test(username)) return setErr("اسم المستخدم: حروف إنجليزي صغيرة وأرقام فقط (3 حروف على الأقل)");
    if (!init && f.password.length < 6) return setErr("كلمة المرور لازم تكون 6 حروف أو أرقام على الأقل");
    if (init && f.password && f.password.length < 6) return setErr("كلمة المرور لازم تكون 6 حروف أو أرقام على الأقل");
    if (username === "admin" || [...data.reps, ...data.keepers, ...(data.accountants || []), ...(data.callcenters || []), ...(data.hrs || [])].some((r) => r.username === username && r.id !== f.id)) return setErr("اسم المستخدم مستخدم بالفعل");
    const c = N(f.commission);
    if (c < 0 || c > 100) return setErr("نسبة العمولة يجب أن تكون بين 0 و100");
    if (isRep && data.whReady && data.warehouses.filter((w) => w.active).length > 1 && !f.warehouseId) return setErr("اختار المخزن اللي المندوب هيحمّل منه");
    setBusy(true);
    const r = await onSave({ ...f, name: f.name.trim(), username, target: isRep ? N(f.target) : 0, commission: isRep ? c : 0, routes: isRep ? f.routes : [] });
    setBusy(false);
    if (!r.ok) setErr(r.error);
  };
  return (
    <Modal title={init ? "تعديل موظف" : "إضافة موظف"} onClose={onClose}>
      {data.whReady && <div className="flex flex-wrap gap-2 mb-3">{[["rep", "مندوب مبيعات"], ["keeper", "مسؤول مخزن"], ...(data.acc?.ready && data.feat.accounting ? [["accountant", "محاسب"]] : []), ...(data.ccReady ? [["callcenter", "موظف اتصال"]] : []), ...(data.feat.hr ? [["hr", "موارد بشرية"]] : [])].map(([k, l]) => (
        <button key={k} onClick={() => setF({ ...f, role: k })} className={"flex-1 min-w-[96px] rounded-lg border p-2 text-sm " + (f.role === k ? "border-brand-600 bg-brand-50 font-semibold" : "border-stone-300")}>{l}</button>))}</div>}
      <div className="grid grid-cols-2 gap-3">
        <Field label="الاسم *"><input id="rep-name" className={inp} value={f.name} onChange={set("name")} /></Field>
        <Field label="التليفون"><input id="rep-phone" className={inp} dir="ltr" inputMode="tel" value={f.phone || ""} onChange={set("phone")} /></Field>
        <Field label="اسم المستخدم * (إنجليزي)"><input id="rep-user" className={inp} dir="ltr" autoCapitalize="none" value={f.username} onChange={set("username")} /></Field>
        <Field label={init ? "كلمة مرور جديدة (اتركها فاضية)" : "كلمة المرور *"}><input id="rep-pass" className={inp} dir="ltr" value={f.password} onChange={set("password")} autoComplete="new-password" /></Field>
        {isRep && <Field label="التارجت الشهري (ج.م)"><input id="rep-target" type="number" min="0" className={inp} value={f.target} onChange={set("target")} /></Field>}
        {isRep && <Field label="نسبة العمولة %"><input id="rep-comm" type="number" min="0" max="100" step="0.1" className={inp} value={f.commission} onChange={set("commission")} /></Field>}
      </div>
      {data.whReady && f.role !== "accountant" && f.role !== "callcenter" && f.role !== "hr" && <Field label={isRep ? "المخزن اللي بيحمّل منه" : "المخزن المسؤول عنه"}>
        <select id="rep-wh" className={inp} value={f.warehouseId || ""} onChange={(e) => setF({ ...f, warehouseId: e.target.value || null })}>
          {!isRep && <option value="">كل المخازن</option>}
          {isRep && <option value="">— اختار المخزن —</option>}
          {data.warehouses.filter((w) => w.active).map((w) => <option key={w.id} value={w.id}>{w.name}</option>)}
        </select></Field>}
      {isRep && <div className="mb-3"><div className="text-sm text-stone-600 mb-1">خطوط السير المخصصة</div><div className="flex flex-wrap gap-2">{ROUTES.map((r) => (
        <button key={r} onClick={() => toggle(r)} className={"px-3 py-1.5 rounded-full border text-sm " + (f.routes.includes(r) ? "bg-brand-700 text-white border-brand-700" : "border-stone-300")}>{r}</button>
      ))}</div></div>}
      <label className="flex items-center gap-2 text-sm mb-3"><input type="checkbox" checked={f.active} onChange={(e) => setF({ ...f, active: e.target.checked })} />الحساب نشط</label>
      <ErrBox text={err} />
      <button className={btnP + " w-full"} onClick={save} disabled={busy}>{busy ? <Spin /> : <CheckCircle size={18} />}حفظ</button>
    </Modal>
  );
}

function Reps({ data, act }) {
  const [edit, setEdit] = useState(null);
  // عدد المستخدمين الشغالين (الأدمن + كل الموظفين) مقارنة بحد الباقة
  const activeUsers = 1 + [...data.reps, ...data.keepers, ...data.accountants, ...(data.callcenters || []), ...(data.hrs || [])].filter((x) => x.active).length;
  const full = !!data.license.maxUsers && activeUsers >= data.license.maxUsers;
  const today = isoDay(new Date());
  const shiftOf = (id) => data.shifts.find((s) => s.repId === id && (!s.end || localDay(s.start) === today));
  return (
    <div className="space-y-4">
      <div className="flex justify-between items-center flex-wrap gap-2">
        <h2 className="font-bold text-xl flex items-center gap-2"><UserCog className="text-brand-700" />الموظفين
          {data.license.maxUsers && <span className={"text-sm font-semibold rounded-full px-3 py-0.5 " + (activeUsers >= data.license.maxUsers ? "bg-rose-100 text-rose-800" : "bg-stone-200 text-stone-700")}>
            المستخدمين {nf(activeUsers)} من {nf(data.license.maxUsers)}</span>}</h2>
        <button className={btnP} disabled={full} title={full ? "وصلت للحد الأقصى في باقتك" : undefined} onClick={() => setEdit({})}><Plus size={18} />موظف جديد</button>
      </div>
      {full && <div className="text-sm bg-brand-50 border border-brand-200 rounded-xl p-3">وصلت للحد الأقصى للمستخدمين في باقتك ({nf(data.license.maxUsers)}). عشان تضيف موظف جديد، وقّف موظف مش محتاجه، أو كلّم {data.license.vendorName || "مزوّد النظام"}{data.license.vendorPhone ? ` (${data.license.vendorPhone})` : ""} عشان تزوّد العدد.</div>}
      <h3 className="font-bold text-stone-700">مناديب المبيعات ({nf(data.reps.length)})</h3>
      <div className="grid md:grid-cols-2 xl:grid-cols-3 gap-4">{data.reps.map((r) => { const s = repStats(r, data.invoices); const t = targetInfo(r, data.invoices, data.settings); const sh = shiftOf(r.id); return (
        <div key={r.id} className={card + (r.active ? "" : " opacity-60")}>
          <div className="flex justify-between items-start mb-2">
            <div><div className="font-bold">{r.name}</div><div className="text-xs text-stone-500" dir="ltr">{r.username}</div>
              {data.whReady && <div className={"text-xs mt-1 " + (sh && !sh.end ? "text-emerald-700" : "text-stone-500")}>{sh ? (sh.end ? `اشتغل النهارده ${fmtTime(sh.start)} – ${fmtTime(sh.end)}` : `شغال من ${fmtTime(sh.start)}`) : "مبدأش شغل النهارده"}</div>}</div>
            <div className="flex gap-1">
              <button className="p-1.5 rounded hover:bg-sky-100" title="تعديل" onClick={() => setEdit(r)}><Edit size={16} /></button>
              <button className="p-1.5 rounded hover:bg-rose-100 text-rose-600" title={s.count ? "إيقاف" : "حذف"} onClick={() => act.confirm(s.count ? `المندوب "${r.name}" له فواتير، هيتوقف حسابه بدل ما يتحذف. متابعة؟` : `حذف المندوب "${r.name}"؟`, () => act.deleteRep(r.id))}>{s.count ? <Ban size={16} /> : <Trash2 size={16} />}</button>
            </div>
          </div>
          <div className="text-xs mb-2 flex flex-wrap gap-1">{r.routes.map((x) => <span key={x} className="bg-brand-100 text-brand-800 rounded px-2 py-0.5">{x}</span>)}{!r.routes.length && <span className="text-stone-400">بدون خطوط سير</span>}</div>
          <div className="text-sm flex justify-between mb-1 gap-2 flex-wrap"><span>تارجت الشهر</span><b>{money(t.monthSales)} / {money(r.target)}</b></div>
          <Bar value={t.progressMonth} />
          <div className="text-sm flex justify-between mt-2 mb-1 gap-2 flex-wrap"><span>النهارده</span><b>{t.isOff ? "إجازة" : `${money(t.todaySales)} / ${money(t.daily)}`}</b></div>
          {!t.isOff && <Bar value={t.progressToday} color="bg-sky-600" />}
          <div className="grid grid-cols-2 gap-1 text-sm mt-3">
            <span>نسبة العمولة:</span><b>{pct(r.commission)}</b><span>عمولة الشهر:</span><b>{money(s.mComm)}</b>
            <span>إجمالي المبيعات:</span><b>{money(s.total)}</b><span>الفواتير:</span><b>{nf(s.count)}</b>
            {data.whReady && <><span>في عربيته:</span><b className="text-xs">{data.products.map((p) => `${p.short} ${fmtQ(data.vans[r.id]?.[p.id], p.id)}`).join(" • ")}</b></>}
          </div>
        </div>); })}</div>
      {data.whReady && <>
        <h3 className="font-bold text-stone-700 pt-2">مسؤولين المخازن ({nf(data.keepers.length)})</h3>
        <div className="grid md:grid-cols-2 xl:grid-cols-3 gap-4">{data.keepers.map((k) => (
          <div key={k.id} className={card + " flex justify-between items-start" + (k.active ? "" : " opacity-60")}>
            <div><div className="font-bold">{k.name}</div><div className="text-xs text-stone-500" dir="ltr">{k.username}</div><div className="text-xs mt-1">المخزن: {k.warehouseId ? whName(data, k.warehouseId) : "كل المخازن"}</div></div>
            <div className="flex gap-1">
              <button className="p-1.5 rounded hover:bg-sky-100" title="تعديل" onClick={() => setEdit(k)}><Edit size={16} /></button>
              <button className="p-1.5 rounded hover:bg-rose-100 text-rose-600" title="حذف" onClick={() => act.confirm(`حذف "${k.name}"؟`, () => act.deleteRep(k.id))}><Trash2 size={16} /></button>
            </div>
          </div>))}</div>
        {data.keepers.length === 0 && <div className="text-sm text-stone-500">مفيش مسؤول مخزن لسه. اضغط «موظف جديد» واختار «مسؤول مخزن».</div>}
      </>}
      {data.acc?.ready && <>
        <h3 className="font-bold text-stone-700 pt-2">المحاسبين ({nf(data.accountants.length)})</h3>
        <div className="grid md:grid-cols-2 xl:grid-cols-3 gap-4">{data.accountants.map((k) => (
          <div key={k.id} className={card + " flex justify-between items-start" + (k.active ? "" : " opacity-60")}>
            <div><div className="font-bold">{k.name}</div><div className="text-xs text-stone-500" dir="ltr">{k.username}</div><div className="text-xs mt-1">الحسابات + يشوف المبيعات والعملاء</div></div>
            <div className="flex gap-1">
              <button className="p-1.5 rounded hover:bg-sky-100" title="تعديل" onClick={() => setEdit(k)}><Edit size={16} /></button>
              <button className="p-1.5 rounded hover:bg-rose-100 text-rose-600" title="حذف" onClick={() => act.confirm(`حذف "${k.name}"؟`, () => act.deleteRep(k.id))}><Trash2 size={16} /></button>
            </div>
          </div>))}</div>
        {data.accountants.length === 0 && <div className="text-sm text-stone-500">مفيش محاسب لسه. اضغط «موظف جديد» واختار «محاسب».</div>}
      </>}
      {data.ccReady && <>
        <h3 className="font-bold text-stone-700 pt-2">موظفين الاتصال ({nf(data.callcenters.length)})</h3>
        <div className="grid md:grid-cols-2 xl:grid-cols-3 gap-4">{data.callcenters.map((k) => (
          <div key={k.id} className={card + " flex justify-between items-start" + (k.active ? "" : " opacity-60")}>
            <div><div className="font-bold">{k.name}</div><div className="text-xs text-stone-500" dir="ltr">{k.username}</div><div className="text-xs mt-1">مكالمات النهارده: {nf(data.calls.filter((c) => c.byName === k.name && isoDay(new Date(c.at)) === isoDay(new Date())).length)}</div></div>
            <div className="flex gap-1">
              <button className="p-1.5 rounded hover:bg-sky-100" title="تعديل" onClick={() => setEdit(k)}><Edit size={16} /></button>
              <button className="p-1.5 rounded hover:bg-rose-100 text-rose-600" title="حذف" onClick={() => act.confirm(`حذف "${k.name}"؟`, () => act.deleteRep(k.id))}><Trash2 size={16} /></button>
            </div>
          </div>))}</div>
        {data.callcenters.length === 0 && <div className="text-sm text-stone-500">مفيش موظف اتصال لسه. اضغط «موظف جديد» واختار «موظف اتصال».</div>}
      </>}
      {data.feat.hr && <>
        <h3 className="font-bold text-stone-700 pt-2">الموارد البشرية ({nf(data.hrs.length)})</h3>
        <div className="grid md:grid-cols-2 xl:grid-cols-3 gap-4">{data.hrs.map((k) => (
          <div key={k.id} className={card + " flex justify-between items-start" + (k.active ? "" : " opacity-60")}>
            <div><div className="font-bold">{k.name}</div><div className="text-xs text-stone-500" dir="ltr">{k.username}</div><div className="text-xs mt-1">الموظفين والحضور والإجازات والمرتبات</div></div>
            <div className="flex gap-1">
              <button className="p-1.5 rounded hover:bg-sky-100" title="تعديل" onClick={() => setEdit(k)}><Edit size={16} /></button>
              <button className="p-1.5 rounded hover:bg-rose-100 text-rose-600" title="حذف" onClick={() => act.confirm(`حذف "${k.name}"؟`, () => act.deleteRep(k.id))}><Trash2 size={16} /></button>
            </div>
          </div>))}</div>
        {data.hrs.length === 0 && <div className="text-sm text-stone-500">مفيش موظف موارد بشرية لسه. اضغط «موظف جديد» واختار «موارد بشرية».</div>}
      </>}
      {edit && <RepForm init={edit.id ? edit : null} data={data} onClose={() => setEdit(null)} onSave={async (f) => { const r = await act.upsertRep(f); if (r.ok) setEdit(null); return r; }} />}
    </div>
  );
}

/* ======================= التارجت اليومي والتقارير ======================= */
const fmtTime = (iso) => new Date(iso).toLocaleTimeString("ar-EG-u-nu-latn", { hour: "numeric", minute: "2-digit" });
const fmtDur = (ms) => { const m = Math.max(0, Math.round(ms / 60000)); return `${nf(Math.floor(m / 60))} س ${nf(m % 60)} د`; };
function workingDays(y, m, off) { const n = new Date(y, m + 1, 0).getDate(); let c = 0; for (let d = 1; d <= n; d++) if (!off.includes(new Date(y, m, d).getDay())) c++; return c; }
/* التارجت اليومي = التارجت الشهري ÷ أيام الشغل في الشهر (من غير الإجازة) */
function targetInfo(rep, invoices, settings, today = new Date()) {
  const off = settings?.weeklyOff || [5];
  const y = today.getFullYear(), m = today.getMonth(), n = new Date(y, m + 1, 0).getDate();
  const wd = workingDays(y, m, off);
  const daily = wd ? N(rep.target) / wd : 0;
  const todayKey = isoDay(today), monthKey = todayKey.slice(0, 7);
  const mine = invoices.filter((i) => i.repId === rep.id);
  const monthSales = sum(mine.filter((i) => localDay(i.date).slice(0, 7) === monthKey), (i) => i.total);
  const todaySales = sum(mine.filter((i) => localDay(i.date) === todayKey), (i) => i.total);
  let rem = 0; for (let d = today.getDate(); d <= n; d++) if (!off.includes(new Date(y, m, d).getDay())) rem++;
  const neededPerDay = rem ? Math.max(0, N(rep.target) - (monthSales - todaySales)) / rem : 0;
  const isOff = off.includes(today.getDay());
  return { wd, daily, monthSales, todaySales, rem, neededPerDay, isOff, progressToday: daily ? (todaySales / daily) * 100 : 0, progressMonth: rep.target ? (monthSales / rep.target) * 100 : 0 };
}
/* تارجت فترة معينة = مجموع التارجت اليومي لأيام الشغل فيها */
function periodTarget(target, from, to, off) {
  if (!from || !to || !target) return 0;
  let t = 0; const d = new Date(from + "T12:00:00"), end = new Date(to + "T12:00:00");
  while (d <= end) { if (!off.includes(d.getDay())) t += target / workingDays(d.getFullYear(), d.getMonth(), off); d.setDate(d.getDate() + 1); }
  return t;
}

function DailyTargetCard({ rep, data }) {
  const t = targetInfo(rep, data.invoices, data.settings);
  const offNames = data.settings.weeklyOff.map((i) => DAY_NAMES[i]).join(" و");
  return (
    <div className={card + " space-y-3"}>
      <div className="flex justify-between items-center gap-2"><h2 className="font-bold flex items-center gap-2"><Target size={20} className="text-brand-700" />تارجت النهارده</h2>{!t.isOff && <span className="font-bold text-sky-800 tabular-nums">{pct(t.progressToday)}</span>}</div>
      {t.isOff ? <div className="bg-stone-50 rounded-xl p-3 text-sm">النهارده إجازة ({offNames}). استمتع بيومك 🌿</div> : (
        <>
          <Bar value={t.progressToday} color="bg-sky-600" />
          <div className="flex justify-between text-sm gap-2 flex-wrap tabular-nums"><span>بعت النهارده: <b>{money(t.todaySales)}</b></span><span>التارجت اليومي: <b>{money(t.daily)}</b></span></div>
          <div className={"rounded-xl p-3 text-sm font-semibold " + (t.todaySales >= t.daily ? "bg-emerald-50 text-emerald-800" : "bg-brand-50 text-brand-900")}>
            {t.todaySales >= t.daily ? "خلصت تارجت النهارده ✔ كل اللي بعد كده زيادة ليك" : `فاضلك ${money(t.daily - t.todaySales)} عشان تخلص تارجت النهارده`}
          </div>
        </>
      )}
      <div className="border-t pt-3 space-y-1">
        <div className="flex justify-between text-sm"><span className="text-stone-600">تارجت الشهر</span><b className="tabular-nums">{money(t.monthSales)} / {money(rep.target)}</b></div>
        <Bar value={t.progressMonth} />
        <div className="text-xs text-stone-500 leading-5">التارجت اليومي = {money(rep.target)} ÷ {nf(t.wd)} يوم شغل (من غير {offNames}).
          {t.monthSales < rep.target && t.rem > 0 && <> عشان تحقق الشهر محتاج <b className="text-stone-700">{money(t.neededPerDay)}</b> في اليوم في الـ {nf(t.rem)} يوم الباقيين.</>}</div>
      </div>
    </div>
  );
}

/* تقرير المبيعات لفترة: للمندوب (نفسه) وللأدمن (أي مندوب أو الكل) */
function SalesReport({ data, fixedRep = null, admin = false }) {
  const [preset, setPreset] = useState("month");
  const [range, setRange] = useState(() => datePreset("month"));
  const [repSel, setRepSel] = useState("");
  const repId = fixedRep || repSel;
  const rep = data.reps.find((r) => r.id === repId);
  const [from, to] = range;
  const inRange = (iso) => { const d = localDay(iso); return (!from || d >= from) && (!to || d <= to); };
  const list = data.invoices.filter((i) => (!repId || i.repId === repId) && inRange(i.date));
  const rets = (data.returns || []).filter((r) => !r.voided && (!repId || r.repId === repId) && inRange(r.date));
  const retTotal = sum(rets, (r) => r.total);
  const gross0 = sum(list, (i) => i.total);
  const total = gross0 - retTotal, comm = sum(list, (i) => i.commission) - sum(rets, (r) => r.commission), cost = sum(list, (i) => i.cost) - sum(rets, (r) => r.cost);
  const bonus = sum(list, (i) => bonusOf(i)), bonusVal = sum(list, (i) => i.bonusValue);
  const custs = new Set(list.map((i) => i.customerId)).size;
  const pk = (pid) => sum(list, (i) => qtyOf(i, pid));
  const tgt = rep ? periodTarget(rep.target, from, to, data.settings.weeklyOff) : sum(data.reps.filter((r) => r.active), (r) => periodTarget(r.target, from, to, data.settings.weeklyOff));
  // تفصيل يومي
  const days = {};
  list.forEach((i) => { const d = localDay(i.date); const x = days[d] || (days[d] = { n: 0, total: 0, pk: 0, bonus: 0 }); x.n++; x.total += i.total; x.pk += sum(i.items, (it) => it.qty); x.bonus += bonusOf(i); });
  const dayRows = Object.entries(days).sort((a, b) => b[0].localeCompare(a[0]));
  const dayTarget = (d) => rep ? periodTarget(rep.target, d, d, data.settings.weeklyOff) : 0;
  // أكبر العملاء
  const byCust = {};
  list.forEach((i) => { const x = byCust[i.customerId] || (byCust[i.customerId] = { name: i.customerName, n: 0, total: 0 }); x.n++; x.total += i.total; });
  const topCust = Object.values(byCust).sort((a, b) => b.total - a.total).slice(0, 8);
  // الحضور
  const shifts = data.shifts.filter((s) => (!repId || s.repId === repId) && inRange(s.start)).sort((a, b) => b.start.localeCompare(a.start));
  const worked = sum(shifts, (s) => new Date(s.end || Date.now()) - new Date(s.start));
  const exportIt = () => downloadCSV(`تقرير_مبيعات_${rep?.name || "الكل"}_${from}_${to}`,
    ["التاريخ", "عدد الفواتير", "باكتات", "أظرف هدية", "المبيعات", ...(rep ? ["التارجت", "التحقيق %"] : [])],
    dayRows.map(([d, x]) => [d, x.n, x.pk, x.bonus, x.total, ...(rep ? [Math.round(dayTarget(d)), dayTarget(d) ? Math.round((x.total / dayTarget(d)) * 100) : ""] : [])]));
  const sel = inpAuto + " !py-1.5 text-sm";
  const presets = [["today", "النهارده"], ["yesterday", "امبارح"], ["week", "آخر 7 أيام"], ["month", "الشهر ده"], ["lastmonth", "الشهر اللي فات"]];
  return (
    <div className="space-y-4">
      <div className={card + " space-y-2"}>
        <h2 className={h2 + " !mb-1"}><BarChart3 size={20} className="text-brand-700" />تقرير المبيعات</h2>
        <div className="flex flex-wrap gap-2 items-center">
          {admin && !fixedRep && <select id="rep-report-rep" className={sel} value={repSel} onChange={(e) => setRepSel(e.target.value)}><option value="">كل المناديب</option>{data.reps.map((r) => <option key={r.id} value={r.id}>{r.name}</option>)}</select>}
          {presets.map(([k, l]) => <button key={k} onClick={() => { setPreset(k); setRange(datePreset(k)); }} className={"px-3 py-1 rounded-full border text-sm " + (preset === k ? "bg-brand-700 text-white border-brand-700" : "border-stone-300")}>{l}</button>)}
        </div>
        <div className="flex flex-wrap gap-2 items-center">
          <span className="text-sm text-stone-500 flex items-center gap-1">من <input id="rep-report-from" type="date" className={sel} value={from} onChange={(e) => { setPreset(""); setRange([e.target.value, to]); }} /></span>
          <span className="text-sm text-stone-500 flex items-center gap-1">إلى <input id="rep-report-to" type="date" className={sel} value={to} onChange={(e) => { setPreset(""); setRange([from, e.target.value]); }} /></span>
          <button className={btnS + " !py-1.5 text-sm"} onClick={exportIt}><Download size={16} />Excel</button>
        </div>
      </div>
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
        <Stat icon={Wallet} label={retTotal > 0 ? "صافي المبيعات" : "المبيعات"} value={money(total)} sub={`${nf(list.length)} فاتورة • ${nf(custs)} عميل` + (retTotal > 0 ? ` • مرتجعات ${money(retTotal)} من ${money(gross0)}` : "")} />
        <Stat icon={Package} label="الكميات المباعة" value={`${nf(data.products.filter((p) => pk(p.id) > 0).length)} صنف`} sub={data.products.filter((p) => pk(p.id) > 0).slice(0, 6).map((p) => `${p.short} ${nfU(pk(p.id))} ${p.unit}`).join(" • ")} color="stone" />
        <Stat icon={Gift} label="أظرف هدية (بونص)" value={`${nf(bonus)} ظرف`} sub={`قيمتها ${money(bonusVal)}`} color="red" />
        {admin ? <Stat icon={TrendingUp} label="الربح" value={money(total - cost)} sub={`التكلفة ${money(cost)} • العمولة ${money(comm)}`} color="green" />
          : <Stat icon={TrendingUp} label="عمولتي" value={money(comm)} sub={`متوسط الفاتورة ${money(list.length ? total / list.length : 0)}`} color="green" />}
      </div>
      {tgt > 0 && <div className={card}>
        <div className="flex justify-between text-sm mb-1 gap-2 flex-wrap"><span>تارجت الفترة {rep ? "" : "(كل المناديب)"}</span><b className="tabular-nums">{money(total)} / {money(tgt)} ({pct(tgt ? (total / tgt) * 100 : 0)})</b></div>
        <Bar value={tgt ? (total / tgt) * 100 : 0} />
      </div>}
      <div className="grid lg:grid-cols-2 gap-4">
        <div className={card + " !p-0 overflow-x-auto"}>
          <div className="p-3 font-bold">باليوم</div>
          <table className="w-full text-sm tabular-nums">
            <thead><tr>{["اليوم", "فواتير", "باكتات", "هدية", "المبيعات", ...(rep ? ["التارجت"] : [])].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
            <tbody>{dayRows.map(([d, x]) => { const t = dayTarget(d); return (
              <tr key={d} className="border-t">
                <td className={td}>{DAY_NAMES[new Date(d + "T12:00:00").getDay()]} {d.slice(5).split("-").reverse().join("/")}</td>
                <td className={td}>{nf(x.n)}</td><td className={td}>{nf(x.pk)}</td><td className={td}>{x.bonus ? nf(x.bonus) + " ظرف" : "—"}</td>
                <td className={td + " font-semibold"}>{money(x.total)}</td>
                {rep && <td className={td + (t && x.total >= t ? " text-emerald-700" : " text-brand-700")}>{t ? pct((x.total / t) * 100) : "إجازة"}</td>}
              </tr>); })}</tbody>
          </table>
          {dayRows.length === 0 && <Empty text="مفيش مبيعات في الفترة دي" />}
        </div>
        <div className={card}>
          <div className="font-bold mb-2">أكبر العملاء في الفترة</div>
          {topCust.length === 0 ? <Empty text="—" /> : <div className="divide-y">{topCust.map((c, i) => (
            <div key={i} className="py-2 flex justify-between text-sm"><span>{c.name} <span className="text-xs text-stone-500">({nf(c.n)} فاتورة)</span></span><b className="tabular-nums">{money(c.total)}</b></div>))}</div>}
        </div>
      </div>
      {data.whReady && (admin || fixedRep) && <div className={card + " !p-0 overflow-x-auto"}>
        <div className="p-3 font-bold flex justify-between items-center flex-wrap gap-2"><span className="flex items-center gap-2"><Timer size={18} className="text-brand-700" />الحضور (بدء وإنهاء العمل)</span><span className="text-sm text-stone-600">إجمالي: {fmtDur(worked)}</span></div>
        <table className="w-full text-sm tabular-nums">
          <thead><tr>{[...(repId ? [] : ["المندوب"]), "اليوم", "بدأ", "خلّص", "المدة", "مبيعات الوردية"].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
          <tbody>{shifts.map((s) => { const sales = sum(data.invoices.filter((i) => i.repId === s.repId && i.date >= s.start && (!s.end || i.date <= s.end)), (i) => i.total); return (
            <tr key={s.id} className="border-t">
              {!repId && <td className={td}>{repNameOf(data, s.repId)}</td>}
              <td className={td}>{DAY_NAMES[new Date(s.start).getDay()]} {localDay(s.start).slice(5).split("-").reverse().join("/")}</td>
              <td className={td}>{fmtTime(s.start)}</td>
              <td className={td}>{s.end ? fmtTime(s.end) : <span className="text-emerald-700 font-semibold">شغال دلوقتي</span>}</td>
              <td className={td}>{fmtDur(new Date(s.end || Date.now()) - new Date(s.start))}</td>
              <td className={td}>{money(sales)}</td>
            </tr>); })}</tbody>
        </table>
        {shifts.length === 0 && <Empty text="مفيش أيام شغل متسجلة في الفترة دي" />}
      </div>}
    </div>
  );
}

/* ---------- الرئيسية والملخص المالي ---------- */
function Dashboard({ data, go }) {
  const P = data.products, I = data.invoices;
  const capital = sum(P, (p) => p.stock * unitCost(p));
  const expValue = sum(P, (p) => p.stock * p.price);
  const sales = sum(I, (i) => i.total), cogs = sum(I, (i) => i.cost);
  const profit = sales - cogs, comm = sum(I, (i) => i.commission);
  const soldPk = sum(I, (i) => sum(i.items, (x) => x.qty));
  const bonusVal = sum(I, (i) => i.bonusValue), bonusS = sum(I, (i) => bonusOf(i));
  const avgPrice = P.length ? sum(P, (p) => p.price) / P.length : 0;
  const invested = capital + cogs;
  const be = avgPrice > 0 ? Math.ceil(invested / avgPrice) : 0;
  const onShift = data.reps.filter((r) => data.shifts.some((s) => s.repId === r.id && !s.end));
  const openLoads = data.loadReqs.filter((r) => r.status === "pending" || r.status === "preparing").length;
  const today = isoDay(new Date());
  const todaySales = sum(I.filter((i) => localDay(i.date) === today), (i) => i.total);
  // أرقام النهارده
  const todayInv = I.filter((i) => localDay(i.date) === today);
  const collectedToday = data.acc?.ready ? sum(data.acc.payments.filter((x) => !x.voided && x.date === today), (x) => x.amount) : sum(todayInv, (i) => i.total);
  const receivables = data.acc?.ready ? sum(Object.values(data.acc.custBal), (b) => Math.max(0, N(b))) : null;
  const custody = data.acc?.ready ? sum(Object.values(data.acc.repBal), (b) => Math.max(0, N(b.custody))) : null;
  // «محتاج منك»: كل حاجة مستنية الأدمن في مكان واحد
  const pendEdits = data.requests.filter((r) => r.status === "pending").length;
  const pendHand = data.acc?.ready ? data.acc.handovers.filter((h) => h.status === "pending") : [];
  const pendClose = (data.closings || []).filter((c) => c.status === "submitted").length;
  const pendTr = (data.transfers || []).filter((t) => t.status === "pending").length;
  const noCost = P.filter((p) => p.active !== false && !unitCost(p) && !p.isGift).length;
  const lowStock = data.whReady ? P.filter((p) => p.active !== false && !p.isGift && p.pieces > 0 && p.wh / p.pieces < 20) : [];
  const todo = [
    pendEdits && { k: "edits", icon: FilePen, t: `${nf(pendEdits)} طلب تعديل فواتير مستني موافقتك` },
    pendHand.length && data.feat.accounting !== false && { k: "acc_reps", icon: HandCoins, t: `${nf(pendHand.length)} مندوب سلّم فلوس (${money(sum(pendHand, (h) => h.amount))}) ومستني تأكيد الاستلام` },
    pendClose && { k: "closings", icon: ListChecks, t: `${nf(pendClose)} تقفيل يومي من المناديب مستني مراجعتك` },
    openLoads && { k: "wh", icon: Truck, t: `${nf(openLoads)} طلب تحميل عربية مستني المخزن` },
    pendTr && { k: "wh", icon: ArrowLeftRight, t: `${nf(pendTr)} طلب تحويل بين المخازن مستني` },
    lowStock.length && { k: "wh", icon: AlertTriangle, t: `بضاعة قربت تخلص في المخازن: ${lowStock.map((p) => p.short || p.name).join("، ")}` },
    noCost && { k: "pricing", icon: Calculator, t: `${nf(noCost)} صنف من غير تكلفة، فالأرباح مش هتبان صح` },
  ].filter(Boolean);
  const [more, setMore] = useState(false);
  return (
    <div className="space-y-4">
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
        <button onClick={() => go("sales")} className={card + " text-right hover:border-brand-400"}><div className="text-xs text-stone-500 mb-1">مبيعات النهارده</div>
          <div className="font-bold text-xl tabular-nums">{money(todaySales)}</div><div className="text-xs text-stone-500">{nf(todayInv.length)} فاتورة</div></button>
        <div className={card}><div className="text-xs text-stone-500 mb-1">اتحصّل النهارده</div><div className="font-bold text-xl tabular-nums text-emerald-700">{money(collectedToday)}</div>
          {custody != null && <div className="text-xs text-stone-500">مع المناديب دلوقتي {money(custody)}</div>}</div>
        {receivables != null && data.feat.accounting !== false ? <button onClick={() => go(data.feat.accounting === false ? "crm" : data.dailyReady ? "acc_aging" : "acc_customers")} className={card + " text-right hover:border-brand-400"}><div className="text-xs text-stone-500 mb-1">فلوس عند العملاء</div>
          <div className="font-bold text-xl tabular-nums text-rose-700">{money(receivables)}</div><div className="text-xs text-stone-500">شوف مين متأخر ←</div></button>
          : <div className={card}><div className="text-xs text-stone-500 mb-1">صافي الربح</div><div className="font-bold text-xl tabular-nums">{money(profit)}</div></div>}
        <button onClick={() => go(data.feat.map ? "map" : "reps")} className={card + " text-right hover:border-brand-400"}><div className="text-xs text-stone-500 mb-1">شغالين دلوقتي</div>
          <div className="font-bold text-xl">{nf(onShift.length)} <span className="text-sm font-normal text-stone-500">من {nf(data.reps.filter((r) => r.active && (r.role || "rep") === "rep").length)} مندوب</span></div>
          <div className="text-xs text-stone-500 truncate">{onShift.length ? onShift.map((r) => r.name).join("، ") : "محدش بدأ شغل لسه"}</div></button>
      </div>
      <div className={card}>
        <h2 className={h2}><ListChecks size={20} className="text-brand-700" />محتاج منك</h2>
        {todo.length === 0 ? <div className="text-sm text-emerald-700 flex items-center gap-2"><CheckCircle size={18} />مفيش حاجة مستنياك دلوقتي</div> : (
          <div className="divide-y">{todo.map((x, n) => (
            <button key={n} onClick={() => go(x.k)} className="w-full flex items-center gap-3 py-2.5 text-right hover:bg-stone-50 rounded-lg px-1">
              <x.icon size={18} className="text-brand-700 shrink-0" /><span className="flex-1 text-sm">{x.t}</span><ArrowLeft size={16} className="text-stone-400" />
            </button>))}</div>)}
      </div>
      <div className="grid lg:grid-cols-2 gap-4">
        <div className={card}>
          <h2 className={h2}><UserCog size={20} className="text-brand-700" />المناديب الشهر ده</h2>
          <div className="space-y-3">{data.reps.filter((r) => r.active && (r.role || "rep") === "rep").map((r) => { const t = targetInfo(r, I, data.settings); return (
            <div key={r.id}>
              <div className="flex justify-between text-sm mb-1 gap-2 flex-wrap"><span className="font-semibold">{r.name}</span><span className="tabular-nums">{money(t.monthSales)} / {money(r.target)} ({pct(t.progressMonth)})</span></div>
              <Bar value={t.progressMonth} />
              {!t.isOff && <div className="text-xs text-stone-500 mt-1 tabular-nums">النهارده {money(t.todaySales)} من {money(t.daily)}</div>}
            </div>); })}</div>
        </div>
        <div className={card}>
          <h2 className={h2}><History size={20} className="text-brand-700" />آخر الفواتير</h2>
          {I.length === 0 ? <Empty text="لا توجد فواتير بعد" /> : (
            <div className="divide-y">{I.slice(0, 6).map((i) => (
              <div key={i.id} className="py-2 flex justify-between text-sm gap-2">
                <div><div className="font-semibold">#{i.no} — {i.customerName}</div><div className="text-xs text-stone-500">{i.repName} • {dt(i.date)}</div></div>
                <div className="text-left"><div className="font-bold">{money(i.total)}</div>{i.preAcc === false && i.total - i.paid > 0.5 && <div className="text-xs text-rose-700">آجل {money(i.total - i.paid)}</div>}</div>
              </div>))}</div>
          )}
        </div>
      </div>
      <button onClick={() => setMore(!more)} aria-expanded={more} className={btnS + " w-full justify-center"}><BarChart3 size={18} />{more ? "اخفي تحليل البضاعة والأرباح" : "تحليل البضاعة والأرباح (رأس المال، الهامش، نقطة التعادل)"}<ChevronDown size={16} className={more ? "rotate-180" : ""} /></button>
      {more && <>
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-3">
        <Stat icon={Boxes} label="رأس المال في البضاعة (مخازن + عربيات)" value={money(capital)} sub={data.whReady ? `مخازن ${money(sum(P, (p) => (p.wh / p.pieces) * unitCost(p)))} • عربيات ${money(sum(P, (p) => (p.van / p.pieces) * unitCost(p)))}` : `${nf(P.length)} صنف`} color="stone" />
        <Stat icon={TrendingUp} label="القيمة البيعية المتوقعة" value={money(expValue)} sub={`ربح متوقع: ${money(expValue - capital)}`} color="blue" />
        <Stat icon={Wallet} label="إجمالي المبيعات" value={money(sales)} sub={`${nf(I.length)} فاتورة — ${nf(soldPk)} باكتة`} color="amber" />
        <Stat icon={Package} label="تكلفة البضاعة المباعة (COGS)" value={money(cogs)} sub={bonusS ? `منها بونص ${nf(bonusS)} ظرف` : ""} color="red" />
        <Stat icon={TrendingUp} label="صافي الأرباح الفعلية" value={money(profit)} sub={`بعد عمولات المناديب: ${money(profit - comm)}`} color="green" />
        <Stat icon={Gift} label="البونص (أظرف هدية)" value={money(bonusVal)} sub={`${nf(bonusS)} ظرف بسعر البيع`} color="stone" />
        <Stat icon={Target} label="نقطة التعادل" value={`${nf(be)} باكتة`} sub={`رأس المال المستثمر ${money(invested)} ÷ متوسط سعر ${money(avgPrice)}`} color="blue" />
        <div className={card}>
          <div className="text-xs text-stone-500 mb-1">التقدم نحو نقطة التعادل</div>
          <div className="font-bold mb-2">{nf(soldPk)} / {nf(be)} باكتة</div>
          <Bar value={be ? (soldPk / be) * 100 : 0} />
          <div className="text-xs text-stone-500 mt-1">{soldPk >= be ? "تم تجاوز نقطة التعادل ✔" : `متبقي ${nf(be - soldPk)} باكتة`}</div>
        </div>
      </div>
      <div className={card}>
        <h2 className={h2}><Coffee size={20} className="text-brand-700" />ملخص الأصناف</h2>
        <div className="overflow-x-auto"><table className="w-full text-sm">
          <thead><tr>{["الصنف", ...(data.whReady ? ["في المخازن", "في العربيات"] : []), "الإجمالي", "تكلفة الوحدة", "سعر البيع", "ربح الوحدة", "هامش", "رأس المال", "القيمة البيعية"].map((h) => <th key={h} className={th}>{h}</th>)}</tr></thead>
          <tbody>{P.map((p) => { const c = unitCost(p), pr = p.price - c; return (
            <tr key={p.id} className="border-t">
              <td className={td + " font-semibold"}>{p.name}</td>
              {data.whReady && <><td className={td}>{fmtQ(p.wh, p.id)}</td><td className={td}>{fmtQ(p.van, p.id)}</td></>}
              <td className={td}>{fmtQ(p.stock * p.pieces, p.id)}</td>
              {c > 0 ? <td className={td}>{money(c)}</td> : <td className={td}><button className="text-xs text-brand-800 underline" onClick={() => go?.("pricing")}>حدد التكلفة</button></td>}
              <td className={td}>{money(p.price)}</td><td className={td + " text-emerald-700 font-semibold"}>{c > 0 ? money(pr) : "—"}</td>
              <td className={td}>{c > 0 ? pct(p.price ? (pr / p.price) * 100 : 0) : "—"}</td>
              <td className={td}>{money(p.stock * c)}</td><td className={td}>{money(p.stock * p.price)}</td>
            </tr>); })}</tbody>
        </table></div>
      </div>
      </>}
    </div>
  );
}

/* ---------- سجل الفواتير والمبيعات ---------- */
const isoDay = (d) => { const x = new Date(d); x.setMinutes(x.getMinutes() - x.getTimezoneOffset()); return x.toISOString().slice(0, 10); };
const localDay = (iso) => isoDay(new Date(iso));
function datePreset(p) {
  const now = new Date(), today = isoDay(now);
  if (p === "today") return [today, today];
  if (p === "yesterday") { const y = new Date(now - DAY); return [isoDay(y), isoDay(y)]; }
  if (p === "week") return [isoDay(new Date(now - 6 * DAY)), today];
  if (p === "month") return [isoDay(new Date(now.getFullYear(), now.getMonth(), 1)), today];
  if (p === "lastmonth") return [isoDay(new Date(now.getFullYear(), now.getMonth() - 1, 1)), isoDay(new Date(now.getFullYear(), now.getMonth(), 0))];
  return ["", ""];
}

function Sales({ data, act, readOnly = false }) {
  const [f, setF] = useState({ q: "", rep: "", route: "", product: "", from: "", to: "", preset: "" });
  const [open, setOpen] = useState(null);
  const set = (k) => (e) => setF((o) => ({ ...o, [k]: e.target.value, ...(k === "from" || k === "to" ? { preset: "" } : {}) }));
  const preset = (p) => { const [from, to] = datePreset(p); setF((o) => ({ ...o, from, to, preset: p })); };
  const active = ["q", "rep", "route", "product", "from", "to"].filter((k) => f[k]).length;
  const list = data.invoices.filter((i) => {
    const d = localDay(i.date);
    if (f.rep && i.repId !== f.rep) return false;
    if (f.route && i.route !== f.route) return false;
    if (f.product && !i.items.some((x) => x.pid === f.product)) return false;
    if (f.from && d < f.from) return false;
    if (f.to && d > f.to) return false;
    if (f.q && !(`${i.no} ${i.customerName}`.includes(f.q.trim()))) return false;
    return true;
  });
  const [shownSales, moreSales] = useMore(list);
  const T = { total: sum(list, (i) => i.total), cost: sum(list, (i) => i.cost), profit: sum(list, (i) => i.profit), comm: sum(list, (i) => i.commission) };
  const pk = (pid) => sum(list, (i) => qtyOf(i, pid));
  const exportList = () => downloadCSV("الفواتير_المفلترة",
    ["رقم الفاتورة", "التاريخ", "المندوب", "العميل", "خط السير", ...PCOLS(data), "هدية (ظرف)", "قيمة الهدية", "قيمة الفاتورة", "التكلفة", "الربح", "العمولة", "صافي بعد العمولة"],
    list.map((i) => [i.no, dt(i.date), i.repName, i.customerName, i.route, ...data.products.map((p) => qtyOf(i, p.id)), bonusOf(i), i.bonusValue, i.total, i.cost, i.profit, i.commission, i.profit - i.commission]));
  const sel = inpAuto + " !py-1.5 text-sm";
  const presets = [["today", "النهارده"], ["yesterday", "امبارح"], ["week", "آخر 7 أيام"], ["month", "الشهر ده"], ["lastmonth", "الشهر اللي فات"]];
  return (
    <div className="space-y-4">
      <div className="flex justify-between items-center flex-wrap gap-2">
        <h2 className="font-bold text-xl flex items-center gap-2"><Receipt className="text-brand-700" />سجل الفواتير والمبيعات</h2>
        <button className={btnS} onClick={exportList}><Download size={18} />تصدير النتيجة Excel</button>
      </div>
      <div className={card + " space-y-2"}>
        <div className="flex flex-wrap gap-2">
          <div className="relative flex-1 min-w-[200px]"><Search size={16} className="absolute top-3 right-3 text-stone-400" /><input id="sales-q" className={inp + " pr-9"} placeholder="بحث برقم الفاتورة أو اسم العميل..." value={f.q} onChange={set("q")} /></div>
        </div>
        <div className="flex flex-wrap gap-2 items-center">
          {presets.map(([k, l]) => <button key={k} onClick={() => preset(f.preset === k ? "" : k)} className={"px-3 py-1 rounded-full border text-sm " + (f.preset === k ? "bg-brand-700 text-white border-brand-700" : "border-stone-300 hover:bg-stone-50")}>{l}</button>)}
          <span className="text-sm text-stone-500 flex items-center gap-1">من <input id="sales-from" type="date" className={sel} value={f.from} onChange={set("from")} /></span>
          <span className="text-sm text-stone-500 flex items-center gap-1">إلى <input id="sales-to" type="date" className={sel} value={f.to} onChange={set("to")} /></span>
        </div>
        <div className="flex flex-wrap gap-2 items-center">
          <SlidersHorizontal size={16} className="text-stone-500" />
          <select id="sales-rep" className={sel} value={f.rep} onChange={set("rep")}><option value="">كل المناديب</option>{data.reps.map((r) => <option key={r.id} value={r.id}>{r.name}</option>)}</select>
          <select id="sales-route" className={sel} value={f.route} onChange={set("route")}><option value="">كل خطوط السير</option>{ROUTES.map((r) => <option key={r}>{r}</option>)}</select>
          <select id="sales-product" className={sel} value={f.product} onChange={set("product")}><option value="">كل الأصناف</option>{data.products.map((p) => <option key={p.id} value={p.id}>فيها {p.short}</option>)}</select>
          {active > 0 && <button className="text-sm text-rose-700 hover:underline px-1" onClick={() => setF({ q: "", rep: "", route: "", product: "", from: "", to: "", preset: "" })}>مسح الفلاتر ({nf(active)})</button>}
        </div>
      </div>
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
        <Stat icon={Wallet} label="المبيعات" value={money(T.total)} sub={`${nf(list.length)} فاتورة • ${data.products.filter((p) => pk(p.id) > 0).slice(0, 5).map((p) => `${p.short} ${nfU(pk(p.id))} ${p.unit}`).join(" / ")}`} />
        <Stat icon={Package} label="التكلفة" value={money(T.cost)} color="red" />
        <Stat icon={TrendingUp} label="الربح" value={money(T.profit)} sub={`هامش ${pct(T.total ? (T.profit / T.total) * 100 : 0)}`} color="green" />
        <Stat icon={UserCog} label="العمولات / الصافي" value={money(T.comm)} sub={`صافي بعد العمولة ${money(T.profit - T.comm)}`} color="blue" />
      </div>
      <div className={card + " !p-0 overflow-x-auto"}><table className="w-full text-sm">
        <thead><tr>{["#", "التاريخ", "المندوب", "العميل", "خط السير", "الأصناف", "القيمة", ...(data.acc?.ready ? ["الدفع"] : []), "التكلفة", "الربح", "الهامش", "العمولة", "الصافي", ""].map((h, i) => <th key={i} className={th}>{h}</th>)}</tr></thead>
        <tbody>{shownSales.map((i) => (
          <tr key={i.id} className="border-t hover:bg-stone-50">
            <td className={td + " font-mono"}>{i.no}{data.requests.some((r) => r.invoiceId === i.id && r.status === "pending") && <div className="text-xs text-brand-700 font-sans flex items-center gap-1"><Clock size={12} />طلب تعديل</div>}</td><td className={td}>{dt(i.date)}</td><td className={td}>{i.repName}</td><td className={td + " font-semibold"}>{i.customerName}</td><td className={td}>{i.route}</td>
            <td className={td}>{itemsText(i.items)}</td>
            <td className={td + " font-semibold"}>{money(i.total)}</td>{data.acc?.ready && <td className={td}><PayBadge inv={i} /></td>}<td className={td}>{money(i.cost)}</td><td className={td + " text-emerald-700 font-semibold"}>{money(i.profit)}</td>
            <td className={td}>{pct(i.total ? (i.profit / i.total) * 100 : 0)}</td><td className={td}>{money(i.commission)}</td><td className={td}>{money(i.profit - i.commission)}</td>
            <td className={td}><div className="flex gap-1">
              <button title="عرض ومشاركة وتحميل الفاتورة" className="p-1.5 rounded hover:bg-brand-100 text-brand-800" onClick={() => setOpen(i)}><Share2 size={16} /></button>
              {!readOnly && <button title="إلغاء الفاتورة وإرجاع الكمية للمخزون" className="p-1.5 rounded hover:bg-rose-100 text-rose-600" onClick={() => act.confirm(`إلغاء الفاتورة #${i.no} وإرجاع الكميات للمخزون؟`, () => act.cancelInvoice(i.id))}><Trash2 size={16} /></button>}
            </div></td>
          </tr>))}</tbody>
      </table>{list.length === 0 && <Empty text="لا توجد فواتير مطابقة" />}{moreSales}</div>
      {open && <InvoiceModal inv={open} cust={data.customers.find((c) => c.id === open.customerId)} notify={act.notify} onClose={() => setOpen(null)} />}
    </div>
  );
}

/* ======================= بوابة مندوب المبيعات ======================= */
function ShiftBar({ data, rep, act, big = false }) {
  const sh = data.shifts.find((s) => s.repId === rep.id && !s.end);
  const [busy, setBusy] = useState(false);
  const [, tick] = useState(0);
  useEffect(() => { if (!sh) return; const t = setInterval(() => tick((x) => x + 1), 60000); return () => clearInterval(t); }, [sh?.id]);
  if (!data.whReady) return null;
  const go = async (fn) => { setBusy(true); await fn(); setBusy(false); };
  return sh ? (
    <div className="flex items-center justify-between gap-2 bg-emerald-50 border border-emerald-200 rounded-2xl p-3 mb-4">
      <div className="text-sm"><div className="font-bold text-emerald-800 flex items-center gap-1"><span className="w-2 h-2 rounded-full bg-emerald-600 animate-pulse" />إنت شغال دلوقتي</div><div className="text-xs text-emerald-700 tabular-nums">من {fmtTime(sh.start)} • {fmtDur(Date.now() - new Date(sh.start))}</div></div>
      <button className={btnP + " !bg-rose-600 hover:!bg-rose-700"} disabled={busy} onClick={() => act.confirm("إنهاء العمل النهارده؟ مش هتقدر تبيع لحد ما تبدأ تاني.", () => go(act.endShift))}>{busy ? <Spin /> : <Square size={16} />}إنهاء العمل</button>
    </div>
  ) : big ? (
    <div className={card + " text-center py-10 px-6 mb-4"}>
      <div className="mx-auto mb-4 w-16 h-16 rounded-full bg-emerald-50 flex items-center justify-center"><Play size={30} className="text-emerald-600" /></div>
      <div className="text-xl font-bold mb-1">أهلاً يا {(rep.name || "").split(" ")[0]} 👋</div>
      <p className="text-sm text-stone-500 mb-6">دوس «ابدأ يومك» عشان تقدر تبيع وتحصّل، ومكانك يظهر للإدارة.</p>
      <button className={btnP + " !bg-emerald-600 hover:!bg-emerald-700 w-full max-w-xs mx-auto justify-center text-lg !py-4"} disabled={busy} onClick={() => go(act.startShift)}>{busy ? <Spin /> : <Play size={22} />}ابدأ يومك</button>
    </div>
  ) : (
    <div className="flex items-center justify-between gap-2 bg-brand-50 border border-brand-300 rounded-2xl p-3 mb-4">
      <div className="text-sm"><div className="font-bold text-brand-900">إنت مش بادئ شغل</div><div className="text-xs text-brand-800">اضغط «بدء العمل» عشان تقدر تبيع ومكانك يظهر للإدارة.</div></div>
      <button className={btnP + " !bg-emerald-600 hover:!bg-emerald-700 text-base"} disabled={busy} onClick={() => go(act.startShift)}>{busy ? <Spin /> : <Play size={18} />}بدء العمل</button>
    </div>
  );
}

function RepPortal({ data, rep, act, live }) {
  const [tab, setTab] = useState("new");
  const [pw, setPw] = useState(false);
  const [me, setMe] = useState(false);
  const [profileC, setProfileC] = useState(null);
  const onShift = !data.whReady || data.shifts.some((s) => s.repId === rep.id && !s.end);
  const { pos, status: gps } = useTracking(data.locReady && onShift, act.reportLocation);
  // الفلترة الفعلية بتحصل في Supabase (RLS)، ودي تأكيد إضافي في الواجهة
  const customers = data.customers.filter((c) => rep.routes.includes(c.route) || c.createdBy === rep.id);
  const myReq = data.loadReqs.find((r) => r.repId === rep.id && (r.status === "pending" || r.status === "preparing"));
  const debtors = data.acc?.ready ? customers.filter((c) => N(data.acc.custBal[c.id]) > 0.005).length : 0;
  const tabs = [["new", "بيعة جديدة", ShoppingCart], ...(data.whReady ? [["van", "عربيتي", Truck, myReq ? "•" : 0]] : []), ["cust", "عملائي", Store],
    ...(data.acc?.ready ? [["collect", "التحصيل", HandCoins, debtors]] : []), ["dash", "لوحتي", Home], ["inv", "فواتيري", Receipt]];
  return (
    <div className="min-h-screen pb-24 md:pb-6">
      <header className="bg-brand-900 text-white sticky top-0 z-30 shadow">
        <div className="max-w-5xl mx-auto px-4 py-3 flex justify-between items-center gap-2">
          <div className="flex items-center gap-2 min-w-0"><Logo compact size={30} maxWidth={90} className="text-brand-300 shrink-0" /><div className="min-w-0"><div className="font-bold flex items-center gap-2">{rep.name} <LiveBadge live={live} /></div><div className="text-xs text-brand-200 truncate flex items-center gap-1">{data.locReady && onShift && <span className={"inline-flex items-center gap-0.5 " + (gps === "on" ? "text-emerald-300" : "text-rose-300")}><MapPin size={11} />{gps === "on" ? "الموقع شغال" : gps === "asking" ? "بنحدد مكانك..." : "الموقع مقفول"} •</span>}بوابة المندوب • {rep.routes.join(" + ")}</div></div></div>
          <div className="flex gap-1 shrink-0">
            {data.feat.hr && <button onClick={() => setMe(true)} className="inline-flex items-center gap-1 bg-brand-800 hover:bg-brand-700 rounded-lg px-3 py-2 text-sm" title="حسابي: الحضور والإجازات"><UserRound size={16} /><span className="hidden sm:inline">حسابي</span></button>}
            <button onClick={() => setPw(true)} className="inline-flex items-center gap-1 bg-brand-800 hover:bg-brand-700 rounded-lg px-3 py-2 text-sm" title="تغيير كلمة المرور"><KeyRound size={16} /></button>
            <button onClick={act.logout} className="inline-flex items-center gap-1 bg-brand-800 hover:bg-brand-700 rounded-lg px-3 py-2 text-sm" aria-label="خروج"><LogOut size={16} /><span className="hidden sm:inline">خروج</span></button>
          </div>
        </div>
        <nav className="hidden md:flex max-w-5xl mx-auto px-2 gap-1">{tabs.map(([k, l, I, b]) => (
          <button key={k} onClick={() => setTab(k)} className={"flex items-center gap-2 px-4 py-2 rounded-t-lg text-sm " + (tab === k ? "bg-stone-100 text-stone-900 font-bold" : "text-brand-100 hover:bg-brand-800")}><I size={16} />{l}{b ? <span className="w-2 h-2 rounded-full bg-sky-400" /> : null}</button>
        ))}</nav>
      </header>
      <main className="max-w-5xl mx-auto p-4">
        <ShiftBar data={data} rep={rep} act={act} big={tab === "new" && !onShift} />
        {data.locReady && onShift && gps !== "on" && gps !== "asking" && <div className="mb-4 flex items-start gap-2 bg-rose-50 border border-rose-200 text-rose-800 rounded-xl p-3 text-sm"><MapPinOff size={18} className="shrink-0 mt-0.5" /><div><b>الإدارة محتاجة تشوف مكانك أثناء الشغل.</b> {GEO_MSG[gps]}</div></div>}
        {tab === "new" && onShift && <NewOrder data={data} rep={rep} act={act} customers={customers} myPos={pos} onShift={onShift} openProfile={setProfileC} goVan={() => setTab("van")} />}
        {tab === "van" && <MyVan data={data} rep={rep} act={act} />}
        {tab === "collect" && <RepCollections data={data} rep={rep} customers={customers} act={act} myPos={pos} openProfile={setProfileC} />}
        {tab === "dash" && <RepDashboard data={data} rep={rep} customers={customers} act={act} openProfile={setProfileC} />}
        {tab === "cust" && <RepCustomers data={data} rep={rep} customers={customers} act={act} myPos={pos} openProfile={setProfileC} />}
        {tab === "inv" && <div className={card}><h2 className={h2}><Receipt size={20} className="text-brand-700" />فواتيري</h2><p className="text-xs text-stone-500 -mt-2 mb-2">اضغط على أي فاتورة عشان تشاركها أو تبعتها للعميل أو تطلب تعديلها.</p><InvoiceList invoices={data.invoices.filter((i) => i.repId === rep.id)} customers={data.customers} notify={act.notify} requests={data.requests} products={data.products} onRequestEdit={data.editsReady ? act.requestEdit : null} /></div>}
      </main>
      <nav className={"md:hidden fixed bottom-0 inset-x-0 z-40 bg-white border-t border-stone-200 grid pb-[env(safe-area-inset-bottom)] " + ({ 4: "grid-cols-4", 5: "grid-cols-5", 6: "grid-cols-6" }[tabs.length] || "grid-cols-5")}>
        {tabs.map(([k, l, I, b]) => (
          <button key={k} onClick={() => setTab(k)} className={"relative flex flex-col items-center gap-1 py-2 text-[11px] " + (tab === k ? "text-brand-800 font-bold" : "text-stone-500")}><I size={22} />{l}{typeof b === "number" && b > 0 ? <span className="absolute top-0.5 left-1/2 -translate-x-[-6px] bg-rose-600 text-white text-[10px] rounded-full min-w-4 h-4 px-1 inline-flex items-center justify-center">{b}</span> : b ? <span className="absolute top-1.5 left-1/2 ml-2 w-2 h-2 rounded-full bg-sky-500" /> : null}</button>
        ))}
      </nav>
      {pw && <PasswordModal act={act} onClose={() => setPw(false)} />}
      {me && <MyHR data={data} act={act} onClose={() => setMe(false)} />}
      {profileC && <CustomerProfile c={data.customers.find((x) => x.id === profileC) || null} data={data} act={act} myPos={pos} onClose={() => setProfileC(null)} />}
      <PoweredBy className="pb-6" />
    </div>
  );
}

/* عربيتي: الرصيد + طلب تحميل + حالة الطلبات + حركة النهارده */
function MyVan({ data, rep, act }) {
  const [asking, setAsking] = useState(false);
  const van = data.vans[rep.id] || {};
  const mine = data.loadReqs.filter((r) => r.repId === rep.id);
  const open = mine.find((r) => r.status === "pending" || r.status === "preparing");
  return (
    <div className="space-y-4">
      <div className={card}>
        <h2 className={h2}><Truck size={20} className="text-brand-700" />اللي معايا في العربية دلوقتي</h2>
        <div className="grid sm:grid-cols-2 lg:grid-cols-3 gap-3">{data.products.filter((p) => N(van[p.id]) > 0 || !p.isGift).map((p) => { const q = N(van[p.id]); const low = q < 2 * p.pieces && !p.isGift; return (
          <div key={p.id} className={"rounded-xl p-3 border " + (low ? "border-rose-200 bg-rose-50" : "border-stone-200 bg-stone-50")}>
            <div className="text-sm text-stone-600">{p.name}</div>
            <div className="text-2xl font-bold tabular-nums">{fmtQ(q, p.id)}</div>
            <div className="text-xs text-stone-500">{p.pieces > 1 ? `${nf(q)} ${p.piece} • ` : ""}قيمتها {money((q / p.pieces) * p.price)}</div>
            {low && <div className="text-xs text-rose-700 mt-1">قربت تخلص، اطلب تحميل</div>}
          </div>); })}</div>
      </div>
      {open ? (
        <div className={card + " border-sky-300 space-y-2"}>
          <div className="flex justify-between items-center gap-2"><div className="font-bold flex items-center gap-2"><ClipboardList size={18} className="text-sky-700" />طلب التحميل بتاعك</div><LoadBadge status={open.status} /></div>
          <div className="text-sm">{open.items.map((x) => `${x.name} ${nfU(x.packets)} ${x.unit || UNIT(x.pid)}`).join(" • ")} — من {whName(data, open.warehouseId)}</div>
          <div className="text-xs text-stone-500">{dt(open.date)}{open.note ? ` • ${open.note}` : ""}</div>
          <div className={"text-sm rounded-lg p-2 " + (open.status === "preparing" ? "bg-sky-50 text-sky-900" : "bg-brand-50 text-brand-900")}>{open.status === "preparing" ? "مسؤول المخزن بيجهز طلبك دلوقتي" : "الطلب وصل لمسؤول المخزن، مستني يراجعه"}</div>
          {open.status === "pending" && <button className={btnS + " text-rose-700"} onClick={() => act.confirm("إلغاء طلب التحميل؟", () => act.cancelLoadRequest(open.id))}><XCircle size={16} />إلغاء الطلب</button>}
        </div>
      ) : (
        <button className={btnP + " w-full py-3 text-base"} onClick={() => setAsking(true)}><ClipboardList size={20} />طلب تحميل من المخزن</button>
      )}
      <div className={card}>
        <h3 className="font-bold mb-2 flex items-center gap-2"><History size={18} className="text-brand-700" />طلباتي السابقة</h3>
        {mine.filter((r) => r !== open).length === 0 ? <Empty text="مفيش طلبات سابقة" /> : <div className="divide-y">{mine.filter((r) => r !== open).slice(0, 15).map((r) => (
          <div key={r.id} className="py-2 text-sm">
            <div className="flex justify-between gap-2"><span className="font-semibold">{dt(r.date)}</span><LoadBadge status={r.status} /></div>
            <div className="text-xs text-stone-500">طلبت: {r.items.map((x) => `${x.name} ${nfU(x.packets)} ${x.unit || UNIT(x.pid)}`).join(" • ")}{r.loaded.length > 0 && <> • اتحمّل: <b className="text-emerald-700">{r.loaded.map((x) => `${x.name} ${fmtQ(x.sachets, x.pid)}`).join(" • ")}</b></>}{r.keeperNote && ` • المخزن: ${r.keeperNote}`}</div>
          </div>))}</div>}
      </div>
      <MovesReport data={data} act={act} fixedVan={rep.id} />
      {asking && <LoadRequestForm data={data} rep={rep} act={act} onClose={() => setAsking(false)} />}
    </div>
  );
}

function LoadRequestForm({ data, rep, act, onClose }) {
  const whs = data.warehouses.filter((w) => w.active);
  const wh = whs.some((w) => w.id === rep.warehouseId) ? rep.warehouseId : (whs.length === 1 ? whs[0].id : "");
  const [q, setQ] = useState({});
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const van = data.vans[rep.id] || {};
  const save = async () => {
    const items = toItems(q);
    if (!wh) return setErr("الإدارة لسه ماحددتلكش مخزن. كلّمهم يحددوه.");
    if (!items.length) return setErr("اكتب الكمية اللي محتاجها");
    if (badFrac(q)) return setErr("فيه كمية مش بعدد صحيح من القطع");
    setBusy(true); const r = await act.requestLoad(wh, items, note); setBusy(false);
    if (r.ok) onClose(); else setErr(r.error);
  };
  return (
    <Modal title="طلب تحميل من المخزن" onClose={onClose}>
      <div className="text-sm bg-stone-50 rounded-lg p-2 mb-3 flex items-center gap-2"><Warehouse size={16} className="text-brand-700" />{wh ? <>من: <b>{whName(data, wh)}</b></> : <span className="text-rose-700">الإدارة لسه ماحددتلكش مخزن</span>}</div>
      <div className="text-sm text-stone-600 mb-2">محتاج كام من كل صنف؟</div>
      <PacketInputs products={data.products} value={q} onChange={setQ} idPrefix="lr-" />
      <div className="mt-3"><Field label="ملاحظة لمسؤول المخزن (اختياري)"><input id="lr-note" className={inp} value={note} onChange={(e) => setNote(e.target.value)} placeholder="مثال: محتاجها قبل الضهر" /></Field></div>
      <ErrBox text={err} />
      <button className={btnP + " w-full"} onClick={save} disabled={busy}>{busy ? <Spin /> : <ClipboardList size={18} />}إرسال الطلب</button>
    </Modal>
  );
}

const BONUS_STEPS = [5, 10, 25, 50];
// العروض اللي الفاتورة هتاخدها (نفس حساب السيرفر)
function previewOffers(offers, products, qty) {
  return (offers || []).filter((o) => o.active).map((o) => {
    let t = null;
    for (const c of o.conditions || []) {
      const s = sum(products.filter((p) => (c.pid ? p.id === c.pid : p.category === c.category)), (p) => N(qty[p.id]));
      const k = Math.floor(s / Math.max(N(c.min), 0.001) + 1e-9);
      t = t == null ? k : Math.min(t, k);
    }
    if (!t || t < 1) return null;
    if (!o.repeat) t = 1;
    return { o, t, rewards: (o.rewards || []).map((r) => ({ pid: r.pid, pieces: N(r.pieces) * t })) };
  }).filter(Boolean);
}
function NewOrder({ data, rep, act, customers, myPos, onShift, openProfile, goVan }) {
  const [cid, setCid] = useState("");
  const [q, setQ] = useState("");
  const [qty, setQty] = useState({});
  const [bonus, setBonus] = useState({});
  const [tasting, setTasting] = useState({});
  const [gift, setGift] = useState({});
  const [disc, setDisc] = useState({});
  const [showBonus, setShowBonus] = useState(false);
  const [showDisc, setShowDisc] = useState(false);
  const [allP, setAllP] = useState(false);
  const [err, setErr] = useState("");
  const [done, setDone] = useState(null);
  const [addC, setAddC] = useState(false);
  const [busy, setBusy] = useState(false);
  const [paid, setPaid] = useState(null); // null = الفاتورة كلها كاش
  const accOn = !!data.acc?.ready, catOn = !!data.catalogReady;
  const van = data.vans[rep.id] || {};
  const avail = (p) => (data.whReady ? N(van[p.id]) : p.stock * p.pieces);
  const filtered = customers.filter((c) => !q || [c.shop, c.contact, c.phone, c.code].join(" ").includes(q));
  const routes = [...new Set(filtered.map((c) => c.route))].sort((a, b) => ROUTES.indexOf(a) - ROUTES.indexOf(b));
  const P = data.products;
  const sellable = P.filter((p) => !p.isGift && (allP || !data.whReady || avail(p) > 0 || N(qty[p.id]) > 0));
  const gifts = P.filter((p) => p.isGift && (avail(p) > 0 || N(gift[p.id]) > 0));
  const { list, ui } = useProductFilter(sellable);
  const pcs = (p) => Math.round(N(qty[p.id]) * p.pieces);
  const free = (p) => N(bonus[p.id]) + N(tasting[p.id]) + N(gift[p.id]);
  const gross = sum(P, (p) => N(qty[p.id]) * p.price);
  const freeVal = sum(P, (p) => (free(p) * p.price) / p.pieces);
  const maxFree = (gross * data.settings.maxBonusPct) / 100;
  const discTypes = data.feat.offers ? data.settings.discountTypes || [] : [];
  const discount = sum(discTypes, (t) => N(disc[t.key]));
  const maxDisc = (gross * N(data.settings.maxDiscountPct)) / 100;
  const total = Math.max(0, gross - discount);
  const credit = accOn && cid ? Math.max(0, -N(data.acc.custBal[cid])) : 0; // فلوس ليه (مرتجع أو دفع زيادة) بتتخصم من الفاتورة
  const due = Math.max(0, total - credit);
  const [retOpen, setRetOpen] = useState(false);
  const offers = catOn && data.feat.offers ? previewOffers(data.offers, P, qty) : [];
  const offerNeed = {}; offers.forEach((x) => x.rewards.forEach((r) => { offerNeed[r.pid] = N(offerNeed[r.pid]) + r.pieces; }));
  const tooMuch = P.find((p) => pcs(p) + free(p) > avail(p));
  const badFr = P.find((p) => N(qty[p.id]) > 0 && !fracOk(p.id, qty[p.id]));
  const setN = (setter, obj) => (pid, v) => { setErr(""); setter({ ...obj, [pid]: v === "" ? "" : Math.max(0, N(v)) }); };
  const setQ1 = setN(setQty, qty), setB1 = (pid, v) => setN(setBonus, bonus)(pid, Math.floor(N(v))), setT1 = (pid, v) => setN(setTasting, tasting)(pid, Math.floor(N(v))), setG1 = (pid, v) => setN(setGift, gift)(pid, Math.floor(N(v)));
  const reset = () => { setQty({}); setBonus({}); setTasting({}); setGift({}); setDisc({}); setShowBonus(false); setShowDisc(false); setCid(""); setPaid(null); };
  const confirm = async () => {
    if (busy) return;
    setErr("");
    if (badFr) return setErr(`كمية ${badFr.short} لازم تبقى عدد صحيح من ال${badFr.piece} (ال${badFr.unit} = ${badFr.pieces} ${badFr.piece})`);
    if (tooMuch) return setErr(`${tooMuch.short}: الكمية أكبر من اللي في العربية. اطلب تحميل من «عربيتي».`);
    if (freeVal > maxFree + 0.005) return setErr(`البونص والتذوق والهدايا أكبر من المسموح (${money(maxFree)} = ${pct(data.settings.maxBonusPct)} من الفاتورة)`);
    if (discount > maxDisc + 0.005) return setErr(`الخصم أكبر من المسموح (${money(maxDisc)} = ${pct(data.settings.maxDiscountPct)} من الفاتورة)`);
    if (accOn && paid != null && (N(paid) < 0 || paid === "")) return setErr("اكتب المبلغ اللي العميل دفعه (ولو مدفعش اكتب 0)");
    const lines = P.map((p) => ({ pid: p.id, qty: N(qty[p.id]), bonus: N(bonus[p.id]), tasting: N(tasting[p.id]), gift: N(gift[p.id]) }));
    setBusy(true);
    const r = await act.createInvoice(cid, lines, accOn ? (paid == null ? due : N(paid)) : null, discTypes.map((t) => ({ type: t.key, amount: N(disc[t.key]) })),
      { customerName: data.customers.find((c) => c.id === cid)?.shop, total });
    setBusy(false);
    if (!r.ok) return setErr(r.error);
    const d = r.data || {};
    if (d.offline) { setDone({ offline: true, total, customerName: data.customers.find((c) => c.id === cid)?.shop }); reset(); return; }
    const items = [];
    P.forEach((p) => {
      if (N(qty[p.id]) > 0 || N(bonus[p.id]) > 0) items.push({ pid: p.id, name: p.short, qty: N(qty[p.id]), price: p.price, bonus: N(bonus[p.id]), kind: "sale" });
      if (N(tasting[p.id]) > 0) items.push({ pid: p.id, name: p.short, qty: 0, price: p.price, bonus: N(tasting[p.id]), kind: "tasting" });
      if (N(gift[p.id]) > 0) items.push({ pid: p.id, name: p.short, qty: 0, price: p.price, bonus: N(gift[p.id]), kind: "gift" });
    });
    (d.offers || []).forEach((o) => items.push({ pid: o.pid, name: o.product, qty: 0, price: 0, bonus: N(o.pieces), kind: "offer", offer: o.name }));
    if ((d.skippedOffers || []).length) act.notify(`عرض مش اتطبق لأن العربية مفيهاش: ${d.skippedOffers.map((x) => `${x.product} (${x.offer})`).join("، ")}`, "err");
    setDone({ ...d, repName: rep.name, customerId: cid, preAcc: !accOn, paid: accOn ? N(d.paid) : N(d.total), balance: accOn ? N(d.balance) : null, creditUsed: accOn ? Math.min(credit, N(d.total)) : 0,
      gross: d.gross ?? gross, discount: N(d.discount), discounts: d.discounts || [], items });
    reset();
  };
  const cust = data.customers.find((c) => c.id === cid);
  const vanEmpty = data.whReady && P.every((p) => !N(van[p.id]));
  const numIn = (id, v, onChange, w = "!w-20") => <input id={id} type="number" min="0" inputMode="numeric" className={inp + " " + w + " text-center !py-1"} value={v || ""} placeholder="0" onChange={(e) => onChange(e.target.value)} />;
  return (
    <div className="space-y-4">
      {!onShift && <div className="bg-brand-50 border border-brand-300 text-brand-900 rounded-xl p-3 text-sm flex items-center gap-2"><Lock size={16} />البيع مقفول لحد ما تدوس «بدء العمل» فوق.</div>}
      {onShift && vanEmpty && <button onClick={goVan} className="w-full bg-rose-50 border border-rose-200 text-rose-800 rounded-xl p-3 text-sm flex items-center justify-between gap-2"><span className="flex items-center gap-2"><Truck size={16} />العربية فاضية. اطلب تحميل من المخزن الأول.</span><ArrowLeft size={16} /></button>}
      <div className={card}>
        <h2 className={h2}><Store size={20} className="text-brand-700" />1) اختيار العميل</h2>
        <div className="flex gap-2 mb-2">
          <div className="relative flex-1"><Search size={16} className="absolute top-3 right-3 text-stone-400" /><input id="order-search" className={inp + " pr-9"} placeholder="بحث بالاسم أو التليفون أو الكود..." value={q} onChange={(e) => setQ(e.target.value)} /></div>
          <button className={btnS} onClick={() => setAddC(true)}><Plus size={18} /><span className="hidden sm:inline">عميل جديد</span></button>
        </div>
        <select id="order-customer" className={inp} value={cid} onChange={(e) => { setCid(e.target.value); setErr(""); }}>
          <option value="">— اختر العميل ({nf(filtered.length)}) —</option>
          {myPos && (() => { const near = filtered.filter((c) => hasLoc(c) && distanceKm(myPos, c) <= 0.3).sort((a, b) => distanceKm(myPos, a) - distanceKm(myPos, b)); return near.length ? <optgroup label="📍 قريبين منك دلوقتي">{near.map((c) => <option key={"n" + c.id} value={c.id}>{c.shop} ({fmtDistance(distanceKm(myPos, c))})</option>)}</optgroup> : null; })()}
          {routes.map((r) => <optgroup key={r} label={"خط سير: " + r}>{filtered.filter((c) => c.route === r).map((c) => <option key={c.id} value={c.id}>{c.shop}{c.contact ? " — " + c.contact : ""} ({c.code})</option>)}</optgroup>)}
        </select>
        {cust && accOn && (() => { const b = N(data.acc.custBal[cust.id]); return (
          <div className={"mt-2 text-sm rounded-lg p-2 flex justify-between items-center gap-2 " + (b > 0.005 ? "bg-rose-50 text-rose-800" : "bg-emerald-50 text-emerald-800")}>
            <span className="flex items-center gap-1"><Wallet size={14} />رصيد العميل: <b>{balLabel(b)}</b>{cust.creditLimit != null && <span className="text-xs text-stone-600"> (حد الآجل {money(cust.creditLimit)})</span>}</span>
            {b < -0.005 && <span className="text-xs">هيتخصم من الفاتورة دي</span>}
          </div>); })()}
        {cust && data.retReady && <button className="mt-2 text-sm text-brand-800 hover:underline flex items-center gap-1" onClick={() => setRetOpen(true)}><Undo2 size={14} />العميل عايز يرجّع بضاعة؟ اعمل مرتجع</button>}
        {retOpen && cust && <ReturnModal data={data} act={act} customer={cust} onClose={() => setRetOpen(false)} />}
        {cust && <div className="mt-2 text-sm bg-stone-50 rounded-lg p-2 space-y-2">
          <div className="flex flex-wrap gap-3 items-center"><span className="flex items-center gap-1"><MapPin size={14} />{cust.route} — {cust.address}</span>{cust.phone && <a href={"tel:" + cust.phone.split("/")[0].trim()} className="flex items-center gap-1 text-sky-700" dir="ltr"><Phone size={14} />{cust.phone}</a>}<button className="text-brand-800 hover:underline flex items-center gap-1" onClick={() => openProfile(cust.id)}><UserRound size={14} />بروفايل العميل</button></div>
          {cust.notes && <div className="text-xs bg-brand-50 rounded p-1.5"><StickyNote size={12} className="inline ml-1" />{cust.notes}</div>}
          {data.locReady && <CustomerLocation c={cust} myPos={myPos} act={act} />}
        </div>}
      </div>

      <div className={card}>
        <div className="flex justify-between items-center gap-2 mb-3 flex-wrap"><h2 className={h2 + " !mb-0"}><Coffee size={20} className="text-brand-700" />2) الأصناف</h2>
          <div className="flex gap-1 flex-wrap">
            {data.whReady && <button className={"text-sm rounded-full px-3 py-1 border inline-flex items-center gap-1 " + (showBonus ? "bg-rose-50 border-rose-300 text-rose-800" : "border-stone-300")} onClick={() => setShowBonus(!showBonus)}><Gift size={14} />{showBonus ? "إخفاء البونص والتذوق" : "بونص / تذوق"}</button>}
            {data.whReady && <button className={"text-sm rounded-full px-3 py-1 border " + (allP ? "bg-stone-800 text-white border-stone-800" : "border-stone-300")} onClick={() => setAllP(!allP)}>{allP ? "اللي في العربية بس" : "كل الأصناف"}</button>}
          </div></div>
        {ui}
        <div className="grid sm:grid-cols-2 gap-3">{list.map((p) => { const v = qty[p.id] ?? "", n = N(v); const a = avail(p); const used = pcs(p) + free(p); const bad = n > 0 && !fracOk(p.id, n); return (
          <div key={p.id} className={"rounded-xl border-2 p-3 " + (n > 0 || free(p) > 0 ? "border-brand-600 bg-brand-50" : "border-stone-200")}>
            <div className="flex justify-between gap-2"><div className="font-bold">{p.name}</div>{p.code && <span className="text-xs text-stone-400 font-mono shrink-0">{p.code}</span>}</div>
            <div className="text-sm text-stone-600 flex items-center gap-1 mt-1 flex-wrap"><Lock size={14} /><b>{money(p.price)}</b> لل{p.unit}{p.pieces > 1 && <span className="text-xs">({money(p.price / p.pieces)} لل{p.piece})</span>}</div>
            <div className="text-xs text-stone-500 mb-2">{data.whReady ? "في عربيتك" : "المتاح"}: <b className={a < p.pieces ? "text-rose-700" : ""}>{fmtQ(a, p.id)}</b></div>
            <div className="flex items-center gap-2">
              <button className={btnS + " !px-3"} aria-label="نقص" onClick={() => setQ1(p.id, Math.max(0, n - 1))}><Minus size={18} /></button>
              <input id={"qty-" + p.id} type="number" min="0" step="any" inputMode="decimal" className={inp + " text-center text-lg font-bold"} value={v === 0 ? "" : v} placeholder="0" onChange={(e) => setQ1(p.id, e.target.value)} />
              <button className={btnS + " !px-3"} aria-label="زود" onClick={() => setQ1(p.id, n + 1)}><Plus size={18} /></button>
              <span className="text-xs text-stone-500 w-10">{p.unit}</span>
            </div>
            {p.pieces > 1 && <div className="flex gap-1 mt-1.5">{[0.25, 0.5].filter((f) => fracOk(p.id, f)).map((f) => <button key={f} className="text-xs rounded-full border border-stone-300 px-2 py-0.5 hover:bg-stone-50" onClick={() => setQ1(p.id, n + f)}>+{f === 0.5 ? "½" : "¼"}</button>)}</div>}
            {showBonus && <div className="mt-2 pt-2 border-t border-dashed border-rose-200 grid grid-cols-2 gap-2">
              <div><div className="text-xs text-rose-800 mb-1 flex items-center gap-1"><Gift size={12} />بونص ({p.piece})</div>
                <div className="flex items-center gap-1 flex-wrap">{numIn("bonus-" + p.id, bonus[p.id], (x) => setB1(p.id, x))}{BONUS_STEPS.filter((s2) => s2 < p.pieces || p.pieces === 1).slice(0, 2).map((s2) => <button key={s2} className="text-xs rounded-full border border-rose-200 px-2 py-0.5" onClick={() => setB1(p.id, N(bonus[p.id]) + s2)}>+{s2}</button>)}</div></div>
              <div><div className="text-xs text-sky-800 mb-1">تذوق ({p.piece})</div>{numIn("tasting-" + p.id, tasting[p.id], (x) => setT1(p.id, x))}</div>
            </div>}
            {used > a && <div className="text-xs text-rose-700 mt-1">أكبر من اللي في العربية</div>}
            {bad && <div className="text-xs text-rose-700 mt-1">لازم تبقى عدد صحيح من ال{p.piece} (ال{p.unit} = {p.pieces} {p.piece})</div>}
            {(n > 0 || free(p) > 0) && !bad && <div className="text-sm mt-2">الإجمالي: <b>{money(n * p.price)}</b>{p.pieces > 1 && n > 0 && <> • {fmtQ(pcs(p), p.id)}</>}{free(p) > 0 && <span className="text-rose-700"> + {nf(free(p))} {p.piece} مجاناً</span>}</div>}
          </div>); })}</div>
        {list.length === 0 && <Empty text={sellable.length ? "مفيش أصناف مطابقة" : "العربية فاضية"} />}

        {gifts.length > 0 && <div className="mt-4 border-t pt-3">
          <div className="font-semibold text-sm mb-2 flex items-center gap-1"><Gift size={16} className="text-rose-600" />هدايا للعميل (من عربيتك)</div>
          <div className="grid sm:grid-cols-2 gap-2">{gifts.map((p) => (
            <div key={p.id} className="flex items-center justify-between gap-2 rounded-lg border border-stone-200 p-2">
              <div className="text-sm"><b>{p.short}</b><div className="text-xs text-stone-500">معاك {fmtQ(avail(p), p.id)}{p.price ? ` • قيمتها ${money(p.price / p.pieces)}` : ""}</div></div>
              {numIn("gift-" + p.id, gift[p.id], (x) => setG1(p.id, x), "!w-16")}
            </div>))}</div>
        </div>}

        {(showBonus || gifts.some((p) => N(gift[p.id]) > 0)) && <div className={"mt-3 text-sm rounded-lg p-2 " + (freeVal > maxFree + 0.005 ? "bg-rose-50 text-rose-800" : "bg-stone-50 text-stone-600")}>
          قيمة البونص والتذوق والهدايا: <b>{money(freeVal)}</b> من أقصى {money(maxFree)} ({pct(data.settings.maxBonusPct)} من الفاتورة)</div>}

        {offers.length > 0 && <div className="mt-3 rounded-xl border border-emerald-300 bg-emerald-50 p-3 text-sm space-y-1">
          <div className="font-bold text-emerald-800 flex items-center gap-1"><Gift size={16} />عروض هتتضاف لوحدها</div>
          {offers.map((x) => <div key={x.o.id}>• {x.o.name}{x.t > 1 ? ` (×${x.t})` : ""}: {x.rewards.map((r) => { const p = P.find((pp) => pp.id === r.pid); const ok = p && avail(p) - pcs(p) - free(p) >= N(offerNeed[r.pid]); return <span key={r.pid} className={ok ? "" : "text-rose-700"}>{p ? `${fmtQ(r.pieces, r.pid)} ${p.short}` : "صنف محذوف"}{!ok && " (مش في عربيتك)"} </span>; })}</div>)}
        </div>}
      </div>

      {catOn && discTypes.length > 0 && gross > 0 && <div className={card}>
        <button className="w-full flex justify-between items-center" onClick={() => setShowDisc(!showDisc)}>
          <h2 className={h2 + " !mb-0"}><BadgePercent size={20} className="text-brand-700" />3) خصم{discount > 0 && <span className="text-sm text-rose-700 font-normal"> — {money(discount)}</span>}</h2>
          <ChevronDown size={18} className={showDisc ? "rotate-180 transition-transform" : "transition-transform"} />
        </button>
        {showDisc && <div className="mt-3 space-y-2">
          <div className="grid grid-cols-2 gap-2">{discTypes.map((t) => (
            <Field key={t.key} label={t.name}><input id={"disc-" + t.key} type="number" min="0" step="0.5" inputMode="decimal" className={inp + " !py-1.5"} value={disc[t.key] || ""} placeholder="0" onChange={(e) => { setErr(""); setDisc({ ...disc, [t.key]: Math.max(0, N(e.target.value)) }); }} /></Field>))}</div>
          <div className={"text-sm rounded-lg p-2 " + (discount > maxDisc + 0.005 ? "bg-rose-50 text-rose-800" : "bg-stone-50 text-stone-600")}>أقصى خصم: {money(maxDisc)} ({pct(data.settings.maxDiscountPct)} من الفاتورة)</div>
        </div>}
      </div>}

      <div className={card + " sticky bottom-20 md:bottom-4 z-20 shadow-lg"}>
        <div className="flex flex-wrap justify-between items-center gap-3">
          <div>
            <div className="text-sm text-stone-500">الإجمالي{discount > 0 && <span> ({money(gross)} − خصم {money(discount)})</span>}</div>
            <div className="text-2xl font-bold text-brand-800">{money(total)}</div>
            {credit > 0 && total > 0 && <div className="text-xs text-emerald-700">− رصيده {money(Math.min(credit, total))} = المطلوب {money(due)}</div>}
            <div className="text-xs text-sky-700">عمولتك المتوقعة: {money((total * rep.commission) / 100)}</div>
          </div>
          {accOn && total > 0 && <div className="w-full sm:w-auto sm:flex-1 order-last sm:order-none">
            <div className="text-xs text-stone-500 mb-1">الدفع</div>
            <div className="flex gap-1 items-center flex-wrap">
              <button className={"px-3 py-1.5 rounded-lg border text-sm " + (paid == null ? "bg-emerald-600 text-white border-emerald-600" : "border-stone-300")} onClick={() => setPaid(null)}>{credit > 0 ? `كاش ${money(due)}` : "كاش كامل"}</button>
              <button className={"px-3 py-1.5 rounded-lg border text-sm " + (paid === 0 ? "bg-rose-600 text-white border-rose-600" : "border-stone-300")} onClick={() => setPaid(0)}>آجل</button>
              <button className={"px-3 py-1.5 rounded-lg border text-sm " + (paid !== null && paid !== 0 ? "bg-brand-600 text-white border-brand-600" : "border-stone-300")} onClick={() => setPaid(paid == null || N(paid) === 0 ? "" : paid)}>جزء</button>
              {paid !== null && paid !== 0 ? <input id="order-paid" type="number" min="0" step="0.5" inputMode="decimal" autoFocus className={inp + " !w-28 !py-1.5"} placeholder="دفع كام؟" value={paid} onChange={(e) => setPaid(e.target.value)} /> : null}
            </div>
            {paid !== null && <div className="text-xs mt-1 text-rose-700">هيتسجل على العميل: {money(Math.max(0, due - N(paid)))}</div>}
          </div>}
          <button className={btnP + " text-lg px-6 py-3"} disabled={!onShift || !cid || gross <= 0 || busy || data.license?.readOnly} onClick={confirm}>{busy ? <Spin size={22} /> : <CheckCircle size={22} />}تأكيد البيعة</button>
        </div>
        {data.license?.readOnly && <div className="mt-2 text-sm text-rose-700">التسجيل متوقف مؤقتاً. كلّم الإدارة.</div>}
        {err && <div className="mt-3"><ErrBox text={err} /></div>}
      </div>

      {addC && <CustomerForm routes={rep.routes.length ? rep.routes : ROUTES} locReady={data.locReady} gpsOn={!!myPos} onClose={() => setAddC(false)} onSave={async (f) => { const r = await act.upsertCustomer(f, true); if (r.ok) { setAddC(false); if (r.data?.id) setCid(r.data.id); } return r; }} />}
      {done && !done.offline && <InvoiceModal inv={done} cust={data.customers.find((c) => c.id === done.customerId)} success notify={act.notify} onClose={() => setDone(null)} />}
      {done?.offline && <Modal title="اتحفظت على الموبايل ✔" onClose={() => setDone(null)}>
        <div className="space-y-3 text-sm">
          <div className="bg-stone-100 rounded-xl p-3 flex items-center gap-2"><WifiOff size={20} className="text-stone-600 shrink-0" />النت فاصل، فالفاتورة اتحفظت على الموبايل وهتتبعت لوحدها أول ما النت يرجع.</div>
          <div className="flex justify-between"><span>{done.customerName}</span><b>{money(done.total)}</b></div>
          <p className="text-xs text-stone-500">رقم الفاتورة هيظهر في «فواتيري» بعد ما تتبعت، ووقتها تقدر تطبعها أو تبعتها واتساب. البضاعة اتخصمت من عربيتك على الموبايل.</p>
          <button className={btnP + " w-full"} onClick={() => setDone(null)}>تمام، بيعة جديدة</button>
        </div>
      </Modal>}
    </div>
  );
}

function RepDashboard({ data, rep, customers, act, openProfile }) {
  const [more, setMore] = useState(false);
  return (
    <div className="space-y-4">
      {data.whReady && <DailyTargetCard rep={rep} data={data} />}
      {!data.whReady && (() => { const s = repStats(rep, data.invoices); return (
        <div className={card}><div className="flex justify-between items-center mb-2"><h2 className="font-bold flex items-center gap-2"><Target size={20} className="text-brand-700" />تارجت الشهر</h2><span className="font-bold text-brand-800">{pct(s.progress)}</span></div><Bar value={s.progress} /></div>); })()}
      <RepCashCard data={data} rep={rep} act={act} />
      <RepVisitsCard data={data} rep={rep} act={act} openProfile={openProfile} />
      <ClosingCard data={data} rep={rep} act={act} />
      <button onClick={() => setMore(!more)} aria-expanded={more} className={btnS + " w-full justify-center"}><BarChart3 size={18} />{more ? "اخفي تقاريري" : "تقاريري: مبيعاتي وحضوري"}<ChevronDown size={16} className={more ? "rotate-180" : ""} /></button>
      {more && <SalesReport data={data} fixedRep={rep.id} />}
      <div className="text-xs text-stone-500 text-center">عدد عملائك: {nf(customers.length)}</div>
    </div>
  );
}

/* ======================= مرتجعات العميل ======================= */
function CustomerReturnsBox({ c, data, act }) {
  const [open, setOpen] = useState(false);
  const rows = data.returns.filter((r) => r.customerId === c.id);
  const canDo = ["admin", "rep", "accountant"].includes(data.me.role);
  if (!rows.length && !canDo) return null;
  return (
    <div className="border border-stone-200 rounded-xl p-3">
      <div className="flex justify-between items-center gap-2">
        <div className="font-semibold flex items-center gap-2"><Undo2 size={18} className="text-brand-700" />المرتجعات{rows.length > 0 && <span className="text-xs text-stone-500">({nf(rows.filter((r) => !r.voided).length)})</span>}</div>
        {canDo && <button className={btnS + " !py-1.5 text-sm"} onClick={() => setOpen(true)}><Undo2 size={16} />عمل مرتجع</button>}
      </div>
      {rows.length > 0 && <div className="mt-2"><ReturnsList data={data} act={act} rows={rows.slice(0, 5)} compact /></div>}
      {open && <ReturnModal data={data} act={act} customer={c} onClose={() => setOpen(false)} />}
    </div>
  );
}

/* ======================= بروفايل العميل ======================= */
function CustomerProfile({ c, data, act, myPos, onClose, admin = false }) {
  const [photos, setPhotos] = useState(null);
  const [view, setView] = useState(null);
  const [uploading, setUploading] = useState(false);
  const [notes, setNotes] = useState(c?.notes || "");
  const [savingNotes, setSavingNotes] = useState(false);
  const fileRef = useRef(null);
  const loadPhotos = useCallback(async () => { if (c) setPhotos(await act.listPhotos(c.id)); }, [c?.id]);
  useEffect(() => { loadPhotos(); }, [loadPhotos]);
  if (!c) return null;
  const invs = data.invoices.filter((i) => i.customerId === c.id).sort((a, b) => b.date.localeCompare(a.date));
  const total = sum(invs, (i) => i.total), n = invs.length;
  const first = invs[n - 1]?.date, last = invs[0]?.date;
  const gaps = invs.slice(0, -1).map((i, k) => (new Date(i.date) - new Date(invs[k + 1].date)) / DAY);
  const avgGap = gaps.length ? sum(gaps, (g) => g) / gaps.length : null;
  const months = [...Array(6)].map((_, k) => { const d = new Date(); d.setDate(1); d.setMonth(d.getMonth() - (5 - k)); const key = isoDay(d).slice(0, 7); return { key, label: d.toLocaleDateString("ar-EG-u-nu-latn", { month: "short" }), v: sum(invs.filter((i) => localDay(i.date).slice(0, 7) === key), (i) => i.total) }; });
  const maxM = Math.max(1, ...months.map((m) => m.v));
  const upload = async (e) => {
    const files = [...(e.target.files || [])]; e.target.value = "";
    if (!files.length) return;
    setUploading(true);
    for (const f of files.slice(0, 5)) await act.uploadPhoto(c.id, f);
    setUploading(false); loadPhotos();
  };
  const wa = waNumber(c.phone);
  return (
    <Modal title="بروفايل العميل" onClose={onClose} wide>
      <div className="space-y-4">
        <div className="flex gap-3 items-start">
          <div className="w-24 h-24 rounded-2xl bg-stone-100 overflow-hidden shrink-0 flex items-center justify-center border border-stone-200">
            {photos?.[0] ? <button onClick={() => setView(photos[0])} className="w-full h-full"><img src={photos[0].url} alt={c.shop} loading="lazy" decoding="async" className="w-full h-full object-cover" /></button> : <Store size={36} className="text-stone-300" />}
          </div>
          <div className="min-w-0 flex-1">
            <div className="text-xl font-bold">{c.shop}</div>
            <div className="text-sm text-stone-500">كود {c.code} • {c.route}{areaOf(c) !== OTHER_AREA ? " / " + areaOf(c) : ""}</div>
            {c.contact && <div className="text-sm">المتعامل: <b>{c.contact}</b></div>}
            <div className="text-sm text-stone-600">{c.address}</div>
            <div className="flex gap-2 flex-wrap mt-2">
              {c.phone && <a href={"tel:" + c.phone.split("/")[0].trim()} className={btnS + " !py-1 text-sm"} dir="ltr"><Phone size={14} />{c.phone}</a>}
              {wa && <a href={`https://wa.me/${wa}`} target="_blank" rel="noopener noreferrer" className={btnS + " !py-1 text-sm !bg-emerald-600 !text-white"}><MessageCircle size={14} />واتساب</a>}
              <LastBadge last={last} />
            </div>
          </div>
        </div>
        {data.acc?.ready && <CustomerAccountBox c={c} data={data} act={act} rep={data.me.role === "rep"} />}
        {data.retReady && data.me.role !== "callcenter" && <CustomerReturnsBox c={c} data={data} act={act} />}
        {data.me.role !== "rep" && <CustomerCalls c={c} data={data} />}
        {data.locReady && <div className="space-y-2"><CustomerLocation c={c} myPos={myPos} act={act} />{hasLoc(c) && <MapView height={200} fitKey={c.id} markers={[{ id: c.id, kind: "customer", lat: c.lat, lng: c.lng, color: lastColor(last), popup: esc(c.shop) }, ...(myPos ? [{ id: "me", kind: "me", lat: myPos.lat, lng: myPos.lng, label: "إنت هنا" }] : [])]} />}</div>}
        <div className="grid grid-cols-2 sm:grid-cols-4 gap-2 text-sm">
          <div className="bg-stone-50 rounded-xl p-2"><div className="text-xs text-stone-500">إجمالي السحوبات</div><b className="tabular-nums">{money(total)}</b></div>
          <div className="bg-stone-50 rounded-xl p-2"><div className="text-xs text-stone-500">عدد الفواتير</div><b>{nf(n)}</b> <span className="text-xs text-stone-500">متوسط {money(n ? total / n : 0)}</span></div>
          <div className="bg-stone-50 rounded-xl p-2"><div className="text-xs text-stone-500">باكتات</div><b className="text-xs">{data.products.map((p) => `${p.short} ${nf(sum(invs, (i) => qtyOf(i, p.id)))}`).join(" • ")}</b></div>
          <div className="bg-stone-50 rounded-xl p-2"><div className="text-xs text-stone-500">بيسحب كل</div><b>{avgGap != null ? `${nf(avgGap, 0)} يوم تقريباً` : "—"}</b></div>
          <div className="bg-stone-50 rounded-xl p-2"><div className="text-xs text-stone-500">أول تعامل</div><b>{first ? localDay(first) : "—"}</b></div>
          <div className="bg-stone-50 rounded-xl p-2"><div className="text-xs text-stone-500">آخر تعامل</div><b>{last ? ago(last) : "—"}</b></div>
          <div className="bg-stone-50 rounded-xl p-2"><div className="text-xs text-stone-500">هدايا خدها</div><b>{nf(sum(invs, (i) => bonusOf(i)))} ظرف</b></div>
          {admin && <div className="bg-stone-50 rounded-xl p-2"><div className="text-xs text-stone-500">الربح منه</div><b className="text-emerald-700">{money(sum(invs, (i) => i.profit))}</b></div>}
        </div>
        <div>
          <div className="text-sm font-semibold mb-1">مشترياته آخر 6 شهور</div>
          <div className="flex items-end gap-2 h-28 border-b border-stone-200 pb-1">{months.map((m) => (
            <div key={m.key} className="flex-1 flex flex-col items-center justify-end h-full gap-1" title={money(m.v)}>
              <div className="text-[10px] text-stone-500 tabular-nums">{m.v ? nf(m.v / 1000, 1) + "k" : ""}</div>
              <div className="w-full max-w-[36px] rounded-t bg-brand-600" style={{ height: `${(m.v / maxM) * 80}%`, minHeight: m.v ? 3 : 0 }} />
            </div>))}</div>
          <div className="flex gap-2 text-[11px] text-stone-500 mt-1">{months.map((m) => <div key={m.key} className="flex-1 text-center">{m.label}</div>)}</div>
        </div>
        <div>
          <div className="text-sm font-semibold mb-1 flex items-center gap-1"><StickyNote size={14} />ملاحظات</div>
          {admin ? (
            <div className="space-y-2">
              <textarea id="cust-notes" rows={2} className={inp} value={notes} onChange={(e) => setNotes(e.target.value)} placeholder="مثال: بيفضّل التوريد بعد العصر، الدفع كاش" />
              {notes !== (c.notes || "") && <button className={btnP + " !py-1.5 text-sm"} disabled={savingNotes} onClick={async () => { setSavingNotes(true); await act.saveNotes(c.id, notes); setSavingNotes(false); }}>{savingNotes ? <Spin size={14} /> : <Save size={14} />}حفظ الملاحظات</button>}
            </div>
          ) : <div className="text-sm bg-stone-50 rounded-lg p-2 min-h-[2rem]">{c.notes || <span className="text-stone-400">مفيش ملاحظات</span>}</div>}
        </div>
        <div>
          <div className="flex justify-between items-center mb-2"><div className="text-sm font-semibold flex items-center gap-1"><Camera size={14} />صور المحل ({photos ? nf(photos.length) : "…"})</div>
            {data.whReady && <><input ref={fileRef} type="file" accept="image/*" capture="environment" multiple className="hidden" onChange={upload} />
              <button className={btnS + " !py-1.5 text-sm"} disabled={uploading} onClick={() => fileRef.current?.click()}>{uploading ? <Spin size={14} /> : <Camera size={14} />}إضافة صورة</button></>}</div>
          {photos === null ? <div className="flex justify-center p-4"><Spin /></div> : photos.length === 0 ? <div className="text-sm text-stone-400 bg-stone-50 rounded-lg p-3 text-center">مفيش صور لسه. صوّر واجهة المحل من الموبايل.</div> : (
            <div className="grid grid-cols-3 sm:grid-cols-5 gap-2">{photos.map((ph) => (
              <button key={ph.path} onClick={() => setView(ph)} className="aspect-square rounded-lg overflow-hidden bg-stone-100 border border-stone-200"><img src={ph.url} alt="" loading="lazy" decoding="async" className="w-full h-full object-cover" /></button>))}</div>
          )}
        </div>
        <div>
          <div className="text-sm font-semibold mb-1">الفواتير</div>
          <InvoiceList invoices={invs.slice(0, 20)} showProfit={admin} customers={data.customers} notify={act.notify} requests={data.requests} />
        </div>
      </div>
      {view && (
        <div className="fixed inset-0 z-[70] bg-black/85 flex flex-col items-center justify-center p-4" onClick={() => setView(null)}>
          <img src={view.url} alt="" className="max-h-[80vh] max-w-full rounded-lg" />
          <div className="flex gap-2 mt-3" onClick={(e) => e.stopPropagation()}>
            <span className="text-white/70 text-sm self-center">{view.at ? dt(view.at) : ""}</span>
            {admin && <button className={btnS + " !bg-rose-600 !text-white"} onClick={() => act.confirm("مسح الصورة دي؟", async () => { if (await act.deletePhoto(view.path)) { setView(null); loadPhotos(); } })}><Trash2 size={16} />مسح</button>}
            <button className={btnS} onClick={() => setView(null)}><X size={16} />إغلاق</button>
          </div>
        </div>
      )}
    </Modal>
  );
}

function RepCustomers({ data, rep, customers, act, myPos, openProfile }) {
  const [add, setAdd] = useState(false);
  const [view, setView] = useState("list");
  const mine = useMemo(() => data.invoices.filter((i) => i.repId === rep.id), [data.invoices, rep.id]);
  const { ui, list, stats, empty } = useCustomerFilters(customers, mine, { myPos, locReady: data.locReady });
  const late = customers.filter((c) => { const s = stats[c.id]; return !s || daysSince(s.last) > 14; }).length;
  return (
    <div className="space-y-3">
      <div className="flex justify-between items-center gap-2 flex-wrap">
        <div className="text-sm text-stone-600">{nf(list.length)} عميل • <span className="text-rose-700">{nf(late)} محتاجين زيارة (أكتر من 14 يوم)</span></div>
        <div className="flex gap-2">
          {data.locReady && data.feat.map && <div className="flex rounded-lg border border-stone-300 overflow-hidden text-sm">
            <button className={"px-3 py-2 inline-flex items-center gap-1 " + (view === "list" ? "bg-stone-800 text-white" : "bg-white")} onClick={() => setView("list")}><ListIcon size={16} />قائمة</button>
            <button className={"px-3 py-2 inline-flex items-center gap-1 " + (view === "map" ? "bg-stone-800 text-white" : "bg-white")} onClick={() => setView("map")}><MapIcon size={16} />خريطة</button>
          </div>}
          <button className={btnP} onClick={() => setAdd(true)}><Plus size={18} />عميل جديد</button>
        </div>
      </div>
      <div className={card + " !p-3"}>{ui}</div>
      {view === "map" && (
        <>
          <MapView height={460} fitKey={"rep-" + list.length + (myPos ? "m" : "")}
            markers={[...list.filter(hasLoc).map((c) => ({ id: c.id, kind: "customer", lat: c.lat, lng: c.lng, color: lastColor(stats[c.id]?.last), popup: customerPopup(c, stats[c.id]) })),
              ...(myPos ? [{ id: "me", kind: "me", lat: myPos.lat, lng: myPos.lng, label: "إنت هنا" }] : [])]} />
          <div className="text-xs text-stone-500">{nf(list.filter(hasLoc).length)} من {nf(list.length)} عميل مكانهم متسجل. اللي مش متسجل، سجّله أول ما تروحله من القائمة.</div>
        </>
      )}
      {view === "list" && list.map((c) => { const s = stats[c.id] || empty; const a = areaOf(c); return (
        <div key={c.id} className={card + " !p-3 flex justify-between gap-2"}>
          <div className="min-w-0">
            <button className="font-semibold text-right hover:text-brand-800 hover:underline" onClick={() => openProfile?.(c.id)}>{c.shop} <span className="text-xs text-stone-400 font-mono">({c.code})</span></button>
            {data.acc?.ready && N(data.acc.custBal[c.id]) > 0.005 && <span className="mr-2 text-xs bg-rose-100 text-rose-700 rounded px-1.5 py-0.5 whitespace-nowrap">عليه {money(data.acc.custBal[c.id])}</span>}
            <div className="text-xs text-stone-500">{c.contact && c.contact + " • "}{c.route}{a !== OTHER_AREA ? " / " + a : ""} — {c.address}</div>
            <div className="flex items-center gap-2 mt-1 flex-wrap"><LastBadge last={s.last} />{c.phone && <a href={"tel:" + c.phone.split("/")[0].trim()} className="text-xs text-sky-700 inline-flex items-center gap-1" dir="ltr"><Phone size={12} />{c.phone}</a>}</div>
            {data.locReady && <div className="mt-2"><CustomerLocation c={c} myPos={myPos} act={act} compact /></div>}
          </div>
          <div className="text-left shrink-0 text-sm"><div className="font-bold">{money(s.total)}</div><div className="text-xs text-stone-500">{nf(s.n)} فاتورة</div></div>
        </div>); })}
      {list.length === 0 && <Empty text="لا يوجد عملاء مطابقون" />}
      {add && <CustomerForm routes={rep.routes.length ? rep.routes : ROUTES} locReady={data.locReady} gpsOn={!!myPos} onClose={() => setAdd(false)} onSave={async (f) => { const r = await act.upsertCustomer(f, true); if (r.ok) setAdd(false); return r; }} />}
    </div>
  );
}

// مشترك مع شاشات الحسابات
export { card, inp, inpAuto, btnP, btnS, th, td, h2, Field, Modal, Empty, Spin, ErrBox, Stat, N, sum, nf, money, dt, isoDay, datePreset, downloadCSV };
