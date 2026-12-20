# AAROHA-26 Photo Booth

- `/` — student booth
- `/work/` — operator print station
- `supabase/schema.sql` — AAROHA order and analytics schema
- `supabase/migrations/20261220155018_aaroha_funnel_analytics.sql` — funnel tracking and operator-only analytics RPC
- `supabase/migrations/20261220155421_aaroha_analytics_quality_metrics.sql` — session duration and tracked-order metrics
- `supabase/migrations/20261220155957_aaroha_analytics_conversion_by_visitor.sql` — conversion rate based on unique visitors

Supabase project: `czvkpmdvaoochgmkhzjt` (Mumbai). The database stores metadata only. PNG artwork remains in the browser, encrypted as AES-256-GCM .txt files for WhatsApp transfer.

The original MyTrippy root page was backed up at `backups/index.html.before-aaroha-2026-12-19.html`.

The `game` Cloudflare Worker serves `mytrippy.in` and `www.mytrippy.in`. It is deployed separately from GitHub (Wrangler deployment), so a GitHub commit by itself does not publish it.

Print-station access uses Supabase Auth email OTP for `bnonlyuser@gmail.com`, plus the station passcode. In Supabase Dashboard → Authentication → Email Templates → Magic Link, use `{{ .Token }}` in the email template so the operator receives a six-digit OTP rather than only a confirmation link.

## A4 print layout (Canon G3012, bordered)

Printed on A4 (210 × 297 mm). Equal 7 mm margin on all four edges (left = right = top = bottom), 4 mm between pieces, whole group centred.

- Strip slot: 196 × 67.75 mm (length runs along the A4 short side), printed sideways, 4 stacked, cut with 3 horizontal cuts. Artwork (1600 × 4772 px) is stretched about 3% to fill the slot exactly.
- Portrait slot: 96 × 139.5 mm, 2 × 2 (artwork stretched about 3% in width).
- Mixed page (print station): one half of the A4 = 2 portraits side by side (96 × 139.5 mm), the other half = 2 strips stacked (196 × 67.75 mm each). Same 7 mm margins and 4 mm gaps. Add it with "+ Mixed Page", or "Convert to Mixed" on a page holding up to 2 pieces; choose which size sits in the top half.
- Smart packing (print station): "Queue" on a design and "Auto-fill all orders" sort pieces into pages automatically. Every 4 strips = a strip page, every 4 portraits = a portrait page. Leftover 1-2 strips + 1-2 portraits share one Mixed page. 3 leftover strips (or 3 portraits) are never split, so the other size goes to its own page. Pages edited by hand (placed, removed, mode changed, reversed) are left untouched.
- Portrait orientation: portraits in the upper half of the sheet are printed upside-down (rotated 180°), so every portrait has its top toward the middle of the sheet and its bottom toward the page edge. Any edge loss or cutting slack then lands on the bottom of the photo only. Switch off with the checkbox under the preview, or `SHEET.mirrorPhotos = false`.
- If the printed group is still off-centre on a given printer, nudge `SHEET.shiftX` / `SHEET.shiftY` (mm) in `work/index.html`.

Print station prints each page as a full A4 image (`@page` A4, margin 0, no headers/footers). Chrome print dialog: A4, scale 100% (not Fit to page), Margins None, untick Headers and footers.

## Print station placement (work/)

- "Add Nx to Pages" and "Put in Next Slot" fill the current page first, then the next page that fits, and only then create a new page. A page with 3-4 pieces of one size never takes the other size; a page with 1-2 pieces becomes Mixed when the other size is added.
- Drag a design card onto any slot in the page preview to place it (or replace what is there). Drag a filled slot onto another slot of the same kind to swap. The red ✕ on a slot removes it from the page.
- The ✕ on a design card removes that file from the queue (and from any page it was placed on).
- The booth has no UPI button: students pay at the Print Desk counter and printing starts after confirmation. The booth also has a Memories tab (no AAROHA-26 branding, custom note and optional date).

## Booth UI update (Style Studio, Memories, per-copy editor)

