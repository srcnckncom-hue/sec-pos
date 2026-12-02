import type { SupabaseClient } from 'jsr:@supabase/supabase-js@2';
import { staffEmail, validCode, validPassword, validUsername } from './util.ts';

export type NewBusiness = {
  code: string;
  name: string;
  username: string;
  fullName: string;
  password: string;
};

/// Yeni işletme + patron kullanıcısı + varsayılan ödeme yöntemleri.
/// Hata metni döner; başarılıysa null.
export async function createBusiness(
  admin: SupabaseClient,
  input: NewBusiness,
): Promise<string | null> {
  const { code, name, username, fullName, password } = input;
  if (!validCode(code)) return 'İşletme kodu 3-30 karakter olmalı: harf, rakam ve tire';
  if (name.length < 2 || name.length > 80) return 'İşletme adı hatalı';
  if (!validUsername(username)) return 'Kullanıcı adı 2-30 karakter olmalı: harf, rakam, nokta, tire';
  if (fullName.length < 2 || fullName.length > 80) return 'Ad soyad hatalı';
  if (!validPassword(password)) return 'Şifre en az 8 karakter olmalı';

  const { data: existing, error: existingError } = await admin
    .from('businesses')
    .select('id')
    .eq('code', code)
    .maybeSingle();
  if (existingError) return existingError.message;
  if (existing) return 'Bu işletme kodu kullanılıyor';

  const { data: created, error: createError } = await admin.auth.admin.createUser({
    email: staffEmail(username, code),
    password,
    email_confirm: true,
    user_metadata: { full_name: fullName },
  });
  if (createError || !created.user) {
    return `Kullanıcı oluşturulamadı: ${createError?.message ?? ''}`;
  }

  const { error: rpcError } = await admin.rpc('bootstrap_business', {
    p_code: code,
    p_name: name,
    p_user_id: created.user.id,
    p_username: username,
    p_full_name: fullName,
  });
  if (rpcError) {
    await admin.auth.admin.deleteUser(created.user.id);
    return `İşletme oluşturulamadı: ${rpcError.message}`;
  }
  return null;
}
