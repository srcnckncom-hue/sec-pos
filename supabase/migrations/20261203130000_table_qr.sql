-- Her masaya tahmin edilemeyen QR kodu (QR menü / garson çağır / hesap iste
-- bu kodla masayı tanır). Yenilenince eski QR geçersiz olur.

alter table public.tables
  add column qr_token text not null unique
    default substr(replace(gen_random_uuid()::text, '-', ''), 1, 16);

create or replace function public.regenerate_table_qr(p_table_id uuid)
returns text
language plpgsql security definer set search_path = public
as $$
declare
  s public.staff;
  v_token text;
begin
  s := public.require_role('owner');
  v_token := substr(replace(gen_random_uuid()::text, '-', ''), 1, 16);
  update public.tables set qr_token = v_token
   where id = p_table_id and business_id = s.business_id;
  if not found then
    raise exception 'Masa bulunamadı';
  end if;
  perform public.log_action(s, 'regenerate_qr', 'table', p_table_id, '{}'::jsonb);
  return v_token;
end
$$;
