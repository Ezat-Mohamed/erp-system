/* =====================================================================
   صورة الفاتورة + المشاركة والتحميل وإرسال واتساب
   ===================================================================== */
// بيتظبطوا من إعدادات الشركة (setInvoiceConfig)
let BRAND = "Hacket ERP";
let SACHETS = 50;
let INFO = { phone: "", address: "", footer: "شكراً لتعاملكم معنا", logo: "" };
let PNAMES = {};
export function setInvoiceConfig({ brand, packSize, products } = {}) {
  if (brand?.name) BRAND = brand.name;
  if (brand) INFO = { phone: brand.phone || "", address: brand.address || "", footer: brand.footer || "", logo: brand.logo || "" };
  if (packSize > 0) SACHETS = packSize;
  if (products) PNAMES = products;
}
const PI = (pid) => { const v = PNAMES[pid]; return typeof v === "object" && v ? v : { name: v, pieces: SACHETS, unit: "باكتة", piece: "ظرف" }; };
const fullName = (x) => PI(x.pid).name || x.name;
const KIND = { tasting: "تذوق", gift: "هدية", offer: "عرض" };
// كمية بالقطع → «3 كيلو + 50 ظرف»
function fq(pieces, pid) {
  const { pieces: per = SACHETS, unit = "باكتة", piece = "ظرف" } = PI(pid);
  const a = Math.round(Number(pieces) || 0), u = Math.floor(a / (per || 1)), r = a % (per || 1);
  if (per <= 1 || !r) return `${nf(per <= 1 ? a : u)} ${unit}`;
  if (!u) return `${nf(r)} ${piece}`;
  return `${nf(u)} ${unit} + ${nf(r)} ${piece}`;
}
const isSale = (x) => (x.kind || "sale") === "sale";
const grossOf = (inv) => (inv.gross != null ? Number(inv.gross) : Number(inv.total));
const nf = (n, d = 0) => Number(n || 0).toLocaleString("ar-EG-u-nu-latn", { maximumFractionDigits: d, minimumFractionDigits: 0 });
const money = (n) => nf(n, 2) + " ج.م";
const dt = (iso) => new Date(iso).toLocaleString("ar-EG-u-nu-latn", { dateStyle: "medium", timeStyle: "short" });

// الدفع: كاش / آجل / جزئي + رصيد العميل بعد الفاتورة
const hasPay = (inv) => inv && !inv.preAcc && inv.paid != null;
function payLines(inv) {
  if (!hasPay(inv)) return [];
  const used = Number(inv.creditUsed) || 0; // رصيد كان للعميل (مرتجع أو دفع زيادة) واتخصم من الفاتورة
  const rest = Number(inv.total) - Number(inv.paid) - used;
  const out = used > 0.005 ? [`اتخصم من رصيدك: ${money(used)}`] : [];
  if (rest > 0.005) out.push(`المدفوع: ${money(inv.paid)}`, `الباقي (آجل): ${money(rest)}`);
  else out.push(Number(inv.paid) > 0.005 ? `المدفوع كاش: ${money(inv.paid)} ✔` : "مدفوعة ✔");
  if (inv.balance != null) out.push(Math.abs(inv.balance) < 0.005 ? "رصيد حسابك: مسدد" : `رصيد حسابك بعد الفاتورة: ${money(Math.abs(inv.balance))} ${inv.balance > 0 ? "عليك" : "لك"}`);
  return out;
}
export const invoiceFileName = (inv) => `فاتورة-${inv.no}.png`;
const bonusTotal = (inv) => (inv.items || []).reduce((s, x) => s + (Number(x.bonus) || 0), 0);

