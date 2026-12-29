# Where an online store loses its shoppers

An analysis of 110 million events from a large multi-category online store in October and November 2019. It asks where shoppers drop out, which products convert, and which customers are worth keeping.

**Tools:** SQL (DuckDB), Python, Tableau. Every figure below covers all users, not a sample.

**Dashboard:** [Where shoppers drop out](https://public.tableau.com/app/profile/vanshaj.verma/viz/ecommerce_dashboard_17985390886750/Funnel) and [who comes back and buys again](https://public.tableau.com/app/profile/vanshaj.verma/viz/ecommerce_dashboard_17985390886750/Retention), on Tableau Public.

## Findings

| | Finding | What I would test |
|---|---|---|
| 1 | 89% of sessions with a product view never add anything to the cart | Product page changes in busy categories that convert poorly |
| 2 | Electronics converts about four times as well as furniture; price alone explains little | Conversion targets set by category |
| 3 | 23% of abandoned-cart sessions are followed by a purchase within 7 days | Cart reminders after 24 hours, against a control group |
| 4 | 16% of buyers bring in 67% of spend | A second-purchase offer in the first week |

### 1. Most sessions are lost before the cart

| Step | Sessions | % of views | % of previous step |
|---|---|---|---|
| Product view | 7,949,841 | 100% | |
| Cart | 846,225 | 10.6% | 10.6% |
| Purchase | 396,284 | 5.0% | 46.8% |

About 7.1 million sessions leave before the cart, against 450,000 between cart and purchase. Daily conversion ranged from 4.1% to 6.0%.

The biggest drop-off is not automatically the biggest opportunity. Raising either step by 10% would add the same number of purchases, as long as the other step held steady. Which one is easier to move is a question for a test.

**Test:** product page changes, such as clearer delivery details or reviews, starting with computers and furniture. Both get plenty of views but convert at under 3%.

### 2. Category matters more than price

![Conversion by category](charts/category_conversion.png)

Across the whole store, conversion barely changes with price: between 3.6% and 4.2% in all four price bands. That average hides a pattern. In every category except electronics, the most expensive band converts worst. In appliances it falls from 4.8% for products under 50 to 2.0% for those at 350 and over.

**Test:** separate conversion targets for each category. A single site-wide target mostly tracks electronics, which appears in 56% of purchase sessions.

### 3. An abandoned cart is not always a lost sale

I followed 116,753 sessions from 18–22 November that had a cart but no purchase. Within 7 days, 23% were followed by the same user buying something, and 11% by the same user buying a product from that cart.

Most of those who buy do it quickly:

| Time after the session | Sessions followed by a purchase | Share of all 7-day buyers |
|---|---|---|
| 1 hour | 7.3% | 32% |
| 24 hours | 14.5% | 64% |
| 3 days | 18.8% | 83% |
| 7 days | 22.8% | 100% |

**Test:** wait 24 hours, then send a reminder to a random half of the users who still have not bought. An instant reminder would take credit for many sales that were about to happen anyway, and the control group shows how many of the later ones would have happened too.

### 4. A small group of repeat buyers brings in most of the spend

![Buyers and spend by segment](charts/segments.png)

Of 175,845 buyers, 38% bought again on a different day within 30 days. Half of them did so within 6 days. Buyers whose first day of spending was in the top fifth came back more often (49%) than those in the bottom fifth (34%).

**Test:** a second-purchase offer in the first week, starting with high first-day spenders, again with a control group.

### Supporting result: weekly retention

![Weekly retention](charts/retention.png)

Among users first seen in the weeks of 15 and 22 October, 19% came back the following week. The earliest groups look better mainly because regular visitors are likely to appear in the first days of any dataset.

## The data problem that shaped the analysis

![Share of sessions with a cart event](charts/cart_tracking.png)

Cart events cannot be compared across the two months. On every day before 8 November, between 41% and 69% of purchase sessions have no cart event. From 8 November that falls to about 1%, outside the sale spike. Purchases barely changed on the day, so this looks like a change in tracking, not in how people shop. The dataset does not document it, so that is my interpretation.

14–17 November is also unusual. Traffic roughly tripled on 15–17 November, yet no purchases are recorded on the 15th and far more than usual on the 17th.

A funnel over both months would have shown a surge in cart use that probably never happened. I therefore use only 8–13 and 18–30 November for anything involving carts.

## Definitions

- **Funnel:** counted by session, and each step needs the ones before it. User-based rates rise with the length of the period, so they are not the headline.
- **Category and price splits:** a session counts once in each group it viewed, with the cart and purchase in the same group. Groups overlap, so they do not add up to the total.
- **Retention:** users are grouped by the week they were first seen, and any later visit counts. Only weeks with complete follow-up are shown.
- **Repeat purchase:** bought again on a different day within 30 days, for buyers whose first recorded purchase was on 1–14 October.
- **High spend:** the top 20% of those buyers by 30-day spend.

## Limits

- The data shows what happened, not why. The actions above are ideas to test, not proven gains.
- "First seen" does not mean new. Some users were customers before October, so repeat rates for truly new customers are probably lower.
- Two months is too short to measure lifetime value.
- The funnel dates fall around a November sale and include Black Friday, so 5.0% may not be the store's usual conversion rate.
- 32% of events have no category and appear as "Unknown".
- The files do not state a currency, so prices are in "price units".

## Run it yourself

You need Python 3.13 and about 15 GB of free disk space. I ran it on a Mac with 16 GB of memory.

1. Download `2019-Oct.csv.zip` and `2019-Nov.csv.zip` from [Kaggle](https://www.kaggle.com/datasets/mkechinov/ecommerce-behavior-data-from-multi-category-store) and put them in `data/raw/`.
2. Run:

```bash
python3.13 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/python scripts/convert.py 2019-Oct
.venv/bin/python scripts/convert.py 2019-Nov
.venv/bin/python scripts/run.py sql/02_funnel.sql --full
.venv/bin/python scripts/export.py
.venv/bin/python scripts/charts.py
```

Leave out `--full` to run a query on a 10% sample of users, which keeps each user's full history.

| Path | Contents |
|---|---|
| `sql/` | Numbered queries: data quality, funnel, splits, retention, repeat purchase |
| `scripts/` | Conversion, query runner, exports and charts |
| `exports/` | Summary CSVs behind the dashboard and charts |

## Data source

[eCommerce behavior data from multi category store](https://www.kaggle.com/datasets/mkechinov/ecommerce-behavior-data-from-multi-category-store), published on Kaggle by Michael Kechinov and collected by [REES46](https://rees46.com/). The raw data is not included in this repo.
