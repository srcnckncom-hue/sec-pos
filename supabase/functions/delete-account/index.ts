// Hesap silme (App Store kuralı: hesap açılan uygulamada silme de olmalı).
//
// - Patron + scope "business": işletmenin TÜM verisi (masalar, menü,
//   adisyonlar, ödemeler, raporlar, fotoğraflar) ve tüm personel girişleri
//   kalıcı olarak silinir. Onay için işletme kodu yazılmalıdır.
// - Diğer personel (scope "self"): yalnız kendi girişi silinir; geçmiş
//   kayıtlarda adı kalır.
import { adminClient, corsHeaders, json, str } from '../_shared/util.ts';

const BUCKET = 'menu-images';

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ error: 'Yalnız POST' }, 405);

  const admin = adminClient();
  const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '');
  const { data: userData, error: userError } = await admin.auth.getUser(token);
  if (userError || !userData.user) return json({ error: 'Oturum geçersiz' }, 401);

  const { data: me } = await admin
    .from('staff')
    .select('id, business_id, role')
    .eq('user_id', userData.user.id)
    .eq('active', true)
    .maybeSingle<{ id: string; business_id: string; role: string }>();
  if (!me) return json({ error: 'Personel kaydı bulunamadı' }, 404);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    body = {};
  }
  const scope = str(body.scope);

  // ------------------------------------------------------------ kendi girişi
  if (scope === 'self') {
    if (me.role === 'owner') {
      const { count } = await admin
        .from('staff')
        .select('id', { count: 'exact', head: true })
        .eq('business_id', me.business_id)
        .eq('role', 'owner')
        .eq('active', true)
        .neq('id', me.id);
      if ((count ?? 0) === 0) {
        return json({ error: 'Tek patron sizsiniz. İşletme hesabını silmeyi seçin.' }, 400);
      }
    }
    await admin.from('staff').update({ active: false }).eq('id', me.id);
    const { error } = await admin.auth.admin.deleteUser(userData.user.id);
    if (error) return json({ error: `Hesap silinemedi: ${error.message}` }, 400);
    return json({ ok: true });
  }

  // -------------------------------------------------------- işletmenin tamamı
  if (scope === 'business') {
    if (me.role !== 'owner') return json({ error: 'İşletmeyi yalnız patron silebilir' }, 403);

    const { data: business } = await admin
      .from('businesses')
      .select('id, code')
      .eq('id', me.business_id)
      .single<{ id: string; code: string }>();
    if (!business) return json({ error: 'İşletme bulunamadı' }, 404);
    if (str(body.confirm_code).toLowerCase() !== business.code) {
      return json({ error: 'İşletme kodu eşleşmedi' }, 400);
    }

    const { data: staff } = await admin
      .from('staff')
      .select('user_id')
      .eq('business_id', business.id);

    // Fotoğraflar (klasör: <business_id>/categories, /items).
    for (const folder of ['categories', 'items']) {
      const prefix = `${business.id}/${folder}`;
      const { data: files } = await admin.storage.from(BUCKET).list(prefix, { limit: 1000 });
      if (files && files.length > 0) {
        await admin.storage.from(BUCKET).remove(files.map((f) => `${prefix}/${f.name}`));
      }
    }

    // İşletme satırı silinince tüm tablolar (cascade) temizlenir.
    const { error: deleteError } = await admin.from('businesses').delete().eq('id', business.id);
    if (deleteError) return json({ error: `İşletme silinemedi: ${deleteError.message}` }, 400);

    for (const s of staff ?? []) {
      if (s.user_id) await admin.auth.admin.deleteUser(s.user_id);
    }
    return json({ ok: true });
  }

  return json({ error: 'Bilinmeyen işlem' }, 400);
});
