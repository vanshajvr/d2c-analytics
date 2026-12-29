"""Forecast demand 7 days ahead for each store-product pair, and compare three models.

Usage: python scripts/forecast.py           practice: three earlier weeks, to choose settings
       python scripts/forecast.py --final   the untouched last week, 26 Jun to 2 Jul; saves CSVs to exports/

Every input is known on the day the forecast is made, assuming discounts and promotions are planned a week ahead.
Weather is left out: the file holds what happened, not what was forecast.
"""
import csv
import sys
from datetime import date, timedelta

import duckdb
import lightgbm as lgb
import numpy as np
from sklearn.linear_model import LinearRegression
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import StandardScaler

from run import ROOT, connect

LAST_ORIGIN = date(2024, 6, 25)
INPUTS = ["same_weekday", "last_same_weekday", "mean_7", "mean_14", "mean_28", "product_mean", "product_mean_7", "store_mean",
          "discount", "discount_change", "discount_28", "promotion", "promotion_28", "out_28", "holiday", "days_ahead"]
# Lowest average miss in the practice rounds, though every option was within 0.4 points
SETTINGS = {"objective": "regression", "num_leaves": 15, "learning_rate": 0.05, "n_estimators": 200, "min_child_samples": 100,
            "n_jobs": 4}


def load():
    con = connect("sample")
    for name in ("06_demand.sql", "07_lost_sales.sql", "08_forecast.sql"):
        for statement in duckdb.extract_statements((ROOT / "sql" / name).read_text()):
            if statement.type == duckdb.StatementType.CREATE:
                con.execute(statement.query)
    tables = {}
    for name, use_recorded in (("demand", "false"), ("recorded", "true")):
        t = con.execute(f"SELECT * FROM inputs({use_recorded}) ORDER BY store_id, product_id, day").fetchnumpy()
        t["origin"] = t["origin"].astype("datetime64[D]")
        t["X"] = np.column_stack([np.asarray(t[c], dtype=float) for c in INPUTS])
        assert not np.isnan(t["X"]).any()
        tables[name] = t
    return tables


def split(t, origin):
    """Train on every earlier origin whose 7 days had finished by this one."""
    return t["origin"] < np.datetime64(origin), t["origin"] == np.datetime64(origin)


def baseline(t, train, test):
    return t["same_weekday"][test]


def linear(t, train, test):
    # Discount effects scale with the size of the product, so they are multiplied by its usual sales
    base, X = t["mean_28"][:, None], t["X"]
    scaled = X[:, [INPUTS.index(c) for c in ("discount_change", "promotion", "holiday", "discount")]] * base
    X = np.hstack([X, scaled])
    model = make_pipeline(StandardScaler(), LinearRegression()).fit(X[train], t["target"][train])
    return np.clip(model.predict(X[test]), 0, None)


def trees(t, train, test, **changes):
    model = lgb.LGBMRegressor(**{**SETTINGS, **changes}, random_state=0, verbose=-1)
    model.fit(t["X"][train], t["target"][train])
    return np.clip(model.predict(t["X"][test]), 0, None)


def score(actual, guess):
    """Average miss and overall miss, both as a share of demand."""
    return np.abs(guess - actual).sum() / actual.sum(), guess.sum() / actual.sum() - 1


def practice(tables):
    t = tables["demand"]
    rounds = [LAST_ORIGIN - timedelta(days=7 * i) for i in (3, 2, 1)]
    options = {"baseline": baseline, "linear": linear}
    for objective in ("regression", "tweedie"):
        for leaves, count in ((15, 200), (31, 200), (63, 200), (31, 500)):
            options[f"trees {objective} {leaves} leaves x{count}"] = lambda t, a, b, o=objective, l=leaves, n=count: trees(
                t, a, b, objective=o, num_leaves=l, n_estimators=n)
    print(f"{'':34}" + "".join(f"{f'after {o:%-d %b}':>18}" for o in rounds) + f"{'average':>18}")
    for name, model in options.items():
        scores = []
        for origin in rounds:
            train, test = split(t, origin)
            scores.append(score(t["actual"][test], model(t, train, test)))
        scores.append(tuple(np.mean(scores, axis=0)))
        print(f"{name:34}" + "".join(f"{100 * e:9.1f}% {100 * b:+6.1f}%" for e, b in scores))


def save(name, header, rows):
    with open(ROOT / "exports" / f"{name}.csv", "w", newline="") as f:
        csv.writer(f, lineterminator="\n").writerows([header, *rows])
    print(f"{name}.csv: {len(rows)} rows")


def final(tables):
    t = tables["demand"]
    train, test = split(t, LAST_ORIGIN)
    r = tables["recorded"]   # same rows in the same order, so the split is shared
    assert (r["day"] == t["day"]).all() and (r["store_id"] == t["store_id"]).all() and (r["product_id"] == t["product_id"]).all()
    guesses = [("Baseline", "Estimated demand", baseline(t, train, test)),
               ("Linear regression", "Estimated demand", linear(t, train, test)),
               ("LightGBM", "Estimated demand", trees(t, train, test)),
               ("Linear regression", "Recorded sales", linear(r, train, test)),
               ("LightGBM", "Recorded sales", trees(r, train, test))]
    actual, stocked, days = t["actual"][test], t["fully_stocked"][test].astype(bool), t["day"][test]

    rows = []
    for group, keep in (("All days", np.ones(len(actual), bool)), ("No stockout", stocked)):
        for order, (model, learned_from, guess) in enumerate(guesses, 1):
            miss, bias = score(actual[keep], guess[keep])
            rows.append([group, order, model, learned_from, int(keep.sum()), round(miss, 6), round(bias, 6)])
            print(f"{group:12} {model:18} {learned_from:17} miss {100 * miss:5.1f}%  overall {100 * bias:+5.1f}%")
    save("forecast_models", ["days", "model_order", "model", "learned_from", "pair_days", "average_miss_rate", "overall_bias_rate"], rows)

    # Totals by day, where 100 = the average day of actual demand in this week
    level = actual.sum() / len(np.unique(days)) / 100
    save("forecast_daily", ["day", "actual_demand", "baseline", "linear_regression", "lightgbm"],
         [[str(d.astype("datetime64[D]")), *(round(v[days == d].sum() / level, 2) for v in (actual, *(g for _, _, g in guesses[:3])))]
          for d in np.unique(days)])


if __name__ == "__main__":
    tables = load()
    (final if "--final" in sys.argv else practice)(tables)
