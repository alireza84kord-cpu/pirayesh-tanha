import { createClient } from '@supabase/supabase-js';
const url=(import.meta.env.VITE_SUPABASE_URL as string|undefined)||'https://penwlfzldldjgxoilnak.supabase.co';
// Supabase publishable key: intended for browser clients; database access is protected by RLS.
const key=(import.meta.env.VITE_SUPABASE_ANON_KEY as string|undefined)||'sb_publishable_kudzbdL09GiSz_wt0ivGvA_klOArEJ6';
export const isConfigured=Boolean(url&&key);
export const supabase=isConfigured?createClient(url,key,{auth:{persistSession:true,autoRefreshToken:true,detectSessionInUrl:true}}):null;
