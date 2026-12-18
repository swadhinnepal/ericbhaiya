#!/usr/bin/env python3
"""Check every number Heme shows on its "How it works" and caution pages against the validation files.

Run (standard library, plus pyarrow for the one claim that counts spots in a parquet file, C45):
    /home/user/pv/bin/python -I co-app/model/validation/app_claims/check_claims.py

What it does
1. Reads the app's Swift files FRESH (no copy): Services/HemeFacts.swift, Views/HowItWorksView.swift,
   Views/SafetyView.swift (rule bodies and limitLines), RedAlertNotifier.limitsText (shown on the
   caution page), ResultsView.modelCaption / modelSentence, RuleCompare.swift and WindShadowGate.reason.
   It pulls out every string literal outside comments (string interpolations become "{...}").
2. For each claim below it finds the shown sentence, recomputes or reads the value from the named
   validation file, and prints PASS or FAIL. A claim whose sentence is no longer shown is "NOT SHOWN"
   (not a failure: the text was removed or reworded).
3. Number audit: every number in a shown sentence must be covered by a claim. A number no claim
   explains is a FAIL ("UNCHECKED NUMBER"), so a new figure cannot slip in unsourced.
4. Safety wording: no shown string may contain the word "safe" in any form (the page title "Safety"
   is the only allowed exception and is not a sentence).

5. Doc checks (F3-B, Dec 18): a few doc sentences that repeat the caution-page figure (README.md,
   docs/HOW_IT_WORKS.md, docs/JUDGE_QA.md) are checked against the same files, and the old loose
   phrases ("Expect Warning most of the time", "answers Warning most of the time", "Warning almost
   everywhere") must not come back in those docs.

It writes CLAIMS.md next to this file and exits 1 if anything FAILs. It never edits app files.
All values are simulation results (NIST CONTAM + plume formula), never measurements.
"""
from __future__ import annotations

import json
import math
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]                      # co-app/
APP = ROOT / "ios" / "GenSpot"
VAL = ROOT / "model" / "validation"
FT = 0.3048


def rel(p: Path) -> str:
    try:
        return str(p.relative_to(ROOT))
    except ValueError:
        return str(p)


# ---------------------------------------------------------------------------------------------
# Swift string literals
# ---------------------------------------------------------------------------------------------

def swift_literals(path: Path, start: str | None = None, end: str | None = None):
    """(line, text) for every string literal outside comments. Optional [start, end) region by
    substring of a line. Interpolations \\( ... ) become {...}."""
    src = path.read_text(encoding="utf-8")
    lines = src.split("\n")
    if start is not None:
        s = next((i for i, l in enumerate(lines) if start in l), None)
        if s is None:
            return []
        e = len(lines)
        if end is not None:
            e = next((i for i in range(s + 1, len(lines)) if end in lines[i]), len(lines))
        offset = s
        src = "\n".join(lines[s:e])
    else:
        offset = 0
    out = []
    i, n, line = 0, len(src), 1 + offset
    while i < n:
        c = src[i]
        if c == "\n":
            line += 1
            i += 1
        elif src.startswith("//", i):
            j = src.find("\n", i)
            i = n if j < 0 else j
        elif src.startswith("/*", i):
            j = src.find("*/", i + 2)
            j = n if j < 0 else j + 2
            line += src.count("\n", i, j)
            i = j
        elif c == '"':
            triple = src.startswith('"""', i)
            quote = '"""' if triple else '"'
            i += len(quote)
            start_line = line
            buf = []
            while i < n and not src.startswith(quote, i):
                ch = src[i]
                if ch == "\\" and i + 1 < n:
                    nxt = src[i + 1]
                    if nxt == "(":                      # interpolation: skip balanced parens
                        depth, k = 1, i + 2
                        while k < n and depth:
                            if src[k] == "(":
                                depth += 1
                            elif src[k] == ")":
                                depth -= 1
                            elif src[k] == '"':         # nested literal inside interpolation
                                k += 1
                                while k < n and src[k] != '"':
                                    k += 2 if src[k] == "\\" else 1
                            k += 1
                        buf.append("{...}")
                        i = k
                        continue
                    buf.append({"n": "\n", "t": "\t", '"': '"', "\\": "\\"}.get(nxt, nxt))
                    i += 2
                    continue
                if ch == "\n":
                    line += 1
                buf.append(ch)
                i += 1
            i += len(quote)
            out.append((start_line, "".join(buf)))
        else:
            i += 1
    return out


def is_sentence(t: str) -> bool:
    return " " in t.strip() and not t.startswith("http")


# Shown-text sources. (file, region start, region end); None = whole file.
SHOWN_SOURCES = [
    (APP / "Services" / "HemeFacts.swift", None, None),
    (APP / "Views" / "HowItWorksView.swift", None, None),
    (APP / "Views" / "SafetyView.swift", None, None),
    (APP / "Services" / "RedAlertNotifier.swift", "static let limitsText", "\n"),
    (APP / "Views" / "ResultsView.swift", "static func modelCaption", "MARK: model did not load"),
    (APP / "Services" / "RuleCompare.swift", None, None),
    (APP / "Services" / "WindShadowGate.swift", "static let reason", "\n"),
]


def collect_shown():
    shown = []          # dicts: file, line, text
    for path, s, e in SHOWN_SOURCES:
        if not path.exists():
            shown.append({"file": rel(path), "line": 0, "text": "", "missing": True})
            continue
        if s is not None and e == "\n":
            lits = [(ln, t) for ln, t in swift_literals(path, s, None)][:1]
        else:
            lits = swift_literals(path, s, e)
        for ln, t in lits:
            shown.append({"file": rel(path), "line": ln, "text": t})
    return shown


# ---------------------------------------------------------------------------------------------
# Source data
# ---------------------------------------------------------------------------------------------