/* نص الفاتورة (للواتساب والمشاركة) */
export function invoiceText(inv, cust) {
  const lines = [
    `*${BRAND}*`,
    `فاتورة رقم: ${inv.no}`,
    `التاريخ: ${dt(inv.date)}`,
    `العميل: ${inv.customerName}${cust?.code ? ` (${cust.code})` : ""}`,
    "",
    ...inv.items.filter((x) => isSale(x) && x.qty > 0).map((x) => `• ${x.name}: ${nf(x.qty, 3)} ${PI(x.pid).unit} × ${money(x.price)} = ${money(x.qty * x.price)}`),
    ...(bonusTotal(inv) ? [`🎁 مجاناً: ${inv.items.filter((x) => x.bonus > 0).map((x) => `${fq(x.bonus, x.pid)} ${x.name}${isSale(x) ? " (بونص)" : ` (${KIND[x.kind]}${x.offer ? `: ${x.offer}` : ""})`}`).join(" + ")}`] : []),
    "",
    ...(Number(inv.discount) > 0 ? [`الإجمالي قبل الخصم: ${money(grossOf(inv))}`, ...(inv.discounts || []).map((d) => `${d.name}: −${money(d.amount)}`)] : []),
    `*الإجمالي: ${money(inv.total)}*`,
    ...payLines(inv),
    `المندوب: ${inv.repName || ""}`,
    ...(INFO.phone ? [`للتواصل: ${INFO.phone}`] : []),
    ...(INFO.footer ? [INFO.footer] : []),
  ];
  return lines.join("\n");
}

/* رقم واتساب مصري: 010xxxxxxxx → 2010xxxxxxxx */
export function waNumber(phone) {
  if (!phone) return null;
  const first = String(phone).split(/[\/،,]/)[0].replace(/\D/g, "");
  if (/^01\d{9}$/.test(first)) return "2" + first;
  if (/^201\d{9}$/.test(first)) return first;
  return null;
}
export function waLink(inv, cust) {
  const n = waNumber(cust?.phone);
  return n ? `https://wa.me/${n}?text=${encodeURIComponent(invoiceText(inv, cust))}` : null;
}

/* اللوجو: ارفع صورة باسم logo.png جوه فولدر public وهتظهر تلقائياً */
export const LOGO_URL = "/logo.png";
const logoCache = {};
function loadOne(src) {
  return new Promise((res) => {
    const img = new Image();
    if (/^https?:/.test(src)) img.crossOrigin = "anonymous"; // عشان الصورة تترسم على الفاتورة
    img.onload = () => res(img.naturalWidth ? img : null);
    img.onerror = () => res(null);
    img.src = src;
  });
}
function loadLogo() {
  const src = INFO.logo || LOGO_URL;
  if (!logoCache[src]) logoCache[src] = loadOne(src).then((img) => img || (src !== LOGO_URL ? loadOne(LOGO_URL) : null));
  return logoCache[src];
}

