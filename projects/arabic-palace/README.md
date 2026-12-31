# Arabic Palace Restaurant

The final standalone pages are:

- Customer: `customer/arabic-palace-customer.html`
- Owner: `owner/arabic-palace-owner-dashboard.html`

The supplied integration package remains preserved in `integration/`, including its earlier customer and owner sources, config files, Supabase schema, seed data, migration, helper script, and setup notes.

In the final pages, `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `OWNER_EMAIL`, and `OWNER_PASSWORD` are blank. Without these values, customer orders and dashboard views use same-browser local/demo behavior. A hosted Supabase database and cross-device real-time order flow are therefore not configured or verified. Never put a service-role or secret key in these frontend pages.