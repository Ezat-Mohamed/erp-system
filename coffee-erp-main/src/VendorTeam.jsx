/* =====================================================================
   لوحة المزوّد: يوزرات الشركات + الديمو + فريق hacket + إعداد شركة جديدة
   ===================================================================== */
import { useState, useEffect, useCallback } from "react";
import { supabase as hub } from "./supabase.js";
import { card, inp, btnP, btnS, nf, day, ago, ROLE, call, Modal, Field, genPass } from "./vendorKit.jsx";
import {
  Users, UserPlus, Pencil, KeyRound, Loader2, Copy, Check, MessageCircle, Sparkles, CalendarPlus, Ban, Trash2, ShieldCheck, Database,
  ExternalLink, Save, Play, Building2,
} from "lucide-react";

const ROLES_HELP = {
  admin: "كل حاجة في السيستم",
  accountant: "الحسابات والخزنة والتقارير",
  rep: "البيع والتحصيل من الموبايل",
  keeper: "المخزن والتحميل",
  callcenter: "المكالمات والمتابعة",
  hr: "الموظفين والحضور والإجازات والمرتبات",
};
const waLink = (phone, text) => {
  let d = String(phone || "").replace(/\D/g, "");
  if (d.startsWith("0")) d = "2" + d; else if (d && !d.startsWith("20")) d = "20" + d;
  return `https://wa.me/${d}?text=${encodeURIComponent(text)}`;
};
const daysTo = (iso) => Math.ceil((new Date(iso) - Date.now()) / 864e5);

function useCopy() {
  const [done, setDone] = useState("");
  const copy = async (key, text) => { try { await navigator.clipboard.writeText(text); setDone(key); setTimeout(() => setDone(""), 1500); } catch { window.prompt("انسخ:", text); } };
  return [done, copy];
}

/* بيانات الدخول بتظهر مرة واحدة بس بعد الحفظ */
export function CredBox({ title, appUrl, username, password, until, phone, intro, onClose }) {
  const [done, copy] = useCopy();
  const msg = [intro, appUrl && `الرابط: ${appUrl}`, `اسم الدخول: ${username}`, password && `كلمة السر: ${password}`, until && `متاح لحد: ${day(until)}`].filter(Boolean).join("\n");
  return (
    <Modal title={title} onClose={onClose}>
      <div className="bg-stone-50 border border-stone-200 rounded-xl p-3 space-y-2 text-sm">
        {appUrl && <Row k="الرابط" v={appUrl} />}
        <Row k="اسم الدخول" v={username} />
        {password && <Row k="كلمة السر" v={password} />}
        {until && <Row k="متاح لحد" v={day(until)} />}
      </div>
      {password && <p className="text-xs text-brand-900 bg-brand-50 rounded-lg p-2 mt-2">كلمة السر دي مش هتظهر تاني. انسخها أو ابعتها دلوقتي.</p>}
      <div className="flex gap-2 mt-3 flex-wrap">
        <button className={btnP + " flex-1"} onClick={() => copy("all", msg)}>{done === "all" ? <Check size={18} /> : <Copy size={18} />}{done === "all" ? "اتنسخ" : "انسخ الرسالة"}</button>
        {phone && <a className={btnS + " flex-1 !bg-emerald-600 !text-white hover:!bg-emerald-700"} href={waLink(phone, msg)} target="_blank" rel="noopener noreferrer"><MessageCircle size={18} />ابعت واتساب</a>}
      </div>
    </Modal>
  );
  function Row({ k, v }) {
    return <div className="flex items-center gap-2"><span className="text-stone-500 w-20 shrink-0">{k}</span><b className="font-mono break-all flex-1" dir="ltr">{v}</b>
      <button className="text-stone-400 hover:text-stone-700" aria-label={"نسخ " + k} title="نسخ" onClick={() => copy(k, v)}>{done === k ? <Check size={15} /> : <Copy size={15} />}</button></div>;
  }
}

