#!/usr/bin/env python3
"""Summarise Heme's user test sheet for the PDF (Table 4) and the video.

Usage:  python3 summarize_user_test.py user_test_TEMPLATE.csv

Standard library only. It reads only what you typed: it never adds, guesses or
fills in a row. Rows with nothing in result, seconds and notes are skipped. A
tester counts only if one of their rows has consent = yes. With no filled rows
it prints "no data yet".

Codes (see IN_PERSON_KIT.md, Job 2):
  T1-T5  tasks: result pass/fail, seconds, notes = where they got stuck
  Q1-Q3  questions: result right/wrong, notes = their words
  R1-R5  ratings: result 1-5
  S1-S3  things they said: notes = the quote
"""
import csv
import statistics
import sys

COLUMNS = ["tester", "household", "consent", "owns_generator", "code", "result", "seconds", "notes"]
TASKS = {
    "T1": "Scan one room (or open the example house)",
    "T2": "Place the generator and get an answer",
    "T3": "Say what the answer means",
    "T4": "Find a better spot on the map",
    "T5": "Find what Heme can't know",
}
QUESTIONS = {
    "Q1": "What does yellow mean?",
    "Q2": "Can you run it at a yellow spot?",
    "Q3": "What do you do when the CO alarm sounds?",
}
RATINGS = {
    "R1": "It was easy to use",
    "R2": "I understood the answer",
    "R3": "I'd trust it more than the 20 ft rule alone",
    "R4": "The wording was calm",
    "R5": "I'd use it in a power outage",
}
SAID = ("S1", "S2", "S3")


def clean(v):
    return (v or "").strip()


def fmt(x, nd=1):
    return "-" if x is None else f"{x:.{nd}f}"


