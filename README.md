# Where online sales are won and lost: shoppers, stockouts and forecasts

Two questions, two public datasets:

1. **Shoppers:** where do they drop out, and which ones come back? 110 million events from a large multi-category online store, October and November 2019.
2. **Stockouts:** how much demand do empty shelves hide, and what does that do to a forecast? 90 days of hourly sales for 6,427 store-product pairs at a fresh grocery retailer, March to June 2024.

**Short on time?** Read the [one-page summary](SUMMARY.md).

**Tools:** SQL (DuckDB), Python (scikit-learn, LightGBM), dbt, Tableau.

**Live dashboard on Tableau Public:** [Overview](https://public.tableau.com/app/profile/vanshaj.verma/viz/ecommerce_dashboard_17985390886750/Overview) · [Funnel](https://public.tableau.com/app/profile/vanshaj.verma/viz/ecommerce_dashboard_17985390886750/Funnel) · [Retention](https://public.tableau.com/app/profile/vanshaj.verma/viz/ecommerce_dashboard_17985390886750/Retention) · [Demand](https://public.tableau.com/app/profile/vanshaj.verma/viz/ecommerce_dashboard_17985390886750/Demand)

[![Overview page of the dashboard: 5 in 100 visits end in a purchase, 16 in 100 buyers bring in 67% of spend, 17 in 100 units of demand are lost](images/overview.png)](https://public.tableau.com/app/profile/vanshaj.verma/viz/ecommerce_dashboard_17985390886750/Overview)

## Findings

| | Finding | What I would do or test |
|---|---|---|
| 1 | 89% of sessions with a product view never add anything to the cart | Product page changes in busy categories that convert poorly |
| 2 | Electronics converts about four times as well as furniture; price alone explains little | Conversion targets set by category |
| 3 | 23% of abandoned-cart sessions are followed by a purchase within 7 days | Cart reminders after 24 hours, against a control group |
| 4 | High-spending repeat buyers are 16% of buyers and bring in 67% of spend | A second-purchase offer in the first week |
| 5 | About 17% of demand is lost to stockouts, nearly half of it from 4pm | Restock before the evening, starting with products that often run out |
| 6 | Forecasts trained on recorded sales come out 20–22% too low; correcting for stockouts cuts that to 7–8% | Correct sales for stockouts before forecasting |
| 7 | Sales are higher on discount days, but nearly all deep discounts were also promoted | A store test that separates the two |

## Shoppers

[![Funnel page of the dashboard](images/funnel.png)](https://public.tableau.com/app/profile/vanshaj.verma/viz/ecommerce_dashboard_17985390886750/Funnel)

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

[![Retention page of the dashboard](images/retention.png)](https://public.tableau.com/app/profile/vanshaj.verma/viz/ecommerce_dashboard_17985390886750/Retention)

I followed 175,845 buyers for 30 days after their first recorded purchase, and split them by whether they bought again on a different day and whether they were in the top 20% by spend:

| Buyer group | Buyers | Share of buyers | Share of spend |
|---|---|---|---|
| **Bought again, high spend** | **27,596** | **16%** | **67%** |
| Bought again, lower spend | 39,530 | 22% | 11% |
| Bought once, high spend | 7,573 | 4% | 8% |
| Bought once, lower spend | 101,146 | 58% | 15% |

The first group is 27,596 of 175,845 buyers (16%) and 104.0 million of 155.7 million price units (67%). A large share is partly built in, because high spend is part of how the group is defined. The query is [`sql/05_repeat_segments.sql`](sql/05_repeat_segments.sql).

Of all these buyers, 38% bought again on a different day within 30 days. Half of them did so within 6 days. Buyers whose first day of spending was in the top fifth came back more often (49%) than those in the bottom fifth (34%).

**Test:** a second-purchase offer in the first week, starting with high first-day spenders, again with a control group.

### Supporting result: weekly retention

Among users first seen in the weeks of 15 and 22 October, 19% came back the following week. The earliest groups look better mainly because regular visitors are likely to appear in the first days of any dataset.

### The data problem that shaped this part

Cart events cannot be compared across the two months. On every day before 8 November, between 41% and 69% of purchase sessions have no cart event. From 8 November that falls to about 1%, outside the sale spike. Purchases barely changed on the day, so this looks like a change in tracking, not in how people shop. The dataset does not document it, so that is my interpretation.

14–17 November is also unusual. Traffic roughly tripled on 15–17 November, yet no purchases are recorded on the 15th and far more than usual on the 17th.

A funnel over both months would have shown a surge in cart use that probably never happened. I therefore use only 8–13 and 18–30 November for anything involving carts.

## Demand and stockouts

[![Demand page of the dashboard](images/demand.png)](https://public.tableau.com/app/profile/vanshaj.verma/viz/ecommerce_dashboard_17985390886750/Demand)

This part covers one product category in one city: 45 products in 289 stores, from 6:00 to 22:00. The data flags the hours when a product was out of stock. It has no stock quantities, prices or costs, and its sales figures are scaled, so results are given as percentages.

### 5. Empty shelves hide about 17% of demand

At 6:00, 5% of products are out of stock. By 21:00 it is 39%. Recorded sales only show what sold before the shelf emptied, so I estimated the rest. For each out-of-stock hour, I used what that product normally sells in that store at that hour, adjusted for how the day was going before it ran out.

To test the method, I took days with no stockout, hid the hours after a made-up one, and compared each estimate with the real sales:

| Method | Average miss per day | Error in total lost sales |
|---|---|---|
| Ignore stockouts | 41% | 100% too low |
| Normal day | 16% | 7% too low |
| **Adjusted normal day** | **16%** | **less than 1% too high** |

By this estimate, 17% of demand was lost, and 47% of that loss came from 4pm onwards.

### 6. Forecasts that ignore stockouts come out too low

I forecast demand for each product, store and day, up to 7 days ahead. Settings were chosen on three earlier weeks. The final week, 26 June to 2 July, was scored once.

| Model | Trained on | Average miss | Overall |
|---|---|---|---|
| Average of the last four same weekdays | Corrected demand | 29.1% | 13% too low |
| Linear regression | Corrected demand | 27.3% | 8% too low |
| LightGBM | Corrected demand | 26.8% | 7% too low |
| Linear regression | Recorded sales | 31.1% | 22% too low |
| LightGBM | Recorded sales | 30.9% | 20% too low |

Correcting the data mattered more than the choice of model. This does not rest only on my lost-sales estimate: on days with no stockout, where true demand is known, the models trained on recorded sales were still 12–14% too low, and the other two trained models were within 1%.

**Recommendation:** use linear regression on corrected demand. LightGBM is only half a point better and harder to explain.

### 7. Discounts and promotions cannot be separated here

Compared with days at 0–5% off, sales are 25% higher at 10–20% off and 70% higher at over 30% off. But at least 98% of the days with 10% off or more were also promoted, so the data cannot say whether the price or the promotion did the work.

### How I'd test discounts

Assign stores at random to four groups, balanced by size and usual sales:

| | No promotion | Promotion |
|---|---|---|
| **No discount** | Control | Promotion only |
| **20% off** | Discount only | Both |

- **Measure:** profit per store per day, with units sold alongside it. A discount can raise sales and still lose money.
- **Run it** for whole weeks, because demand rises at weekends, and set the length beforehand from the smallest gain worth acting on.
- **Watch** stockouts, which would hide part of the effect, and sales of similar products, which a discount may simply take from.
- **Decide** by comparing the groups: discount only against control gives the effect of price, promotion only against control gives the effect of promotion, and the last group shows whether they work better together.

## In progress: clothing store tracker

How fast do clothing brands sell out and restock? Since 28 December 2026, a daily GitHub Actions job has collected public prices and stock from 11 clothing stores. The job and its snapshots are in a private repo. The dbt models that process them are here, in [`tracker/`](tracker/):

- **Models:** clean the snapshots, compare each store with its last successful one, and summarise the changes by brand.
- **Counting rule:** a sell-out counts only if the size is still out of stock in the next snapshot.
- **Tests:** six data checks, including one row per size per day and a warning when a store is missing, and two unit tests of the counting rules.

There are no findings yet, because it needs more days of data.

## Definitions

- **Funnel:** counted by session, and each step needs the ones before it. User-based rates rise with the length of the period, so they are not the headline.
- **Category and price splits:** a session counts once in each group it viewed, with the cart and purchase in the same group. Groups overlap, so they do not add up to the total.
- **Retention:** users are grouped by the week they were first seen, and any later visit counts. Only weeks with complete follow-up are shown.
- **Repeat purchase:** bought again on a different day within 30 days, for buyers whose first recorded purchase was on 1–14 October.
- **High spend:** the top 20% of those buyers by 30-day spend.
- **Demand:** recorded sales plus the estimated sales lost while out of stock.
- **Average miss:** the total size of the forecast errors as a share of total demand. **Overall** is the total forecast against total demand.

## Limits

**Both parts**

- The data shows what happened, not why. The actions above are ideas to test, not proven gains.

**Shoppers**

- "First seen" does not mean new. Some users were customers before October, so repeat rates for truly new customers are probably lower.
- Two months is too short to measure lifetime value.
- The funnel dates fall around a November sale and include Black Friday, so 5.0% may not be the store's usual conversion rate.
- 32% of events have no category and appear as "Unknown".
- The files do not state a currency, so prices are in "price units".

**Demand and stockouts**

- Lost sales are an estimate. Products often run out because demand was unusually high, so the real loss could be larger.
- The loss is per product. Some shoppers will have bought something else, so the stores themselves lost less than 17%.
- A miss of about 27% per product, store and day is still large. All the models also missed a jump in demand on Sunday 30 June.
- The forecasts assume that discounts and promotions are planned a week ahead.
- One category in one city may not represent the rest of the business.

## Run it yourself

You need Python 3.13 and about 15 GB of free disk space. On a Mac, LightGBM also needs `brew install libomp`. I ran it on a Mac with 16 GB of memory.

1. Download `2019-Oct.csv.zip` and `2019-Nov.csv.zip` from [Kaggle](https://www.kaggle.com/datasets/mkechinov/ecommerce-behavior-data-from-multi-category-store) and put them in `data/raw/`.
2. Download `train.parquet` and `eval.parquet` from [Hugging Face](https://huggingface.co/datasets/Dingdong-Inc/FreshRetailNet-50K/tree/main/data) and put them in `data/raw/freshretailnet/`.
3. Run:

```bash
python3.13 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/python scripts/convert.py 2019-Oct
.venv/bin/python scripts/convert.py 2019-Nov
.venv/bin/python scripts/run.py sql/02_funnel.sql --full
.venv/bin/python scripts/export.py
.venv/bin/python scripts/run.py sql/06_demand.sql sql/07_lost_sales.sql
.venv/bin/python scripts/forecast.py --final
```

Leave out `--full` to run a query on a 10% sample of users, which keeps each user's full history. The demand queries have no sample version.

| Path | Contents |
|---|---|
| `sql/` | Numbered queries: data quality, funnel, splits, retention, repeat purchase, demand, lost sales, forecast inputs |
| `scripts/` | Conversion, query runner, exports and forecast |
| `exports/` | Summary CSVs behind the dashboard |
| `images/` | Screenshots of the dashboard |
| `tracker/` | dbt models and tests for the clothing store tracker (in progress) |

## Data sources

**Shoppers:** [eCommerce behavior data from multi category store](https://www.kaggle.com/datasets/mkechinov/ecommerce-behavior-data-from-multi-category-store), published on Kaggle by Michael Kechinov and collected by [REES46](https://rees46.com/).

**Demand:** [FreshRetailNet-50K](https://huggingface.co/datasets/Dingdong-Inc/FreshRetailNet-50K) by Dingdong-Inc, licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). I used one city and one category, and calculated the summaries and estimates myself. Paper: Wang et al. (2025), [*FreshRetailNet-50K: A Stockout-Annotated Censored Demand Dataset for Latent Demand Recovery and Forecasting in Fresh Retail*](https://arxiv.org/abs/2505.16319).

The raw data is not included in this repo.
