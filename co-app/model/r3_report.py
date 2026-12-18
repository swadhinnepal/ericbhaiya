"""
r3_report.py - round 3 (v4) headline tables: the app's 3 answers vs CONTAM, next to the 20 ft rule, from the
nested leave-one-house-out predictions (margins sized inside the training folds only, same app rule), split
by rooms visible (room-merge level), house size and wind. Writes <out>/round3_tables.md + round3_results.json
+ predictions/<tag>_spots.parquet.
  /tmp/venv/bin/python r3_report.py --table rooms_v4.parquet --pred /tmp/v4work/cache/v4_xgb.parquet \
      --range-policy range_policy.json --out validation/round3_v4
"""
import argparse, json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import numpy as np, pandas as pd
import genspot_common as gc
import calibrate as cal
import r3_eval

SIZE_BINS = [0, 155, 300, 600, 1e9]
SIZE_LABELS = ["< 155 m3 (smaller than any v3 house)", "155-300 m3", "300-600 m3", ">= 600 m3"]
ROOM_BINS = [0, 1, 3, 6, 10, 99]
ROOM_LABELS = ["1 room", "2-3 rooms", "4-6 rooms", "7-10 rooms", "11-15 rooms"]
WIND_BINS = [-1, 0, 0.5, 2, 99]
WIND_LABELS = ["0 m/s (calm)", "0-0.5 m/s", "0.5-2 m/s", "2-10 m/s"]


def add_groups(df):
    m0 = df[df["merge_id"] == 0] if "merge_id" in df.columns else df
    vol = m0.groupby("case_id")["f_house_volume_m3"].first()
    df["g_size"] = pd.cut(df["case_id"].map(vol), SIZE_BINS, labels=SIZE_LABELS, right=False).astype(str)
    nv = df["n_rooms_visible"] if "n_rooms_visible" in df.columns else df["f_house_n_rooms"]
    df["g_rooms"] = pd.cut(nv, ROOM_BINS, labels=ROOM_LABELS).astype(str)
    df["g_wind"] = pd.cut(df["f_wind_speed_ms"], WIND_BINS, labels=WIND_LABELS).astype(str)
    df["g_merge"] = df["merge_kind"].astype(str) if "merge_kind" in df.columns else "none"
    df["g_unmerged"] = (df["merge_id"] == 0) if "merge_id" in df.columns else True
    return df


def cm_md(cm, r20, title):
    L = ["**%s**" % title, "",
         "| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: \"OK\" (20 ft or more) | 20 ft rule: \"too close\" |",
         "|---|---|---|---|---|---|"]
    tot = np.array(cm).sum()
    for i, lab in enumerate(cal.TRUTH):
        n = int(np.array(cm[i]).sum())
        L.append("| %s (%s spots) | %s | %s | %s | %s | %s |" % (
            lab.replace(">=", "70 ppm or more").replace("< 9 ppm", "below 9 ppm").replace("9-70 ppm", "9 to 70 ppm")
            if False else lab, f"{n:,}",
            *(("**%s**" % f"{cm[i][j]:,}") if (i > 0 and j == 0) else f"{cm[i][j]:,}" for j in range(3)),
            ("**%s**" % f"{r20[i][0]:,}") if i > 0 else f"{r20[i][0]:,}", f"{r20[i][2]:,}"))
    sh = np.array(cm).sum(axis=0) / tot
    s20 = np.array(r20).sum(axis=0) / tot
    L.append("| share of all spots | %.0f %% | %.0f %% | %.0f %% | %.0f %% | %.0f %% |" % (
        100 * sh[0], 100 * sh[1], 100 * sh[2], 100 * s20[0], 100 * s20[2]))
    return L


