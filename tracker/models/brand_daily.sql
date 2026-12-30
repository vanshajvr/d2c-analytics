-- One row per store per snapshot, for Tableau.
-- Sell-outs stay empty until the next snapshot confirms them. Rates are per 24 hours,
-- because the time between snapshots varies.
with listings as (
    select
        brand,
        snapshot_date,
        count(distinct product_id) as products,
        count(*) as sizes,
        count(*) filter (where in_stock) as sizes_in_stock,
        avg((coalesce(compare_at_price > price, false))::int) filter (where not is_free)
            as discounted_share,
        median(1 - price / compare_at_price) filter (where compare_at_price > price and not is_free)
            as median_discount
    from {{ ref('stg_snapshots') }}
    group by all
),

size_changes as (
    select
        brand,
        snapshot_date,
        count(*) filter (where in_stock_before) as sizes_in_stock_before,
        count(*) filter (where sell_out_status = 'confirmed') as sizes_sold_out,
        count(*) filter (where is_restock) as sizes_restocked,
        count(*) filter (where is_launch) as sizes_launched,
        count(*) filter (where is_removed) as sizes_removed,
        count(distinct product_id) filter (where is_price_cut) as products_price_cut,
        count(distinct product_id) filter (where is_price_rise) as products_price_rise,
        count(distinct product_id) filter (where sell_out_status = 'confirmed')
            as products_with_size_sold_out
    from {{ ref('daily_changes') }}
    group by all
),

-- Had stock before, then every listed size was out in this snapshot and the next.
products_out as (
    select brand, snapshot_date, count(*) as products_sold_out
    from (
        select brand, snapshot_date, product_id
        from {{ ref('daily_changes') }}
        group by all
        having bool_or(in_stock_before)
            and bool_or(in_stock) = false
            and bool_or(in_stock_next) = false
    )
    group by all
)

select
    d.brand,
    d.snapshot_date,
    d.previous_date,
    d.hours_since_previous,
    l.products,
    l.sizes,
    l.sizes_in_stock,
    l.sizes_in_stock / l.sizes as in_stock_share,
    l.discounted_share,
    l.median_discount,
    c.sizes_in_stock_before,
    case when d.next_date is not null then c.sizes_sold_out end as sizes_sold_out,
    case when d.next_date is not null
        then c.sizes_sold_out / nullif(c.sizes_in_stock_before, 0) * 24 / d.hours_since_previous
    end as sell_out_rate_24h,
    case when d.next_date is not null then c.products_with_size_sold_out end
        as products_with_size_sold_out,
    case when d.next_date is not null and d.previous_date is not null
        then coalesce(p.products_sold_out, 0) end as products_sold_out,
    c.sizes_restocked,
    c.sizes_launched,
    c.sizes_removed,
    c.products_price_cut,
    c.products_price_rise
from {{ ref('store_snapshots') }} as d
inner join listings as l using (brand, snapshot_date)
left join size_changes as c using (brand, snapshot_date)
left join products_out as p using (brand, snapshot_date)