def jload(p: Path):
    return json.loads(p.read_text(encoding="utf-8"))


SRC = {
    "feature_order": ROOT / "model" / "feature_order.json",
    "frozen": VAL / "frozen_house" / "results.json",
    "frozen_md": VAL / "frozen_house" / "RESULTS.md",
    "rates": VAL / "frozen_house" / "rates_results.json",
    "rates_md": VAL / "frozen_house" / "RESULTS_rates.md",
    "ktable": VAL / "red_sooner" / "k_table.json",
    "aivp_md": VAL / "round3_v4" / "ai_vs_plume" / "results.md",
    "how": ROOT / "docs" / "HOW_IT_WORKS.md",
    "qa": ROOT / "docs" / "JUDGE_QA.md",
    "sources_md": VAL / "frozen_house" / "SOURCES.md",
    "ws": VAL / "wind_shadow" / "results.json",
    "ws_md": VAL / "wind_shadow" / "RESULTS.md",
    "pairs": VAL / "paired_spots" / "results.json",
    "pairs_md": VAL / "paired_spots" / "RESULTS.md",
    "pairs_miss": VAL / "paired_spots" / "posthoc_green_misses.json",
    "pairs_miss_check": HERE / "paired_miss_check.json",
    "ws_paired": VAL / "wind_shadow_paired" / "results.json",
    "rooms_frozen": VAL / "frozen_house" / "data" / "rooms_frozen_ah.parquet",
    "readme": ROOT / "README.md",
}
_cache: dict = {}


def D(key):
    if key not in _cache:
        p = SRC[key]
        if p.suffix == ".parquet":
            _cache[key] = frozen_spots_summary(p)
        else:
            _cache[key] = jload(p) if p.suffix == ".json" else p.read_text(encoding="utf-8")
    return _cache[key]


def frozen_spots_summary(p: Path) -> dict:
    """Recompute the spot counts behind the caution page's "70 of 22,455" (F3-B, Dec 18) from the
    never-seen townhouse rows: room list as CONTAM has it (merge_id 0), one spot per house and case
    (the generator distance is the same in every room row of a case), counted at the green rule's
    floor (feature_order.json decision.app_rule.green.min_distance_m = 6.1 m = 20 ft)."""
    import pyarrow.parquet as pq                       # not standard library: only this claim needs it
    floor_m = D("feature_order")["decision"]["app_rule"]["green"]["min_distance_m"]
    cols = ["case_id", "house_name", "merge_id", "f_gen_dist_house_m", "f_room_floor_z_m"]
    t = pq.read_table(p, columns=cols).to_pydict()
    spots: dict = {}                                   # (house, case) -> distance
    dist_varies = 0
    low_floor: dict = {}                               # house -> lowest room floor (m)
    for c, h, mg, d, z in zip(t["case_id"], t["house_name"], t["merge_id"], t["f_gen_dist_house_m"], t["f_room_floor_z_m"]):
        if mg != 0:
            continue
        k = (h, c)
        if k in spots and spots[k] != d:
            dist_varies += 1
        spots[k] = d
        low_floor[h] = min(low_floor.get(h, z), z)
    per_house_floor = {}
    for (h, _), d in spots.items():
        if d >= floor_m:
            per_house_floor[h] = per_house_floor.get(h, 0) + 1
    ds = list(spots.values())
    return {"n_spots": len(spots), "floor_m": floor_m, "n_at_floor": sum(1 for d in ds if d >= floor_m),
            "per_house_at_floor": per_house_floor, "min_ft": min(ds) / FT, "max_ft": max(ds) / FT,
            "dist_varies_within_case": dist_varies, "lowest_floor_m": low_floor}


def lower_rare_facts() -> dict:
    """Everything the "Lower risk is rare" sentences rest on, from the three files (F3-B)."""
    t = D("ws")["tables"]["q3|merge0|rule+check+house_blocks+band_north30"]
    green = t["<9"]["GREEN"] + t["9-70"]["GREEN"] + t[">=70"]["GREEN"]
    per = {h.replace("_23.prj", ""): v["rule+check+house_blocks+band_north30"]
           for h, v in D("ws")["per_house_green_3kgh_merge0"].items()}
    green_houses = {h: v for h, v in per.items() if v}
    ba = D("ws_paired")["step3_by_answer_frozen"]["q3|merge0|app_checks_k3"]
    sp = D("rooms_frozen")
    floor_by_house = {h.replace("_23.prj", ""): v for h, v in sp["per_house_at_floor"].items()}
    basement = sorted(h.replace("_23.prj", "") for h, z in sp["lowest_floor_m"].items() if z < -0.5)
    return {"green": green, "n_spots_table": t["n_spots"], "green_ge9": t["green_truth_ge9"],
            "green_houses": green_houses, "red": ba["RED"]["n"], "yellow": ba["YELLOW"]["n"],
            "green_by_answer": ba["GREEN"]["n"], "n_spots_by_answer": ba["n_spots"],
            "n_spots": sp["n_spots"], "n_at_floor": sp["n_at_floor"], "floor_m": sp["floor_m"],
            "floor_by_house": floor_by_house, "min_ft": sp["min_ft"], "max_ft": sp["max_ft"],
            "dist_varies": sp["dist_varies_within_case"], "basement_plans": basement,
            "n_plans": len(sp["lowest_floor_m"])}


def lower_rare_consistent(f: dict) -> bool:
    """The three files agree with each other: the same 60,000 spots, the same 70 green, none at 9 ppm
    or more, all green on one house, one distance per case."""
    return (f["n_spots"] == f["n_spots_table"] == f["n_spots_by_answer"]
            == f["red"] + f["yellow"] + f["green_by_answer"]
            and f["green"] == f["green_by_answer"] == sum(f["green_houses"].values())
            and f["green_ge9"] == 0 and len(f["green_houses"]) == 1 and f["dist_varies"] == 0)


