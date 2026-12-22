-- Winery Stock & Export Control: reference schema (PostgreSQL 14+)
-- A wireframe, not a product. Rename, extend or map to your own ERP/WMS.
-- Every derived number in the spreadsheet template is a VIEW here, so the
-- business logic lives in one place and any AI agent reads the same truth.

-- ─────────────────────────── Reference data ───────────────────────────

create table sku (
  sku_code               text primary key,              -- e.g. KH-PIN-23
  wine_name              text not null,
  cultivar               text not null,
  vintage                text not null,                 -- '2023' or 'NV'
  format                 text not null check (format in ('375ml','750ml','1.5L','3L')),
  bottles_per_case       int  not null check (bottles_per_case > 0),
  cost_per_bottle_zar    numeric(10,2) not null,
  local_wholesale_zar    numeric(10,2) not null,
  export_fob_usd         numeric(10,2),
  closure                text,
  reorder_point_bottles  int  not null default 0,
  bottling_lead_weeks    int  not null default 4,
  active                 boolean not null default true
);

create table zone (
  zone_code   text primary key,                         -- A, B, C, D
  name        text not null,                            -- 'B Temp-controlled 14C'
  temp_c      numeric(4,1),
  is_bonded   boolean not null default false
);

create table bin (
  bin_code    text primary key,                         -- B-04-2  (zone-rack-level)
  zone_code   text not null references zone,
  capacity_cases int
);

-- ─────────────────────────── Stock ───────────────────────────

create type bond_status    as enum ('in_bond','duty_paid');
create type stock_condition as enum ('good','label_scuffed','carton_damaged','qc_hold');

create table lot (
  lot_code      text primary key,                       -- L-PIN23-01
  sku_code      text not null references sku,
  bottled_on    date not null,
  lab_cert_ref  text                                    -- certificate of analysis id
);

-- One row per lot per bin. Quantities are always stored in BOTTLES.
create table stock_position (
  id            bigserial primary key,
  lot_code      text not null references lot,
  bin_code      text not null references bin,
  bond          bond_status not null,
  condition     stock_condition not null default 'good',
  hold_reason   text,
  bottles       int not null check (bottles >= 0),
  updated_at    timestamptz not null default now(),
  unique (lot_code, bin_code, bond)
);

-- ─────────────────────────── Ledger ───────────────────────────
-- Append-only. stock_position is the materialised result of this ledger.

create type movement_type as enum (
  'bottling_receipt','local_sale','export_dispatch','transfer','breakage',
  'samples_marketing','cellar_door','return_from_trade','count_adj_plus','count_adj_minus'
);

create table movement (
  id            bigserial primary key,
  ref           text unique not null,                   -- MV-0001
  occurred_at   timestamptz not null default now(),
  type          movement_type not null,
  lot_code      text not null references lot,
  bottles       int not null check (bottles > 0),       -- always positive, sign is derived
  from_bin      text references bin,
  to_bin        text references bin,
  export_order  text,                                   -- set when type = export_dispatch
  performed_by  text not null,
  note          text
);

create view movement_signed as
select m.*,
       case
         when type in ('bottling_receipt','return_from_trade','count_adj_plus') then  bottles
         when type = 'transfer'                                                 then  0
         else -bottles
       end as signed_bottles
from movement m;

-- ─────────────────────────── Exports ───────────────────────────

create type export_status as enum (
  'quote','awaiting_payment','production','booked','docs_pending','on_water','delivered'
);
create type incoterm as enum ('EXW','FCA','FOB','CIF','DAP','DDP');
create type container_type as enum ('20ft','40ft','LCL');

create table export_order (
  order_ref       text primary key,                     -- EX-26-101
  market          text not null,                        -- country
  importer        text not null,
  incoterm        incoterm not null,
  currency        char(3) not null,
  fx_to_zar       numeric(12,5) not null,               -- rate booked on the order
  container       container_type not null,
  pallets         int not null,
  reefer          boolean not null default false,
  etd             date,
  transit_days    int,
  status          export_status not null default 'quote',
  payment_terms   text
);

