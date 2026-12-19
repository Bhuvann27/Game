# AAROHA-26 Photo Booth

- `/` — student booth
- `/work/` — operator print station
- `supabase/schema.sql` — dedicated order metadata schema

Supabase project: `czvkpmdvaoochgmkhzjt` (Mumbai). The database stores metadata only. PNG artwork remains in the browser, encrypted as AES-256-GCM .txt files for WhatsApp transfer.

The original MyTrippy root page was backed up at `backups/index.html.before-aaroha-2026-12-19.html`.

The `game` Cloudflare Worker serves `mytrippy.in` and `www.mytrippy.in`. It is deployed separately from GitHub (Wrangler deployment), so a GitHub commit by itself does not publish it.

Print-station access uses Supabase Auth email OTP for `bnonlyuser@gmail.com`, plus the station passcode. In Supabase Dashboard → Authentication → Email Templates → Magic Link, use `{{ .Token }}` in the email template so the operator receives a six-digit OTP rather than only a confirmation link.

## A4 print layout (Canon G3012, bordered)

Printed on A4 (210 × 297 mm). Equal 7 mm margin on all four edges (left = right = top = bottom), 4 mm between pieces, whole group centred.

- Strip slot: 196 × 67.75 mm (length runs along the A4 short side), printed sideways, 4 stacked, cut with 3 horizontal cuts. Artwork (1600 × 4772 px) is stretched about 3% to fill the slot exactly.
- Portrait slot: 96 × 139.5 mm, 2 × 2 (artwork stretched about 3% in width).
- Mixed page (print station): one half of the A4 = 2 portraits side by side (96 × 139.5 mm), the other half = 2 strips stacked (196 × 67.75 mm each). Same 7 mm margins and 4 mm gaps. Add it with "+ Mixed Page", or "Convert to Mixed" on a page holding up to 2 pieces; choose which size sits in the top half.
- If the printed group is still off-centre on a given printer, nudge `SHEET.shiftX` / `SHEET.shiftY` (mm) in `work/index.html`.

Print station prints each page as a full A4 image (`@page` A4, margin 0, no headers/footers). Chrome print dialog: A4, scale 100% (not Fit to page), Margins None, untick Headers and footers.