/* رسم الفاتورة كصورة PNG */
export async function renderInvoice(inv, cust) {
  try { await Promise.all([document.fonts.load("700 28px \"IBM Plex Sans Arabic\""), document.fonts.load("400 20px \"IBM Plex Sans Arabic\"")]); } catch (e) { /* خط احتياطي */ }
  const F = "\"IBM Plex Sans\", \"IBM Plex Sans Arabic\", Tahoma, sans-serif";
  const W = 820, S = 2, pad = 40;
  const rowH = 54;
  const contact = [INFO.phone, INFO.address].filter(Boolean).join("  •  ");
  const pay = payLines(inv);
  const discRows = Number(inv.discount) > 0 ? 1 + (inv.discounts || []).length : 0;
  const H = 590 + inv.items.length * rowH + (contact ? 26 : 0) + (pay.length ? 20 + pay.length * 28 : 0) + discRows * 30 + (discRows ? 16 : 0);
  const c = document.createElement("canvas");
  c.width = W * S; c.height = H * S;
  const g = c.getContext("2d");
  g.scale(S, S);
  g.direction = "rtl";

  // خلفية
  g.fillStyle = "#F5F8F7"; g.fillRect(0, 0, W, H);
  // رأس
  g.fillStyle = "#0B7A70"; g.fillRect(0, 0, W, 120);
  // اللوجو (لو ملف public/logo.png موجود) + اسم الشركة
  let titleRight = W - pad, titleSize = 32;
  const logo = await loadLogo();
  if (logo) {
    // لوجو مربع: 84×84 • لوجو عريض: ارتفاع 70 وعرض لحد 240
    const wide = logo.width / logo.height > 1.6;
    const bw = wide ? 240 : 84, bh = wide ? 70 : 84;
    const r = Math.min(bw / logo.width, bh / logo.height);
    const lw = logo.width * r, lh = logo.height * r;
    g.drawImage(logo, W - pad - lw, (120 - lh) / 2, lw, lh);
    titleRight = W - pad - lw - 22;
    if (wide) titleSize = 26;
  }
  g.fillStyle = "#ffffff"; g.textAlign = "right"; g.textBaseline = "middle";
  const maxTitle = titleRight - pad - 230; // سيب مكان لرقم الفاتورة على الشمال
  g.font = `700 ${titleSize}px ${F}`;
  while (g.measureText(BRAND).width > maxTitle && titleSize > 18) { titleSize -= 2; g.font = `700 ${titleSize}px ${F}`; }
  let title = BRAND;
  while (g.measureText(title).width > maxTitle && title.length > 4) title = title.slice(0, -2);
  if (title !== BRAND) title += "…";
  g.fillText(title, titleRight, 60);
  g.textAlign = "left"; g.fillStyle = "#ffffff";
  g.font = `700 26px ${F}`; g.fillText(`فاتورة #${inv.no}`, pad, 50);
  g.font = `400 16px ${F}`; g.fillStyle = "#D6EBE8"; g.fillText(dt(inv.date), pad, 88);

  // بيانات العميل
  let y = 160;
  const info = [
    ["العميل", inv.customerName + (cust?.code ? `  (${cust.code})` : "")],
    ["خط السير", [inv.route, cust?.address].filter(Boolean).join(" — ")],
    ["التليفون", cust?.phone || "—"],
    ["المندوب", inv.repName || "—"],
  ];
  g.textAlign = "right";
  for (const [k, v] of info) {
    g.font = `400 17px ${F}`; g.fillStyle = "#4A5F5D"; g.fillText(k, W - pad, y);
    g.font = `700 19px ${F}`; g.fillStyle = "#11272A";
    let val = String(v);
    while (g.measureText(val).width > W - pad * 2 - 130 && val.length > 4) val = val.slice(0, -2);
    if (val !== String(v)) val += "…";
    g.fillText(val, W - pad - 120, y);
    y += 40;
  }

  // جدول الأصناف
  y += 14;
  const cols = [W - pad, W - pad - 280, W - pad - 440, W - pad - 590]; // الصنف، الكمية، السعر، الإجمالي (حواف يمين)
  g.fillStyle = "#EBF1EF"; g.fillRect(pad, y, W - pad * 2, 46);
  g.fillStyle = "#0B7A70"; g.font = `700 17px ${F}`;
  ["الصنف", "الكمية", "سعر الوحدة", "الإجمالي"].forEach((h, i) => g.fillText(h, cols[i] - 14, y + 23));
  y += 46;
  inv.items.forEach((x, i) => {
    if (i % 2) { g.fillStyle = "#EBF1EF"; g.fillRect(pad, y, W - pad * 2, rowH); }
    g.fillStyle = "#11272A"; g.font = `700 18px ${F}`;
    let nm = fullName(x);
    while (g.measureText(nm).width > 250 && nm.length > 4) nm = nm.slice(0, -2);
    if (nm !== fullName(x)) nm += "…";
    g.fillText(nm, cols[0] - 14, y + rowH / 2 - 6);
    const pi = PI(x.pid), sale = isSale(x);
    const sub = sale ? [pi.pieces > 1 && x.qty ? fq(Math.round(x.qty * pi.pieces), x.pid) : "", x.bonus ? `+ ${fq(x.bonus, x.pid)} بونص 🎁` : ""].filter(Boolean).join(" ")
      : `${KIND[x.kind] || "هدية"} 🎁${x.offer ? ` — ${x.offer}` : ""}`;
    g.font = `400 13px ${F}`; g.fillStyle = sale && !x.bonus ? "#4A5F5D" : "#be123c";
    let sb = sub; while (g.measureText(sb).width > 270 && sb.length > 4) sb = sb.slice(0, -2);
    g.fillText(sb, cols[0] - 14, y + rowH / 2 + 15);
    g.font = `400 18px ${F}`; g.fillStyle = "#11272A";
    g.fillText(sale && x.qty ? `${nf(x.qty, 3)} ${pi.unit}` : fq(x.bonus, x.pid), cols[1] - 14, y + rowH / 2);
    g.fillText(sale && x.qty ? money(x.price) : "—", cols[2] - 14, y + rowH / 2);
    g.font = `700 18px ${F}`;
    g.fillText(sale && x.qty ? money(x.qty * x.price) : "مجاناً", cols[3] - 14, y + rowH / 2);
    y += rowH;
  });
  g.strokeStyle = "#DCE5E3"; g.lineWidth = 1; g.strokeRect(pad, y - inv.items.length * rowH - 46, W - pad * 2, inv.items.length * rowH + 46);

  // الخصومات
  y += 24;
  if (discRows) {
    g.textAlign = "right"; g.font = `400 17px ${F}`; g.fillStyle = "#35494B";
    g.fillText("الإجمالي قبل الخصم", W - pad - 20, y + 14); g.textAlign = "left"; g.fillText(money(grossOf(inv)), pad + 20, y + 14); y += 30;
    (inv.discounts || []).forEach((d) => {
      g.textAlign = "right"; g.fillStyle = "#be123c"; g.fillText(d.name || "خصم", W - pad - 20, y + 14);
      g.textAlign = "left"; g.fillText("−" + money(d.amount), pad + 20, y + 14); y += 30;
    });
    y += 16;
  }
  // الإجمالي
  const gift = bonusTotal(inv);
  const units = inv.items.filter((x) => isSale(x) && x.qty > 0).length;
  g.fillStyle = "#0B7A70"; g.fillRect(pad, y, W - pad * 2, 70);
  g.fillStyle = "#ffffff"; g.font = `700 22px ${F}`; g.textAlign = "right";
  g.fillText("الإجمالي المستحق", W - pad - 20, y + 35);
  g.font = `400 15px ${F}`; g.fillStyle = "#D6EBE8";
  g.fillText(`${nf(units)} صنف${gift ? " + هدايا" : ""}`, W - pad - 220, y + 36);
  g.textAlign = "left"; g.fillStyle = "#ffffff"; g.font = `700 28px ${F}`;
  g.fillText(money(inv.total), pad + 20, y + 35);

  // الدفع
  if (pay.length) {
    y += 90;
    g.textAlign = "right"; g.direction = "rtl";
    pay.forEach((t, k) => {
      g.font = `${k === 0 ? 700 : 400} 18px ${F}`;
      g.fillStyle = /آجل|عليك/.test(t) ? "#be123c" : /كاش|مسدد/.test(t) ? "#047857" : "#11272A";
      g.fillText(t, W - pad - 10, y + k * 28);
    });
    y += (pay.length - 1) * 28 + 20;
  }
  // تذييل
  y += pay.length ? 50 : 110;
  g.textAlign = "center"; g.fillStyle = "#A9BDBA"; g.font = `400 15px ${F}`;
  if (INFO.footer) g.fillText(INFO.footer, W / 2, y);
  if (contact) { g.font = `400 14px ${F}`; g.fillStyle = "#4A5F5D"; g.fillText(contact, W / 2, y + 26); }
  // الحقوق
  const by = y + (contact ? 26 : 0) + 44;
  g.fillStyle = "#DCE5E3"; g.fillRect(W / 2 - 40, by - 24, 80, 2);
  g.font = `600 13px ${F}`; g.fillStyle = "#0B7A70"; g.fillText("Powered by Hacket ERP", W / 2, by + 4);
  g.font = `400 12px ${F}`; g.fillStyle = "#A9BDBA"; g.fillText(`© ${new Date().getFullYear()} Hacket Studio · hacket.studio`, W / 2, by + 24);

  return await new Promise((res) => c.toBlob(res, "image/png"));
}

export function downloadBlob(blob, name) {
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url; a.download = name;
  document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 2000);
}

/* مشاركة: صورة الفاتورة عبر قائمة المشاركة في الموبايل، وإلا تحميل الصورة */
export async function shareInvoice(blob, inv, cust) {
  const file = new File([blob], invoiceFileName(inv), { type: "image/png" });
  const text = invoiceText(inv, cust);
  if (navigator.canShare && navigator.canShare({ files: [file] })) {
    try {
      await navigator.share({ files: [file], title: `فاتورة #${inv.no}`, text });
      return "shared";
    } catch (e) {
      if (e.name === "AbortError") return "cancelled";
    }
  } else if (navigator.share) {
    try { await navigator.share({ title: `فاتورة #${inv.no}`, text }); return "shared"; } catch (e) { if (e.name === "AbortError") return "cancelled"; }
  }
  downloadBlob(blob, file.name);
  return "downloaded";
}
