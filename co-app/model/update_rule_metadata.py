"""Update the DESCRIPTIVE rule notes inside GenSpotCO.mlmodel (no retraining).

Since 2026-12-17 the app ships a three-level answer (red line 3 ppm = 9 ppm / k with k = 3 since the evening of Dec 17) (red "High risk" / yellow "Warning" / green "Lower risk"),
but decision_json inside the model file still described the round-3 rule where red was worst x m70 >= 70.
This script:
  1. adds notes to the "decision" entry of feature_order.json (additive: every existing key is kept; the old
     "rule" text is moved word for word to "legacy_rule_m70" and "rule" now states the shipping rule), so a
     future export_coreml.py run writes the same decision_json;
  2. writes decision_json = json.dumps(decision, default=float) (exactly as export_coreml.py does) into every
     .mlmodel copy given, by splicing only that one metadata entry in the protobuf bytes: every other byte of
     the file (trees, inputs, outputs, every other metadata key) stays as it was;
  3. checks: the spec with metadata cleared is identical before/after, m70/m9 tables and every other key the
     Swift loader reads are unchanged, the new decision_json parses, and all copies end up byte-identical;
  4. updates the two sha256 entries in MANIFEST.json.

Nothing the app reads changes: the app reads only m70 and m9 from decision_json (CoreMLPredictor.swift).

Run (needs coremltools for the protobuf classes, used only to verify):
  python update_rule_metadata.py                # writes model/GenSpotCO.mlmodel and the iOS copy
  python update_rule_metadata.py --dry-run      # verify only, write nothing
It is idempotent: running it again changes nothing.
"""
import argparse
import hashlib
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
V = "model/validation/round3_v4/"

NEW_RULE = (
    "SHIPPING RULE since 2026-12-17 (details in app_rule; the earlier m70 rule is kept word for word in "
    "legacy_rule_m70). worst = max over rooms of ppm(model output) x kg_per_h for ONE generator spot (the "
    "model's middle estimate, no multiplier). HIGHER ('High risk') if distance_to_outline_m < 0.9144 (3 ft, by "
    "rule) or worst x 3 >= 9, i.e. worst >= 3 ppm (red trigger factor k = 3, since 2026-12-17 evening; also when a feature is out of range); else LOWER ('Lower risk') only if "
    "distance_to_outline_m >= 6.1 and worst*m9 < 9 and wind <= 10 m/s and no room has a feature outside "
    "feature_ranges (beyond min/max by more than range_policy.tolerance_fraction_of_range x (max - min)) on a "
    "side that range_policy marks block_lower, and an opening leads outside, and no opening is left unchecked; "
    "else CANT_TELL ('Warning'). Out of range never blocks Higher. m70 decides nothing. Never call anything "
    "'safe'. No per-room multiplier.")

