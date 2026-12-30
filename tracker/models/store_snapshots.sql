-- One row per store per successful snapshot, linked to that store's snapshots before and after.
-- A missed day has no row, so changes are always measured from the last successful snapshot.
with snapshots as (
    select brand, snapshot_date, min(collected_at) as collected_at
    from {{ ref('stg_snapshots') }}
    group by all
)

select
    *,
    lag(snapshot_date) over store as previous_date,
    lag(snapshot_date, 2) over store as date_before_previous,
    lead(snapshot_date) over store as next_date,
    round(date_diff('second', lag(collected_at) over store, collected_at) / 3600.0, 2)
        as hours_since_previous
from snapshots
window store as (partition by brand order by snapshot_date)
