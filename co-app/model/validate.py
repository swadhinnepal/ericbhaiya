"""
ROUND-1 SCRIPT (kept for the record). The shipped round-2 model is made by ship.py and tested by
calibrate.py; running this file would overwrite feature_order.json in the round-1 format (room multipliers).

validate.py - honest test of the GenSpot surrogate: LEAVE-ONE-HOUSE-OUT.

What "leave-one-house-out" (LOHO) means
---------------------------------------
We have 6 real NIST house plans (plus stretched / mirrored copies of them).
For each house:
  1. Hide that house completely (and every copy of it).
  2. Choose hyperparameters, train the model and size the safety margin using
     ONLY the other 5 houses (the tuning itself is another leave-one-house-out
     inside those 5 - "nested" cross-validation).
  3. Predict every room of the hidden house and compare with CONTAM.
So every number reported here is for a house the model has never seen, which
is the situation the app is in when a family scans their own home.

Two ways of counting
--------------------
  room level: every room of every simulated placement is one test item.
  spot level: one item per generator placement, using the WORST room of the
              house. This is the question "is it OK to put the generator
              here?", and it is the fair comparison with the 20 ft rule,
              which only looks at the spot.

Compared against
----------------
  (a) the CPSC "20 feet" rule: 6.1 m or more = OK, closer = dangerous
  (b) distance-only: a straight line log10(ppm) = a + b*log10(distance)
  (c) plume-only:    a straight line on the best single plume-formula feature
                     (picked on the training houses)
  (d) XGBoost without monotonic constraints (to show what they cost)
  (e) XGBoost 95th-percentile (quantile) model
  (f) XGBoost + safety margin (multiplier sized on training houses only)

Run:
  /tmp/venv/bin/python validate.py --table ../data/features/rooms_v2.parquet
  (add --from-preds to rebuild tables/charts from a finished run)
Outputs (in --out): validation_tables.md, validation_by_house.csv,
margin_tradeoff.csv, validation_summary.json, loho_predictions.parquet,
loho_folds.json, PNG charts.
"""
import argparse
import json
import os
import time

import numpy as np
import pandas as pd

import genspot_common as gc


# ----------------------------------------------------------------------------
# 1. The leave-one-house-out loop
# ----------------------------------------------------------------------------
def run_loho(df, features, target_col, n_configs, variants, do_quantile, verbose, max_rows):
    houses = sorted(df["base_house"].unique())
    preds = pd.DataFrame(index=df.index)
    preds["house"] = df["house_label"]
    preds["case_id"] = df["case_id"]
    preds["distance_m"] = df["distance_m"]
    preds["true_ppm"] = df[target_col].to_numpy()
    fold_info = []
    X = df[features].to_numpy(dtype=np.float32)
    y = gc.to_log(df[target_col].to_numpy())
    # Baseline (c) candidates: every plume-formula feature, as log10 so a straight line fits.
    plume_cands = {}
    for f in features:
        if "plume" in f:
            x = df[f].to_numpy(dtype=float)
            if x.min() >= 0 and np.nanmax(x) > 50 * (np.nanmedian(x) + 1e-9):
                x = np.log10(x + 1e-3)
            plume_cands[f] = x
    dist_x = gc.pick_distance_feature(df)

    for h in houses:
        t0 = time.time()
        te = (df["base_house"] == h).to_numpy()
        tr_df = df[~te].reset_index(drop=True)
        info = {"held_out": str(df.loc[te, "house_label"].iloc[0]), "n_test_rows": int(te.sum())}
        for v in variants:
            mono, applied = gc.monotone_vector(features, enabled=(v == "mono"))
            # 1) hyperparameters: searched on the training houses only
            p, n_trees, inner_score = gc.tune(tr_df, features, target_col, mono, n_configs=n_configs,
                                              max_rows=max_rows, verbose=verbose)
            info[v] = {"params": p, "n_trees": n_trees, "inner_rmse_log10": inner_score,
                       "monotone": applied}
            # 2) model on all training houses -> predict the hidden house
            m = gc.make_model(p, n_trees, mono)
            m.fit(X[~te], y[~te])
            preds.loc[te, "xgb_" + v] = m.predict(X[te])
            if v == variants[0]:
                # 3) safety margins: from the training houses' OWN leave-one-house-out
                #    errors. The hidden house is never used to size them.
                oof = gc.inner_oof(tr_df, features, target_col, p, n_trees, mono)
                info["margins_log10"] = gc.margins_from_oof(tr_df[target_col].to_numpy(), oof,
                                                            tr_df["case_id"].to_numpy())
                info["inner_oof_rmse_log10"] = float(np.sqrt(np.mean(
                    (oof - gc.to_log(tr_df[target_col].to_numpy())) ** 2)))
                if do_quantile:
                    mq = gc.make_model(p, n_trees, mono, objective="reg:quantileerror", alpha=0.95)
                    mq.fit(X[~te], y[~te])
                    preds.loc[te, "xgb_q95"] = mq.predict(X[te])
        # Baseline (b): straight line on log distance, fitted on the training houses.
        a, b = gc.fit_line(dist_x[~te], y[~te])
        preds.loc[te, "dist_only"] = a + b * dist_x[te]
        # Baseline (c): the single plume feature whose line fits the TRAINING houses best.
        best = None
        for f, x in plume_cands.items():
            a, b = gc.fit_line(x[~te], y[~te])
            r = np.sqrt(np.mean((a + b * x[~te] - y[~te]) ** 2))
            if best is None or r < best[0]:
                best = (r, f, a, b)
        if best:
            _, f, a, b = best
            preds.loc[te, "plume_only"] = a + b * plume_cands[f][te]
            info["plume_baseline_feature"] = f
        info["seconds"] = round(time.time() - t0, 1)
        fold_info.append(info)
        mg = info["margins_log10"]
        print("held out %-10s rows %6d  %s  spot margin x%.1f (1 kg/h) x%.1f (0.15 kg/h)  (%.0f s)" % (
            info["held_out"], info["n_test_rows"],
            "  ".join("%s: depth %d trees %d" % (v, info[v]["params"]["max_depth"], info[v]["n_trees"])
                      for v in variants),
            10 ** mg["spot"]["1"]["0"], 10 ** mg["spot"]["0.15"]["0"], info["seconds"]), flush=True)
    return preds, fold_info


