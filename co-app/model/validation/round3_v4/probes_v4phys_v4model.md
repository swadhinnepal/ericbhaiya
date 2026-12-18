### v4 physics, v4 leave-one-house-out model, v4 boundaries, shipped v4 m9

**ceiling factor, boundary = 0.9** (300 situations, 105 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| 0.8 | x1.00 | x0.99 | x1.05 | 25 % | x4.4 | x2.2 | x2.8 |
| **0.9** | x1.00 | x1.00 | x1.00 | 0 % | x4.7 | x1.9 | x1.5 |
| 1.0 | x1.00 | x1.01 | x1.30 | 40 % | x4.4 | x9.9 | x0.9 |
| 1.2 | x0.98 | x1.02 | x2.07 | 51 % | x5.6 | x14.3 | x0.9 |
| 1.35 | x0.98 | x1.04 | x2.89 | 55 % | x6.0 | x14.2 | x0.9 |

**ceiling factor, boundary = 1.2** (300 situations, 105 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| 0.8 | x1.03 | x0.96 | x1.18 | 35 % | x4.4 | x2.2 | x2.8 |
| 0.9 | x1.02 | x0.98 | x1.15 | 31 % | x4.7 | x1.9 | x1.5 |
| 1.0 | x1.01 | x0.98 | x1.11 | 30 % | x4.4 | x9.9 | x0.9 |
| **1.2** | x1.00 | x1.00 | x1.00 | 0 % | x5.6 | x14.3 | x0.9 |
| 1.35 | x0.99 | x1.01 | x1.37 | 48 % | x6.0 | x14.2 | x0.9 |

**distance to outline (m), boundary = 20.0** (300 situations, 300 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| 10.0 | x3.47 | x3.47 | x81.50 | 100 % | x6.3 | x11.1 | x3.9 |
| 15.0 | x1.58 | x1.58 | x5.62 | 100 % | x2.9 | x3.5 | - |
| **20.0** | x1.00 | x1.00 | x1.00 | 0 % | x2.1 | - | - |
| 25.0 | x0.72 | x0.72 | x0.80 | 1 % | x1.8 | - | - |
| 30.0 | x0.56 | x0.56 | x0.67 | 1 % | x1.6 | - | - |
| 40.0 | x0.38 | x0.38 | x0.51 | 1 % | x1.5 | - | - |

**leak factor, boundary = 0.6** (300 situations, 124 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| 0.3 | x0.82 | x0.92 | x1.01 | 7 % | x4.0 | x7.5 | x0.5 |
| 0.45 | x0.93 | x0.98 | x1.00 | 7 % | x4.0 | x7.5 | x0.5 |
| **0.6** | x1.00 | x1.00 | x1.00 | 0 % | x4.1 | x7.5 | x3.0 |
| 1.0 | x1.09 | x1.05 | x1.38 | 57 % | x3.8 | x6.5 | x2.7 |
| 2.0 | x1.18 | x1.23 | x2.02 | 62 % | x4.2 | x6.1 | x2.0 |
| 2.5 | x1.20 | x1.25 | x2.21 | 65 % | x4.4 | x6.1 | x2.0 |
| 3.0 | x1.22 | x1.25 | x2.38 | 65 % | x4.5 | x6.1 | x2.0 |

**leak factor, boundary = 2.0** (300 situations, 124 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| 0.3 | x0.72 | x0.73 | x1.05 | 14 % | x4.0 | x7.5 | x0.5 |
| 0.45 | x0.80 | x0.78 | x1.04 | 14 % | x4.0 | x7.5 | x0.5 |
| 0.6 | x0.85 | x0.82 | x1.03 | 11 % | x4.1 | x7.5 | x3.0 |
| 1.0 | x0.93 | x0.92 | x1.02 | 11 % | x3.8 | x6.5 | x2.7 |
| **2.0** | x1.00 | x1.00 | x1.00 | 0 % | x4.2 | x6.1 | x2.0 |
| 2.5 | x1.02 | x1.02 | x1.11 | 52 % | x4.4 | x6.1 | x2.0 |
| 3.0 | x1.02 | x1.03 | x1.19 | 52 % | x4.5 | x6.1 | x2.0 |

**plan scale sx = sy, boundary = 0.55** (300 situations, 116 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| 0.4 | x1.16 | x1.04 | x1.23 | 58 % | x4.6 | x5.7 | - |
| 0.45 | x1.10 | x1.03 | x1.14 | 55 % | x4.6 | x5.6 | - |
| **0.55** | x1.00 | x1.00 | x1.00 | 0 % | x5.0 | x5.5 | - |
| 0.7 | x0.89 | x0.98 | x1.50 | 40 % | x5.0 | x5.3 | - |
| 1.0 | x0.73 | x0.95 | x2.56 | 44 % | x5.2 | x6.3 | - |
| 1.25 | x0.63 | x0.94 | x6.33 | 48 % | x6.0 | x7.7 | x4.1 |
| 1.5 | x0.55 | x0.99 | x9.44 | 49 % | x6.2 | x8.2 | x4.3 |

**plan scale sx = sy, boundary = 1.25** (300 situations, 116 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| 0.4 | x1.80 | x1.11 | x2.22 | 52 % | x4.6 | x5.7 | - |
| 0.45 | x1.75 | x1.09 | x2.15 | 51 % | x4.6 | x5.6 | - |
| 0.55 | x1.59 | x1.06 | x1.90 | 52 % | x5.0 | x5.5 | - |
| 0.7 | x1.47 | x1.04 | x1.80 | 51 % | x5.0 | x5.3 | - |
| 1.0 | x1.18 | x1.02 | x1.27 | 50 % | x5.2 | x6.3 | - |
| **1.25** | x1.00 | x1.00 | x1.00 | 0 % | x6.0 | x7.7 | x4.1 |
| 1.5 | x0.87 | x0.98 | x1.46 | 42 % | x6.2 | x8.2 | x4.3 |

**indoor - outdoor, boundary = 0 C** (300 situations, 121 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| -6 C (hot day, indoor colder) | x1.15 | x1.10 | x236.87 | 57 % | x37.2 | x24.8 | x48.6 |
| -3 C | x1.01 | x1.02 | x234.71 | 50 % | x31.4 | x24.8 | x48.6 |
| **0 C** | x1.00 | x1.00 | x1.00 | 0 % | x5.4 | x3.5 | - |
| 32 C | x6.23 | x2.45 | x253.81 | 70 % | x4.3 | x10.5 | x1.3 |
| 42 C | x6.31 | x2.33 | x247.47 | 69 % | x4.2 | x10.5 | x1.3 |
| 52 C | x6.49 | x2.38 | x244.14 | 69 % | x4.2 | x10.5 | x1.3 |

**indoor - outdoor, boundary = 32 C** (300 situations, 121 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| -6 C (hot day, indoor colder) | x0.56 | x0.65 | x1.44 | 36 % | x37.2 | x24.8 | x48.6 |
| -3 C | x0.43 | x0.59 | x1.37 | 32 % | x31.4 | x24.8 | x48.6 |
| 0 C | x0.16 | x0.41 | x1.30 | 28 % | x5.4 | x3.5 | - |
| **32 C** | x1.00 | x1.00 | x1.00 | 0 % | x4.3 | x10.5 | x1.3 |
| 42 C | x0.97 | x0.97 | x1.07 | 14 % | x4.2 | x10.5 | x1.3 |
| 52 C | x0.94 | x0.94 | x1.08 | 14 % | x4.2 | x10.5 | x1.3 |

**wind speed (m/s), boundary = 0.0** (300 situations, 110 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| **0.0** | x1.00 | x1.00 | x1.00 | 0 % | x5.3 | x5.1 | x5.8 |
| 0.1 | x1.00 | x1.00 | x1.14 | 13 % | x5.7 | x4.3 | x6.2 |
| 0.3 | x1.00 | x1.00 | x1.33 | 20 % | x6.4 | x3.6 | x7.6 |
| 1.0 | x0.50 | x0.53 | x1.06 | 13 % | x6.2 | x6.2 | x6.5 |
| 10.0 | x0.03 | x0.07 | x0.97 | 10 % | x9.4 | x33.3 | - |
| 12.0 | x0.03 | x0.07 | x0.84 | 7 % | x9.7 | x34.2 | - |
| 15.0 | x0.03 | x0.06 | x0.68 | 5 % | x10.0 | x34.8 | - |

**wind speed (m/s), boundary = 10.0** (300 situations, 110 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| 0.0 | x29.49 | x14.29 | x416.62 | 89 % | x5.3 | x5.1 | x5.8 |
| 0.1 | x28.46 | x14.45 | x466.20 | 90 % | x5.7 | x4.3 | x6.2 |
| 0.3 | x28.36 | x15.44 | x464.98 | 91 % | x6.4 | x3.6 | x7.6 |
| 1.0 | x14.27 | x8.98 | x248.68 | 87 % | x6.2 | x6.2 | x6.5 |
| **10.0** | x1.00 | x1.00 | x1.00 | 0 % | x9.4 | x33.3 | - |
| 12.0 | x0.84 | x0.85 | x0.91 | 0 % | x9.7 | x34.2 | - |
| 15.0 | x0.68 | x0.70 | x0.81 | 0 % | x10.0 | x34.8 | - |

**open windows, boundary = 6** (300 situations, 108 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| 0 | x1.04 | x1.03 | x5.97 | 50 % | x5.3 | x4.6 | x5.0 |
| 3 | x1.00 | x1.00 | x2.02 | 30 % | x9.0 | x8.9 | x4.0 |
| **6** | x1.00 | x1.00 | x1.00 | 0 % | x7.4 | x12.5 | x5.0 |
| 8 | x1.00 | x1.00 | x1.37 | 23 % | x6.7 | x12.3 | x5.0 |
| 10 | x1.00 | x1.00 | x1.59 | 36 % | x6.1 | x7.3 | x4.2 |
