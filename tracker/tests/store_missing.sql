-- Warns about each store and day without a snapshot, including days when every store was missed.
{{ config(severity = 'warn') }}

select b.brand, d.day::date as missing_date
from (select distinct brand from {{ ref('store_snapshots') }}) as b
cross join (
    select unnest(generate_series(min(snapshot_date), max(snapshot_date), interval 1 day)) as day
    from {{ ref('store_snapshots') }}
) as d
left join {{ ref('store_snapshots') }} as s
    on s.brand = b.brand and s.snapshot_date = d.day
where s.brand is null
