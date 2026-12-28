"""Run a SQL file on the user sample, or on all users with --full.

Usage: python scripts/run.py sql/01_quality.sql [--full]
Every query reads the same view, `events`, so the SQL is identical for both.
"""
import sys
from pathlib import Path

import duckdb

ROOT = Path(__file__).resolve().parent.parent


def connect(folder):
    con = duckdb.connect()
    con.execute("SET memory_limit = '10GB'")
    con.execute(f"SET temp_directory = '{ROOT / 'data' / 'tmp'}'")
    con.execute(f"CREATE VIEW events AS SELECT * FROM '{ROOT / 'data' / folder}/*.parquet'")
    return con


def main(sql_file, folder):
    con = connect(folder)
    print(f"{sql_file} on {folder} data")
    for statement in duckdb.extract_statements(Path(sql_file).read_text()):
        result = con.sql(statement.query)
        if statement.type == duckdb.StatementType.SELECT:
            result.show(max_rows=100, max_width=200)


if __name__ == "__main__":
    main(sys.argv[1], "full" if "--full" in sys.argv else "sample")
