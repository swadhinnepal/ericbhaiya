# Extra tables (v2, central XGBoost, leave-one-house-out)

## Error by true room level (1 kg/h)

| CONTAM room peak | rooms | median x-error | median predicted / true | 90th pct x-error |
|---|---|---|---|---|
| < 1 ppm | 167,532 | x1.56 | x1.27 | x5.2 |
| 1-9 | 202,937 | x1.60 | x0.93 | x3.8 |
| 9-70 | 128,117 | x1.86 | x0.66 | x5.0 |
| >= 70 | 34,743 | x2.00 | x0.53 | x6.9 |

## Spot reliability (raw worst-room prediction, no margin, 1 kg/h)

| raw worst-room prediction | spots | CONTAM median | share really >= 9 ppm | share really >= 70 ppm |
|---|---|---|---|---|
| 0-1 ppm | 9,198 | 0.5 | 0.2 % | 0.0 % |
| 1-3 ppm | 10,028 | 2.2 | 5.5 % | 0.0 % |
| 3-9 ppm | 9,953 | 7.1 | 38.3 % | 0.3 % |
| 9-20 ppm | 6,050 | 20.0 | 85.2 % | 3.3 % |
| 20-40 ppm | 5,112 | 39.8 | 95.4 % | 19.8 % |
| 40-70 ppm | 3,606 | 68.8 | 98.1 % | 48.7 % |
| 70-150 ppm | 3,608 | 115.1 | 99.2 % | 77.9 % |
| >= 150 ppm | 2,445 | 198.2 | 99.9 % | 94.1 % |