def num(s: str) -> float:
    return float(s.replace(",", ""))


def fmt(x) -> str:
    if isinstance(x, float) and x.is_integer():
        x = int(x)
    return f"{x:,}" if isinstance(x, int) else str(x)


def frozen_table(q="1.0", merge="merge0"):
    return D("frozen")["tables"][f"q{q}|{merge}|all_spots"]


def frozen_misses(merge0_only=True):
    det = D("frozen")["green_ge9_details"]
    return [d for d in det if d["q"] == 1.0 and (d["merge_id"] == 0 or not merge0_only)]


def ktable(test="never-seen townhouses", q="3.0", k="3"):
    return D("ktable")[f"{test}|q={q}|k={k}"]


# ---------------------------------------------------------------------------------------------
# Claims. Each: id, what, regex over a shown sentence, source key(s), check(match) -> (ok, value
# text, shown text). Claims are tried in order; "fallback" claims only look at numbers not yet
# covered by an earlier claim.
# ---------------------------------------------------------------------------------------------

def c_deaths(m):
    how = D("how")
    ok = "742 carbon monoxide deaths associated with portable generators from 2012 to 2022" in how
    ok = ok and m.group(1) == "742" and m.group(2) == "2012" and m.group(3) == "2022"
    return ok, "742 deaths, 2012 to 2022 (CPSC July 2023 report, Table 1)", m.group(0)


def c_cases(m):
    v = D("feature_order")["n_cases"]
    return num(m.group(1)) == v, f"n_cases = {fmt(v)}", m.group(1)


def c_train_plans(m):
    v = len(D("feature_order")["houses"])
    return num(m.group(1)) == v, f"houses: {v} ({', '.join(h.split('_23')[0] for h in D('feature_order')['houses'])})", m.group(1)


def c_trees(m):
    v = D("feature_order")["hyperparameters"]["n_estimators"]
    return num(m.group(1)) == v, f"n_estimators = {v}", m.group(1)


def c_features(m):
    v = len(D("feature_order")["features"])
    return num(m.group(1)) == v, f"{v} features", m.group(1)


def c_frozen_plans(m):
    v = len(D("frozen")["per_house"])
    return num(m.group(1)) == v, f"{v} never-seen attached houses (per_house)", m.group(1)


def c_frozen_spots(m):
    v = D("frozen")["n_spots_merge0"]
    return num(m.group(1)) == v, f"n_spots_merge0 = {fmt(v)}", m.group(1)


def c_red_share(m):
    r = ktable()
    red = 100 - r["hi_yellow_pct"]
    ok = round(red) == num(m.group(1)) and r["hi_green"] == 0
    return ok, f"never-seen townhouses, 3 kg/h, k=3: >=70 ppm yellow {r['hi_yellow_pct']:.1f}% -> red {red:.1f}%, green {r['hi_green']} of {fmt(r['n_hi'])}", m.group(0)


def c_price(m):
    r = ktable()
    return round(r["lo_red_pct"]) == num(m.group(1)), f"never-seen townhouses, 3 kg/h, k=3: <9 ppm shown red {r['lo_red_pct']:.1f}%", m.group(1) + "%"


def c_20ft_rule(m):
    t = frozen_table()
    ok = num(m.group(1)) == t["rule_20ft"]["ge70_OK"] and num(m.group(2)) == t[">=70"]["n"] and t[">=70"]["GREEN"] == 0
    return ok, f"1 kg/h merge 0: 20 ft rule OK at >=70 ppm {t['rule_20ft']['ge70_OK']} of {fmt(t['>=70']['n'])}; app GREEN {t['>=70']['GREEN']}", m.group(0)


def c_formula(m):
    md = D("aivp_md")
    ok = "20.2-21.9 % of < 9 ppm spots vs 17.2 % at 1 kg/h" in md
    return ok, "Verdict 2: formulas 20.2-21.9 % vs AI 17.2 % of truly low spots green at 1 kg/h; AI wins room numbers and red (Verdict 1)", m.group(0)


def c_twice(m):
    t = frozen_table()
    greens = t["9-70"]["GREEN"] + t[">=70"]["GREEN"]
    n9 = t["9-70"]["n"] + t[">=70"]["n"]
    word = m.group(1).lower()
    shown_count = {"once": 1, "twice": 2}.get(word, None)
    if shown_count is None:
        mm = re.match(r"(\d+)", word)
        shown_count = int(mm.group(1)) if mm else -1
    ok = shown_count == greens and num(m.group(2)) == n9
    return ok, f"1 kg/h merge 0: GREEN at >=9 ppm = {greens} of {fmt(n9)}", m.group(0)


def c_truths(m):
    tr = sorted(round(d["truth_ppm"]) for d in frozen_misses())
    shown = sorted([int(m.group(1)), int(m.group(2))])
    return tr == shown, f"green_ge9_details (merge 0) truth = {', '.join(str(d['truth_ppm']) for d in frozen_misses())} ppm", m.group(0)


def c_estimate(m):
    p = [d["pred_worst_ppm"] for d in frozen_misses()]
    ok = all(round(x, 1) == num(m.group(1)) for x in p)
    return ok, f"model worst room = {', '.join(str(x) for x in p)} ppm", m.group(1) + " ppm"


def c_where_ft(m):
    ft = sorted(d["d_app"] / FT for d in frozen_misses())
    ok = round(ft[0]) == int(m.group(1)) and round(ft[-1]) == int(m.group(2))
    return ok, f"d_app = {', '.join(str(d['d_app']) for d in frozen_misses())} m = {', '.join(f'{x:.1f}' for x in ft)} ft", m.group(0)


