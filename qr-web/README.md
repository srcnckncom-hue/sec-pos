# QR menü web sayfası

Adres: `https://qr.scsoftware.com.tr/<işletme kodu>/<masa kodu>`

- Tek sayfa (`index.html`), sunucu tarafı yok; veriyi Supabase `public_menu` fonksiyonundan okur.
- `config.js` repoda yok; GitHub Actions → **QR menü paketle** işi ENV_JSON'dan üretir.
- `.htaccess` (cPanel/Apache) ve `_redirects` (Cloudflare Pages/Netlify) her adresi `index.html`'e yönlendirir.
