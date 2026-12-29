"""Run a SQL file on the user sample, or on all users with --full.

Usage: python scripts/run.py sql/01_quality.sql [--full]
       python scripts/run.py sql/06_demand.sql sql/07_lost_sales.sql   (07 uses tables from 06)
Module 1 queries read the view `events`, so the SQL is identical for both.
Module 2 queries (06 onwards) read `demand`, which has no sample version.
"""
import sys
from pathlib import Path

import duckdb

ROOT = Path(__file__).resolve().parent.parent
DEMAND = ROOT / "data" / "raw" / "freshretailnet" / "train.parquet"   # module 2; the last 7 days sit in eval.parquet


def connect(folder):
    con = duckdb.connect()
    con.execute("SET memory_limit = '10GB'")
    con.execute(f"SET temp_directory = '{ROOT / 'data' / 'tmp'}'")
    con.execute(f"CREATE VIEW events AS SELECT * FROM '{ROOT / 'data' / folder}/*.parquet'")
    if DEMAND.exists():
        con.execute(f"CREATE VIEW demand AS SELECT * FROM '{DEMAND}'")
        con.execute(f"CREATE VIEW demand_final_week AS SELECT * FROM '{DEMAND.with_name('eval.parquet')}'")
    return con


def main(sql_files, folder):
    con = connect(folder)
    print(f"{', '.join(sql_files)} on {folder} data")
    for statement in duckdb.extract_statements("\n".join(Path(f).read_text() for f in sql_files)):
        result = con.sql(statement.query)
        if statement.type == duckdb.StatementType.SELECT:
            result.show(max_rows=100, max_width=200)


if __name__ == "__main__":
    main([a for a in sys.argv[1:] if a != "--full"], "full" if "--full" in sys.argv else "sample")
