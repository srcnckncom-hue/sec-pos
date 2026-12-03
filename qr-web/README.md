# QR menü web sayfası

Adres: `https://qr.scsoftware.com.tr/<işletme kodu>/<masa kodu>`

- Tek sayfa (`index.html`), sunucu tarafı yok; veriyi Supabase `public_menu` fonksiyonundan okur.
- Supabase adresi ve herkese açık anahtar, GitHub Actions → **QR menü paketle** işinde ENV_JSON'dan `index.html` içine yazılır (ayrı config.js yok; bazı hostingler "config" dosyalarını engelliyor).
- `.htaccess` (cPanel/Apache) ve `_redirects` (Cloudflare Pages/Netlify) her adresi `index.html`'e yönlendirir.
