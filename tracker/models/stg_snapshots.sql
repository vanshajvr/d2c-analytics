-- One row per size (variant) per store per day, with proper data types.
-- The quote settings are needed: DuckDB guesses them wrongly for some stores.
select
    snapshot_date::date as snapshot_date,
    collected_at::timestamptz as collected_at,
    brand,
    product_id::bigint as product_id,
    variant_id::bigint as variant_id,
    title,
    nullif(trim(product_type), '') as product_type,
    price::decimal(12, 2) as price,
    nullif(compare_at_price::decimal(12, 2), 0) as compare_at_price,
    price::decimal(12, 2) = 0 as is_free,
    case available when 'True' then true when 'False' then false end as in_stock
from read_csv(
    '{{ var("snapshots") }}',
    all_varchar = true, header = true, delim = ',', quote = '"', escape = '"'
)
qualify row_number() over (
    partition by brand, variant_id, snapshot_date order by collected_at desc
) = 1
