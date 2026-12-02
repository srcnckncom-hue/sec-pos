// KAPALI: İşletmeler artık uygulamadan kayıt olmuyor; admin panelinden
// (platform-admin fonksiyonu) ekleniyor. Fonksiyon, daha önce yüklenmiş
// sürüm açık kalmasın diye bu hâliyle yerinde duruyor.
import { corsHeaders, json } from '../_shared/util.ts';

Deno.serve((req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  return json({ error: 'İşletme kaydı kapalı. Lütfen SEC POS ile iletişime geçin.' }, 410);
});
