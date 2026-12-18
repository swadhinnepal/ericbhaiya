### v3 physics, v3 leave-one-house-out model, v3 boundaries

**ceiling factor, boundary = 0.9** (300 situations, 105 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| 0.75 | x1.00 | x1.00 | x1.03 | 14 % | x10.4 | x28.3 | x1.7 |
| **0.9** | x1.00 | x1.00 | x1.00 | 0 % | x8.9 | x25.7 | x1.3 |
| 1.0 | x1.00 | x1.00 | x1.02 | 10 % | x8.0 | x23.3 | x1.2 |
| 1.2 | x1.00 | x1.00 | x1.04 | 18 % | x6.2 | x19.7 | x1.0 |
| 1.4 | x1.00 | x1.00 | x1.06 | 22 % | x5.4 | x18.2 | x0.9 |

**ceiling factor, boundary = 1.2** (300 situations, 105 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| 0.75 | x1.00 | x1.00 | x1.08 | 31 % | x10.4 | x28.3 | x1.7 |
| 0.9 | x1.00 | x1.00 | x1.06 | 22 % | x8.9 | x25.7 | x1.3 |
| 1.0 | x1.00 | x1.00 | x1.05 | 18 % | x8.0 | x23.3 | x1.2 |
| **1.2** | x1.00 | x1.00 | x1.00 | 0 % | x6.2 | x19.7 | x1.0 |
| 1.4 | x1.00 | x1.00 | x1.02 | 9 % | x5.4 | x18.2 | x0.9 |

**distance to outline (m), boundary = 20.0** (300 situations, 300 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| 10.0 | x3.45 | x3.45 | x93.31 | 99 % | x6.4 | x9.7 | x1.7 |
| 15.0 | x1.62 | x1.62 | x5.11 | 99 % | x3.3 | - | - |
| **20.0** | x1.00 | x1.00 | x1.00 | 0 % | x2.3 | - | - |
| 25.0 | x0.72 | x0.72 | x0.82 | 1 % | x2.0 | - | - |
| 30.0 | x0.56 | x0.56 | x0.68 | 1 % | x1.9 | - | - |
| 40.0 | x0.37 | x0.37 | x0.53 | 1 % | x1.6 | - | - |

**leak factor, boundary = 0.6** (300 situations, 124 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| 0.3 | x0.77 | x0.83 | x1.01 | 9 % | x4.8 | x11.2 | x0.2 |
| 0.45 | x0.90 | x0.93 | x1.00 | 4 % | x4.5 | x11.2 | x2.0 |
| **0.6** | x1.00 | x1.00 | x1.00 | 0 % | x4.7 | x11.2 | x2.0 |
| 1.0 | x1.15 | x1.10 | x1.37 | 65 % | x4.1 | x8.4 | x1.8 |
| 2.0 | x1.31 | x1.27 | x2.08 | 69 % | x4.5 | x6.7 | x1.4 |
| 2.5 | x1.34 | x1.32 | x2.28 | 70 % | x4.7 | x6.7 | x1.4 |
| 3.0 | x1.37 | x1.36 | x2.44 | 71 % | x4.7 | x6.7 | x1.4 |

**leak factor, boundary = 2.0** (300 situations, 124 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| 0.3 | x0.60 | x0.68 | x1.07 | 13 % | x4.8 | x11.2 | x0.2 |
| 0.45 | x0.68 | x0.74 | x1.03 | 11 % | x4.5 | x11.2 | x2.0 |
| 0.6 | x0.77 | x0.79 | x1.01 | 10 % | x4.7 | x11.2 | x2.0 |
| 1.0 | x0.89 | x0.89 | x1.01 | 10 % | x4.1 | x8.4 | x1.8 |
| **2.0** | x1.00 | x1.00 | x1.00 | 0 % | x4.5 | x6.7 | x1.4 |
| 2.5 | x1.03 | x1.04 | x1.10 | 56 % | x4.7 | x6.7 | x1.4 |
| 3.0 | x1.05 | x1.06 | x1.18 | 59 % | x4.7 | x6.7 | x1.4 |

**plan scale sx = sy, boundary = 0.8** (300 situations, 116 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| 0.45 | x1.37 | x1.04 | x1.55 | 51 % | x4.7 | x2.7 | - |
| 0.55 | x1.27 | x1.03 | x1.38 | 51 % | x5.1 | x11.0 | - |
| 0.65 | x1.15 | x1.01 | x1.22 | 47 % | x5.0 | x8.5 | - |
| **0.8** | x1.00 | x1.00 | x1.00 | 0 % | x5.5 | x7.5 | - |
| 1.0 | x0.85 | x0.96 | x1.71 | 40 % | x7.0 | x6.3 | - |
| 1.25 | x0.71 | x0.91 | x3.06 | 41 % | x7.7 | x11.6 | - |
| 1.5 | x0.59 | x0.81 | x2.95 | 39 % | x6.3 | x12.0 | - |

**plan scale sx = sy, boundary = 1.25** (300 situations, 116 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| 0.45 | x1.87 | x1.04 | x2.61 | 52 % | x4.7 | x2.7 | - |
| 0.55 | x1.74 | x1.08 | x2.24 | 58 % | x5.1 | x11.0 | - |
| 0.65 | x1.59 | x1.12 | x2.06 | 57 % | x5.0 | x8.5 | - |
| 0.8 | x1.41 | x1.10 | x1.67 | 57 % | x5.5 | x7.5 | - |
| 1.0 | x1.21 | x1.07 | x1.35 | 56 % | x7.0 | x6.3 | - |
| **1.25** | x1.00 | x1.00 | x1.00 | 0 % | x7.7 | x11.6 | - |
| 1.5 | x0.83 | x0.91 | x1.27 | 28 % | x6.3 | x12.0 | - |

**indoor - outdoor, boundary = 0 C** (300 situations, 121 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| -6 C (hot day, indoor colder) | x1.11 | x1.06 | x133.92 | 51 % | x43.4 | x56.9 | x66.7 |
| -3 C | x1.01 | x1.00 | x94.26 | 44 % | x33.0 | x56.9 | x66.7 |
| **0 C** | x1.00 | x1.00 | x1.00 | 0 % | x10.1 | x23.1 | - |
| 32 C | x6.36 | x2.74 | x219.48 | 72 % | x4.6 | x15.3 | x2.1 |
| 42 C | x7.76 | x2.72 | x211.82 | 72 % | x5.2 | x15.3 | x2.1 |
| 52 C | x7.92 | x2.63 | x203.83 | 72 % | x5.1 | x15.3 | x2.1 |

**indoor - outdoor, boundary = 32 C** (300 situations, 121 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| -6 C (hot day, indoor colder) | x0.58 | x0.62 | x1.25 | 23 % | x43.4 | x56.9 | x66.7 |
| -3 C | x0.49 | x0.53 | x1.21 | 23 % | x33.0 | x56.9 | x66.7 |
| 0 C | x0.16 | x0.37 | x1.16 | 26 % | x10.1 | x23.1 | - |
| **32 C** | x1.00 | x1.00 | x1.00 | 0 % | x4.6 | x15.3 | x2.1 |
| 42 C | x0.98 | x0.98 | x1.04 | 15 % | x5.2 | x15.3 | x2.1 |
| 52 C | x0.96 | x0.94 | x1.03 | 15 % | x5.1 | x15.3 | x2.1 |

**wind speed (m/s), boundary = 0.1** (300 situations, 110 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| 0.0 | x1.00 | x1.00 | x1.03 | 11 % | x6.0 | x6.9 | x4.3 |
| 0.03 | x1.00 | x1.00 | x1.02 | 10 % | x6.0 | x6.9 | x4.3 |
| **0.1** | x1.00 | x1.00 | x1.00 | 0 % | x6.0 | x6.9 | x4.3 |
| 0.3 | x1.00 | x1.00 | x1.10 | 21 % | x6.1 | x7.5 | x4.4 |
| 1.0 | x0.50 | x0.52 | x0.92 | 5 % | x6.3 | x7.7 | x1.2 |
| 10.0 | x0.03 | x0.07 | x0.71 | 7 % | x7.8 | x27.5 | - |
| 12.0 | x0.03 | x0.07 | x0.61 | 6 % | x7.9 | x36.7 | - |
| 15.0 | x0.02 | x0.06 | x0.50 | 5 % | x8.2 | x12.4 | - |

**wind speed (m/s), boundary = 10.0** (300 situations, 110 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| 0.0 | x30.87 | x14.59 | x890.37 | 91 % | x6.0 | x6.9 | x4.3 |
| 0.03 | x30.45 | x14.95 | x890.31 | 93 % | x6.0 | x6.9 | x4.3 |
| 0.1 | x30.77 | x14.47 | x915.64 | 93 % | x6.0 | x6.9 | x4.3 |
| 0.3 | x29.15 | x14.45 | x906.47 | 93 % | x6.1 | x7.5 | x4.4 |
| 1.0 | x14.78 | x8.41 | x405.95 | 91 % | x6.3 | x7.7 | x1.2 |
| **10.0** | x1.00 | x1.00 | x1.00 | 0 % | x7.8 | x27.5 | - |
| 12.0 | x0.84 | x0.85 | x0.93 | 0 % | x7.9 | x36.7 | - |
| 15.0 | x0.68 | x0.71 | x0.86 | 0 % | x8.2 | x12.4 | - |

**open windows, boundary = 3** (300 situations, 108 of them >= 6.1 m)

| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |
|---|---|---|---|---|---|---|---|
| 0 | x1.03 | x1.02 | x4.61 | 48 % | x5.0 | x15.2 | x1.8 |
| **3** | x1.00 | x1.00 | x1.00 | 0 % | x7.3 | x9.6 | x2.4 |
| 4 | x1.00 | x1.00 | x1.24 | 22 % | x7.9 | x6.8 | x8.3 |
| 6 | x1.00 | x1.00 | x1.99 | 38 % | x6.0 | x6.3 | x6.7 |
| 8 | x1.00 | x1.00 | x2.05 | 46 % | x5.6 | x6.2 | x5.9 |
