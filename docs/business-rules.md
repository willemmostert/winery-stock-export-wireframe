# Business rules

Every rule here is implemented once, in [`schema/schema.sql`](../schema/schema.sql) views, and mirrored as formulas in the spreadsheet template.

## Stock

| Rule | Definition |
|---|---|
| Total bottles | `full_cases × bottles_per_case + loose_bottles` |
| Cost value | `bottles × cost_per_bottle_zar` |
| Months in bottle | Whole months from `bottled_on` to today |
| Age bucket | 0-6 m, 6-18 m, 18-36 m, 36 m+ |
| On hold | `condition <> good`. Held stock is never available to promise. |
| Bond | `in_bond` = excise not yet paid (export or held). `duty_paid` = cleared for local sale. Moving stock from bond to duty paid is a tax event; model it as its own movement if your excise authority needs it. |

## Movements

| Type | Effect on stock |
|---|---|
| bottling_receipt, return_from_trade, count_adj_plus | + bottles |
| local_sale, export_dispatch, breakage, samples_marketing, cellar_door, count_adj_minus | − bottles |
| transfer | 0 overall: − from `from_bin`, + to `to_bin` |

A movement that would take a bin below zero is rejected.

## Planning

| Rule | Definition |
|---|---|
| Committed to exports | Bottles on export orders with status `awaiting_payment`, `production`, `booked` or `docs_pending`. Quotes are not committed; `on_water`/`delivered` stock has already left. |
| **Available to promise (ATP)** | `on_hand − qc_hold − committed_exports` |
| Avg weekly outbound | Outbound bottles in the last 12 weeks ÷ 12 |
| Weeks of cover | `ATP ÷ avg weekly outbound` |
| Action | `OVERSOLD` if ATP < 0 → `BOOK_BOTTLING` if ATP < reorder point → `COVER_BELOW_LEAD_TIME` if cover < bottling lead time → `OK` |

## Exports

| Rule | Definition |
|---|---|
| Order bottles | `Σ cases × bottles_per_case` |
| Value (ZAR) | `Σ bottles × price_per_bottle × fx_to_zar` (rate fixed on the order) |
| Container fill | 20ft = pallets ÷ 10, 40ft = pallets ÷ 20, LCL = n/a. Under 80% flagged amber, over 100% red. |
| ETA | `ETD + transit_days` |
| Docs ready | No document in state `no`. Required pack: export certificate, certificate of analysis, certificate of origin / EUR.1, label approval (only some markets), commercial invoice, packing list, bill of lading. |
| Status gate | Cannot move to `on_water` until docs are ready. Moving to `on_water` posts `export_dispatch` movements. |

Status flow: `quote → awaiting_payment → production → booked → docs_pending → on_water → delivered`

## Dry goods

| Rule | Definition |
|---|---|
| Weeks of cover | `on_hand ÷ weekly_usage` |
| Order by | `today + (cover − supplier_lead − safety_stock) weeks` |
| Status | `ORDER_NOW` if cover < supplier lead time → `ORDER_THIS_WEEK` if cover < lead + safety → `OK` |

## Cycle counts

| Rule | Definition |
|---|---|
| Variance | `counted − system` (system figure snapshotted at count time) |
| Escalate | `|variance ÷ system| > 2%` |
| Value variance | `variance × cost_per_bottle_zar` |
| Posting | Approved variance becomes a `count_adj_plus` / `count_adj_minus` movement. |
