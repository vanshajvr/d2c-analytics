"""Convert one month of REES46 events to Parquet, plus a 10% user sample.

Usage: python scripts/convert.py 2019-Oct
Reads data/raw/<month>.csv, or streams <month>.csv.zip without unzipping it to disk.
"""
import subprocess, sys
from pathlib import Path

import duckdb

DATA = Path(__file__).resolve().parent.parent / "data"
SAMPLE_PERCENT = 10


def main(month):
    csv, archive = DATA / "raw" / f"{month}.csv", DATA / "raw" / f"{month}.csv.zip"
    unzip = None
    if csv.exists():
        source = str(csv)
    else:
        unzip = subprocess.Popen(["unzip", "-p", str(archive)], stdout=subprocess.PIPE)
        source = f"/dev/fd/{unzip.stdout.fileno()}"

    full, sample = DATA / "full" / f"{month}.parquet", DATA / "sample" / f"{month}.parquet"
    for path in (full, sample):
        path.parent.mkdir(exist_ok=True)
    tmp = full.with_suffix(".tmp")

    con = duckdb.connect()
    con.execute("SET memory_limit = '5GB'; SET preserve_insertion_order = false")
    # user_bucket is 0-99 and depends only on the user ID, so a user is in the same bucket every month.
    con.execute(f"""
        COPY (
            SELECT *, (md5_number_lower(user_id::VARCHAR) % 100)::UTINYINT AS user_bucket
            FROM read_csv('{source}', header = true, auto_detect = false, delim = ',', quote = '"',
                timestampformat = '%Y-%m-%d %H:%M:%S UTC',
                columns = {{
                    'event_time': 'TIMESTAMP', 'event_type': 'VARCHAR', 'product_id': 'BIGINT',
                    'category_id': 'BIGINT', 'category_code': 'VARCHAR', 'brand': 'VARCHAR',
                    'price': 'DECIMAL(10,2)', 'user_id': 'BIGINT', 'user_session': 'VARCHAR'}})
        ) TO '{tmp}' (FORMAT parquet, COMPRESSION zstd)""")
    if unzip:
        unzip.stdout.close()
        if unzip.wait() != 0:
            sys.exit(f"{archive.name}: unzip failed")
    tmp.replace(full)
    con.execute(f"""
        COPY (SELECT * FROM '{full}' WHERE user_bucket < {SAMPLE_PERCENT})
        TO '{sample}' (FORMAT parquet, COMPRESSION zstd)""")

    for name, path in (("full", full), ("sample", sample)):
        rows, users = con.execute(f"SELECT count(*), count(DISTINCT user_id) FROM '{path}'").fetchone()
        print(f"{month} {name}: {rows:,} events, {users:,} users, {path.stat().st_size / 1e6:,.0f} MB")


if __name__ == "__main__":
    main(sys.argv[1])