APP_RULE = {
    "since": "2026-12-17",
    "levels": ["higher", "cantTell", "lower"],
    "app_code": ("GenSpot/Services/CoreMLPredictor.swift spotLevel(); thresholds in SafetyRules "
                 "(GenSpot/Services/COPredictor.swift)"),
    "rule_file": V + "three_level_rule.md",
    "worst": ("max over rooms of ppm = (10**model_output - ppm_floor) x kg_per_h for one generator spot: the "
              "model's middle estimate, no safety multiplier"),
    "red": {
        "stored_as": "higher",
        "label": "High risk",
        "when": ("distance_to_outline_m < 0.9144 (3 ft, by rule) OR worst x red_trigger_factor >= 9 ppm, i.e. worst >= 3 ppm. Out of range never blocks "
                 "red."),
        "min_distance_m": 0.9144,
        "high_risk_ppm": 9.0,
        "red_trigger_factor": 3.0,
        "red_line_ppm": 3.0,
        "red_trigger_evidence": ("model/validation/red_sooner/k_table.md: at 3 kg/h, >= 70 ppm spots shown yellow 4.2 % -> 1.1 % (hidden-house) and 4.0 % -> 0.8 % (never-seen townhouses) going from k=1 to k=3; cost: < 9 ppm spots shown red 5 % -> 20 % and 22 % -> 38 %. At 1 kg/h: 2.8 % -> 0.7 % and 3.1 % -> 0.6 % yellow-dangerous; 3.5 % -> 13.4 % and 18.7 % -> 30.0 % low spots red. Green unchanged, 0 green >= 70 ppm at every k."),
        "uses_multiplier": False,
    },
    "green": {
        "stored_as": "lower",
        "label": "Lower risk",
        "when": ("unchanged validated rule: distance_to_outline_m >= 6.1 (20 ft) AND worst x m9 < 9 ppm AND "
                 "wind <= 10 m/s AND no room has a feature outside feature_ranges on a side range_policy marks "
                 "block_lower (tolerance = range_tolerance_fraction x (max - min)) AND an opening leads outside "
                 "AND no opening is left unchecked"),
        "min_distance_m": 6.1,
        "lower_ppm": 9.0,
        "multiplier": "m9",
        "max_wind_ms": 10.0,
        "never_within_20ft": True,
    },
    "yellow": {
        "stored_as": "cantTell",
        "label": "Warning",
        "when": "everything else",
    },
    "m9_choice": ("the m9 entry whose key equals the generator's kg/h ('1' = conventional, '0.15' = CO-reducing); "
                  "any other size uses the largest m9; never below 1"),
    "uses_m70": False,
    "same_green_as_before": ("The green (LOWER) test is the same as in the earlier rule, so its validation "
                             "counts carry over; only the red/yellow split changed."),
    "not_a_safety_device": "Always use a CO alarm.",
}

LEGACY_M70_NOTE = (
    "Since 2026-12-17 the app no longer uses m70 or the red rule 'worst x m70 >= 70 ppm'. The m70 table, "
    "alpha70, the m70 parts of how_sized and needed_per_house, legacy_rule_m70 and the 'Higher' rows of "
    "nested_loho_result describe that earlier rule and are kept for reference only. The app still checks that "
    "m70 is present (hasDecisionRule) but no answer depends on it. safety_margin_json 'spot' holds the same m70 "
    "values (also legacy).")

NESTED_LOHO_NOTE = (
    "nested_loho_result scores the earlier rule (Higher = distance < 0.9 m or worst x m70 >= 70). Its LOWER "
    "(green) counts, such as lower_but_ge9 and n_lower, use the same green test the app ships. Its Higher / "
    "Can't tell split does not match the shipping red / yellow split: see validation_three_level.")

