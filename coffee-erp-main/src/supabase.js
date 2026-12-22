import { createClient } from "@supabase/supabase-js";

const url = import.meta.env.VITE_SUPABASE_URL;
const key = import.meta.env.VITE_SUPABASE_ANON_KEY;

export const configured = Boolean(url && key);
export const supabase = configured ? createClient(url, key) : null;

// المستخدم بيكتب اسم مستخدم بس، وSupabase محتاج إيميل: بنحوّله داخلياً
export const toEmail = (username) => `${String(username).trim().toLowerCase()}@coffee.local`;
