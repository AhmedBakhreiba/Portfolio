# Arabic Palace customer website and owner dashboard

The customer site and owner dashboard are separate applications.

## Owner dashboard

The owner page opens directly with no login. It saves edits in `localStorage` for the current browser profile and device. It does not query Supabase and does not receive customer orders from the customer website. There is no demo order generator or sample business data. Empty sections stay empty until you enter local dashboard data.

The preserved `owner/config.js` file is not loaded by this no-login dashboard.

## Customer website Supabase setup

To enable online customer orders, configure `customer/config.js` with the Supabase Project URL and anon/publishable key. For a new project, run `supabase/schema.sql`, then `supabase/seed.sql`. Never use a service-role or secret key in browser code.

For an existing database that predates retry-safe order submissions, run `supabase/migrations/20261228_order_request_idempotency.sql` once. It adds an idempotency table and RPC without deleting restaurant records.

## Limitation

The customer site and no-login dashboard do not share order data. Secure cross-device Supabase data requires an authenticated owner or a server-side access layer. This page is intentionally local-only so opening the HTML does not ask for an account or show a fabricated connected state.