VALIDATION_THREE_LEVEL = {
    "status": ("Development score, not a frozen test: the alpha, the range policy and the 9 ppm red line were "
               "chosen while looking at leave-one-house-out results on these same 6 houses."),
    "sources": [V + "three_level_rule.md", V + "revalidation_dec17/README.md",
                V + "revalidation_dec17/audit/AUDIT.md", V + "baseline_compare/README.md"],
    "data": ("predictions/v4_spots.parquet: nested leave-one-house-out (round 3), rooms as CONTAM has them, "
             "50,000 spots, upper truth (y_peak_ppm_upper), with range policy"),
    "shipping_red_line_k3": ("The app ships red at worst >= 3 ppm (k = 3). The held_out_* tables below are for the earlier 9 ppm red line (k = 1); green is the same in both. With k = 3 (model/validation/red_sooner/k_table.md, rooms as CONTAM has them, upper truth): hidden-house 1 kg/h: >= 70 ppm 0.7 % yellow, 9-70 ppm 19.2 % yellow, < 9 ppm 13.4 % red, all spots 47/43/9 % red/yellow/green; 0.15 kg/h: 1.0 % / 11.2 % / 9.6 %; 3 kg/h: 1.1 % / 12.5 % / 20.4 %. Never-seen townhouses 1 kg/h: 0.6 % / 17.0 % / 30.0 %; 3 kg/h: 0.8 % / 9.4 % / 37.8 %. 0 green >= 70 ppm everywhere."),
    "held_out_1kg_per_h": {
        "truth_lt_9ppm": "3.2 % red / 79.5 % yellow / 17.3 % green (old rule: 40.9 % Higher)",
        "truth_9_to_70ppm": "52.6 % red / 47.4 % yellow / 0.01 % green (1 spot) (old rule: 96.7 % Higher)",
        "truth_ge_70ppm": "97.2 % red / 2.8 % yellow / 0 green (old rule: 99.9 % Higher)",
        "share_of_all_spots": "red 34 %, yellow 57 %, green 10 % (old: Higher 67 %)",
        "green_within_20ft": 0,
        "source": V + "three_level_rule.md",
    },
    "held_out_0.15kg_per_h": {
        "truth_lt_9ppm": "2.4 % red / 82.2 % yellow / 15.4 % green (old rule: 17.8 % Higher)",
        "truth_9_to_70ppm": "61.3 % red / 38.7 % yellow / 0 green (old rule: 95.7 % Higher)",
        "truth_ge_70ppm": "91.7 % red / 8.3 % yellow / 0 green (old rule: 99.4 % Higher)",
        "source": V + "three_level_rule.md",
    },
    "every_merged_version": "190,204 spots, central truth: >= 70 ppm 98 % red, 2 % yellow, 0 green",
    "reproduced_2026_12_17": {
        "ge_70ppm_1kg_per_h": ("existing code recomputed 97.15 / 2.85 / 0; blind rebuild 97.15 / 2.85 / 0; blind, "
                               "exact app red line (< 0.9144 m) 97.19 / 2.81 / 0 (% red / yellow / green)"),
        "dangerous_spots_green": "0 of 9,305 spots >= 70 ppm green (all three checks)",
        "leakage": ("no leakage: the held-out house (all variants and merges) is never used for fitting, feature "
                    "ranges or margin (m9) calibration"),
        "source": V + "revalidation_dec17/README.md",
    },
    "vs_placement_rules_1kg_per_h": {
        "heme_green": ("0 of 9,305 spots >= 70 ppm called OK; 1 of 22,505 spots >= 9 ppm; 4,761 (17.3 %) of "
                       "27,495 low (< 9 ppm) spots"),
        "20ft_rule": ("362 of 9,305 spots >= 70 ppm called OK (361 at the app's 6.1 m); 2,973 >= 9 ppm; 16,183 "
                      "(58.9 %) low spots"),
        "distance_cut_tuned_for_0_misses_at_9ppm_loho": "0 >= 70 ppm; 1 >= 9 ppm; 924 (3.4 %) low spots",
        "wording": ("2-5x more truly low spots than a distance rule held to the same miss level (the ~5x figure "
                    "is fragile)"),
        "source": V + "baseline_compare/README.md",
    },
    "green_ge_9ppm_every_merge_version": ("7 Lower >= 9 ppm (model file, every merge version; central and upper "
                                          "truth both 7; blind rebuild 8)"),
    "green_misses": ("A green call that was really >= 9 ppm: 7-8 m from the house, truth 17-24 ppm, predicted "
                     "0.08-0.15 ppm (100-300x underprediction), all from 3 situations. None >= 70 ppm."),
    "caveats": [
        ("The range policy blocks all green on DH-B_(2) and DH-C_(1), so every green comes from 4 houses. "
         "Without it, 3 spots >= 9 ppm would be green (still 0 >= 70)."),
        "Tree count (377) was tuned on all 6 houses (effect < 1 % RMSE).",
        "Only ~4 independent house families (DH-A and DH-B each have a sibling plan).",
        ("The 9 ppm red line was picked after also checking 35 and 70 ppm on these held-out numbers; it changes "
         "only the red/yellow split, not green."),
        "Fix: score a frozen house never used in any decision (NIST AH-* attached houses).",
    ],
    "not_validated_here": ("These numbers check the rule against CONTAM simulations, not real houses. The "
                           "'opening leads outside' and 'openings confirmed' gates are not modelled in the test."),
}

ADDED = {
    "app_rule": APP_RULE,
    "legacy_m70_note": LEGACY_M70_NOTE,
    "nested_loho_result_note": NESTED_LOHO_NOTE,
    "validation_three_level": VALIDATION_THREE_LEVEL,
}

# Keys the Swift loader (GenSpotCOModel.init) reads from userDefined; each must stay byte-for-byte the same.
SWIFT_KEYS = ["feature_order", "ppm_floor", "log_base", "safety_margin_json", "feature_ranges_json",
              "range_policy_json", "range_tolerance_fraction"]


