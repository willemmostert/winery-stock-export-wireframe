# Winery Stock & Export Control: wireframe

A blueprint for a wine estate's warehouse and export system. It covers finished-goods stock by batch and bin, bonded vs duty-paid stock, a movement ledger, export orders with their document packs, reorder planning, packaging (dry goods) and cycle counts.

It is a **wireframe, not a product**. It gives you the data model, the business rules, an API shape, AI tool definitions and low-fi screens. Take what fits, map it onto your own ERP / WMS / database, and plug it into your AI stack.

> All companies, importers, suppliers and figures in this repo are fictional sample data.

**▶ Clickable screens:** open [`wireframes/index.html`](wireframes/index.html) in a browser (or the GitHub Pages link in the repo's About panel).

---

## What's in the box

| Path | What it is | Use it for |
|---|---|---|
| [`docs/data-model.md`](docs/data-model.md) | Entity diagram and design choices | Understanding the shape before mapping it |
| [`docs/business-rules.md`](docs/business-rules.md) | Every calculation in plain language | Checking your system does the same maths |
| [`schema/schema.sql`](schema/schema.sql) | PostgreSQL tables + views for every derived number | Standing up a working database in minutes |
| [`schema/json/`](schema/json/) | JSON Schema per entity | Validation, codegen, structured AI outputs |
| [`api/openapi.yaml`](api/openapi.yaml) | OpenAPI 3.1 REST spec | Building or mocking the backend |
| [`ai/tools.json`](ai/tools.json) | 12 agent tools (7 read, 5 write with confirmation) | Anthropic tool use, OpenAI functions, or an MCP server |
| [`ai/agent-system-prompt.md`](ai/agent-system-prompt.md) | Starter system prompt with domain rules | Your stock / export assistant |
| [`wireframes/index.html`](wireframes/index.html) | 11 low-fi screens, no dependencies | Front-end scope and layout |
| [`sample-data/`](sample-data/) | CSVs: SKUs, stock, movements, export orders, dry goods | Seeding a test database |
| [`template/`](template/) | The working Excel version, every number a live formula | Running it today, before any software exists |

## The model in one paragraph

Each **wine (SKU)** is bottled in **lots**. Lots sit in **bins** inside **zones**, as **stock positions** that are either *in bond* or *duty paid* and either *good* or *on hold*. Stock only ever changes through the **movement ledger**. **Export orders** carry lines, a container, a booked FX rate and a **document pack**, and when they ship they post dispatch movements. **Available to promise** = on hand − holds − stock committed to open export orders, and that drives the **reorder planner**. **Dry goods** (glass, corks, labels, cartons) have their own cover and order-by dates, because no packaging means no bottling run. **Cycle counts** check the system against the shelf.

## Screens

Dashboard · Stock on hand · Record movement · Movement ledger · Cycle count · Reorder planner · Dry goods · Export orders (table + board) · Order detail with document pack · SKU master · AI assistant panel.

## Integrating

1. **Map, don't copy.** Match the entities in `docs/data-model.md` to what you already have. Most ERPs have SKU, location and stock already. The usual gaps are *lot*, *bond status*, *document pack* and *ATP net of export commitments*.
2. **Keep the ledger rule.** Whatever your storage, stock should only change through movements. That gives you an audit trail, and it lets an AI agent explain *why* a number changed.
3. **Put the maths in one place.** `schema.sql` keeps every derived figure in views. Do the same in your system, whether as views, a service layer or dbt models, so the app, reports and agents all agree.
4. **Wire the AI.**
   - *Tool use / function calling:* load `ai/tools.json`, give each tool a handler that hits your API, and use `ai/agent-system-prompt.md` as the system prompt.
   - *MCP:* wrap each tool as an MCP tool on a server in front of your API. Read tools can auto-run. Write tools (`requires_confirmation: true`) should need a human approval.
   - *RAG / docs:* point your retrieval at `docs/` so the agent knows the rules, not just the data.
5. **Seed and test.** `psql -f schema/schema.sql`, load `sample-data/*.csv`, then check `select * from v_dashboard;` against the template workbook's Dashboard tab.

## Quick start (PostgreSQL)

```bash
createdb winery
psql winery -f schema/schema.sql
# load reference + sample data with your tool of choice (\copy, dbt seed, etc.)
psql winery -c "select * from v_reorder_planner where action <> 'OK';"
```

The CSVs follow the spreadsheet layout (one stock row per lot per bin, cases + loose bottles). A small loader needs to split them into `lot`, `bin` and `stock_position` and convert cases to bottles.

## Not covered (deliberately)

Purchasing / POs, invoicing and payments, excise returns, bulk wine in tank (pre-bottling), bill of materials per bottling run, multi-warehouse, user roles. Each one is a natural next module. The data model leaves room for them.

## License

MIT. Use it however you like.
