select brand, variant_id, snapshot_date
from {{ ref('stg_snapshots') }}
group by all
having count(*) > 1