# ----------------------------------------------------------------------------
# 2. Scoring
# ----------------------------------------------------------------------------
def spot_table(g, col):
    """One row per generator placement: worst room, true and predicted."""
    return g.groupby("case_id").agg(t=("true_ppm", "max"), p=(col, "max"), d=("distance_m", "first"))


def summarize(preds, methods):
    """Metrics per held-out house and overall, for every method."""
    rows = []
    groups = list(preds.groupby("house")) + [("ALL", preds)]
    for meth in methods:
        if meth not in preds:
            continue
        for h, g in groups:
            r = {"method": meth, "house": h}
            r.update(gc.accuracy_metrics(g["true_ppm"].to_numpy(), g[meth].to_numpy()))
            r.update(gc.risk_metrics(g["true_ppm"].to_numpy(), gc.from_log(g[meth].to_numpy())))
            sg = spot_table(g, meth)
            sr = gc.risk_metrics(sg["t"].to_numpy(), gc.from_log(sg["p"].to_numpy()))
            r.update({"spot_" + k: v for k, v in sr.items()})
            rows.append(r)
    for h, g in groups:
        r = {"method": "rule_20ft", "house": h, "n": len(g)}
        r.update(gc.rule_20ft_metrics(g["true_ppm"].to_numpy(), g["distance_m"].to_numpy()))
        sg = spot_table(g, "true_ppm")
        r.update({"spot_" + k: v for k, v in gc.rule_20ft_metrics(sg["t"].to_numpy(), sg["d"].to_numpy()).items()})
        rows.append(r)
    return pd.DataFrame(rows)


def apply_margin(preds, folds, main, level, gen, rate):
    """Predictions (log10) with each held-out house's OWN fold margin added."""
    out = preds[main].copy()
    for fi in folds:
        sel = preds["house"] == fi["held_out"]
        out[sel] = out[sel] + fi["margins_log10"][level]["%g" % gen]["%g" % rate]
    return out


