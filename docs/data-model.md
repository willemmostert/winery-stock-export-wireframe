# Data model

Full DDL with every derived view: [`../schema/schema.sql`](../schema/schema.sql). JSON Schemas per entity: [`../schema/json/`](../schema/json/).

```mermaid
erDiagram
    SKU ||--o{ LOT : "bottled as"
    LOT ||--o{ STOCK_POSITION : "stored in"
    BIN ||--o{ STOCK_POSITION : holds
    ZONE ||--o{ BIN : contains
    LOT ||--o{ MOVEMENT : "moved by"
    BIN ||--o{ MOVEMENT : "from / to"
    EXPORT_ORDER ||--o{ EXPORT_LINE : has
    SKU ||--o{ EXPORT_LINE : "ordered as"
    EXPORT_ORDER ||--o{ EXPORT_DOCUMENT : requires
    EXPORT_ORDER ||--o{ MOVEMENT : "dispatched by"
    STOCK_POSITION ||--o{ CYCLE_COUNT : "counted in"

    SKU {
        text sku_code PK
        text wine_name
        text cultivar
        text vintage
        text format
        int bottles_per_case
        numeric cost_per_bottle_zar
        numeric local_wholesale_zar
        numeric export_fob_usd
        int reorder_point_bottles
        int bottling_lead_weeks
    }
    ZONE {
        text zone_code PK
        text name
        bool is_bonded
    }
    BIN {
        text bin_code PK
        text zone_code FK
    }
    LOT {
        text lot_code PK
        text sku_code FK
        date bottled_on
        text lab_cert_ref
    }
    STOCK_POSITION {
        bigint id PK
        text lot_code FK
        text bin_code FK
        enum bond
        enum condition
        int bottles
    }
    MOVEMENT {
        bigint id PK
        text ref
        enum type
        text lot_code FK
        int bottles
        text from_bin
        text to_bin
        text export_order
    }
    EXPORT_ORDER {
        text order_ref PK
        text market
        text importer
        enum incoterm
        char currency
        numeric fx_to_zar
        enum container
        int pallets
        enum status
    }
    EXPORT_LINE {
        bigint id PK
        text order_ref FK
        text sku_code FK
        int cases
        numeric price_per_bottle
    }
    EXPORT_DOCUMENT {
        text order_ref FK
        text doc_type
        enum state
    }
    DRY_GOOD {
        text item_code PK
        text category
        int on_hand
        numeric weekly_usage
        int supplier_lead_weeks
        int safety_stock_weeks
    }
    CYCLE_COUNT {
        bigint id PK
        bigint stock_position_id FK
        int system_bottles
        int counted_bottles
    }
```

## Design choices worth keeping

| Choice | Why |
|---|---|
| Store **bottles**, never cases | Loose bottles, magnums (3/case) and halves (12/case) all reconcile. Cases are a display. |
| **Ledger first** (`movement`), balance second (`stock_position`) | Audit trail, easy reversal, and an AI agent can explain *why* a number changed. |
| Sign derived from movement type | Nobody types a minus sign wrong. |
| **Lot** between SKU and stock | Recalls, lab certificates and ageing work per batch, not per wine. |
| **Bond status** on the stock position | Excise: export stock stays in bond, local stock is duty paid. Same wine, different tax state. |
| FX rate stored **on the order** | Value stays the value you agreed, not today's rate. |
| Documents as rows, with `n_a` | Different markets need different packs (label approval only where required). |
| All maths in **views** | One definition of "available", shared by spreadsheet, app, API and agents. |
