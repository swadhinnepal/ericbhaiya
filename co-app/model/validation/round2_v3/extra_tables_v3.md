# Extra tables (v3, central XGBoost, leave-one-house-out)

## Error by true room level (1 kg/h)

| CONTAM room peak | rooms | median x-error | median predicted / true | 90th pct x-error |
|---|---|---|---|---|
| < 1 ppm | 286,005 | x1.77 | x1.28 | x7.8 |
| 1-9 | 126,063 | x2.12 | x0.66 | x7.6 |
| 9-70 | 94,054 | x2.52 | x0.47 | x11.9 |
| >= 70 | 27,207 | x2.38 | x0.46 | x18.9 |

## Spot reliability (raw worst-room prediction, no margin, 1 kg/h)

| raw worst-room prediction | spots | CONTAM median | share really >= 9 ppm | share really >= 70 ppm |
|---|---|---|---|---|
| 0-1 ppm | 18,861 | 0.0 | 2.9 % | 0.1 % |
| 1-3 ppm | 7,914 | 3.3 | 20.3 % | 0.4 % |
| 3-9 ppm | 6,349 | 9.8 | 53.2 % | 2.4 % |
| 9-20 ppm | 4,123 | 25.7 | 84.7 % | 10.9 % |
| 20-40 ppm | 3,763 | 47.0 | 93.1 % | 28.6 % |
| 40-70 ppm | 3,026 | 71.3 | 96.0 % | 51.0 % |
| 70-150 ppm | 3,369 | 106.5 | 98.7 % | 74.8 % |
| >= 150 ppm | 2,595 | 175.5 | 99.8 % | 93.3 % |