create table export_line (
  id              bigserial primary key,
  order_ref       text not null references export_order on delete cascade,
  sku_code        text not null references sku,
  cases           int not null check (cases > 0),
  price_per_bottle numeric(10,2) not null                -- in order currency
);

-- Document pack. 'n_a' when the market does not need it.
create type doc_state as enum ('yes','no','n_a');
create table export_document (
  order_ref   text not null references export_order on delete cascade,
  doc_type    text not null check (doc_type in (
                'export_certificate','certificate_of_analysis','certificate_of_origin',
                'label_approval','commercial_invoice','packing_list','bill_of_lading')),
  state       doc_state not null default 'no',
  file_url    text,
  primary key (order_ref, doc_type)
);

-- ─────────────────────────── Dry goods ───────────────────────────

create table dry_good (
  item_code           text primary key,
  description         text not null,
  category            text not null check (category in ('glass','closure','capsule','label','carton','logistics')),
  supplier            text,
  unit                text not null,
  on_hand             int not null default 0,
  weekly_usage        numeric(10,2) not null default 0,
  supplier_lead_weeks int not null,
  safety_stock_weeks  int not null,
  unit_cost_zar       numeric(10,2)
);

-- ─────────────────────────── Cycle counts ───────────────────────────

create table cycle_count (
  id              bigserial primary key,
  counted_on      date not null,
  stock_position_id bigint not null references stock_position,
  system_bottles  int not null,                         -- snapshot at count time
  counted_bottles int not null,
  counted_by      text not null,
  cause           text
);

-- ═════════════════════════ DERIVED VIEWS ═════════════════════════
-- These replace every formula in the spreadsheet template.

create view v_stock_on_hand as
select sp.id, l.sku_code, s.wine_name, sp.lot_code, l.bottled_on, b.zone_code, sp.bin_code,
       sp.bond, sp.condition, sp.hold_reason, sp.bottles,
       floor(sp.bottles / s.bottles_per_case)::int  as full_cases,
       sp.bottles % s.bottles_per_case              as loose_bottles,
       sp.bottles * s.cost_per_bottle_zar           as cost_value_zar,
       (extract(year from age(current_date, l.bottled_on))*12
        + extract(month from age(current_date, l.bottled_on)))::int as months_in_bottle,
       case
         when age(current_date, l.bottled_on) < interval '6 months'  then '0-6 m'
         when age(current_date, l.bottled_on) < interval '18 months' then '6-18 m'
         when age(current_date, l.bottled_on) < interval '36 months' then '18-36 m'
         else '36 m+' end                           as age_bucket
from stock_position sp
join lot l using (lot_code)
join sku s on s.sku_code = l.sku_code
join bin b on b.bin_code = sp.bin_code;

create view v_export_order as
select o.*,
       sum(el.cases * s.bottles_per_case)                       as bottles,
       sum(el.cases * s.bottles_per_case * el.price_per_bottle) as value_ccy,
       sum(el.cases * s.bottles_per_case * el.price_per_bottle) * o.fx_to_zar as value_zar,
       case o.container when '20ft' then o.pallets / 10.0
                        when '40ft' then o.pallets / 20.0 end   as container_fill,
       o.etd + o.transit_days                                    as eta,
       (select count(*) from export_document d
         where d.order_ref = o.order_ref and d.state = 'no')     as docs_missing
from export_order o
left join export_line el using (order_ref)
left join sku s on s.sku_code = el.sku_code
group by o.order_ref;

-- Available to promise = on hand - QC holds - committed to open export orders.
-- "Open" = not quote, not on_water, not delivered (stock already left or not yet promised).
create view v_reorder_planner as
with oh as (
  select sku_code, sum(bottles) on_hand,
         sum(bottles) filter (where condition = 'qc_hold') qc_hold
  from v_stock_on_hand group by sku_code),