def new_decision(old: dict) -> dict:
    d = dict(old)                                  # keeps the order of every existing key
    if "legacy_rule_m70" not in d:
        d["legacy_rule_m70"] = old["rule"]         # the earlier text, word for word
    d["rule"] = NEW_RULE                           # same key, same position: now the shipping rule
    for k, v in ADDED.items():
        d[k] = v
    return d


# ---------------- protobuf wire format: splice one userDefined entry ----------------
def varint(buf, i):
    shift = val = 0
    while True:
        b = buf[i]
        i += 1
        val |= (b & 0x7F) << shift
        if b < 0x80:
            return val, i
        shift += 7


def enc_varint(n):
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        out.append(b | (0x80 if n else 0))
        if not n:
            return bytes(out)


def fields(buf):
    """[(field_no, wire_type, start, payload_start, end)] for one message's bytes."""
    out, i = [], 0
    while i < len(buf):
        start = i
        tag, i = varint(buf, i)
        fno, wt = tag >> 3, tag & 7
        if wt == 0:
            _, i = varint(buf, i)
            ps = start
        elif wt == 1:
            ps, i = i, i + 8
        elif wt == 5:
            ps, i = i, i + 4
        elif wt == 2:
            n, ps = varint(buf, i)
            i = ps + n
        else:
            raise ValueError(f"unsupported wire type {wt}")
        out.append((fno, wt, start, ps, i))
    return out


def ld(fno, payload):
    return enc_varint((fno << 3) | 2) + enc_varint(len(payload)) + payload


def only(fs, fno):
    hits = [f for f in fs if f[0] == fno and f[1] == 2]
    if len(hits) != 1:
        raise ValueError(f"expected one field {fno}, found {len(hits)}")
    return hits[0]


def splice_user_defined(raw: bytes, key: str, value: str) -> bytes:
    # Model.description = 2; ModelDescription.metadata = 100; Metadata.userDefined = 100 (map key=1, value=2)
    top = fields(raw)
    _, _, ds, dps, de = only(top, 2)
    desc = raw[dps:de]
    _, _, ms, mps, me = only(fields(desc), 100)
    meta = desc[mps:me]
    new_meta, hits = bytearray(), 0
    for fno, wt, s, ps, e in fields(meta):
        if fno == 100 and wt == 2:
            entry = meta[ps:e]
            kv = {f[0]: entry[f[3]:f[4]] for f in fields(entry)}
            if kv.get(1, b"").decode() == key:
                hits += 1
                new_meta += ld(100, ld(1, key.encode()) + ld(2, value.encode()))
                continue
        new_meta += meta[s:e]
    if hits != 1:
        raise ValueError(f"userDefined key {key!r} found {hits} times")
    new_desc = desc[:ms] + ld(100, bytes(new_meta)) + desc[me:]
    return raw[:ds] + ld(2, new_desc) + raw[de:]


# ---------------- checks ----------------
def load_spec(raw):
    from coremltools.proto import Model_pb2
    m = Model_pb2.Model()
    m.ParseFromString(raw)
    return m


