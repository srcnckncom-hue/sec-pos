// Yeni işletme kaydı: işletme + patron kullanıcısı + varsayılan ödeme yöntemleri.
// İsteğe bağlı koruma: REGISTRATION_CODE secret'ı tanımlıysa istekte aynı
// "registration_code" gönderilmelidir (rastgele kayıtları önlemek için).
import {
  adminClient,
  corsHeaders,
  json,
  staffEmail,
  str,
  validCode,
  validPassword,
  validUsername,
} from '../_shared/util.ts';

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ error: 'Yalnız POST' }, 405);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: 'Geçersiz istek' }, 400);
  }

  const requiredCode = Deno.env.get('REGISTRATION_CODE');
  if (requiredCode && str(body.registration_code) !== requiredCode) {
    return json({ error: 'Kayıt kodu hatalı' }, 403);
  }

  const code = str(body.business_code).toLowerCase();
  const name = str(body.business_name);
  const username = str(body.username).toLowerCase();
  const fullName = str(body.full_name);
  const password = typeof body.password === 'string' ? body.password : '';

  if (!validCode(code)) {
    return json({ error: 'İşletme kodu 3-30 karakter olmalı: harf, rakam ve tire' }, 400);
  }
  if (name.length < 2 || name.length > 80) return json({ error: 'İşletme adı hatalı' }, 400);
  if (!validUsername(username)) {
    return json({ error: 'Kullanıcı adı 2-30 karakter olmalı: harf, rakam, nokta, tire' }, 400);
  }
  if (fullName.length < 2 || fullName.length > 80) return json({ error: 'Ad soyad hatalı' }, 400);
  if (!validPassword(password)) return json({ error: 'Şifre en az 8 karakter olmalı' }, 400);

  const admin = adminClient();

  const { data: existing, error: existingError } = await admin
    .from('businesses')
    .select('id')
    .eq('code', code)
    .maybeSingle();
  if (existingError) return json({ error: existingError.message }, 500);
  if (existing) return json({ error: 'Bu işletme kodu kullanılıyor' }, 409);

  const { data: created, error: createError } = await admin.auth.admin.createUser({
    email: staffEmail(username, code),
    password,
    email_confirm: true,
    user_metadata: { full_name: fullName },
  });
  if (createError || !created.user) {
    return json({ error: `Kullanıcı oluşturulamadı: ${createError?.message ?? ''}` }, 400);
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
    return json({ error: `İşletme oluşturulamadı: ${rpcError.message}` }, 400);
  }

  return json({ ok: true });
});