/* ---------------- يوزرات شركة ---------------- */
export function UsersManager({ c, s, secret, onChanged }) {
  const [edit, setEdit] = useState(null);
  const [cred, setCred] = useState(null);
  const [busy, setBusy] = useState("");
  const [msg, setMsg] = useState(null);
  const whName = Object.fromEntries((s.warehouses || []).map((w) => [w.id, w.name]));
  const save = async (p, after) => {
    setMsg(null);
    const d = await call(c, secret, "vendor_user_save", { p });
    const { savedId, ...st } = d; onChanged(st); after?.(savedId);
  };
  const toggle = async (u) => {
    if (u.active && !window.confirm(`توقّف ${u.name}؟ هيخرج من السيستم على كل الأجهزة فوراً.`)) return;
    setBusy("t" + u.id); setMsg(null);
    try { await save({ id: u.id, active: !u.active }); setMsg({ ok: true, t: u.active ? `اتوقف ${u.name}` : `اتشغل ${u.name}` }); }
    catch (e) { setMsg({ ok: false, t: e.message }); }
    setBusy("");
  };
  const resetPw = async (u) => {
    if (!window.confirm(`تعمل كلمة سر جديدة لـ ${u.name}؟ القديمة هتبطل، وهيخرج من كل الأجهزة.`)) return;
    const pw = genPass(); setBusy("p" + u.id); setMsg(null);
    try { await save({ id: u.id, password: pw }); setCred({ title: `كلمة السر الجديدة لـ ${u.name}`, username: u.username, password: pw, phone: u.phone, appUrl: c.appUrl, intro: `أهلاً ${u.name}، دي بيانات دخولك الجديدة على السيستم:` }); }
    catch (e) { setMsg({ ok: false, t: e.message }); }
    setBusy("");
  };
  return (
    <div className={card}>
      <div className="flex items-center gap-2 flex-wrap mb-3">
        <h3 className="font-bold flex items-center gap-2"><Users size={18} />المستخدمين ({nf(s.activeUsers)} شغال{s.license?.maxUsers ? ` من ${nf(s.license.maxUsers)}` : ""})</h3>
        <button className={btnP + " mr-auto !py-1.5 text-sm"} onClick={() => setEdit({})}><UserPlus size={16} />إضافة يوزر</button>
      </div>
      {msg && <div className={"text-sm rounded-lg p-2 mb-2 " + (msg.ok ? "bg-emerald-50 text-emerald-800" : "bg-rose-50 text-rose-800")}>{msg.t}</div>}
      <div className="overflow-x-auto"><table className="w-full text-sm">
        <thead><tr>{["الاسم", "اسم الدخول", "النوع", "آخر دخول", ""].map((h) => <th key={h} className="text-right font-semibold text-stone-600 bg-stone-50 px-3 py-2 whitespace-nowrap">{h}</th>)}</tr></thead>
        <tbody>{(s.users || []).map((u) => (
          <tr key={u.id} className={"border-t " + (u.active ? "" : "opacity-50")}>
            <td className="px-3 py-2">{u.name}{u.demoUntil && <span className="mr-1 text-[11px] bg-sky-100 text-sky-800 rounded-full px-2 py-0.5">ديمو لحد {day(u.demoUntil)}</span>}</td>
            <td className="px-3 py-2 font-mono text-xs" dir="ltr">{u.username}</td>
            <td className="px-3 py-2 whitespace-nowrap">{ROLE[u.role] || u.role}{u.role === "rep" && u.warehouseId && <span className="text-xs text-stone-500"> • {whName[u.warehouseId] || ""}</span>}</td>
            <td className="px-3 py-2 whitespace-nowrap">{ago(u.lastSignIn)}</td>
            <td className="px-3 py-2"><div className="flex gap-1 justify-end">
              <button className={btnS + " !p-1.5"} title="تعديل" aria-label={"تعديل " + u.name} onClick={() => setEdit(u)}><Pencil size={15} /></button>
              <button className={btnS + " !p-1.5"} title="كلمة سر جديدة" aria-label={"كلمة سر جديدة لـ " + u.name} disabled={!!busy} onClick={() => resetPw(u)}>{busy === "p" + u.id ? <Loader2 size={15} className="animate-spin" /> : <KeyRound size={15} />}</button>
              <button className={btnS + " !py-1 text-xs whitespace-nowrap"} disabled={!!busy} onClick={() => toggle(u)}>{busy === "t" + u.id ? <Loader2 size={14} className="animate-spin" /> : u.active ? "وقّفه" : "شغّله"}</button>
            </div></td>
          </tr>))}</tbody>
      </table></div>
      <p className="text-xs text-stone-500 mt-2">لازم يفضل أدمن واحد شغال على الأقل. الإيقاف وتغيير كلمة السر بيخرجوا اليوزر من كل الأجهزة فوراً.</p>
      {edit && <UserForm u={edit} warehouses={s.warehouses || []} onClose={() => setEdit(null)} onSave={async (p, pw) => {
        await save(p, () => {
          setEdit(null);
          if (pw) setCred({ title: edit.id ? `بيانات ${p.name || edit.name}` : "اتعمل اليوزر ✔", username: p.username || edit.username, password: pw, phone: p.phone, appUrl: c.appUrl,
            intro: `أهلاً ${p.name || edit.name}، دي بيانات دخولك على السيستم:` });
          else setMsg({ ok: true, t: "اتحفظ ✔" });
        });
      }} />}
      {cred && <CredBox {...cred} onClose={() => setCred(null)} />}
    </div>
  );
}