def verify(old_raw: bytes, new_raw: bytes, decision: dict) -> list:
    msgs = []
    a, b = load_spec(old_raw), load_spec(new_raw)
    ua, ub = dict(a.description.metadata.userDefined), dict(b.description.metadata.userDefined)
    for attr in ("shortDescription", "versionString", "author", "license"):
        assert getattr(a.description.metadata, attr) == getattr(b.description.metadata, attr), attr
    assert set(ua) == set(ub), "userDefined key set changed"
    changed = [k for k in ua if ua[k] != ub[k]]
    assert changed in ([], ["decision_json"]), f"unexpected changed keys {changed}"
    for k in SWIFT_KEYS:
        assert ua.get(k) == ub.get(k), k
    msgs.append(f"(c) Swift-read keys unchanged: {', '.join(SWIFT_KEYS)}; other changed keys: {changed}")
    da, db = json.loads(ua["decision_json"]), json.loads(ub["decision_json"])
    assert db == json.loads(json.dumps(decision, default=float)), "decision_json differs from feature_order.json"
    for k in ("m70", "m9"):
        assert da[k] == db[k] and json.dumps(da[k]) == json.dumps(db[k]), k
        assert all(isinstance(v, float) for v in db[k].values()), k
    missing = [k for k in da if k not in db]
    assert not missing, f"keys dropped: {missing}"
    msgs.append(f"(b) decision_json parses; m70 {db['m70']} and m9 {db['m9']} unchanged; "
                f"{len(da)} old keys kept, {len(db) - len(da)} added")
    a.description.metadata.Clear()
    b.description.metadata.Clear()
    assert a.SerializeToString(deterministic=True) == b.SerializeToString(deterministic=True)
    assert a == b
    msgs.append("(a) spec with metadata cleared: identical serialization before/after")
    # bytes outside the description message are untouched by the splice
    (_, _, ds0, _, de0), (_, _, ds1, _, de1) = only(fields(old_raw), 2), only(fields(new_raw), 2)
    assert old_raw[:ds0] == new_raw[:ds1] and old_raw[de0:] == new_raw[de1:]
    msgs.append(f"(a') bytes before/after the description message identical ({ds0} + {len(old_raw) - de0} bytes)")
    return msgs


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--features", default=os.path.join(HERE, "feature_order.json"))
    ap.add_argument("--models", nargs="+", default=[
        os.path.join(HERE, "GenSpotCO.mlmodel"),
        os.path.join(HERE, "..", "ios", "GenSpot", "Resources", "GenSpotCO.mlmodel")])
    ap.add_argument("--manifest", default=os.path.join(HERE, "MANIFEST.json"))
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    fo_text = open(args.features, encoding="utf-8").read()
    fo = json.loads(fo_text)
    if json.dumps(fo, indent=1) != fo_text:
        sys.exit("feature_order.json is not in json.dumps(indent=1) form; refusing to rewrite it")
    decision = new_decision(fo["decision"])
    fo["decision"] = decision
    new_fo_text = json.dumps(fo, indent=1)
    decision_json = json.dumps(decision, default=float)      # exactly what export_coreml.py writes

    raws = [open(p, "rb").read() for p in args.models]
    news = []
    for p, raw in zip(args.models, raws):
        new = splice_user_defined(raw, "decision_json", decision_json)
        print(p)
        for m in verify(raw, new, decision):
            print("  " + m)
        news.append(new)
    assert len({hashlib.md5(n).hexdigest() for n in news}) == 1, "(d) copies differ"
    md5 = hashlib.md5(news[0]).hexdigest()
    sha = hashlib.sha256(news[0]).hexdigest()
    print(f"(d) all {len(news)} copies identical: md5 {md5}, sha256 {sha}, {len(news[0])} bytes")
    if args.dry_run:
        print("dry run: nothing written")
        return
    if new_fo_text != fo_text:
        with open(args.features, "w", encoding="utf-8") as f:
            f.write(new_fo_text)
    for p, raw, new in zip(args.models, raws, news):
        if new != raw:
            with open(p, "wb") as f:
                f.write(new)
    if os.path.exists(args.manifest):
        mtext = open(args.manifest, encoding="utf-8").read()
        man = json.loads(mtext)
        hashes = man.get("file_sha256", {})
        if "GenSpotCO.mlmodel" in hashes:
            hashes["GenSpotCO.mlmodel"] = sha
        if "feature_order.json" in hashes:
            hashes["feature_order.json"] = hashlib.sha256(new_fo_text.encode("utf-8")).hexdigest()
        man["rule_metadata_update"] = (
            "2026-12-17: update_rule_metadata.py added the shipping three-level rule and its validation numbers "
            "to decision_json / feature_order.json 'decision' (descriptive notes only; trees, m70, m9 and every "
            "key the app reads unchanged). GenSpotCO.mlmodel and feature_order.json sha256 above are after it.")
        new_mtext = json.dumps(man, indent=1)
        if new_mtext != mtext:
            with open(args.manifest, "w", encoding="utf-8") as f:
                f.write(new_mtext)
    print("written")


if __name__ == "__main__":
    main()
