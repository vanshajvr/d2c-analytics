# Where online sales are won and lost: one-page summary

I analysed 110 million shopping events from a large online store, and 90 days of hourly grocery sales, to find where sales are lost and what to do about it.

**[Open the live dashboard](https://public.tableau.com/app/profile/vanshaj.verma/viz/ecommerce_dashboard_17985390886750/Overview)** · [Full write-up and code](README.md)

[![Dashboard overview: 5 in 100 visits end in a purchase, 16 in 100 buyers bring in 67% of spend, 17 in 100 units of demand are lost](images/overview.png)](https://public.tableau.com/app/profile/vanshaj.verma/viz/ecommerce_dashboard_17985390886750/Overview)

| What I found | What I would do |
|---|---|
| **Only 5% of visits end in a purchase.** 89% never reach the cart. | Test product page changes in busy categories that convert poorly, such as computers and furniture |
| **23% of abandoned carts are followed by a purchase within 7 days**, most of them within 24 hours. | Wait 24 hours before sending a reminder, and measure it against a control group |
| **High-spending repeat buyers are 16% of buyers and bring in 67% of spend.** Half of repeat buyers return within 6 days. | Test a second-purchase offer in the first week |
| **About 17% of grocery demand is lost to empty shelves**, nearly half of it from 4pm. | Restock before the evening, starting with products that often run out |
| **Forecasts that ignore stockouts are 20–22% too low.** Correcting for them cuts that to 7–8%. | Correct sales for stockouts before forecasting |

## Why the numbers can be trusted

- **Cart tracking seems to have changed on 8 November**, which would have looked like a surge in cart use. I left out the affected dates.
- **I tested the lost-sales method** by hiding sales on days with no stockout and estimating them. Total lost sales came out within 1% of the real figure.
- **I scored the forecasts once**, on a final week the models had never seen.

## Main limits

The data comes from two different companies and shows what happened, not why. The actions are ideas to test, not proven gains. Lost sales are an estimate, and some shoppers will have bought something else instead.

**Tools:** SQL (DuckDB), Python (scikit-learn, LightGBM), dbt, Tableau
