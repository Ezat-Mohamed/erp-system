// «اسأل، والسيستم يجاوب»: أرقام الشركة التجريبية من تقارير السيستم
import { useState } from "react";

const T = '#0B7A70', E = '#EE4B23', f = (x) => x.toLocaleString('en-US');
const chip = (on) => ({ on, bg: on ? '#0A1719' : '#fff', fg: on ? '#fff' : '#0A1719', bd: on ? '#0A1719' : '#6F8684' });

export default function AskData() {
  const [picked, setPicked] = useState(0);
  const [van, setVan] = useState(0);
  const [tbl, setTbl] = useState(false);
  const [rep, ...load] = [['كريم عادل', [12, 9], [8, 6], [19, 0], [9, 12], [17, 20], [7, 2]], ['محمود سعيد', [12, 17], [6, 1], [8, 10], [12, 19], [16, 19], [14, 13]]][van];
  const items = ['شاي', 'سكر', 'زيت', 'مكرونة', 'عصير', 'بسكويت'], sum = load.reduce((a, x) => a + x[0], 0);
  const low = load.reduce((m, x, i) => (x[0] < load[m][0] ? i : m), 0);
  const Q = [
    { k: 'days', t: 'بعت كام كل يوم؟', big: '43,838', what: 'أعلى يوم مبيعات: التلات 10/11', say: 'من 17 فاتورة. والنهارده لحد الساعة 2:35 وصلت 41,280 واليوم لسه ماخلصش.', c1: 'اليوم', c2: 'المبيعات (ج.م)', c3: 'التفاصيل', hi: 2,
      rows: [['الأحد 8/11', 37564, '16 فاتورة، 111 باكتة'], ['الاتنين 9/11', 36026, '14 فاتورة، 106 باكتة'], ['التلات 10/11', 43838, '17 فاتورة، 129 باكتة'], ['الأربع 11/11', 42025, '18 فاتورة، 141 باكتة'], ['الخميس 12/11', 42505, '15 فاتورة، 130 باكتة'], ['السبت 14/11', 41280, '15 فاتورة، 126 باكتة']] },
    { k: 'cust', t: 'مين أكبر عملائي؟', big: '30,214', what: 'بقالة الفردوس، في 10 فواتير', say: 'أكبر عميل من 36 عميل اشتروا الشهر ده. تعرف تحافظ على مين، وتزوّد مع مين.', c1: 'العميل', c2: 'المشتريات (ج.م)', c3: 'الفواتير', hi: 0,
      rows: [['بقالة الفردوس', 30214, '10 فواتير'], ['ماركت الزهراء 2', 27171, '9 فواتير'], ['بقالة الفردوس 2', 22757, '8 فواتير'], ['ماركت البركة 2', 22672, '7 فواتير'], ['سوبر ماركت الهدى', 22489, '6 فواتير'], ['بقالة الندى 2', 21293, '8 فواتير'], ['سوبر ماركت السلام', 20250, '8 فواتير']] },
    { k: 'target', t: 'مين عدّى تارجت النهارده؟', big: '3 من 3', what: 'كلهم عدّوا تارجت اليوم', say: 'سامح باع أكتر من 3 أضعاف تارجته اليومي، ومحمود صاحب أعلى مبيعات النهارده بـ 15,863.', c1: 'المندوب', c2: 'مبيعات النهارده (ج.م)', c3: 'من التارجت', hi: -1,
      rows: [['محمود سعيد', 15863, '\u200e275%\u200e من 5,769', 5769], ['سامح فؤاد', 14976, '\u200e324.5%\u200e من 4,615', 4615], ['كريم عادل', 10441, '\u200e150.8%\u200e من 6,923', 6923]] },
    { k: 'van' + van, t: 'إيه اللي فاضل في العربيات؟', big: f(sum), what: 'كرتونة كاملة مع ' + rep, say: 'أقل صنف معاه ' + items[low] + '، ' + load[low][0] + ' كراتين بس. يطلب تحميل من الموبايل قبل ما يخلص.', c1: 'الصنف', c2: 'كراتين', c3: 'علب زيادة', hi: low,
      rows: items.map((l, i) => [l, load[i][0], load[i][1] ? '+ ' + load[i][1] + ' علبة' : 'من غير علب مفتوحة']) },
  ];
  const cur = Q[picked], isTarget = picked === 2, isVan = picked === 3;
  const max = isVan ? 20 : Math.max(...cur.rows.map((r) => r[1])) * (picked === 0 ? 1.12 : 1);
  const rows = cur.rows.map((r, i) => ({ l: r[0], txt: f(r[1]), sub: r[2], h: (r[1] / max * 86).toFixed(1) + '%', w: (r[1] / max * 100).toFixed(1) + '%', c: i === cur.hi ? E : T, tg: !!r[3], tw: r[3] ? (r[3] / max * 100).toFixed(1) + '%' : '0%' }));
  const qs = Q.map((q, i) => ({ t: q.t, ...chip(i === picked), pick: () => setPicked(i) }));
  const vans = ['كريم عادل', 'محمود سعيد'].map((t, i) => ({ t, ...chip(i === van), pick: () => setVan(i) }));
  const showCols = !tbl && picked === 0, showBars = !tbl && picked > 0, gap = isTarget ? '40px' : '18px', barH = isTarget ? '30px' : '18px';
  return (
    <>
      <div role="group" aria-label="اختار سؤال" className="qsg" style={{ display: "flex", flexWrap: "wrap", gap: "10px", marginBottom: "28px" }}>
        {qs.map((q, i) => <button key={i} type="button" className="q d" aria-pressed={q.on} onClick={q.pick} style={{ minHeight: "52px", padding: "0 22px", borderRadius: "14px", border: `1.5px solid ${q.bd}`, background: q.bg, color: q.fg, fontSize: "16px", fontWeight: 600, cursor: "pointer" }}>{q.t}</button>)}
      </div>
      <div className="two" style={{ display: "grid", gridTemplateColumns: "minmax(0,.8fr) minmax(0,1.6fr)", gap: "0", background: "#fff", borderRadius: "28px", overflow: "hidden", boxShadow: "0 30px 70px rgba(10,47,45,.10)" }}>
        <div key={cur.k} className="ans pad" style={{ padding: "36px", boxSizing: "border-box", display: "flex", flexDirection: "column" }}>
          <div className="d" style={{ fontSize: "clamp(44px,5.2vw,72px)", lineHeight: "1.15", fontWeight: 800, color: "#0A1719" }}>{cur.big}</div>
          <div className="d" style={{ fontSize: "19px", fontWeight: 600, lineHeight: "1.6", margin: "10px 0 14px" }}>{cur.what}</div>
          <p style={{ margin: "0 0 26px", fontSize: "17px", lineHeight: "1.85", color: "#3F5452" }}>{cur.say}</p>
          {isVan && <><div role="group" aria-label="اختار العربية" style={{ display: "flex", gap: "8px", marginBottom: "22px" }}>
              {vans.map((v, i) => <button key={i} type="button" className="q" aria-pressed={v.on} onClick={v.pick} style={{ minHeight: "44px", padding: "0 16px", borderRadius: "12px", border: `1.5px solid ${v.bd}`, background: v.bg, color: v.fg, font: "inherit", fontSize: "15px", cursor: "pointer" }}>{v.t}</button>)}</div></>}
        <button type="button" className="q" aria-pressed={tbl} onClick={() => setTbl(!tbl)} style={{ marginTop: "auto", alignSelf: "flex-start", minHeight: "44px", padding: "0", border: "0", background: "none", color: "#0B7A70", font: "inherit", fontSize: "16px", fontWeight: 600, textDecoration: "underline", textUnderlineOffset: "5px", cursor: "pointer" }}>{tbl ? "ارجع للرسم" : "شوفها جدول"}</button>
      </div>
      <div className="pad cht" style={{ padding: "36px", boxSizing: "border-box", minHeight: "460px", display: "flex", flexDirection: "column", justifyContent: "center", minWidth: "0" }}>
        {showCols && <>
          <div style={{ display: "flex", gap: "clamp(8px,1.6vw,18px)", alignItems: "flex-end", height: "var(--ch,360px)", borderBottom: "1.5px solid #6F8684" }}>
            {rows.map((r, i) => <div key={i} className="colm" tabIndex={0} style={{ flex: 1, minWidth: "0", height: "100%", display: "flex", flexDirection: "column", justifyContent: "flex-end", alignItems: "center", position: "relative" }}>
              <div className="tip" style={{ position: "absolute", top: "0", zIndex: 2, background: "#0A1719", color: "#fff", fontSize: "14px", lineHeight: "1.6", padding: "8px 12px", borderRadius: "10px", whiteSpace: "nowrap" }}>{r.sub}</div>
              <div className="d n" style={{ fontSize: "clamp(12px,1.35vw,17px)", fontWeight: 700, marginBottom: "8px" }}>{r.txt}</div>
              <div className="fill" style={{ width: "100%", maxWidth: "76px", height: r.h, background: r.c, borderRadius: "6px 6px 0 0" }}></div></div>)}
          </div>
          <div style={{ display: "flex", gap: "clamp(8px,1.6vw,18px)", paddingTop: "12px" }}>{rows.map((r, i) => <div key={i} style={{ flex: 1, minWidth: "0", textAlign: "center", fontSize: "clamp(12px,1.1vw,15px)", lineHeight: "1.5", color: "#35494B" }}>{r.l}</div>)}</div>
        </>}
      {showBars && <>
        <div style={{ display: "flex", flexDirection: "column", gap: gap }}>
          {rows.map((r, i) => <div key={i} className="row">
            <div style={{ display: "flex", justifyContent: "space-between", gap: "12px", alignItems: "baseline", marginBottom: "7px" }}><span style={{ fontSize: "16px", fontWeight: 500 }}>{r.l} <span style={{ color: "#3F5452", fontWeight: 400, fontSize: "14px" }}>{r.sub}</span></span><span className="d n" style={{ fontSize: "17px", fontWeight: 700, whiteSpace: "nowrap" }}>{r.txt}</span></div>
            <div style={{ position: "relative", height: barH, background: "#E4EEEC", borderRadius: "5px" }}><div className="fill" style={{ position: "absolute", insetBlock: "0", insetInlineStart: "0", width: r.w, background: r.c, borderRadius: "5px" }}></div>{r.tg && <div className="fill" style={{ position: "absolute", top: "-6px", bottom: "-6px", insetInlineStart: r.tw, width: "3px", background: "#0A1719" }}></div>}</div>
          </div>)}
        </div>
        {isTarget && <p style={{ margin: "26px 0 0", fontSize: "15px", color: "#3F5452", display: "flex", alignItems: "center", gap: "10px" }}><span aria-hidden="true" style={{ width: "3px", height: "20px", background: "#0A1719" }}></span>الخط الأسود هو تارجت اليوم</p>}
      </>}
    {tbl && <>
      <div style={{ overflowX: "auto" }}><table style={{ width: "100%", borderCollapse: "collapse", fontSize: "16px" }}><thead><tr><th scope="col" style={{ textAlign: "start", padding: "12px 8px", borderBottom: "1.5px solid #6F8684", fontWeight: 600 }}>{cur.c1}</th><th scope="col" style={{ textAlign: "start", padding: "12px 8px", borderBottom: "1.5px solid #6F8684", fontWeight: 600 }}>{cur.c2}</th><th scope="col" style={{ textAlign: "start", padding: "12px 8px", borderBottom: "1.5px solid #6F8684", fontWeight: 600 }}>{cur.c3}</th></tr></thead><tbody>
            {rows.map((r, i) => <tr key={i}><td style={{ padding: "12px 8px", borderBottom: "1px solid #DCE5E3" }}>{r.l}</td><td className="n" style={{ padding: "12px 8px", borderBottom: "1px solid #DCE5E3", fontWeight: 600 }}>{r.txt}</td><td className="n" style={{ padding: "12px 8px", borderBottom: "1px solid #DCE5E3", color: "#3F5452" }}>{r.sub}</td></tr>)}
      </tbody></table></div>
    </>}
</div>
</div>
    </>
  );
}
