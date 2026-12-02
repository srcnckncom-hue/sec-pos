// Admin paneli (yalnız platform_admins tablosundaki kullanıcılar):
// işletmeleri listele, işletme ekle, patron şifresi değiştir, askıya al/aç.
import { createBusiness } from '../_shared/business.ts';
import {
  adminClient,
  corsHeaders,
  json,
  str,
  validPassword,
} from '../_shared/util.ts';

const STATUSES = ['trial', 'active', 'suspended'];

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ error: 'Yalnız POST' }, 405);

  const admin = adminClient();

  const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '');
  const { data: userData, error: userError } = await admin.auth.getUser(token);
  if (userError || !userData.user) return json({ error: 'Oturum geçersiz' }, 401);

  const { data: platformAdmin } = await admin
    .from('platform_admins')
    .select('user_id')
    .eq('user_id', userData.user.id)
    .maybeSingle();
  if (!platformAdmin) return json({ error: 'Yetkiniz yok' }, 403);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: 'Geçersiz istek' }, 400);
  }
  const action = str(body.action);

  // ------------------------------------------------------------------ list
  if (action === 'list') {
    const { data: businesses, error } = await admin
      .from('businesses')
      .select('id, code, name, status, created_at')
      .order('created_at', { ascending: false });
    if (error) return json({ error: error.message }, 500);

    const { data: owners } = await admin
      .from('staff')
      .select('business_id, username, full_name')
      .eq('role', 'owner')
      .eq('active', true);

    const result = (businesses ?? []).map((b) => ({
      ...b,
      owners: (owners ?? [])
        .filter((o) => o.business_id === b.id)
        .map((o) => ({ username: o.username, full_name: o.full_name })),
    }));
    return json({ businesses: result });
  }

  // ---------------------------------------------------------------- create
  if (action === 'create') {
    const error = await createBusiness(admin, {
      code: str(body.business_code).toLowerCase(),
      name: str(body.business_name),
      username: str(body.username).toLowerCase(),
      fullName: str(body.full_name),
      password: typeof body.password === 'string' ? body.password : '',
    });
    if (error) return json({ error }, 400);
    return json({ ok: true });
  }

  // ------------------------------------------------------------ set_status
  if (action === 'set_status') {
    const status = str(body.status);
    if (!STATUSES.includes(status)) return json({ error: 'Durum hatalı' }, 400);
    const { error } = await admin
      .from('businesses')
      .update({ status })
      .eq('id', str(body.business_id));
    if (error) return json({ error: error.message }, 400);
    return json({ ok: true });
  }

  // -------------------------------------------------------- reset_password
  if (action === 'reset_password') {
    const password = typeof body.password === 'string' ? body.password : '';
    if (!validPassword(password)) return json({ error: 'Şifre en az 8 karakter olmalı' }, 400);
    const { data: staff } = await admin
      .from('staff')
      .select('user_id')
      .eq('business_id', str(body.business_id))
      .eq('username', str(body.username).toLowerCase())
      .eq('active', true)
      .maybeSingle();
    if (!staff?.user_id) return json({ error: 'Kullanıcı bulunamadı' }, 404);
    const { error } = await admin.auth.admin.updateUserById(staff.user_id, { password });
    if (error) return json({ error: `Şifre değiştirilemedi: ${error.message}` }, 400);
    return json({ ok: true });
  }

  return json({ error: 'Bilinmeyen işlem' }, 400);
});