def c_hot(m):
    md = D("frozen_md")
    ok = "30 C out" in md and "32 C out" in md and "generator downwind of the house" in md
    return ok, "RESULTS.md section 2: 30 and 32 C outdoors, 3 and 4 openings open, generator downwind of the house", m.group(0)


def c_neither70(m):
    mx = max(d["truth_ppm"] for d in frozen_misses(False))
    return mx < 70, f"largest truth among the misses (all merges) = {mx} ppm", m.group(0)


def c_default_none(m):
    t0 = D("rates")["tables"]["q3|merge0|shipping_rule"]
    ta = D("rates")["tables"]["q3|all_merges|shipping_rule"]
    ok = t0["green_truth_ge9"] == 0 and ta["green_truth_ge9"] == 0
    return ok, f"3 kg/h, rule only: GREEN with truth >=9 ppm = {t0['green_truth_ge9']} (all merges {ta['green_truth_ge9']})", m.group(0)


def c_none70(m):
    fr = D("frozen")["tables"]
    vals = {k: v[">=70"]["GREEN"] for k, v in fr.items() if k.endswith("|all_spots") and ">=70" in v}
    ok = bool(vals) and all(v == 0 for v in vals.values())
    ok = ok and all(r["hi_green"] == 0 for r in D("ktable").values())
    return ok, f"frozen results.json: >=70 ppm GREEN = 0 in {len(vals)} tables (1 and 0.15 kg/h, every merge); k_table G 0 in every row", m.group(0)


def c_plans_total(m):
    v = len(D("feature_order")["houses"]) + len(D("frozen")["per_house"])
    return num(m.group(1)) == v, f"{len(D('feature_order')['houses'])} development + {len(D('frozen')['per_house'])} never-seen = {v} plans", m.group(1)


def c_designs(m):
    dev = {h.split("_(")[0] for h in D("feature_order")["houses"]}      # DH-A, DH-B, DH-C, MH-A
    fro = {h.split("_(")[0] for h in D("frozen")["per_house"]}         # AH-A, AH-B, AH-C
    v = len(dev) + len(fro)
    return num(m.group(1)) == v, f"design families: {len(dev)} development ({', '.join(sorted(dev))}) + {len(fro)} never-seen ({', '.join(sorted(fro))}) = {v}", m.group(1)


def c_dev_plans(m):
    v = len(D("feature_order")["houses"])
    return num(m.group(1)) == v, f"{v} development houses", m.group(1)


def c_typical(m):
    a = D("frozen")["accuracy"]["spot_worst_upper"]
    return round(a["factor_median"], 1) == num(m.group(1)), f"spot_worst_upper factor_median = {a['factor_median']}", m.group(1) + "x"


def c_p90(m):
    a = D("frozen")["accuracy"]["spot_worst_upper"]
    return int(m.group(1)) == 1 and int(m.group(2)) == 10 and round(a["factor_p90"]) == num(m.group(3)), f"spot_worst_upper factor_p90 = {a['factor_p90']}", m.group(0)


def c_rates(m):
    md = D("rates_md")
    ok = '**3 kg/h** (size "Not sure" = the app\'s default, or Large),' in md and "**1.5** (Medium), 1 (Small" in md
    ok = ok and (num(m.group(1)), num(m.group(2)), num(m.group(3))) == (1.0, 1.5, 3.0)
    return ok, "RESULTS_rates.md: Small 1, Medium 1.5, Large / Not sure 3 kg/h", m.group(0)


def c_epa(m):
    ok = "EPA's 8-hour outdoor air standard" in D("how") and D("feature_order")["risk_rules_ppm"]["lower_below"] == 9.0
    return ok and m.group(1) == "8", "HOW_IT_WORKS.md section 7: 9 ppm set from EPA's 8-hour standard; feature_order lower_below = 9.0", m.group(0)


def c_third(m):
    r = D("feature_order")["decision"]["app_rule"]["red"]
    ok = math.isclose(r["red_line_ppm"] / r["high_risk_ppm"], 1 / 3)
    return ok, f"red_line_ppm {r['red_line_ppm']} / {r['high_risk_ppm']} = 1/3", m.group(0)


def c_km(m):
    km = 0.01 * 111.32                      # 2-decimal rounding of latitude, about 1.1 km
    ok = "rounded to 2 decimals" in D("how") and round(km) == num(m.group(1))
    return ok, f"HOW_IT_WORKS.md limitation 13: location rounded to 2 decimals = about {km:.2f} km", m.group(0)


def c_hours(m):
    ok = "for 8 hours" in D("how") and num(m.group(1)) == 8
    return ok, "HOW_IT_WORKS.md: each simulation runs 8 hours (the model predicts the 8-hour peak)", m.group(0)


def c_911(m):
    return True, "U.S. emergency number (fixed advice, not a data claim)", m.group(0)


def c_docname(m):
    name = m.group(0)
    hay = D("qa") + D("how") + D("sources_md")
    return name in hay, f"named in docs/JUDGE_QA.md, docs/HOW_IT_WORKS.md or frozen_house/SOURCES.md: {name in hay}", name


def c_ppm_const(m):
    rr = D("feature_order")["risk_rules_ppm"]
    r = D("feature_order")["decision"]["app_rule"]["red"]
    allowed = {r["red_line_ppm"]: "red line", rr["lower_below"]: "9 ppm line", rr["higher_at_or_above"]: "70 ppm test level"}
    v = num(m.group(1))
    return v in allowed, f"rule constants {sorted(allowed)} ppm (feature_order.json): {allowed.get(v, 'not a rule constant')}", m.group(0)