def margin_eval(preds, folds, main):
    """LOHO cost of every margin choice, for the generator size it was sized for."""
    rows = []
    for level in ("room", "spot"):
        for gen in gc.GEN_SIZES_KG_H:
            for rate in gc.MISS_RATES:
                tmp = preds[["case_id", "true_ppm", "distance_m", "house"]].copy()
                tmp["p"] = apply_margin(preds, folds, main, level, gen, rate)
                if level == "spot":
                    tmp = spot_table(tmp, "p").rename(columns={"t": "true_ppm"})
                t = tmp["true_ppm"].to_numpy() * gen
                p = gc.from_log(tmp["p"].to_numpy()) * gen
                mults = [10 ** fi["margins_log10"][level]["%g" % gen]["%g" % rate] for fi in folds]
                rows.append({
                    "level": level, "gen_kg_h": gen, "allowed_inner_miss_rate": rate,
                    "multiplier_min": min(mults), "multiplier_max": max(mults),
                    "n_true_ge70": int((t >= gc.HIGH_PPM).sum()),
                    "miss70": int(((t >= gc.HIGH_PPM) & (p < gc.HIGH_PPM)).sum()),
                    "falarm70": int(((t < gc.HIGH_PPM) & (p >= gc.HIGH_PPM)).sum()),
                    "n_true_lt70": int((t < gc.HIGH_PPM).sum()),
                    "flagged_ge70": int((p >= gc.HIGH_PPM).sum()), "n": int(len(t)),
                    "miss9": int(((t >= gc.LOW_PPM) & (p < gc.LOW_PPM)).sum()),
                    "called_lower": int((p < gc.LOW_PPM).sum()),
                })
    return pd.DataFrame(rows)


NICE = {"xgb_mono": "XGBoost (monotone)", "xgb_free": "XGBoost (no constraints)",
        "xgb_q95": "XGBoost 95th-percentile model", "dist_only": "Distance-only line",
        "plume_only": "Plume-formula-only line", "rule_20ft": "CPSC 20 ft rule",
        "margin": "XGBoost (monotone) + safety margin"}


def md_tables(summ, meval, main, chosen_rate):
    L = []
    allr = summ[summ.house == "ALL"].set_index("method")
    L.append("### A. Accuracy and risk calls, room level (all held-out houses pooled)\n")
    L.append("| Method | RMSE log10 | median x-error | 90th pct x-error | Spearman | "
             "missed >=70 (1 kg/h) | false alarms >=70 (1 kg/h) | missed >=9 (1 kg/h) | "
             "missed >=70 (0.15 kg/h) | missed >=9 (0.15 kg/h) | 3-class agreement (1 / 0.15 kg/h) |")
    L.append("|---|---|---|---|---|---|---|---|---|---|---|")
    for m, r in allr.iterrows():
        if m == "rule_20ft":
            L.append("| %s | - | - | - | - | %d of %d | %d | %d of %d | %d of %d | %d of %d | - |" % (
                NICE[m], r.miss70_1kg, r.n_true_ge70_1kg, r.falarm70_1kg, r.miss9_1kg, r.n_true_ge9_1kg,
                r["miss70_0.15kg"], r["n_true_ge70_0.15kg"], r["miss9_0.15kg"], r["n_true_ge9_0.15kg"]))
        else:
            L.append("| %s | %.3f | %.2f | %.2f | %.3f | %d of %d | %d | %d of %d | %d of %d | %d of %d | %.0f%% / %.0f%% |" % (
                NICE.get(m, m), r.rmse_log10, r.median_factor, r.p90_factor, r.spearman,
                r.miss70_1kg, r.n_true_ge70_1kg, r.falarm70_1kg, r.miss9_1kg, r.n_true_ge9_1kg,
                r["miss70_0.15kg"], r["n_true_ge70_0.15kg"], r["miss9_0.15kg"], r["n_true_ge9_0.15kg"],
                100 * r.class_acc_1kg, 100 * r["class_acc_0.15kg"]))

    L.append("\n### B. Spot level: worst room per generator placement (pooled)\n")
    L.append("| Method | missed >=70 (1 kg/h) | false alarms >=70 (1 kg/h) | missed >=9 (1 kg/h) | "
             "false alarms >=9 (1 kg/h) | missed >=70 (0.15 kg/h) | false alarms >=70 (0.15 kg/h) | missed >=9 (0.15 kg/h) |")
    L.append("|---|---|---|---|---|---|---|---|")
    for m, r in allr.iterrows():
        L.append("| %s | %d of %d | %d | %d of %d | %d | %d of %d | %d | %d of %d |" % (
            NICE.get(m, m), r.spot_miss70_1kg, r.spot_n_true_ge70_1kg, r.spot_falarm70_1kg,
            r.spot_miss9_1kg, r.spot_n_true_ge9_1kg, r.spot_falarm9_1kg,
            r["spot_miss70_0.15kg"], r["spot_n_true_ge70_0.15kg"], r["spot_falarm70_0.15kg"],
            r["spot_miss9_0.15kg"], r["spot_n_true_ge9_0.15kg"]))
    for gen in gc.GEN_SIZES_KG_H:
        e = meval[(meval.level == "spot") & (meval.gen_kg_h == gen) &
                  (meval.allowed_inner_miss_rate == chosen_rate)].iloc[0]
        L.append("| %s, spot, sized for %g kg/h (x%.0f-x%.0f) | %s | %s | %d | | %s | %s | |" % (
            NICE["margin"], gen, e.multiplier_min, e.multiplier_max,
            "%d of %d" % (e.miss70, e.n_true_ge70) if gen == 1 else "",
            "%d" % e.falarm70 if gen == 1 else "", e.miss9,
            "%d of %d" % (e.miss70, e.n_true_ge70) if gen != 1 else "",
            "%d" % e.falarm70 if gen != 1 else ""))

    L.append("\n### C. Safety margin: what it costs (each held-out house gets the margin sized on the other 5)\n")
    L.append("| Level | Generator | allowed misses inside training | multiplier (range over folds) | "
             "missed >=70 in LOHO | false alarms >=70 | share flagged >=70 | missed >=9 | called 'lower' (<9) |")
    L.append("|---|---|---|---|---|---|---|---|---|")
    for _, e in meval.iterrows():
        L.append("| %s | %g kg/h | %g%% | x%.1f - x%.1f | %d of %d | %d of %d | %.0f%% | %d | %.0f%% |" % (
            e.level, e.gen_kg_h, 100 * e.allowed_inner_miss_rate, e.multiplier_min, e.multiplier_max,
            e.miss70, e.n_true_ge70, e.falarm70, e.n_true_lt70, 100 * e.flagged_ge70 / e.n,
            e.miss9, 100 * e.called_lower / e.n))

    L.append("\n### D. Per held-out house: %s\n" % NICE.get(main, main))
    L.append("| Held-out house | rooms | RMSE log10 | median x-error | 90th pct x-error | Spearman | "
             "missed >=70 rooms (1 kg/h) | missed >=70 spots (1 kg/h) | 20 ft rule missed >=70 spots |")
    L.append("|---|---|---|---|---|---|---|---|---|")
    s = summ.set_index(["method", "house"])
    for h in [x for x in summ.house.unique() if x != "ALL"] + ["ALL"]:
        r = s.loc[(main, h)]
        rr = s.loc[("rule_20ft", h)]
        L.append("| %s | %d | %.3f | %.2f | %.2f | %.3f | %d of %d | %d of %d | %d |" % (
            h, r.n, r.rmse_log10, r.median_factor, r.p90_factor, r.spearman,
            r.miss70_1kg, r.n_true_ge70_1kg, r.spot_miss70_1kg, r.spot_n_true_ge70_1kg, rr.spot_miss70_1kg))
    return "\n".join(L)


