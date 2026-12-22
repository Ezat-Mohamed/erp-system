// فورم طلب التجربة: بيوصل لصندوق طلبات التواصل في لوحة المزوّد (submit_lead)
import { useMemo, useState } from "react";
import { supabase } from "../supabase.js";
import { REPS_OPTIONS } from "../landingDefaults.js";
import { waLink } from "./waLink.js";

const FAILED = "الطلب ما اتبعتش. جرّب تاني، أو كلمنا واتساب.";

export default function LeadForm({ c, preview }) {
  const [f, setF] = useState({ name: "", company: "", phone: "", reps: "", website: "" });
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const [done, setDone] = useState(false);
  const set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  const source = useMemo(() => { try { const q = new URLSearchParams(window.location.search); return [q.get("utm_source"), q.get("utm_campaign")].filter(Boolean).join(" / ") || (document.referrer ? new URL(document.referrer).hostname : ""); } catch { return ""; } }, []);
  const submit = async (e) => {
    e.preventDefault(); setErr("");
    if (preview) return setErr("دي معاينة بس، فالطلب مش هيتبعت.");
    if (f.name.trim().length < 2) return setErr("اكتب اسمك.");
    if (!/^\+?[0-9]{8,15}$/.test(f.phone.replace(/[^0-9+]/g, ""))) return setErr("اكتب رقم موبايل صحيح عشان نعرف نكلّمك.");
    setBusy(true);
    const { error } = supabase ? await supabase.rpc("submit_lead", { p: { ...f, source } }) : { error: { message: "" } };
    setBusy(false);
    // رسايل قاعدة البيانات بالعربي بتظهر زي ما هي، وأي خطأ تقني بيظهر بداله كلام مفهوم
    if (error) return setErr(/[\u0600-\u06FF]/.test(error.message || "") ? error.message : FAILED);
    try { window.fbq?.("track", "Lead"); window.gtag?.("event", "generate_lead"); } catch {}
    setDone(true);
  };
  const wa = waLink(c.whatsapp || c.phone, `أهلاً، أنا ${f.name} وبعتلكم طلب من الموقع`);
  if (done) return (
    <div role="status" className="frm" style={{ background: "#11272A", borderRadius: "26px", padding: "48px 30px", display: "grid", justifyItems: "center", gap: "24px", textAlign: "center" }}>
      <svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="#7FCDC0" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round" style={{ width: "56px", height: "56px" }}><circle cx="12" cy="12" r="10" /><path d="m8 12 3 3 5-6" /></svg>
      <div className="d" style={{ fontSize: "24px", fontWeight: 700, lineHeight: "1.6" }}>{c.contact.thanks}</div>
      {wa && <a href={wa} target="_blank" rel="noopener noreferrer" className="d btn" style={{ background: "#7FCDC0", color: "#0A1719", textDecoration: "none", fontWeight: 700, fontSize: "17px", padding: "0 26px", borderRadius: "14px", minHeight: "56px", display: "inline-flex", alignItems: "center" }}>مستعجل؟ كلمنا واتساب</a>}
    </div>);
  return (
    <form className="frm" onSubmit={submit} noValidate style={{ background: "#11272A", borderRadius: "26px", padding: "30px", display: "grid", gridTemplateColumns: "repeat(2,minmax(0,1fr))", gap: "18px" }}>
      <label style={{ display: "grid", gap: "8px", fontSize: "15px" }}>الاسم<input className="fld" type="text" name="name" autoComplete="name" value={f.name} onChange={set("name")} required /></label>
      <label style={{ display: "grid", gap: "8px", fontSize: "15px" }}>رقم الموبايل<input className="fld" type="tel" name="tel" inputMode="tel" autoComplete="tel" dir="ltr" value={f.phone} onChange={set("phone")} required style={{ textAlign: "right" }} /></label>
      <label style={{ gridColumn: "1 / -1", display: "grid", gap: "8px", fontSize: "15px" }}>اسم الشركة<input className="fld" type="text" name="org" autoComplete="organization" value={f.company} onChange={set("company")} /></label>
      <div role="group" aria-label="عندك كام مندوب؟" style={{ gridColumn: "1 / -1" }}><div style={{ fontSize: "15px", marginBottom: "10px" }}>عندك كام مندوب؟</div><div className="chips" style={{ display: "flex", gap: "8px", flexWrap: "wrap" }}>
          {REPS_OPTIONS.map((o) => { const on = f.reps === o; return <button key={o} type="button" className="q" aria-pressed={on} onClick={() => setF({ ...f, reps: on ? "" : o })} style={{ minHeight: "46px", padding: "0 18px", border: `1.5px solid ${on ? "#7FCDC0" : "#7F9694"}`, background: on ? "#7FCDC0" : "transparent", color: on ? "#0A1719" : "#fff", borderRadius: "12px", font: "inherit", cursor: "pointer" }}>{o.replace("-", "–")}</button>; })}
      </div></div>
      <input type="text" name="website" value={f.website} onChange={set("website")} tabIndex={-1} autoComplete="off" aria-hidden="true" style={{ display: "none" }} />
      <button type="submit" disabled={busy} className="d btn" style={{ gridColumn: "1 / -1", minHeight: "58px", background: "#7FCDC0", color: "#0A1719", border: "0", borderRadius: "14px", fontSize: "18px", fontWeight: 700, cursor: "pointer", opacity: busy ? 0.7 : 1 }}>{busy ? "بنبعت طلبك..." : "اطلب التجربة وعرض السعر"}</button>
      <p role="status" style={{ gridColumn: "1 / -1", margin: "0", fontSize: "15px", lineHeight: "1.7", color: err ? "#FFB4A3" : "#C2D1CE", textAlign: "center" }}>{err || "بنستخدم بياناتك عشان نكلّمك بس."}</p>
    </form>
  );
}
