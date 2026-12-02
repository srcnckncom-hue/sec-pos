// Personel yönetimi (yalnız patron): ekle, güncelle, sil.
// Giriş kullanıcıları (auth) yalnız sunucuda service role ile yönetilebildiği
// için bu işlemler uygulamadan doğrudan değil, bu fonksiyon üzerinden yapılır.
import {
  adminClient,
  corsHeaders,
  json,
  type Role,
  ROLES,
  staffEmail,
  str,
  validPassword,
  validUsername,
} from '../_shared/util.ts';

type StaffRow = {
  id: string;
  business_id: string;
  user_id: string | null;
  role: Role;
  active: boolean;
};

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ error: 'Yalnız POST' }, 405);

  const admin = adminClient();

  // Çağıranı doğrula: oturum + aktif patron.
  const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '');
  const { data: userData, error: userError } = await admin.auth.getUser(token);
  if (userError || !userData.user) return json({ error: 'Oturum geçersiz' }, 401);

  const { data: me } = await admin
    .from('staff')
    .select('id, business_id, user_id, role, active')
    .eq('user_id', userData.user.id)
    .eq('active', true)
    .maybeSingle<StaffRow>();
  if (!me || me.role !== 'owner') {
    return json({ error: 'Personeli yalnız patron yönetebilir' }, 403);
  }

  const { data: business } = await admin
    .from('businesses')
    .select('code')
    .eq('id', me.business_id)
    .single<{ code: string }>();
  if (!business) return json({ error: 'İşletme bulunamadı' }, 404);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: 'Geçersiz istek' }, 400);
  }

  const action = str(body.action);

  async function otherActiveOwners(exceptId: string): Promise<number> {
    const { count } = await admin
      .from('staff')
      .select('id', { count: 'exact', head: true })
      .eq('business_id', me!.business_id)
      .eq('role', 'owner')
      .eq('active', true)
      .neq('id', exceptId);
    return count ?? 0;
  }

  async function loadTarget(): Promise<StaffRow | null> {
    const { data } = await admin
      .from('staff')
      .select('id, business_id, user_id, role, active')
      .eq('id', str(body.staff_id))
      .eq('business_id', me!.business_id)
      .eq('active', true)
      .maybeSingle<StaffRow>();
    return data;
  }

  // ---------------------------------------------------------------- create
  if (action === 'create') {
    const username = str(body.username).toLowerCase();
    const fullName = str(body.full_name);
    const role = str(body.role) as Role;
    const password = typeof body.password === 'string' ? body.password : '';

    if (!validUsername(username)) {
      return json({ error: 'Kullanıcı adı 2-30 karakter olmalı: harf, rakam, nokta, tire' }, 400);
    }
    if (fullName.length < 2 || fullName.length > 80) return json({ error: 'Ad soyad hatalı' }, 400);
    if (!ROLES.includes(role)) return json({ error: 'Rol hatalı' }, 400);
    if (!validPassword(password)) return json({ error: 'Şifre en az 8 karakter olmalı' }, 400);

    const { data: taken } = await admin
      .from('staff')
      .select('id')
      .eq('business_id', me.business_id)
      .eq('username', username)
      .eq('active', true)
      .maybeSingle();
    if (taken) return json({ error: 'Bu kullanıcı adı kullanılıyor' }, 409);

    const { data: created, error: createError } = await admin.auth.admin.createUser({
      email: staffEmail(username, business.code),
      password,
      email_confirm: true,
      user_metadata: { full_name: fullName },
    });
    if (createError || !created.user) {
      return json({ error: `Kullanıcı oluşturulamadı: ${createError?.message ?? ''}` }, 400);
    }

    const { error: insertError } = await admin.from('staff').insert({
      business_id: me.business_id,
      user_id: created.user.id,
      username,
      full_name: fullName,
      role,
    });
    if (insertError) {
      await admin.auth.admin.deleteUser(created.user.id);
      return json({ error: `Personel kaydedilemedi: ${insertError.message}` }, 400);
    }
    return json({ ok: true });
  }

  // ---------------------------------------------------------------- update
  if (action === 'update') {
    const target = await loadTarget();
    if (!target) return json({ error: 'Personel bulunamadı' }, 404);

    const changes: Record<string, unknown> = {};
    if (body.full_name !== undefined) {
      const fullName = str(body.full_name);
      if (fullName.length < 2 || fullName.length > 80) return json({ error: 'Ad soyad hatalı' }, 400);
      changes.full_name = fullName;
    }
    if (body.role !== undefined) {
      const role = str(body.role) as Role;
      if (!ROLES.includes(role)) return json({ error: 'Rol hatalı' }, 400);
      if (target.role === 'owner' && role !== 'owner' && (await otherActiveOwners(target.id)) === 0) {
        return json({ error: 'En az bir patron kalmalı' }, 400);
      }
      changes.role = role;
    }

    if (typeof body.password === 'string' && body.password.length > 0) {
      if (!validPassword(body.password)) return json({ error: 'Şifre en az 8 karakter olmalı' }, 400);
      if (!target.user_id) return json({ error: 'Kullanıcının girişi yok' }, 400);
      const { error } = await admin.auth.admin.updateUserById(target.user_id, {
        password: body.password,
      });
      if (error) return json({ error: `Şifre değiştirilemedi: ${error.message}` }, 400);
    }

    if (Object.keys(changes).length > 0) {
      const { error } = await admin.from('staff').update(changes).eq('id', target.id);
      if (error) return json({ error: error.message }, 400);
    }
    return json({ ok: true });
  }

  // ---------------------------------------------------------------- delete
  if (action === 'delete') {
    const target = await loadTarget();
    if (!target) return json({ error: 'Personel bulunamadı' }, 404);
    if (target.id === me.id) return json({ error: 'Kendinizi silemezsiniz' }, 400);
    if (target.role === 'owner' && (await otherActiveOwners(target.id)) === 0) {
      return json({ error: 'En az bir patron kalmalı' }, 400);
    }

    // Geçmiş kayıtlar (adisyon, iptal) personele bağlı kalsın diye satır
    // silinmez, pasif yapılır; giriş kullanıcısı silinir.
    const { error: updateError } = await admin
      .from('staff')
      .update({ active: false })
      .eq('id', target.id);
    if (updateError) return json({ error: updateError.message }, 400);
    if (target.user_id) {
      const { error } = await admin.auth.admin.deleteUser(target.user_id);
      if (error) return json({ error: `Giriş silinemedi: ${error.message}` }, 400);
    }
    return json({ ok: true });
  }

  return json({ error: 'Bilinmeyen işlem' }, 400);
});