# ----------------------------------------------------------------------------
# 3. Charts
# ----------------------------------------------------------------------------
def charts(preds, summ, meval, main, chosen_rate, outdir):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    ink, ink2, grid = "#191919", "#666666", "#e6e6e6"
    blue, orange = "#257de0", "#f47230"
    plt.rcParams.update({"font.size": 9, "axes.edgecolor": ink2, "axes.labelcolor": ink,
                         "xtick.color": ink2, "ytick.color": ink2, "axes.titlesize": 9.5})

    # 1) Predicted vs CONTAM, one small panel per held-out house.
    houses = sorted(preds.house.unique())
    nc = 3
    nr = int(np.ceil(len(houses) / nc))
    fig, axs = plt.subplots(nr, nc, figsize=(10.5, 3.6 * nr), sharex=True, sharey=True)
    axs = np.atleast_1d(axs).ravel()
    lo = gc.PPM_FLOOR
    hi = max(preds.true_ppm.max(), gc.from_log(preds[main]).max()) * 1.5
    rng = np.random.default_rng(0)
    for ax, h in zip(axs, houses):
        g = preds[preds.house == h]
        if len(g) > 6000:                       # thin the cloud so it stays readable
            g = g.iloc[rng.choice(len(g), 6000, replace=False)]
        ax.scatter(g.true_ppm + lo, gc.from_log(g[main]) + lo, s=6, alpha=0.25,
                   color=blue, edgecolors="none", rasterized=True)
        ax.plot([lo, hi], [lo, hi], color=ink2, lw=1)
        ax.plot([lo, hi], [3 * lo, 3 * hi], color=ink2, lw=0.6, ls=":")
        ax.plot([lo, hi], [lo / 3, hi / 3], color=ink2, lw=0.6, ls=":")
        for t in (gc.HIGH_PPM, gc.LOW_PPM):
            ax.axhline(t, color=orange, lw=0.8, ls="--")
            ax.axvline(t, color=orange, lw=0.8, ls="--")
        r = summ[(summ.method == main) & (summ.house == h)].iloc[0]
        ax.set_title("held out: %s\nSpearman %.2f, median error x%.2f" % (h, r.spearman, r.median_factor),
                     color=ink)
        ax.set_xscale("log"); ax.set_yscale("log"); ax.set_xlim(lo, hi); ax.set_ylim(lo, hi)
        ax.grid(color=grid, lw=0.5)
        ax.text(0.03, 0.97, "solid = perfect\ndotted = 3x off", transform=ax.transAxes, va="top",
                color=ink2, fontsize=7)
    for ax in axs[len(houses):]:
        ax.set_visible(False)
    for ax in axs[(nr - 1) * nc:]:
        ax.set_xlabel("CONTAM room peak, ppm (1 kg/h)")
    for ax in axs[::nc]:
        ax.set_ylabel("model prediction, ppm (1 kg/h)")
    fig.suptitle("GenSpot model vs CONTAM on houses it never saw (leave-one-house-out, up to 6,000 "
                 "rooms shown per house)\norange dashed = 9 and 70 ppm lines for a 1 kg/h generator",
                 color=ink)
    fig.tight_layout()
    fig.savefig(os.path.join(outdir, "loho_pred_vs_contam.png"), dpi=140)
    plt.close(fig)

    # 2) Spot level, 1 kg/h: dangerous misses and false alarms per method.
    allr = summ[summ.house == "ALL"].set_index("method")
    order = [m for m in ["rule_20ft", "dist_only", "plume_only", "xgb_free", main, "xgb_q95"] if m in allr.index]
    labels = [NICE[m] for m in order]
    miss = [int(allr.loc[m, "spot_miss70_1kg"]) for m in order]
    fa = [int(allr.loc[m, "spot_falarm70_1kg"]) for m in order]
    e = meval[(meval.level == "spot") & (meval.gen_kg_h == 1) & (meval.allowed_inner_miss_rate == chosen_rate)].iloc[0]
    labels.append("%s\n(x%.0f to x%.0f, sized on training houses)" % (NICE["margin"], e.multiplier_min, e.multiplier_max))
    miss.append(int(e.miss70)); fa.append(int(e.falarm70))
    n_hot = int(allr.loc[order[0], "spot_n_true_ge70_1kg"])
    n_cold = int(preds.case_id.nunique() - n_hot)
    fig, axs = plt.subplots(1, 2, figsize=(11, 4.0), sharey=True)
    yy = np.arange(len(labels))[::-1]
    for ax, vals, title, col in (
            (axs[0], miss, "Dangerous misses: some room really reaches >= 70 ppm,\n"
                           "but the spot is called below 70  (of %d such spots)" % n_hot, orange),
            (axs[1], fa, "False alarms: every room really stays < 70 ppm,\n"
                         "but the spot is called >= 70  (of %d such spots)" % n_cold, blue)):
        ax.barh(yy, vals, color=col, height=0.6)
        for yi, v in zip(yy, vals):
            ax.text(v, yi, " %d" % v, va="center", color=ink, fontsize=8)
        ax.set_title(title, color=ink)
        ax.grid(axis="x", color=grid, lw=0.5)
        ax.set_axisbelow(True)
        for sp in ("top", "right"):
            ax.spines[sp].set_visible(False)
        ax.set_xlim(0, max(vals) * 1.22 + 1)
        ax.set_xlabel("generator spots (all held-out houses, 1 kg/h generator)")
    axs[0].set_yticks(yy)
    axs[0].set_yticklabels(labels)
    fig.tight_layout()
    fig.savefig(os.path.join(outdir, "dangerous_misses_vs_20ft.png"), dpi=140)
    plt.close(fig)