committed as (
  select el.sku_code, sum(el.cases * s.bottles_per_case) bottles
  from export_line el join export_order o using (order_ref) join sku s using (sku_code)
  where o.status in ('awaiting_payment','production','booked','docs_pending')
  group by el.sku_code),
outbound as (
  select l.sku_code, -sum(signed_bottles) bottles
  from movement_signed m join lot l using (lot_code)
  where signed_bottles < 0 and occurred_at >= now() - interval '12 weeks'
  group by l.sku_code)
select s.sku_code, s.wine_name,
       coalesce(oh.on_hand,0)  on_hand,
       coalesce(oh.qc_hold,0)  qc_hold,
       coalesce(c.bottles,0)   committed_exports,
       coalesce(oh.on_hand,0) - coalesce(oh.qc_hold,0) - coalesce(c.bottles,0) as available_to_promise,
       coalesce(ob.bottles,0) / 12.0 as avg_weekly_out,
       s.reorder_point_bottles, s.bottling_lead_weeks,
       case
         when coalesce(oh.on_hand,0)-coalesce(oh.qc_hold,0)-coalesce(c.bottles,0) < 0 then 'OVERSOLD'
         when coalesce(oh.on_hand,0)-coalesce(oh.qc_hold,0)-coalesce(c.bottles,0) < s.reorder_point_bottles then 'BOOK_BOTTLING'
         when coalesce(ob.bottles,0) > 0 and
              (coalesce(oh.on_hand,0)-coalesce(oh.qc_hold,0)-coalesce(c.bottles,0)) / (ob.bottles/12.0) < s.bottling_lead_weeks
              then 'COVER_BELOW_LEAD_TIME'
         else 'OK' end as action
from sku s
left join oh        on oh.sku_code = s.sku_code
left join committed c on c.sku_code = s.sku_code
left join outbound ob on ob.sku_code = s.sku_code
where s.active;

create view v_dry_goods as
select d.*,
       case when weekly_usage = 0 then null else on_hand / weekly_usage end as weeks_cover,
       (current_date + ((on_hand / nullif(weekly_usage,0)) - supplier_lead_weeks - safety_stock_weeks) * 7 * interval '1 day')::date as order_by,
       case
         when on_hand / nullif(weekly_usage,0) < supplier_lead_weeks then 'ORDER_NOW'
         when on_hand / nullif(weekly_usage,0) < supplier_lead_weeks + safety_stock_weeks then 'ORDER_THIS_WEEK'
         else 'OK' end as status
from dry_good d;

create view v_cycle_count as
select c.*, sp.bin_code, l.sku_code,
       counted_bottles - system_bottles as variance,
       (counted_bottles - system_bottles)::numeric / nullif(system_bottles,0) as variance_pct,
       (counted_bottles - system_bottles) * s.cost_per_bottle_zar as value_variance_zar,
       abs((counted_bottles - system_bottles)::numeric / nullif(system_bottles,0)) > 0.02 as escalate
from cycle_count c
join stock_position sp on sp.id = c.stock_position_id
join lot l using (lot_code)
join sku s on s.sku_code = l.sku_code;

create view v_dashboard as
select
  (select sum(bottles)        from v_stock_on_hand)                          as bottles_on_hand,
  (select sum(cost_value_zar) from v_stock_on_hand)                          as stock_value_zar,
  (select sum(bottles)        from v_stock_on_hand where bond = 'in_bond')   as bottles_in_bond,
  (select sum(bottles)        from v_stock_on_hand where condition <> 'good')as bottles_on_hold,
  (select sum(value_zar)      from v_export_order  where status <> 'delivered') as open_export_value_zar,
  (select count(*)            from v_export_order  where docs_missing > 0 and status <> 'quote') as orders_not_doc_ready,
  (select count(*)            from v_reorder_planner where action <> 'OK')   as skus_needing_action,
  (select count(*)            from v_dry_goods where status = 'ORDER_NOW')   as dry_goods_order_now,
  (select sum(value_variance_zar) from v_cycle_count)                        as cycle_count_variance_zar;
