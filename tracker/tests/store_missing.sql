-- Warns about each store and day without a snapshot, including days when every store was missed.
-- Stores dropped on purpose are ignored from the day they stopped.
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
{%- for store, stopped in var('dropped_stores').items() %}
    and not (b.brand = '{{ store }}' and d.day >= '{{ stopped }}'::date)
{%- endfor %}