function UserForm({ u, warehouses, onSave, onClose }) {
  const isNew = !u.id;
  const [f, setF] = useState({ name: u.name || "", username: u.username || "", role: u.role || "rep", phone: u.phone || "", warehouseId: u.warehouseId || "", active: u.active !== false });
  const [pw, setPw] = useState(isNew ? genPass() : "");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const set = (k) => (e) => setF({ ...f, [k]: e.target.type === "checkbox" ? e.target.checked : e.target.value });
  const go = async () => {
    setBusy(true); setErr("");
    const p = { ...(isNew ? {} : { id: u.id }), name: f.name.trim(), username: f.username.trim().toLowerCase(), role: f.role, phone: f.phone.trim(),
      warehouseId: f.role === "rep" ? f.warehouseId : "", ...(isNew ? {} : { active: f.active }), ...(pw ? { password: pw } : {}) };
    try { await onSave(p, pw); } catch (e) { setErr(e.message); }
    setBusy(false);
  };
  return (
    <Modal title={isNew ? "إضافة يوزر" : `تعديل ${u.name}`} onClose={onClose}>
      <Field label="الاسم"><input className={inp} value={f.name} onChange={set("name")} autoFocus={isNew} /></Field>
      <Field label="اسم الدخول" hint="حروف إنجليزي صغيرة وأرقام، من غير مسافات"><input className={inp} dir="ltr" value={f.username} onChange={set("username")} /></Field>
      <Field label="النوع" hint={ROLES_HELP[f.role]}><select className={inp} value={f.role} onChange={set("role")}>{Object.entries(ROLE).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select></Field>
      {f.role === "rep" && warehouses.length > 0 && <Field label="مخزن المندوب"><select className={inp} value={f.warehouseId} onChange={set("warehouseId")}>
        <option value="">{warehouses.length > 1 ? "— اختار —" : warehouses[0].name}</option>{warehouses.map((w) => <option key={w.id} value={w.id}>{w.name}</option>)}</select></Field>}
      <Field label="رقم الموبايل" hint="عشان تبعتله بيانات الدخول واتساب"><input className={inp} dir="ltr" inputMode="tel" value={f.phone} onChange={set("phone")} /></Field>
      {isNew ? (
        <Field label="كلمة السر" hint="اتعملت لوحدها. تقدر تغيّرها"><div className="flex gap-2"><input className={inp + " font-mono"} dir="ltr" value={pw} onChange={(e) => setPw(e.target.value)} />
          <button type="button" className={btnS} onClick={() => setPw(genPass())}>جديدة</button></div></Field>
      ) : (
        <label className="flex items-center gap-2 text-sm mb-3"><input type="checkbox" checked={!!pw} onChange={(e) => setPw(e.target.checked ? genPass() : "")} />اعمل كلمة سر جديدة كمان</label>
      )}
      {!isNew && <label className="flex items-center gap-2 text-sm mb-3"><input type="checkbox" checked={f.active} onChange={set("active")} />الحساب شغال</label>}
      {err && <div className="mb-3 text-sm bg-rose-50 text-rose-800 rounded-lg p-2">{err}</div>}
      <button className={btnP + " w-full"} disabled={busy || !f.name.trim() || !f.username.trim() || (isNew && pw.length < 6)} onClick={go}>
        {busy ? <Loader2 size={18} className="animate-spin" /> : <Save size={18} />}{isNew ? "اعمل اليوزر" : "حفظ"}</button>
    </Modal>
  );
}

/* ---------------- الديمو ---------------- */
export function DemoView({ demos, stat, secrets, onStatus, onAskSecret, onAddDemo, canSetup }) {
  const [pick, setPick] = useState(demos[0]?.id || "");
  const c = demos.find((d) => d.id === pick) || demos[0];
  const s = c ? stat[c.id] : null;
  const [f, setF] = useState({ label: "", phone: "", days: 7 });
  const [busy, setBusy] = useState("");
  const [msg, setMsg] = useState(null);
  const [cred, setCred] = useState(null);
  if (!c) return (
    <div className={card + " space-y-3"}>
      <h2 className="font-bold text-lg flex items-center gap-2"><Sparkles size={20} className="text-brand-700" />الديمو</h2>
      <p className="text-sm text-stone-600 leading-7">الديمو بيشتغل على <b>شركة ديمو واحدة</b> عليها بيانات جاهزة. كل عميل محتمل بياخد يوزر أدمن مؤقت فيها، بيتقفل لوحده لما مدته تخلص.</p>
      <ol className="text-sm text-stone-700 list-decimal pr-5 space-y-1 leading-7">
        <li>اعمل مشروع Supabase جديد اسمه مثلاً <b>hacket-demo</b>، وموقع على Vercel ليه.</li>
        <li>جهّزه من «إعداد شركة جديدة» وشغّل عليه ملف البيانات التجريبية <span className="font-mono text-xs">demo/demo_activity.sql</span>.</li>
        <li>ضيفه هنا كشركة، وعلّم على «دي شركة ديمو».</li>
      </ol>
      {canSetup && <button className={btnP} onClick={onAddDemo}><Building2 size={18} />إعداد شركة الديمو</button>}
    </div>
  );
  const run = async (key, fn, args, okText) => {
    setBusy(key); setMsg(null);
    try { const d = await call(c, secrets[c.id], fn, args); onStatus(c.id, d.status || d); if (okText) setMsg({ ok: true, t: okText }); return d; }
    catch (e) { setMsg({ ok: false, t: e.message }); }
    finally { setBusy(""); }
  };
  const create = async () => {
    const pw = genPass();
    const d = await run("new", "vendor_demo_create", { p_label: f.label.trim(), p_phone: f.phone.trim(), p_days: Number(f.days), p_password: pw });
    if (d?.username) {
      setCred({ title: `ديمو ${f.label.trim()} جاهز`, appUrl: c.appUrl, username: d.username, password: pw, until: d.expiresAt, phone: f.phone.trim(),
        intro: `أهلاً ${f.label.trim()}، دي نسخة تجريبية من Hacket ERP عليها بيانات جاهزة. جرّب البيع والمخازن والحسابات براحتك:` });
      setF({ label: "", phone: "", days: 7 });
    }
  };
  const newPw = async (u) => {
    const pw = genPass();
    const d = await run("p" + u.id, "vendor_user_save", { p: { id: u.id, password: pw } });
    if (d) setCred({ title: `بيانات ديمو ${u.demoLabel}`, appUrl: c.appUrl, username: u.username, password: pw, until: u.demoUntil, phone: u.demoPhone,
      intro: `أهلاً ${u.demoLabel}، دي بيانات دخولك على النسخة التجريبية من Hacket ERP:` });
  };
  const list = (s?.users || []).filter((u) => u.demoUntil).sort((a, b) => new Date(b.demoUntil) - new Date(a.demoUntil));
  return (
    <div className="space-y-4">
      <div className="flex items-center gap-2 flex-wrap">
        <h2 className="font-bold text-lg flex items-center gap-2"><Sparkles size={20} className="text-brand-700" />الديمو</h2>
        {demos.length > 1 && <select className={inp + " !w-auto"} value={c.id} onChange={(e) => setPick(e.target.value)}>{demos.map((d) => <option key={d.id} value={d.id}>{d.name}</option>)}</select>}
        {c.appUrl && <a className="text-sm text-brand-800 underline mr-auto flex items-center gap-1" href={c.appUrl} target="_blank" rel="noopener noreferrer"><ExternalLink size={14} />افتح الديمو</a>}
      </div>
      {!secrets[c.id] ? <button className={btnS} onClick={() => onAskSecret(c)}><KeyRound size={16} />اكتب كلمة سر شركة الديمو</button> : !s?.license ? (
        s?.error ? <div className="text-sm bg-rose-50 text-rose-800 rounded-lg p-2">{s.error}</div> : <Loader2 className="animate-spin text-stone-400" />
      ) : <>
        {!c.appUrl && <div className="text-sm bg-brand-50 text-brand-900 rounded-lg p-2">حط «رابط موقع الشركة» لشركة الديمو عشان الرابط يتبعت مع البيانات.</div>}
        <div className={card}>
          <h3 className="font-bold mb-3">ديمو جديد</h3>
          <div className="grid sm:grid-cols-4 gap-x-3 items-end">
            <Field label="اسم العميل أو الشركة"><input className={inp} value={f.label} onChange={(e) => setF({ ...f, label: e.target.value })} placeholder="مثال: شركة النور" /></Field>
            <Field label="رقم الموبايل"><input className={inp} dir="ltr" inputMode="tel" value={f.phone} onChange={(e) => setF({ ...f, phone: e.target.value })} placeholder="01xxxxxxxxx" /></Field>
            <Field label="المدة"><select className={inp} value={f.days} onChange={(e) => setF({ ...f, days: e.target.value })}>{[3, 7, 14, 30].map((d) => <option key={d} value={d}>{d} أيام</option>)}</select></Field>
            <button className={btnP + " mb-3"} disabled={!!busy || !f.label.trim()} onClick={create}>{busy === "new" ? <Loader2 size={18} className="animate-spin" /> : <Play size={18} />}اعمل الديمو</button>
          </div>
          <p className="text-xs text-stone-500">بيتعمل يوزر أدمن في شركة الديمو، وبيتقفل لوحده لما المدة تخلص. كل العملاء المحتملين شغالين على نفس البيانات التجريبية.</p>
        </div>
        {msg && <div className={"text-sm rounded-lg p-2 " + (msg.ok ? "bg-emerald-50 text-emerald-800" : "bg-rose-50 text-rose-800")}>{msg.t}</div>}
        <div className={card}>
          <h3 className="font-bold mb-3">الديموهات ({nf(list.length)})</h3>
          {list.length === 0 ? <div className="text-sm text-stone-500">لسه مفيش ديمو</div> : (
            <div className="overflow-x-auto"><table className="w-full text-sm">
              <thead><tr>{["العميل", "اسم الدخول", "الحالة", "دخل؟", ""].map((h) => <th key={h} className="text-right font-semibold text-stone-600 bg-stone-50 px-3 py-2 whitespace-nowrap">{h}</th>)}</tr></thead>
              <tbody>{list.map((u) => { const left = daysTo(u.demoUntil); const live = u.active && left > 0; return (
                <tr key={u.id} className={"border-t " + (live ? "" : "opacity-60")}>
                  <td className="px-3 py-2"><div className="font-semibold">{u.demoLabel}</div>{u.demoPhone && <div className="text-xs text-stone-500" dir="ltr">{u.demoPhone}</div>}</td>
                  <td className="px-3 py-2 font-mono text-xs" dir="ltr">{u.username}</td>
                  <td className="px-3 py-2 whitespace-nowrap">{live ? <span className="text-emerald-700">باقي {nf(left)} يوم</span> : <span className="text-stone-500">خلص {day(u.demoUntil)}</span>}</td>
                  <td className="px-3 py-2 whitespace-nowrap">{u.lastSignIn ? ago(u.lastSignIn) : <span className="text-stone-400">لسه</span>}</td>
                  <td className="px-3 py-2"><div className="flex gap-1 justify-end flex-wrap">
                    <button className={btnS + " !py-1 text-xs"} disabled={!!busy} onClick={() => run("e" + u.id, "vendor_demo_extend", { p_user: u.id, p_days: 7 }, `اتمد ديمو ${u.demoLabel} 7 أيام`)}>{busy === "e" + u.id ? <Loader2 size={14} className="animate-spin" /> : <CalendarPlus size={14} />}+7 أيام</button>
                    <button className={btnS + " !p-1.5"} title="كلمة سر جديدة وابعتها" aria-label="كلمة سر جديدة" disabled={!!busy} onClick={() => newPw(u)}>{busy === "p" + u.id ? <Loader2 size={15} className="animate-spin" /> : <KeyRound size={15} />}</button>
                    {live && <button className={btnS + " !py-1 text-xs !text-rose-700"} disabled={!!busy} onClick={() => window.confirm(`تنهي ديمو ${u.demoLabel} دلوقتي؟`) && run("x" + u.id, "vendor_demo_extend", { p_user: u.id, p_days: 0 }, `اتقفل ديمو ${u.demoLabel}`)}><Ban size={14} />إنهاء</button>}
                  </div></td>
                </tr>); })}</tbody>
            </table></div>)}
        </div>
      </>}
      {cred && <CredBox {...cred} onClose={() => setCred(null)} />}
    </div>
  );
}

/* ---------------- فريق hacket ---------------- */
const TEAM_ROLES = {
  owner: ["صاحب الحساب", "كل حاجة + إدارة الفريق"],
  admin: ["أدمن", "كل حاجة ماعدا إدارة الفريق"],
  support: ["دعم فني", "يشوف الشركات، يدخل كأدمن، ويدير يوزراتهم. مايعدّلش الاشتراك ولا الدفعات"],
  sales: ["مبيعات", "الديمو وطلبات التواصل بس"],
};
export const teamRoleName = (r) => TEAM_ROLES[r]?.[0] || r;
export function TeamView() {
  const [rows, setRows] = useState(null);
  const [err, setErr] = useState("");
  const [edit, setEdit] = useState(null);
  const [cred, setCred] = useState(null);
  const load = useCallback(async () => {
    const { data, error } = await hub.rpc("vendor_team");
    if (error) setErr(/vendor_team/.test(error.message) ? "الفريق محتاج تشغّل ملف vendor_team.sql في مشروعك" : error.message); else setRows(data || []);
  }, []);
  useEffect(() => { load(); }, [load]);
  const remove = async (m) => {
    if (!window.confirm(`تشيل ${m.name || m.email} من الفريق؟ مش هيقدر يدخل اللوحة تاني.`)) return;
    const { data, error } = await hub.rpc("vendor_team_remove", { p_user: m.id });
    if (error) setErr(error.message); else setRows(data);
  };
  return (
    <div className="space-y-4">
      <div className="flex items-center gap-2"><h2 className="font-bold text-lg flex items-center gap-2"><ShieldCheck size={20} className="text-brand-700" />فريق hacket</h2>
        <button className={btnP + " mr-auto"} onClick={() => setEdit({})}><UserPlus size={18} />إضافة عضو</button></div>
      {err && <div className="text-sm bg-rose-50 text-rose-800 rounded-lg p-2">{err}</div>}
      <div className={card}>
        {rows === null ? <Loader2 className="animate-spin text-stone-400" /> : (
          <div className="overflow-x-auto"><table className="w-full text-sm">
            <thead><tr>{["الاسم", "الإيميل", "الصلاحية", "آخر دخول", ""].map((h) => <th key={h} className="text-right font-semibold text-stone-600 bg-stone-50 px-3 py-2 whitespace-nowrap">{h}</th>)}</tr></thead>
            <tbody>{rows.map((m) => (
              <tr key={m.id} className="border-t">
                <td className="px-3 py-2">{m.name || "—"}{m.me && <span className="text-xs text-stone-500"> (إنت)</span>}</td>
                <td className="px-3 py-2 text-xs" dir="ltr">{m.email}</td>
                <td className="px-3 py-2 whitespace-nowrap">{teamRoleName(m.role)}</td>
                <td className="px-3 py-2 whitespace-nowrap">{ago(m.lastSignIn)}</td>
                <td className="px-3 py-2"><div className="flex gap-1 justify-end">
                  <button className={btnS + " !p-1.5"} title="تعديل" aria-label={"تعديل " + (m.name || m.email)} onClick={() => setEdit(m)}><Pencil size={15} /></button>
                  {!m.me && <button className={btnS + " !p-1.5 !text-rose-700"} title="شيله من الفريق" aria-label={"شيل " + (m.name || m.email)} onClick={() => remove(m)}><Trash2 size={15} /></button>}
                </div></td>
              </tr>))}</tbody>
          </table></div>)}
      </div>
      <div className={card + " text-sm text-stone-600 space-y-1"}>{Object.entries(TEAM_ROLES).map(([k, [n, d]]) => <div key={k}><b>{n}:</b> {d}</div>)}</div>
      {edit && <TeamForm m={edit} onClose={() => setEdit(null)} onSaved={(data, pw, email) => { setRows(data); setEdit(null); if (pw) setCred({ title: "بيانات دخول لوحة hacket", appUrl: window.location.origin, username: email, password: pw, intro: "دي بيانات دخولك على لوحة hacket:" }); }} />}
      {cred && <CredBox {...cred} onClose={() => setCred(null)} />}
    </div>
  );
}
function TeamForm({ m, onSaved, onClose }) {
  const isNew = !m.id;
  const [f, setF] = useState({ email: m.email || "", name: m.name || "", role: m.role || "support" });
  const [pw, setPw] = useState(isNew ? genPass(12) : "");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const go = async () => {
    setBusy(true); setErr("");
    const { data, error } = await hub.rpc("vendor_team_save", { p_email: f.email.trim(), p_name: f.name.trim(), p_role: f.role, p_password: pw });
    if (error) setErr(error.message); else onSaved(data, pw, f.email.trim().toLowerCase());
    setBusy(false);
  };
  return (
    <Modal title={isNew ? "إضافة عضو للفريق" : `تعديل ${m.name || m.email}`} onClose={onClose}>
      <Field label="الإيميل"><input className={inp} dir="ltr" type="email" value={f.email} disabled={!isNew} onChange={(e) => setF({ ...f, email: e.target.value })} /></Field>
      <Field label="الاسم"><input className={inp} value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} /></Field>
      <Field label="الصلاحية" hint={TEAM_ROLES[f.role][1]}><select className={inp} value={f.role} onChange={(e) => setF({ ...f, role: e.target.value })}>{Object.entries(TEAM_ROLES).map(([k, [n]]) => <option key={k} value={k}>{n}</option>)}</select></Field>
      {isNew ? (
        <Field label="كلمة السر" hint="10 حروف على الأقل"><div className="flex gap-2"><input className={inp + " font-mono"} dir="ltr" value={pw} onChange={(e) => setPw(e.target.value)} /><button type="button" className={btnS} onClick={() => setPw(genPass(12))}>جديدة</button></div></Field>
      ) : <label className="flex items-center gap-2 text-sm mb-3"><input type="checkbox" checked={!!pw} onChange={(e) => setPw(e.target.checked ? genPass(12) : "")} />اعمل كلمة سر جديدة كمان</label>}
      {err && <div className="mb-3 text-sm bg-rose-50 text-rose-800 rounded-lg p-2">{err}</div>}
      <button className={btnP + " w-full"} disabled={busy || !f.email.trim() || (isNew && pw.length < 10)} onClick={go}>{busy ? <Loader2 size={18} className="animate-spin" /> : <Save size={18} />}حفظ</button>
    </Modal>
  );
}

