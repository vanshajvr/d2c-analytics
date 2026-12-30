-- One row per size per store snapshot: what changed since that store's last successful snapshot.
-- Includes sizes that have just disappeared. A store's first snapshot has nothing to compare with.
with sizes as (
    select d.*, s.variant_id, any_value(s.product_id) as product_id
    from {{ ref('store_snapshots') }} as d
    inner join {{ ref('stg_snapshots') }} as s
        on s.brand = d.brand and s.snapshot_date in (d.snapshot_date, d.previous_date)
    where d.previous_date is not null
    group by all
),

first_seen as (
    select brand, variant_id, min(snapshot_date) as first_date
    from {{ ref('stg_snapshots') }}
    group by all
),

joined as (
    select
        z.brand,
        z.snapshot_date,
        z.previous_date,
        z.next_date,
        z.product_id,
        z.variant_id,
        now.variant_id is not null as is_listed,
        was.variant_id is not null as was_listed,
        after.variant_id is not null as is_listed_next,
        f.first_date,
        was.price as price_before,
        now.price,
        coalesce(was.is_free, false) or coalesce(now.is_free, false) as is_free,
        was.in_stock as in_stock_before,
        now.in_stock,
        after.in_stock as in_stock_next,
        older.in_stock as in_stock_two_before
    from sizes as z
    inner join first_seen as f
        on f.brand = z.brand and f.variant_id = z.variant_id
    left join {{ ref('stg_snapshots') }} as now
        on now.brand = z.brand and now.variant_id = z.variant_id
        and now.snapshot_date = z.snapshot_date
    left join {{ ref('stg_snapshots') }} as was
        on was.brand = z.brand and was.variant_id = z.variant_id
        and was.snapshot_date = z.previous_date
    left join {{ ref('stg_snapshots') }} as older
        on older.brand = z.brand and older.variant_id = z.variant_id
        and older.snapshot_date = z.date_before_previous
    left join {{ ref('stg_snapshots') }} as after
        on after.brand = z.brand and after.variant_id = z.variant_id
        and after.snapshot_date = z.next_date
)

select
    brand,
    snapshot_date,
    previous_date,
    product_id,
    variant_id,
    is_listed,
    price_before,
    price,
    in_stock_before,
    in_stock,
    in_stock_next,
    is_listed and not was_listed and first_date = snapshot_date as is_launch,
    is_listed and not was_listed and first_date < snapshot_date as is_relisted,
    not is_listed as is_removed,
    coalesce(price < price_before and not is_free, false) as is_price_cut,
    coalesce(price > price_before and not is_free, false) as is_price_rise,
    -- A sell-out counts only once the next snapshot shows the size still out of stock.
    case
        when not coalesce(in_stock_before and not in_stock, false) then null
        when next_date is null then 'pending'
        when not is_listed_next then 'removed next'
        when in_stock_next then 'back next'
        else 'confirmed'
    end as sell_out_status,
    -- Back after a single snapshot out of stock is not a restock, to match the sell-out rule.
    coalesce(not in_stock_before and in_stock, false)
        and not coalesce(in_stock_two_before, false) as is_restock
from joined