# ----------------------------------------------------------------------------
# 4. Main
# ----------------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--table", required=True, help="rooms_<name>.parquet")
    ap.add_argument("--features", default=None, help="rooms_<name>.json (default: next to table)")
    ap.add_argument("--target", default="peak", choices=list(gc.TARGETS))
    ap.add_argument("--n-configs", type=int, default=8, help="random-search size per fold")
    ap.add_argument("--search-rows", type=int, default=120000,
                    help="hyperparameter search uses a random subset of whole cases of about this many rows")
    ap.add_argument("--variants", default="mono,free", help="mono and/or free (no constraints); first = main")
    ap.add_argument("--no-quantile", action="store_true")
    ap.add_argument("--miss-rate", type=float, default=0.0,
                    help="which margin is shown as '+ safety margin' (one of genspot_common.MISS_RATES)")
    ap.add_argument("--out", default=os.path.dirname(os.path.abspath(__file__)))
    ap.add_argument("--tag", default="", help="suffix for output file names")
    ap.add_argument("--from-preds", action="store_true",
                    help="skip training; rebuild tables/charts from a saved run")
    ap.add_argument("--verbose", action="store_true")
    a = ap.parse_args()

    df, features = gc.load_table(a.table, a.features)
    target_col = gc.TARGETS[a.target]
    variants = a.variants.split(",")
    tag = ("_" + a.tag) if a.tag else ""
    os.makedirs(a.out, exist_ok=True)
    pred_path = os.path.join(a.out, "loho_predictions%s.parquet" % tag)
    fold_path = os.path.join(a.out, "loho_folds%s.json" % tag)
    print("table %s: %d rooms, %d cases, %d base houses, %d features; target %s" % (
        a.table, len(df), df.case_id.nunique(), df.base_house.nunique(), len(features), target_col))
    t0 = time.time()
    if a.from_preds:
        preds = pd.read_parquet(pred_path)
        with open(fold_path) as f:
            folds = json.load(f)
    else:
        preds, folds = run_loho(df, features, target_col, a.n_configs, variants,
                                not a.no_quantile, a.verbose, a.search_rows)
        preds.to_parquet(pred_path)
        with open(fold_path, "w") as f:
            json.dump(folds, f, indent=1, default=float)

    main_m = "xgb_" + variants[0]
    methods = ["dist_only", "plume_only"] + ["xgb_" + v for v in variants] + ["xgb_q95"]
    summ = summarize(preds, methods)
    meval = margin_eval(preds, folds, main_m)
    summ.to_csv(os.path.join(a.out, "validation_by_house%s.csv" % tag), index=False, float_format="%.10g")
    meval.to_csv(os.path.join(a.out, "margin_tradeoff%s.csv" % tag), index=False, float_format="%.10g")
    tables = md_tables(summ, meval, main_m, a.miss_rate)
    plume_used = sorted({fi.get("plume_baseline_feature") for fi in folds})
    with open(os.path.join(a.out, "validation_tables%s.md" % tag), "w") as f:
        f.write("# LOHO validation tables (auto-generated by validate.py)\n\n")
        f.write("Table: `%s`, target `%s`, %d rooms in %d generator placements, %d base houses. "
                "Plume baseline feature(s) picked on training houses: %s.\n\n" % (
                    os.path.basename(a.table), target_col, len(df), df.case_id.nunique(),
                    df.base_house.nunique(), ", ".join("`%s`" % p for p in plume_used)))
        f.write(tables + "\n")
        f.write("\n### E. Chosen per fold (training houses only)\n\n| Held-out | " +
                " | ".join("%s: depth / trees / inner RMSE" % v for v in variants) + " |\n|---|" +
                "---|" * len(variants) + "\n")
        for fi in folds:
            f.write("| %s | " % fi["held_out"] + " | ".join(
                "%d / %d / %.3f" % (fi[v]["params"]["max_depth"], fi[v]["n_trees"], fi[v]["inner_rmse_log10"])
                for v in variants) + " |\n")
    with open(os.path.join(a.out, "validation_summary%s.json" % tag), "w") as f:
        json.dump({"table": os.path.abspath(a.table), "target": target_col, "features": features,
                   "plume_baseline_features": plume_used, "chosen_miss_rate": a.miss_rate,
                   "overall": summ[summ.house == "ALL"].to_dict(orient="records"),
                   "margins": meval.to_dict(orient="records"),
                   "minutes": round((time.time() - t0) / 60, 1)}, f, indent=1, default=float)
    if a.target == "peak":
        cdir = os.path.join(a.out, "charts" + tag) if tag else a.out
        os.makedirs(cdir, exist_ok=True)
        charts(preds, summ, meval, main_m, a.miss_rate, cdir)
    print(tables)
    print("done in %.1f min" % ((time.time() - t0) / 60))


if __name__ == "__main__":
    main()
