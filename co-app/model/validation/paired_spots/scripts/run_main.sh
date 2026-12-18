#!/bin/bash
# Main run (F1-G): 3,000 settings = 6,000 CONTAM runs in 6 chunks of 500 settings, 2 worker processes.
# Usage: bash run_main.sh   (run from anywhere; WORK holds the pipeline copy and the 6 AH houses)
WORK=/home/user/f1g_work; PY=/tmp/venv/bin/python; SEED=5101; N=3000
for k in 0 1 2 3 4 5; do
  s=$((k*500)); e=$((s+500))
  $PY -I $WORK/scripts/make_pairs.py $WORK $SEED $N $s $e f1g_main_c$k 2 > $WORK/logs/main_c$k.log 2>&1
  cp /tmp/f1g_main_c$k.parquet /tmp/f1g_main_c$k.manifest.json /tmp/rooms_f1g_main_c$k.parquet $WORK/out/
done
echo finished > $WORK/logs/main_done.txt
