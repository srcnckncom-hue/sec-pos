import { createClient, type SupabaseClient } from 'jsr:@supabase/supabase-js@2';

export const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

// Veritabanındaki kurallarla aynı (supabase/migrations/..._init.sql).
export const CODE_RE = /^[a-z0-9]+(-[a-z0-9]+)*$/;
export const USERNAME_RE = /^[a-z0-9]+([._-][a-z0-9]+)*$/;
export const ROLES = ['owner', 'cashier', 'waiter', 'kitchen'] as const;
export type Role = (typeof ROLES)[number];

export function validCode(code: string): boolean {
  return CODE_RE.test(code) && code.length >= 3 && code.length <= 30;
}

export function validUsername(username: string): boolean {
  return USERNAME_RE.test(username) && username.length >= 2 && username.length <= 30;
}

export function validPassword(password: string): boolean {
  return password.length >= 8 && password.length <= 72;
}

/// Personel e-postası hiç kullanılmaz (posta gönderilmez); yalnız giriş kimliğidir.
/// Uygulamadaki karşılığı: lib/features/auth/staff_email.dart
export function staffEmail(username: string, code: string): string {
  return `${username}@${code}.secpos.app`;
}

export function adminClient(): SupabaseClient {
  const url = Deno.env.get('SUPABASE_URL');
  const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !key) {
    throw new Error('SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY yok');
  }
  return createClient(url, key, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

export function str(value: unknown): string {
  return typeof value === 'string' ? value.trim() : '';
}