- Memories mode: welcome mockups show no AAROHA-26 footer. A "Print style" switch (AAROHA-26 / Memories) sits under the stepper on Photo and Style steps; switching keeps photos, frame border and background and only changes the theme family.
- Style Studio is a card system. Left: Live Preview card + Frame Border card. Right: Theme card (masquerade special with a small "Shuffle Masks" pill), Text card (Memories: one Heading + one Note, each switchable, 8 fonts incl. Groovy / Comic / Marker / Neon), Background card.
- A frame border or background you pick stays when you change theme (reset only for a new design).
- Even theme counts: 4 AAROHA-26 themes, 10 Memories themes.
- Cart, 2+ copies: tap a copy (or Edit) to open the Style Studio as a pop-up for that copy only; the pill "Apply" button is in a fixed footer. Copies with different looks become separate print files, same as before.
- Pricing is one table (`PRICING`) shared by both formats: 1 = solo, 2 = pair, 3+ = N x each - 1.
- Strip and Make it big (99 x 139.5 mm) share the same prices in AAROHA-26 and Memories modes: Just Me ₹49, Besties Pair ₹89, Squad Pack N x 40 - 1 (starts at 3 friends). Card labels: "From ₹39/friend" on both.
- Fonts Pacifico, Bangers, Permanent Marker and Monoton load from Google Fonts (needs internet; falls back to system fonts offline).

## Light-only + notifications update

- Both apps are forced to light (`color-scheme: light only`, theme-color, form controls), so phone or browser dark mode and Android force-dark no longer change colours.
- Notifications on both sites are coloured pop-ups at the top: red = error/failed, amber = please do this first, green = done, blue = info. The print station import box is coloured the same way.
- Squad Pack always starts at 3 friends.
- Memories text: heading keeps its size when a note or date is added; sizes shrink together only if the text would overlap.
- Style Studio, cart and copy pop-up were checked at 320 px and 390 px widths (no sideways overflow); theme, font and background lists switch to single/double columns on narrow phones.

## Order Initiated flow

- Booth wording: "Initiate Order" button, "Order Initiated" badge/toast (never "placed").
- Step 1 is a highlighted green card with a pulsing WhatsApp button and a 3-step guide: Attach -> Document -> Recent -> pick the .txt file -> Send. The WhatsApp pop-up repeats the same guide with the exact file name(s) after WhatsApp opens.

## Photo upload + WhatsApp hand-off update

- Uploads accept any image: HEIC/HEIF/HIF are detected by extension, MIME type or file header. The browser's own decoder is tried first (iPhone Safari reads HEIC natively); if that fails, heic2any converts it to JPEG (loaded from jsDelivr, then unpkg as backup).
- After "Initiate Order" a pop-up counts 5-4-3-2-1 with an illustration of the .txt file and the path Attach -> Document -> Recent. At 0 the .txt file(s) are saved and WhatsApp opens (`whatsapp://` on phones, so the booth page stays open; `wa.me` in a new tab on desktop).
- iPhone: Safari asks to confirm every download and blocks pop-ups opened from timers, so on iPhone the pop-up saves the file, then waits for the student to tap "Open WhatsApp" (a real link, so the WhatsApp app opens). "Save .txt file again" and "Share file via..." (when the browser supports it) are fallbacks.
- The green "Download File & Open WhatsApp" button runs the same flow without the wait.

## Back-button navigation

Each page of the booth (Photo 1-3, Style, Cart, Confirmed) is a browser-history entry. The phone's Back button and the on-screen back arrow both go to the previous page the student was on; an open pop-up (WhatsApp guide, previews, copy editor) closes first. From the home page, Back leaves the site as usual.

## One .txt file per order

All designs in the cart (different themes, styles, copies) are packed into a single encrypted `A26-200.txt` (envelope magic unchanged, payload `v:8` with a `designs` array). The student sends one file. The print station (`work/`) unpacks it into Design 1, Design 2, ... under the same order. Old one-design-per-file `.txt` files still import. Metadata rows in Supabase are unchanged (one entry per design).


## Analytics

- The student booth records page views, section progression, photo upload attempts and successes, cart, checkout, order creation and WhatsApp hand-off.
- Student names, phone numbers and photo files are not copied into the analytics event table.
- The Print Station has an Analytics button in its top bar. Analytics uses a one-time email code for the existing authorized Supabase account `bnonlyuser@gmail.com`; the print desk itself remains in temporary open mode.
- The dashboard includes visitors, sessions, funnel conversion, sections reached, daily activity, traffic sources, device types, order value, payment/print status and recent orders without student contact details.
- Visitor funnel tracking starts only after the analytics-enabled student page is deployed. Historical orders remain available, but older visits and upload steps were never recorded and cannot be reconstructed.