def group_rows(S, ans, gcol, truth, g, labels):
    L = ["| %s | spots | >= 70 ppm: not Higher / all | Lower calls (share) | Lower but >= 9 ppm | false Higher (of < 70) | 20 ft rule: >= 70 called OK | 20 ft rule: OK but >= 9 |" % gcol,
         "|---|---|---|---|---|---|---|---|"]
    r20 = cal.rule_20ft(S["d"].to_numpy())
    out = {}
    for lab in labels:
        m = (S[gcol] == lab).to_numpy()
        if not m.any():
            continue
        x = cal.summarize_answers(S, truth, ans, m, g)
        y = cal.summarize_answers(S, truth, r20, m, g)
        out[lab] = {"app": x, "rule_20ft": y}
        L.append("| %s | %s | %d / %s | %s (%.0f %%) | %d | %s / %s | %d | %s |" % (
            lab, f"{int(m.sum()):,}", x["miss70"], f"{x['n_hot']:,}", f"{x['n_lower']:,}", 100 * x["n_lower"] / m.sum(),
            x["lower_but_ge9"], f"{x['false_higher']:,}", f"{x['n_cold']:,}", y["cm"][2][0], f"{y['lower_but_ge9']:,}"))
    return L, out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--table", required=True)
    ap.add_argument("--pred", required=True)
    ap.add_argument("--range-policy", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--tag", default="v4")
    ap.add_argument("--alpha", type=float, default=0.001)
    a = ap.parse_args()
    os.makedirs(os.path.join(a.out, "predictions"), exist_ok=True)
    df, feats = gc.load_table(a.table)
    df = add_groups(df)
    P = pd.read_parquet(a.pred)
    pol = json.load(open(a.range_policy))["features"]
    blk, why = r3_eval.blocked_rows(df, pol, feats, "policy")
    blk_any, why_any = r3_eval.blocked_rows(df, None, feats, "any")
    groups = ["g_size", "g_rooms", "g_wind", "g_merge", "g_unmerged"]
    S = r3_eval.spot_table(df, P, groups, {"policy": blk, "any": blk_any})
    res, ans = r3_eval.evaluate(S, a.alpha, a.alpha, group_cols=[])
    res["accuracy"] = r3_eval.accuracy(df[df.g_unmerged].reset_index(drop=True),
                                       P[df.g_unmerged.to_numpy()].reset_index(drop=True),
                                       S[S.g_unmerged.astype(bool)])
    res["accuracy_all_versions"] = r3_eval.accuracy(df, P, S)
    res["blocked_rows_by_feature"] = {"policy": why, "any": why_any}
    # answers with the range policy (fold ranges = the 5 training houses), what the app does on a new house
    ansp = {g: ans[g].copy() for g in cal.GENS}
    for g in cal.GENS:
        ansp[g][S["blk_policy"].to_numpy().astype(bool) & (ansp[g] == cal.LOWER)] = cal.CANT
    sp = S.copy()
    for g in cal.GENS:
        sp["ans_%g" % g] = ans[g]
        sp["ans_policy_%g" % g] = ansp[g]
    sp.to_parquet(os.path.join(a.out, "predictions", "%s_spots.parquet" % a.tag))
    P.to_parquet(os.path.join(a.out, "predictions", "%s_xgb_nested.parquet" % a.tag))
    md = ["# Round 3 (v4) tables", "", "Nested leave-one-house-out: every number below is for a house the model never saw,",
          "with m70/m9 sized on the other 5 houses only (alpha 0.001, against the upper truth). One spot = one generator",
          "spot on one version of the room list (the rooms as CONTAM has them, or a merged version).", ""]
    r20 = cal.rule_20ft(S["d"].to_numpy())
    unm = S["g_unmerged"].astype(bool).to_numpy()
    res["tables"] = {}
    for truth in ("y_peak_ppm", "y_peak_ppm_upper"):
        for g in cal.GENS:
            for lab, keep in (("rooms as CONTAM has them (one row per generator spot)", unm),
                              ("every version of the room list (merged versions included)", np.ones(len(S), bool))):
                for pn, aa in (("app rule", ans[g]), ("app rule + range policy (fold ranges)", ansp[g])):
                    cm = cal.confusion(S[truth].to_numpy()[keep] * g, aa[keep]).tolist()
                    c20 = cal.confusion(S[truth].to_numpy()[keep] * g, r20[keep]).tolist()
                    key = "%s|%g|%s|%s" % (truth, g, "unmerged" if lab.startswith("rooms") else "all", pn)
                    res["tables"][key] = {"cm": cm, "cm_20ft": c20}
                    md += [""] + cm_md(cm, c20, "%g kg/h, truth = %s, %s, %s" % (
                        g, "best estimate" if truth == "y_peak_ppm" else "upper (max of central, cautious)", lab, pn))
    md += ["", "## By group (truth = upper; every version of the room list; with and without the range policy)"]
    res["groups"] = {}
    for g in cal.GENS:
        for gcol, labels in (("g_rooms", ROOM_LABELS), ("g_size", SIZE_LABELS), ("g_wind", WIND_LABELS),
                             ("g_merge", ["none", "partial", "per_floor", "whole"])):
            for pn, aa in (("app rule", ans[g]), ("app rule + range policy", ansp[g])):
                L, o = group_rows(S, aa, gcol, "y_peak_ppm_upper", g, labels)
                res["groups"]["%s|%g|%s" % (gcol, g, pn)] = o
                md += ["", "**%g kg/h, by %s, %s**" % (g, {"g_rooms": "rooms visible", "g_size": "house size (volume of the unmerged house)",
                                                          "g_wind": "wind speed", "g_merge": "merge kind"}[gcol], pn), ""] + L
    md += ["", "## Per held-out house (app rule, 1 kg/h, upper truth, all versions)", "",
           "| house | spots | >= 70 not Higher / all | Lower | Lower but >= 9 | m70 / m9 this fold got |", "|---|---|---|---|---|---|"]
    for f in res["folds"]:
        h = f["test_house"]
        x = res["per_house"]["y_peak_ppm_upper|1"][h]
        md.append("| %s | %s | %d / %s | %s | %d | x%.1f / x%.1f |" % (
            h.replace("_23.prj", ""), f"{int((S.house == h).sum()):,}", x["miss70"], f"{x['n_hot']:,}",
            f"{x['n_lower']:,}", x["lower_but_ge9"], f["1"]["m70"], f["1"]["m9"]))
    ac = res["accuracy"]
    md += ["", "## Accuracy (rooms of held-out houses, unmerged)", "",
           "median error x%.2f, 9 in 10 within x%.1f, Spearman rooms %.3f, spots %.3f" % (
               ac["median_factor"], ac["p90_factor"], ac["spearman"], ac["spot_spearman"]),
           "", "All versions (merged rooms included): median x%.2f, Spearman rooms %.3f, spots %.3f" % (
               res["accuracy_all_versions"]["median_factor"], res["accuracy_all_versions"]["spearman"],
               res["accuracy_all_versions"]["spot_spearman"]),
           "", "Rows blocked by the range policy in the leave-one-house-out test (feature: rows): %s" % (
               ", ".join("%s %d" % kv for kv in sorted(why.items(), key=lambda kv: -kv[1])) or "none")]
    open(os.path.join(a.out, "round3_tables.md"), "w").write("\n".join(md) + "\n")
    json.dump(res, open(os.path.join(a.out, "round3_results.json"), "w"), indent=1, default=float)
    print("\n".join(md[:80]))


if __name__ == "__main__":
    main()