def c_ft_const(m):
    r = D("feature_order")["decision"]["app_rule"]
    allowed = {round(r["red"]["min_distance_m"] / FT): "3 ft red distance (0.9144 m)",
               round(r["green"]["min_distance_m"] / FT): "20 ft floor (6.1 m)"}
    v = num(m.group(1))
    return v in allowed, f"rule distances {sorted(allowed)} ft (feature_order.json): {allowed.get(v, 'not a rule distance')}", m.group(0)


# Wind-shadow and paired-spot facts, in case the app shows them (F1-D, F1-G).
def c_ws_spots(m):
    md = D("ws_md")
    ok = "only **5 distinct simulated spots**" in md and num(m.group(1)) == 5
    return ok, "wind_shadow/RESULTS.md: 5 distinct spots (3 development, 2 never-seen)", m.group(0)


def c_ws_cost(m):
    t = D("ws")
    a, b = num(m.group(1)), num(m.group(2))
    md = D("ws_md")
    ok = "Lower risk falls\nfrom 248 to 70 of 60,000" in md and (a, b) == (248, 70)
    return ok, "wind_shadow/RESULTS.md: 3 kg/h, every check on: 248 -> 70 of 60,000", m.group(0)


def c_ws_fixed(m):
    t = D("ws")["tables"]
    keys = [k for k in t if k.endswith("|rule+check")]
    ok = len(keys) >= 12 and all(t[k]["green_truth_ge9"] == 0 for k in keys)
    ok = ok and D("ws")["criteria"]["all_pass_ship_swift"] is True and m.group(1) == "9"
    return ok, f"wind_shadow/results.json: GREEN with truth >=9 ppm = 0 in all {len(keys)} rule+check tables (6 sizes, merge 0 and every merge); all 3 pre-registered criteria passed", m.group(0)


def c_ws_posthoc(m):
    md = D("ws_md")
    ok = "The check is **post-hoc**: it was designed after the misses were known" in md and "Everything\nhere is **simulation**" in md
    return ok, "wind_shadow/RESULTS.md 'Read this first': post-hoc, simulation only", m.group(0)


def c_ws_rarer(m):
    a = D("rates")["tables"]["q3|merge0|+house_blocks+band_north30"]["<9"]["GREEN"]
    b = D("ws")["tables"]["q3|merge0|rule+check+house_blocks+band_north30"]["<9"]["GREEN"]
    return b < a, f"3 kg/h, every check on: Lower risk {a} -> {b} of 60,000 never-seen spots (rates_results.json, wind_shadow/results.json)", m.group(0)


# F2-H (Dec 18): the third never-seen miss (paired-spot test) and how rare Lower risk is.
def c_pairs_n(m):
    v = D("pairs")["n_pairs_complete"]
    return num(m.group(1)) == v and D("pairs")["n_pairs_excluded"] == 0, f"paired_spots n_pairs_complete = {fmt(v)} (0 excluded)", m.group(1)


def c_pairs_miss(m):
    pm = D("pairs_miss")
    q1, q3 = pm.get("q1", []), pm.get("q3", [])
    ok = len(q1) == 1 and len(q3) == 0
    if ok:
        d = q1[0]
        ok = (round(d["simulated_worst_ppm"], 1) == num(m.group(1)) and round(d["distance_m"] / FT) == int(m.group(2))
              and d["wind_ms"] >= 8.0)                  # "strong": top fifth of the tested 0-10 m/s
        val = (f"posthoc_green_misses.json: 1 at 1 kg/h (small), 0 at 3 kg/h; pair {d['pair_id']}, "
               f"{d['simulated_worst_ppm']} ppm, {d['distance_m']} m = {d['distance_m'] / FT:.1f} ft, wind {d['wind_ms']} m/s")
    else:
        val = f"expected exactly one miss at 1 kg/h and none at 3 kg/h; found {len(q1)} and {len(q3)}"
    return ok, val, m.group(0)


def c_pairs_caught(m):
    c = D("pairs_miss_check")
    ms = c["misses"]
    ok = len(ms) == 1 and ms[0]["wind_shadow_blocks"] and ms[0]["basement_blocks"] and c["check_fixed_before_paired_test"]
    ok = ok and ms[0]["pair_id"] == D("pairs_miss")["q1"][0]["pair_id"]
    val = (f"paired_miss_check.json (from the case's feature rows): wind {ms[0]['wind_ms']} m/s, largest downwind "
           f"{ms[0]['max_gen_downwind_room']}, {ms[0]['n_open']:.0f} open -> check blocks {ms[0]['wind_shadow_blocks']}; "
           f"lowest floor {ms[0]['lowest_floor_z_m']} m -> basement rule blocks {ms[0]['basement_blocks']}; check fixed "
           f"{c['check_prereg_utc']}, paired test pre-registered {c['paired_prereg_utc']}") if ms else "no miss"
    return ok, val, m.group(0)


def c_lower_rare(m):
    t = D("ws")["tables"]["q3|merge0|rule+check+house_blocks+band_north30"]
    g = t["<9"]["GREEN"] + t["9-70"]["GREEN"] + t[">=70"]["GREEN"]
    ok = num(m.group(1)) == g and num(m.group(2)) == t["n_spots"]
    return ok, f"wind_shadow/results.json q3|merge0|rule+check+house_blocks+band_north30: GREEN {g} of {fmt(t['n_spots'])}", m.group(0)


def c_lower_rare_floor(m):
    f = lower_rare_facts()
    ft = round(f["floor_m"] / FT)
    ok = (lower_rare_consistent(f) and num(m.group(1)) == f["green"] and num(m.group(2)) == f["n_at_floor"]
          and num(m.group(3)) == ft)
    h = next(iter(f["green_houses"]), "?") if len(f["green_houses"]) == 1 else "more than one house"
    val = (f"wind_shadow/results.json q3|merge0|rule+check+house_blocks+band_north30: GREEN {f['green']} "
           f"(truth >=9 ppm: {f['green_ge9']}), all on {h}; rooms_frozen_ah.parquet merge 0: "
           f"{fmt(f['n_at_floor'])} of {fmt(f['n_spots'])} spots at >= {f['floor_m']} m ({ft} ft); "
           f"wind_shadow_paired step3 q3|merge0|app_checks_k3: High risk {fmt(f['red'])}, Warning "
           f"{fmt(f['yellow'])}, Lower risk {f['green_by_answer']}")
    return ok, val, m.group(0)


