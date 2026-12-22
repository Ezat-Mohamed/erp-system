/** @type {import('tailwindcss').Config} */
// براند Hacket: لو عايز تغيّر الألوان، غيّرها هنا بس.
//  brand = Teal (اللون الأساسي للأزرار والعناصر النشطة)
//  stone = الرمادي المائل للأخضر (النصوص والحدود والخلفيات)
//  amber (الافتراضي) بيفضل للتحذيرات بس
export default {
  content: ["./index.html", "./src/**/*.{js,jsx}"],
  theme: {
    extend: {
      colors: {
        brand: { 50: "#EEF6F5", 100: "#D6EBE8", 200: "#ABD7D1", 300: "#A5DACF", 400: "#7FCDC0", 500: "#2FA394", 600: "#0E8E82", 700: "#0B7A70", 800: "#096258", 900: "#0A4A44", 950: "#0A2F2D" },
        stone: { 50: "#F5F8F7", 100: "#EBF1EF", 200: "#DCE5E3", 300: "#C2D1CE", 400: "#A9BDBA", 500: "#5E7371", 600: "#4A5F5D", 700: "#35494B", 800: "#1B3336", 900: "#11272A", 950: "#0A1719" },
      },
      fontFamily: { display: ["Sora", "Alexandria", "system-ui", "sans-serif"] },
    },
  },
  plugins: [],
};
