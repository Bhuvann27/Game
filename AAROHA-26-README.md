# AAROHA-26 Photo Booth

- `/` — student booth
- `/work/` — operator print station
- `supabase/schema.sql` — dedicated order metadata schema

Supabase project: `czvkpmdvaoochgmkhzjt` (Mumbai). The database stores metadata only. PNG artwork remains in the browser, encrypted as AES-256-GCM .txt files for WhatsApp transfer.

The original MyTrippy root page was backed up at `backups/index.html.before-aaroha-2026-12-19.html`.

The `game` Cloudflare Worker serves `mytrippy.in` and `www.mytrippy.in`. It is deployed separately from GitHub (Wrangler deployment), so a GitHub commit by itself does not publish it.

Print-station access uses Supabase Auth email OTP for `bnonlyuser@gmail.com`, plus the station passcode. In Supabase Dashboard → Authentication → Email Templates → Magic Link, use `{{ .Token }}` in the email template so the operator receives a six-digit OTP rather than only a confirmation link.

## A4 print layout (Canon G3012, bordered)

Printed on A4 (210 × 297 mm). Safe area: 4 mm top, 4 mm left/right, 4 mm between pieces, 10 mm bottom.

- Strip: 67.75 × 202 mm (length runs along the A4 short side), printed sideways, 4 stacked, cut with 3 horizontal cuts (1600 × 4772 px at 600 DPI)
- Portrait: 99 × 139.5 mm, 2 × 2 (2339 × 3295 px at 600 DPI)

Print station prints each page as a full A4 image (`@page` A4, margin 0, no headers/footers). Chrome print dialog: A4, scale 100%, Margins None, untick Headers and footers.