CLAIMS = [
    # id, what, regex, source keys, check, fallback?
    ("C01", "CPSC deaths 2012-2022", r"(742)[^0-9]*?(2012) to (2022)", ["how"], c_deaths, False),
    ("C02", "simulated training cases", r"(\d[\d,]*) cases", ["feature_order"], c_cases, False),
    ("C03", "training house plans", r"(?<=cases on )(\d+) house plans", ["feature_order"], c_train_plans, False),
    ("C04", "trees in the model", r"(\d+) decision trees", ["feature_order"], c_trees, False),
    ("C05", "inputs per room", r"(\d+) numbers per room", ["feature_order"], c_features, False),
    ("C06", "never-seen plans", r"(\d+) (?:NIST )?(?:townhouse |house )?plans Heme never saw", ["frozen"], c_frozen_plans, False),
    ("C07", "never-seen simulated spots", r"(\d[\d,]*) simulated spots", ["frozen"], c_frozen_spots, False),
    ("C08", "default size: >=70 ppm red share, no green", r"(\d+)% of spots at 70 ppm or more were High risk", ["ktable"], c_red_share, False),
    ("C09", "price of caution: low spots red", r"(\d+(?:\.\d+)?)% of spots truly under 9 ppm", ["ktable"], c_price, False),
    ("C10", "20 ft rule vs Heme at >=70 ppm", r"passed (\d[\d,]*) of (\d[\d,]*) spots at 70 ppm or more", ["frozen"], c_20ft_rule, False),
    ("C11", "formula as good for Lower risk", r"formula found Lower-risk spots about as well", ["aivp_md"], c_formula, False),
    ("C40", "the 60,000-spot test", r"In the (\d[\d,]*)-spot test", ["frozen"], c_frozen_spots, False),
    ("C12", "Lower risk at >=9 ppm, never-seen", r"((?i:once|twice)|\d+ times) in (\d[\d,]*) never-seen spots at 9 ppm or more", ["frozen"], c_twice, False),
    ("C13", "the two misses: simulated ppm", r"gave (\d+) and (\d+) ppm", ["frozen"], c_truths, False),
    ("C14", "the two misses: Heme's estimate", r"estimated (\d+(?:\.\d+)?) ppm", ["frozen"], c_estimate, False),
    ("C15", "the two misses: distance", r"(\d+) to (\d+) ft out", ["frozen"], c_where_ft, False),
    ("C16", "the two misses: hot day, downwind, open", r"(?:hot day[^.]*?downwind of the house|downwind of the house[^.]*?hot day)[^.]*", ["frozen_md"], c_hot, False),
    ("C17", "the misses stayed under 70 ppm", r"Neither reached 70 ppm", ["frozen"], c_neither70, False),
    ("C18", "none at the default size", r"At the default size there were none", ["rates"], c_default_none, False),
    ("C19", "no Lower risk at >=70 ppm", r"None of the spots at 70 ppm or more got Lower risk", ["frozen", "ktable"], c_none70, False),
    ("C20", "plans tested, all", r"(?<!cases on )\b(\d+) (?:NIST )?(?:house )?(?:plans|PLANS)\b(?! Heme never saw)", ["feature_order", "frozen"], c_plans_total, False),
    ("C21", "designs tested", r"about (\d+) designs", ["feature_order", "frozen"], c_designs, False),
    ("C22", "development plans", r"(\d+) used in development", ["feature_order"], c_dev_plans, False),
    ("C23", "never-seen townhouse plans", r"(\d+) never-seen townhouse plans", ["frozen"], c_frozen_plans, False),
    ("C24", "typical worst-room error", r"typically off by (\d+(?:\.\d+)?)\s?×", ["frozen"], c_typical, False),
    ("C25", "1 in 10 worst-room error", r"(\d+) in (\d+) by more than (\d+)\s?×", ["frozen"], c_p90, False),
    ("C26", "CO rate by generator size", r"about (\d+(?:\.\d+)?) kg/h of CO for a small generator, (\d+(?:\.\d+)?) for a medium one and (\d+(?:\.\d+)?) for a large one", ["rates_md"], c_rates, False),
    ("C27", "EPA 8-hour standard", r"EPA's (\d+)-hour", ["how", "feature_order"], c_epa, False),
    ("C28", "red at a third of 9 ppm", r"a third of it", ["feature_order"], c_third, False),
    ("C29", "location precision", r"about (\d+) km", ["how"], c_km, False),
    ("C30", "alerts up to 8 hours ahead", r"up to (\d+) hours ahead", ["how"], c_hours, False),
    ("C31", "wind-shadow: distinct missed spots", r"(?<![\d,])(\d+) (?:distinct |simulated )*spots[^.]*?(?:9 ppm|Lower risk)", ["ws_md"], c_ws_spots, False),
    ("C32", "wind-shadow: cost at 3 kg/h", r"(\d[\d,]*) to (\d[\d,]*) of 60,000", ["ws_md"], c_ws_cost, False),
    ("C37", "wind-shadow check: no Lower risk at >=9 ppm", r"With this check, no never-seen spot at (\d+) ppm or more got Lower risk", ["ws"], c_ws_fixed, False),
    ("C38", "wind-shadow check: post-hoc, simulation only", r"added after these misses were found, is tested only in simulations", ["ws_md"], c_ws_posthoc, False),
    ("C39", "wind-shadow check: makes Lower risk rarer", r"makes Lower risk rarer", ["rates", "ws"], c_ws_rarer, False),
    ("C41", "paired test: pairs", r"(\d[\d,]*) same-distance pairs", ["pairs"], c_pairs_n, False),
    ("C42", "paired test: the one Lower-risk miss", r"one more: (\d+(?:\.\d+)?) ppm, about (\d+) ft out, small generator, strong wind", ["pairs_miss"], c_pairs_miss, False),
    ("C43", "paired miss: the check (set before) and the basement rule block it", r"The check, set before that test ran, turns it into Warning\. So does the basement rule", ["pairs_miss_check", "pairs_miss"], c_pairs_caught, False),
    ("C44", "Lower risk is rare (3 kg/h, every check on)", r"(\d[\d,]*) of (\d[\d,]*) spots got Lower risk", ["ws"], c_lower_rare, False),
    ("C45", "Lower risk is rare: of the spots at 20 ft or more, one house (3 kg/h, every check on)",
     r"(\d[\d,]*) of (\d[\d,]*) spots at (\d+) ft or more got it, all on one house plan",
     ["ws", "rooms_frozen", "ws_paired", "feature_order"], c_lower_rare_floor, False),
    ("C33", "emergency number", r"\b911\b", [], c_911, False),
    ("C34", "document names", r"\b(?:TN|UL) \d{4}\b", ["qa", "how", "sources_md"], c_docname, False),
    ("C35", "ppm rule constants", r"\b(\d+(?:\.\d+)?) ppm\b", ["feature_order"], c_ppm_const, True),
    ("C36", "feet rule constants", r"\b(\d+) ft\b", ["feature_order"], c_ft_const, True),
]

