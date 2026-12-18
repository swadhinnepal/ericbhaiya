# paired_spots (F1-G)

Same distance, different answer: does the simulator agree with Heme? Simulation only; townhouses only; front/back pairs only. Evidence only, nothing ships from it.

- `PREREGISTRATION.md` - written before the main runs. `RESULTS.md` - tables, worked example, Q&A sentences, limits (generated from `results.json` by `scripts/make_results_md.py`).
- `results.json` (all numbers), `results_shown.json` (every number printed in RESULTS.md with its source), `posthoc_*.json` (post-hoc descriptive checks, labelled as such).
- `scripts/`: `run_main.sh` (6 chunks of 500 settings), `make_pairs.py` (draws the pairs with the unmodified pipeline), `score_pairs.py`, `make_results_md.py`, `check_numbers.py`, `extra_*.py` (post-hoc). `SHA256SUMS_prereg.txt` = hashes at pre-registration; `SHA256SUMS_final.txt` = now.
- `data/`: per-chunk CONTAM sweep tables (`f1g_main_c*.parquet`), per-room feature tables (`rooms_f1g_main_c*.parquet`), per-spot scores (`spot_scores_merge0.parquet`). `logs/`: run logs and the pipeline `cmp` results.
- Reproduce: copy `pipeline/*.py` and the 6 AH houses (`../frozen_house/houses/`) + NIST library files into a work folder (`pipeline/`, `data/houses/`), run `scripts/run_main.sh` (edit WORK), then `score_pairs.py`, `extra_*.py`, `make_results_md.py`, `check_numbers.py` (`/tmp/venv/bin/python -I` for the runs, `/home/user/pv/bin/python -I` for scoring).
