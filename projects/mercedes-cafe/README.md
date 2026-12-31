# Mercedes Cafe

The customer website and owner dashboard are separate, self-contained HTML pages:

- Customer: `customer/mercedes-cafe-online.html`
- Owner: `owner/mercedes-cafe-owner-dashboard-live.html`

Both pages currently contain Firebase `PASTE_*` placeholders. No Firebase project, owner account, or Firestore rules were supplied, so shared hosted orders and real-time updates are not configured. The customer and owner pages include local/demo behavior for exploration. To enable shared order data, configure the same Firebase web app in both files, enable Anonymous Authentication for customer submissions and Email/Password Authentication for the owner, then apply appropriate Firestore security rules.

The customer footer's Owner link and the dashboard's customer-site link both point to the included page. Both pages should be hosted over HTTP(S) for their live Firebase features.