/* ---------------- إعداد شركة جديدة ---------------- */
export function SetupGuide({ demo, onClose, onReady }) {
  const [secret] = useState(() => genPass(20));
  const [adminPw] = useState(() => genPass(10));
  const [sqlState, setSqlState] = useState("");
  const [done, copy] = useCopy();
  const copySql = async () => {
    setSqlState("loading");
    try {
      const { default: schema } = await import("../supabase/schema.sql?raw");
      const tail = `\n\n-- ===== إعداد الشركة الجديدة (اتعمل من لوحة hacket) =====
select public.vendor_set_secret('${secret}');
update auth.users set encrypted_password = extensions.crypt('${adminPw}', extensions.gen_salt('bf')), updated_at = now() where email = 'admin@coffee.local';
delete from public.profiles where username in ('rep1', 'rep2', 'rep3');
delete from auth.users where email in ('rep1@coffee.local', 'rep2@coffee.local', 'rep3@coffee.local');
update public.license set plan = 'trial', trial_until = now() + interval '14 days', updated_at = now() where id = 1;
`;
      await copy("sql", schema + tail); setSqlState("ok");
    } catch (e) { setSqlState(""); alert("مقدرتش أنسخ: " + e.message); }
  };
  const Step = ({ n, title, children }) => <div className="flex gap-3"><div className="w-7 h-7 shrink-0 rounded-full bg-brand-700 text-white text-sm font-bold flex items-center justify-center">{n}</div><div className="flex-1 pb-4"><div className="font-semibold mb-1">{title}</div><div className="text-sm text-stone-600 leading-7">{children}</div></div></div>;
  return (
    <Modal wide title={demo ? "إعداد شركة الديمو" : "إعداد شركة جديدة"} onClose={onClose}>
      <Step n={1} title="اعمل مشروع Supabase جديد">من <a className="underline" href="https://supabase.com/dashboard/new" target="_blank" rel="noopener noreferrer">supabase.com/dashboard/new</a>. سمّيه باسم الشركة{demo ? " (مثلاً hacket-demo)" : ""}، والمنطقة الأقرب: Frankfurt (eu-central-1).</Step>
      <Step n={2} title="شغّل ملف الإعداد">
        <button className={btnP + " mb-2"} onClick={copySql} disabled={sqlState === "loading"}>{sqlState === "loading" ? <Loader2 size={18} className="animate-spin" /> : done === "sql" ? <Check size={18} /> : <Database size={18} />}{done === "sql" ? "اتنسخ" : "انسخ SQL الإعداد"}</button>
        <div>في المشروع الجديد: SQL Editor ← New query ← الصق ← Run. الملف ده فيه السيستم كله، وكلمة سر المزوّد، وكلمة سر الأدمن، وتجربة 14 يوم. الملف فيه كلمات السر، فماتبعتهوش لحد.</div>
        {demo && <div className="mt-1">بعده شغّل <span className="font-mono text-xs">supabase/demo/demo_activity.sql</span> عشان يتملى بيانات تجريبية.</div>}
      </Step>
      <Step n={3} title="اعمل الموقع على Vercel">Add New ← Project ← اختار الريبو. وفي Environment Variables حط <span className="font-mono text-xs" dir="ltr">VITE_SUPABASE_URL</span> و <span className="font-mono text-xs" dir="ltr">VITE_SUPABASE_ANON_KEY</span> من Supabase ← Project Settings ← API. ماتحطش <span className="font-mono text-xs">VITE_VENDOR_CONSOLE</span> ولا <span className="font-mono text-xs">VITE_LANDING</span>.</Step>
      <Step n={4} title="ضيف الشركة هنا">
        <div className="bg-stone-50 border rounded-lg p-2 space-y-1 mb-2">
          <div className="flex items-center gap-2"><span className="w-32 shrink-0">كلمة سر المزوّد</span><b className="font-mono text-xs break-all flex-1" dir="ltr">{secret}</b><button aria-label="نسخ" onClick={() => copy("sec", secret)}>{done === "sec" ? <Check size={15} /> : <Copy size={15} />}</button></div>
          <div className="flex items-center gap-2"><span className="w-32 shrink-0">دخول الأدمن</span><b className="font-mono text-xs flex-1" dir="ltr">admin / {adminPw}</b><button aria-label="نسخ" onClick={() => copy("adm", `admin / ${adminPw}`)}>{done === "adm" ? <Check size={15} /> : <Copy size={15} />}</button></div>
        </div>
        احفظ كلمة سر الأدمن عشان تبعتها للشركة. وبعدها اضغط تحت وكمّل رابط المشروع والمفتاح العام ورابط الموقع.
      </Step>
      <button className={btnP + " w-full"} onClick={() => onReady({ secret, isDemo: !!demo })}><Building2 size={18} />كمّل بيانات الشركة</button>
    </Modal>
  );
}
