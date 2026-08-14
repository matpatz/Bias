# Paddle Catalog — Bias

Paddle amounts are strings in the lowest denomination (USD $10.00 = `"1000"`).
Fill in the Paddle IDs after you create each product/price so checkout + the webhook can reference them.

Prices marked **proposal** aren't in the app yet (the app only defines monthly) — the annual price follows the
standard "2 months free" rule (10 × monthly). Adjust before creating if you want something else.

---

## 1. Subscriptions — one product per plan, monthly + annual prices

| Product (Paddle) | Price name | Billing interval | Amount (`"cents"`) | USD | Paddle Product ID | Paddle Price ID |
|---|---|---|---|---|---|---|
| Bias — Basic | Basic Monthly | month | `"700"` | $7.00 | | |
| Bias — Basic | Basic Annual *(proposal)* | year | `"7000"` | $70.00 | | |
| Bias — Plus | Plus Monthly | month | `"1400"` | $14.00 | | |
| Bias — Plus | Plus Annual *(proposal)* | year | `"14000"` | $140.00 | | |

- **Free**: no product — it's sign-up only, nothing to buy.
- One product per plan (Basic, Plus) with both prices attached to it, per Paddle's model.

## 2. Top-Up tokens — one-time, per tier

Top-ups are variable quantity (1 token = 1 obfuscation, min 1, max 100 per purchase). Use **one-time prices with
quantity** in the checkout. The price charged depends on the buyer's tier, so expose only the matching price (or pick
it server-side from their plan).

| Product (Paddle) | Price name | Type | Amount (`"cents"`) | USD | Paddle Product ID | Paddle Price ID |
|---|---|---|---|---|---|---|
| Bias Top-Up Token — Free tier | Free Token | one-time | `"60"` | $0.60 | | |
| Bias Top-Up Token — Basic tier | Basic Token | one-time | `"30"` | $0.30 | | |
| Bias Top-Up Token — Plus tier | Plus Token | one-time | `"15"` | $0.15 | | |

## 3. Where these map in the app

- `web/src/lib/plans.ts` — subscription prices (`priceCents`): Free 0, Basic 700, Plus 1400; token prices
  (`tokenPriceCents`): Free 60, Basic 30, Plus 15.
- `supabase/functions/bias/index.ts` — `PLANS` mirrors the same values for API enforcement.
- When Paddle is wired up: `priceCents`/`tokenPriceCents` in `plans.ts` become the reference for what a price
  record must be; the Paddle price IDs here will be needed by the checkout redirect and the subscription/top-up
  webhooks.