# Doc checks (F3-B, Dec 18): doc sentences that repeat the caution-page figure. Each regex is
# searched in README.md, docs/HOW_IT_WORKS.md and docs/JUDGE_QA.md.
def d_floor_count(m, f):
    g, n, ft = num(m.group(1)), num(m.group(2)), num(m.group(3))
    house = next(iter(f["green_houses"]), "?")
    per = f["floor_by_house"].get(house)
    ok = lower_rare_consistent(f) and g == f["green"] and ft == round(f["floor_m"] / FT) and n in (f["n_at_floor"], per)
    if ok and m.group(4):
        ok = num(m.group(4)) == round(100 * g / n, 1)
    return ok, (f"GREEN {f['green']} (all on {house}); spots at >= {f['floor_m']} m: {fmt(f['n_at_floor'])} in all, "
                f"{fmt(per)} on {house} ({100 * f['green'] / per:.1f} %)")


def d_by_answer(m, f):
    vals = [num(m.group(i)) for i in range(1, 5)]
    lo, hi = num(m.group(5)), num(m.group(6))
    ok = (lower_rare_consistent(f) and vals == [f["red"], f["yellow"], f["green_by_answer"], f["n_spots"]]
          and lo == round(f["min_ft"]) and hi == round(f["max_ft"]))
    return ok, (f"step3_by_answer_frozen q3|merge0|app_checks_k3: High risk {fmt(f['red'])}, Warning {fmt(f['yellow'])}, "
                f"Lower risk {f['green_by_answer']} of {fmt(f['n_spots'])}; spots {f['min_ft']:.2f} to {f['max_ft']:.2f} ft out")


def d_basement(m, f):
    ok = len(f["basement_plans"]) == 4 and f["n_plans"] == 6
    return ok, f"lowest room floor below -0.5 m on {len(f['basement_plans'])} of {f['n_plans']} plans: {', '.join(f['basement_plans'])}"


DOC_CHECKS = [
    ("D01", "docs: Lower risk count among spots at 20 ft or more",
     r"(\d[\d,]*) of (\d[\d,]*) (?:never-seen )?spots at (\d+) ft or more(?: \((\d+(?:\.\d+)?) %\))?", d_floor_count),
    ("D02", "docs: answers for the 60,000 spots, every check on, 3 kg/h",
     r"(\d[\d,]*) High risk, (\d[\d,]*) Warning and (\d[\d,]*) Lower risk of the (\d[\d,]*) spots \(from (\d+) ft to (\d+) ft out", d_by_answer),
    ("D03", "docs: four of six test plans have a basement-level floor",
     r"Four of the six test plans have a basement-level floor", d_basement),
]
STALE_DOC_PHRASES = ["Expect Warning most of the time", "answers Warning most of the time", "Warning almost everywhere"]


def doc_rows():
    rows, fails = [], 0
    f = None
    for cid, what, rx, fn in DOC_CHECKS:
        hit = False
        for key in ("readme", "how", "qa"):
            text = D(key)
            for m in re.finditer(rx, text):
                hit = True
                line = text.count("\n", 0, m.start()) + 1
                try:
                    f = f or lower_rare_facts()
                    ok, value = fn(m, f)
                except Exception as e:
                    ok, value = False, f"error reading source: {e!r}"
                rows.append((cid, what, f"{rel(SRC[key])}:{line}", m.group(0), "wind_shadow/results.json, "
                             "wind_shadow_paired/results.json, frozen_house/data/rooms_frozen_ah.parquet", value,
                             "PASS" if ok else "FAIL"))
                fails += 0 if ok else 1
        if not hit:
            rows.append((cid, what, "-", "-", "-", "-", "NOT SHOWN"))
    for key in ("readme", "how", "qa"):
        text = D(key)
        for ph in STALE_DOC_PHRASES:
            for m in re.finditer(re.escape(ph), text):
                line = text.count("\n", 0, m.start()) + 1
                rows.append(("D04", "docs: old loose phrase is gone", f"{rel(SRC[key])}:{line}", ph,
                             "wind_shadow_paired/RESULTS.md section 3", "High risk was the most common answer", "FAIL"))
                fails += 1
    if not any(r[0] == "D04" for r in rows):
        rows.append(("D04", "docs: old loose phrase is gone", "README.md, docs/HOW_IT_WORKS.md, docs/JUDGE_QA.md",
                     "none found", "", "", "PASS"))
    return rows, fails


