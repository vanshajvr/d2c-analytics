select brand, variant_id, snapshot_date
from {{ ref('daily_changes') }}
group by all
having count(*) > 1