def main(path):
    warnings = []
    with open(path, newline="", encoding="utf-8-sig") as f:
        reader = csv.DictReader(f)
        missing = [c for c in COLUMNS if c not in (reader.fieldnames or [])]
        if missing:
            print(f"The sheet is missing these columns: {', '.join(missing)}")
            return 1
        rows = [{k: clean(r.get(k)) for k in COLUMNS} for r in reader]

    # Tester-level fields can be typed on any of that tester's rows.
    info = {}
    for r in rows:
        t = r["tester"]
        if not t:
            continue
        d = info.setdefault(t, {"household": "", "consent": False, "owns": ""})
        if r["household"]:
            d["household"] = r["household"]
        if r["consent"].lower() == "yes":
            d["consent"] = True
        if r["owns_generator"]:
            d["owns"] = r["owns_generator"].lower()

    filled = [r for r in rows if r["tester"] and (r["result"] or r["seconds"] or r["notes"])]
    no_consent = sorted({r["tester"] for r in filled if not info[r["tester"]]["consent"]})
    if no_consent:
        warnings.append(f"Left out (no consent = yes): {', '.join(no_consent)}")
    filled = [r for r in filled if info[r["tester"]]["consent"]]

    if not filled:
        print("no data yet")
        for w in warnings:
            print(f"Note: {w}")
        return 0

    testers = sorted({r["tester"] for r in filled}, key=lambda s: (len(s), s))
    households = {info[t]["household"] for t in testers if info[t]["household"]}
    no_house = [t for t in testers if not info[t]["household"]]
    if no_house:
        warnings.append(f"No household typed for: {', '.join(no_house)}")
    owners = sum(1 for t in testers if info[t]["owns"] == "yes")

    print("# Heme user test summary (from the filled sheet only)\n")
    print(f"Testers: {len(testers)}. Households: {len(households)}. "
          f"Own a generator: {owners} of {len(testers)}.\n")

    by_code = {}
    for r in filled:
        code = r["code"].upper()
        if code not in TASKS and code not in QUESTIONS and code not in RATINGS and code not in SAID:
            warnings.append(f"{r['tester']}: unknown code '{r['code']}' skipped")
            continue
        by_code.setdefault(code, []).append(r)

    # Tasks
    print("## Tasks\n")
    print("| Task | Tried | Passed | Median time (s) |")
    print("|---|---|---|---|")
    all_tried = all_pass = 0
    for code, name in TASKS.items():
        tried = passed = 0
        secs = []
        for r in by_code.get(code, []):
            res = r["result"].lower()
            if res in ("pass", "fail"):
                tried += 1
                passed += res == "pass"
            elif res:
                warnings.append(f"{r['tester']} {code}: result '{r['result']}' is not pass/fail, skipped")
            if r["seconds"]:
                try:
                    s = float(r["seconds"])
                    if s < 0:
                        raise ValueError
                    secs.append(s)
                except ValueError:
                    warnings.append(f"{r['tester']} {code}: seconds '{r['seconds']}' is not a number, skipped")
        all_tried += tried
        all_pass += passed
        med = statistics.median(secs) if secs else None
        print(f"| {code} {name} | {tried} | {passed} of {tried} | {fmt(med, 0)} |")
    print(f"\nAll tasks: {all_pass} of {all_tried} passed.\n")

    # Questions
    print("## Understanding questions\n")
    print("| Question | Answered | Right |")
    print("|---|---|---|")
    for code, q in QUESTIONS.items():
        ans = right = 0
        for r in by_code.get(code, []):
            res = r["result"].lower()
            if res in ("right", "wrong"):
                ans += 1
                right += res == "right"
            elif res:
                warnings.append(f"{r['tester']} {code}: result '{r['result']}' is not right/wrong, skipped")
        print(f"| {code} {q} | {ans} | {right} of {ans} |")
    q2_wrong = [r for r in by_code.get("Q2", []) if r["result"].lower() == "wrong"]
    print(f"\nRead yellow as OK to run (Q2 wrong): {len(q2_wrong)}.\n")

    # Ratings
    print("## Ratings (1 = strongly disagree, 5 = strongly agree)\n")
    print("| Statement | Answers | Mean | Lowest | Highest |")
    print("|---|---|---|---|---|")
    for code, text in RATINGS.items():
        vals = []
        for r in by_code.get(code, []):
            if not r["result"]:
                continue
            try:
                v = float(r["result"])
                if v != int(v) or not 1 <= v <= 5:
                    raise ValueError
                vals.append(int(v))
            except ValueError:
                warnings.append(f"{r['tester']} {code}: rating '{r['result']}' is not 1-5, skipped")
        mean = statistics.mean(vals) if vals else None
        lo = min(vals) if vals else "-"
        hi = max(vals) if vals else "-"
        print(f"| {code} {text} | {len(vals)} | {fmt(mean)} | {lo} | {hi} |")

    # Words
    print("\n## What they said\n")
    any_quote = False
    for code in SAID:
        for r in by_code.get(code, []):
            if r["notes"]:
                any_quote = True
                print(f"- {r['tester']}: \"{r['notes']}\"")
    if not any_quote:
        print("- (none typed)")

    print("\n## Where people got stuck\n")
    any_stuck = False
    for code in TASKS:
        for r in by_code.get(code, []):
            if r["notes"]:
                any_stuck = True
                print(f"- {r['tester']} {code} ({r['result'] or 'no result'}): {r['notes']}")
    if not any_stuck:
        print("- (none typed)")

    print("\n## Their answers to the questions\n")
    any_ans = False
    for code in QUESTIONS:
        for r in by_code.get(code, []):
            if r["notes"]:
                any_ans = True
                print(f"- {r['tester']} {code} ({r['result'] or 'no result'}): \"{r['notes']}\"")
    if not any_ans:
        print("- (none typed)")

    if warnings:
        print("\n## Check these in the sheet\n")
        for w in warnings:
            print(f"- {w}")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print("Usage: python3 summarize_user_test.py user_test_TEMPLATE.csv")
        sys.exit(2)
    sys.exit(main(sys.argv[1]))