NUM_RE = re.compile(r"(?<![\w.])\d[\d,]*(?:\.\d+)?")
SAFE_RE = re.compile(r"\bsafe", re.IGNORECASE)


def run():
    shown = collect_shown()
    rows = []
    fails = 0
    seen_claim = {c[0]: False for c in CLAIMS}
    missing = [s for s in shown if s.get("missing")]
    for s in missing:
        rows.append(("FILE", "shown-text file missing", s["file"], "", "", "", "FAIL"))
        fails += 1
    sentences = [s for s in shown if not s.get("missing") and is_sentence(s["text"])]

    for s in sentences:
        text = s["text"]
        covered = []                                    # (start, end)
        for cid, what, rx, srcs, fn, fallback in CLAIMS:
            for m in re.finditer(rx, text):
                span = m.span()
                if fallback and any(a <= span[0] < b or a < span[1] <= b for a, b in covered):
                    continue
                try:
                    ok, value, shown_val = fn(m)
                except Exception as e:                  # a source file changed shape
                    ok, value, shown_val = False, f"error reading source: {e!r}", m.group(0)
                seen_claim[cid] = True
                covered.append(span)
                src = ", ".join(rel(SRC[k]) for k in srcs) or "(fixed)"
                rows.append((cid, what, f"{s['file']}:{s['line']}", shown_val, src, value, "PASS" if ok else "FAIL"))
                fails += 0 if ok else 1
        for m in NUM_RE.finditer(text):
            a = m.start()
            if not any(x <= a < y for x, y in covered):
                rows.append(("NUM", "UNCHECKED NUMBER (no claim covers it)", f"{s['file']}:{s['line']}",
                             f"{m.group(0)} in: {text[:90]}", "", "", "FAIL"))
                fails += 1

    # "safe" check over every shown literal (titles too); the screen title "Safety" is allowed.
    bad = [s for s in shown if not s.get("missing") and not s["text"].startswith("http")
           and SAFE_RE.search(s["text"]) and s["text"].strip() != "Safety"]
    if bad:
        for s in bad:
            rows.append(("S01", 'no word "safe" in shown text', f"{s['file']}:{s['line']}", s["text"][:90], "docs/common rules", "", "FAIL"))
            fails += 1
    else:
        rows.append(("S01", 'no word "safe" in shown text', f"{len(shown)} literals in {len(SHOWN_SOURCES)} files", "none found", "common rules", "", "PASS"))

    drows, dfails = doc_rows()
    rows += drows
    fails += dfails

    not_shown = [c for c in CLAIMS if not seen_claim[c[0]]]
    for cid, what, *_ in not_shown:
        rows.append((cid, what, "-", "-", "-", "-", "NOT SHOWN"))
    return rows, fails, len(sentences)


def write_md(rows, fails, n_sent):
    now = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
    n_pass = sum(1 for r in rows if r[-1] == "PASS")
    n_fail = sum(1 for r in rows if r[-1] == "FAIL")
    n_ns = sum(1 for r in rows if r[-1] == "NOT SHOWN")
    esc = lambda x: str(x).replace("|", "\\|").replace("\n", " ")
    out = [
        "# App claims check: every number Heme shows, checked against the validation files",
        "",
        f"Generated by `check_claims.py` on {now}. Do not edit by hand: re-run",
        "`/home/user/pv/bin/python -I co-app/model/validation/app_claims/check_claims.py`.",
        "",
        "The script reads the app's Swift files as they are now (`Services/HemeFacts.swift`, `Views/HowItWorksView.swift`,",
        "`Views/SafetyView.swift`, `RedAlertNotifier.limitsText`, `ResultsView.modelCaption` / `modelSentence`,",
        "`Services/RuleCompare.swift`, `WindShadowGate.reason`), finds each claim, and recomputes or reads its value from",
        "the named file. Every number in a shown sentence must be covered by a claim, or it is listed as an UNCHECKED NUMBER",
        "(FAIL). NOT SHOWN = the claim is no longer on screen (not a failure). All values are simulation results",
        "(NIST CONTAM + the team's plume formula), never measurements.",
        "D rows check a few doc sentences (README.md, docs/HOW_IT_WORKS.md, docs/JUDGE_QA.md) that repeat the caution-page",
        "figure, and that the old loose phrases about Warning are gone from those docs.",
        "",
        f"**Summary: {n_pass} PASS, {n_fail} FAIL, {n_ns} NOT SHOWN** ({n_sent} shown sentences read).",
        "",
        "| id | claim | where shown | shown | source file | value in source | result |",
        "|---|---|---|---|---|---|---|",
    ]
    for r in rows:
        out.append("| " + " | ".join(esc(x) for x in r) + " |")
    out += ["", "Files read by the script are named in the table; it changes no file except this one."]
    (HERE / "CLAIMS.md").write_text("\n".join(out) + "\n", encoding="utf-8")
    return n_pass, n_fail, n_ns


def main():
    rows, fails, n_sent = run()
    for r in rows:
        print(f"{r[-1]:9s} {r[0]:4s} {r[2]:42s} {r[1]} | shown: {r[3]} | source: {r[5]}")
    n_pass, n_fail, n_ns = write_md(rows, fails, n_sent)
    print(f"\n{n_pass} PASS, {n_fail} FAIL, {n_ns} NOT SHOWN. Table: {rel(HERE / 'CLAIMS.md')}")
    return 1 if n_fail else 0


if __name__ == "__main__":
    sys.exit(main())
