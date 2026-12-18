#!/bin/bash
# Heme (GenSpot) Linux compile + test harness. Re-copies the CURRENT app sources and re-runs.
# Usage: run.sh [--no-test]       Output: $W/logs/{build,test}.log and a summary on stdout.
set -u
APP=${APP:-/mnt/project-files/co-app/ios}
W=${W:-/home/user/linuxcheck}            # scratch folder (copies + build)
H=${H:-$(cd "$(dirname "$0")" && pwd)}   # this folder: shims, Package.swift, helper scripts
SWIFT_DIR=${SWIFT_DIR:-/opt/swift61/usr/bin}
export PATH=$SWIFT_DIR:$PATH
if ! command -v swift >/dev/null; then
  echo "No swift at $SWIFT_DIR: downloading the official swift:6.1-noble image layers (~1 GB) ..."
  bash $H/pull_swift.sh 6.1-noble "${SWIFT_DIR%/usr/bin}" || exit 2
fi
P=$W/pkg; mkdir -p $W/logs
# Shims + Package.swift are kept in $W/harness (copied into pkg each run).
rm -rf $P/Sources/GenSpot $P/Tests; mkdir -p $P/Sources/GenSpot $P/Tests/GenSpotTests
mkdir -p $P; cp $H/Package.swift $P/; for m in CoreGraphics Combine CoreML CoreLocation UserNotifications simd SwiftUI; do
  mkdir -p $P/Sources/$m; cp $H/shims/$m.swift $P/Sources/$m/; done

# 1. Every app file whose imports are all available here (Foundation, or a shim below), unmodified,
#    plus the AppState files (they say `import SwiftUI` but use no views). Everything else is UI.
OK_IMPORTS="Foundation CoreGraphics simd CoreML CoreLocation UserNotifications Combine"
: > $W/logs/files.txt
for f in $(cd "$APP/GenSpot" && find . -name '*.swift' | sed 's#^\./##' | sort); do
  # imports inside `#if canImport(X)` don't count (ScanConverter guards RoomPlan that way)
  imps=$(awk '/^#if canImport/{g=1} /^#endif/{g=0} !g && /^[ \t]*(@preconcurrency |@_exported )?import /{print}' "$APP/GenSpot/$f" | sed -E 's/.*import ([A-Za-z_]+).*/\1/' | sort -u)
  bad=$(for i in $imps; do echo " $OK_IMPORTS " | grep -q " $i " || echo $i; done | tr '\n' ' ')
  case "$f" in App/AppState*.swift) bad="";; esac
  if [ -z "$bad" ]; then cp "$APP/GenSpot/$f" $P/Sources/GenSpot/; echo "compiled  $f" >> $W/logs/files.txt
  else echo "skipped   $f   (imports: $bad)" >> $W/logs/files.txt; fi
done
echo "app files compiled: $(grep -c ^compiled $W/logs/files.txt), skipped (UI): $(grep -c ^skipped $W/logs/files.txt)  (list: $W/logs/files.txt)"
# 2. ScanStore lives in Views/ScanView.swift (a SwiftUI file); copy just the `enum ScanStore { ... }` block.
awk '/^enum ScanStore/{on=1} on{print} on&&/^}/{exit}' "$APP/GenSpot/Views/ScanView.swift" \
   | sed '1i import Foundation\n// EXTRACTED by linux_check/run.sh from Views/ScanView.swift (enum ScanStore only).' \
   > $P/Sources/GenSpot/ScanStore.extracted.swift
# Test files to build (all of them by default).
TESTS=${TESTS:-$(cd "$APP/GenSpotTests" && ls *.swift | sed "s/\.swift$//" | tr "\n" " ")}
# 2b. Pure helpers that tests call but that live in SwiftUI/SceneKit files (verbatim blocks, see harness/extract.py).
X="python3 -I $H/extract.py"; V="$APP/GenSpot/Views"
$X "$V/Components/HouseSceneBuilder.swift" $P/Sources/GenSpot/HouseModel20ft.extracted.swift ext:HouseModel:twentyFootRing
$X "$V/Components/SpotMapView.swift" $P/Sources/GenSpot/SpotHeat.extracted.swift decl:SpotHeat
$X "$V/PlaceGeneratorView.swift" $P/Sources/GenSpot/HouseDistanceCue.extracted.swift decl:HouseDistanceCue
# Static helpers on SwiftUI views / SceneKit builders that the tests call (found automatically: `XxxView.member`).
TSRC=$(for t in $TESTS; do echo "$APP/GenSpotTests/$t.swift"; done); [ -n "$TSRC" ] || TSRC=/dev/null
for T in $(grep -ohE "\b[A-Z][A-Za-z0-9]*(View|SceneBuilder)\.[a-z][A-Za-z0-9_]*" $TSRC | cut -d. -f1 | sort -u); do
  F=$(grep -rlE "^(struct|enum|final class|class) $T\b" "$APP/GenSpot" --include=*.swift | head -1)
  [ -n "$F" ] || { echo "  no file declares $T"; continue; }
  M=$(grep -ohE "\b$T\.[a-z][A-Za-z0-9_]*" $TSRC | cut -d. -f2 | grep -vx swift | sort -u | sed "s/^/member:$T:/")
  $X "$F" $P/Sources/GenSpot/$T.extracted.swift $M || echo "  (some members of $T not found, see above)"
done
# Pure `enum` namespaces that tests use but that live in UI files (e.g. HistoryChartRules, KeepScreenOn):
# any capitalised name in the tests not declared in the copied sources whose app declaration is a top-level enum.
DECLARED=$(cat $P/Sources/GenSpot/*.swift | grep -ohE "^\s*(public |private |fileprivate |final |indirect )*(enum|struct|class|protocol|typealias|extension) [A-Z][A-Za-z0-9_]*" | awk '{print $NF}' | sort -u)
for N in $(grep -ohE "\b[A-Z][A-Za-z0-9_]+\b" $TSRC | sort -u); do
  echo "$DECLARED" | grep -qx "$N" && continue
  F=$(grep -rlE "^enum $N\b" "$APP/GenSpot" --include=*.swift | head -1)
  [ -n "$F" ] && $X "$F" $P/Sources/GenSpot/$N.extracted.swift decl:$N
done
cp $H/shims/UIStubs.swift $P/Sources/GenSpot/UIStubs.linuxshim.swift
# 3. Tests that don't need SwiftUI (AppState) or a real CoreML model.
for t in $TESTS; do cp "$APP/GenSpotTests/$t.swift" $P/Tests/GenSpotTests/; done
cp "$APP"/GenSpotTests/*.json $P/Tests/GenSpotTests/ 2>/dev/null
# Optional per-test-file Linux tweaks (only in the scratch copy): $H/test_tweaks.sh
[ -f $H/test_tweaks.sh ] && bash $H/test_tweaks.sh $P/Tests/GenSpotTests

cd $P
VER=$(swift --version 2>&1 | head -1 | sed 's/.*version \([0-9.]*\).*/\1/'); B=$P/.build-$VER
echo "== build (Swift $(swift --version 2>&1 | head -1 | sed 's/.*version \([0-9.]*\).*/\1/'), -swift-version 5) =="
swift build --scratch-path $B --build-tests -Xswiftc -swift-version -Xswiftc 5 > $W/logs/build-$VER.log 2>&1; BS=$?
grep -E "^/.*(error|warning):" $W/logs/build-$VER.log | sed "s#$P/##" | sort -u > $W/logs/diagnostics-$VER.txt
echo "build exit $BS; errors: $(grep -c ' error:' $W/logs/diagnostics-$VER.txt); warnings: $(grep -c ' warning:' $W/logs/diagnostics-$VER.txt)"
grep ' error:' $W/logs/diagnostics-$VER.txt | sed 's#^Sources/GenSpot/#GenSpot/ #; s#^Tests/GenSpotTests/#GenSpotTests/ #'
[ "${1:-}" = "--no-test" ] || [ $BS -ne 0 ] && exit $BS
# Bundle.main on Linux = the build folder: put the app's GeneratorCatalog.json there.
cp "$APP/GenSpot/Resources/GeneratorCatalog.json" $B/debug/ 2>/dev/null
# The CoreML shim evaluates the real GenSpotCO.mlmodel trees from a JSON dump (needs coremltools in $W/venv).
MODEL="$APP/GenSpot/Resources/GenSpotCO.mlmodel"; MC=$B/debug/GenSpotCO.mlmodelc
SUM=$(sha256sum "$MODEL" | cut -c1-16)
if [ "$(cat $MC/sha 2>/dev/null)" != "$SUM" ]; then
  [ -x $W/venv/bin/python ] || { python3 -m venv $W/venv && $W/venv/bin/pip install -q coremltools; }
  mkdir -p $MC && (cd /tmp && $W/venv/bin/python -I $H/mlmodel_to_json.py "$MODEL" $MC/linux_trees.json 2>&1 | grep -v "Failed to load") \
    && echo $SUM > $MC/sha
fi
mkdir -p "$HOME/Documents"   # always exists in an iOS sandbox, not in this container
echo "== test =="
swift test --scratch-path $B --skip-build > $W/logs/test-$VER.log 2>&1; TS=$?
grep -E "error:|failed|Executed .* tests|skipped" $W/logs/test-$VER.log | grep -v "^Test Case.*passed" | tail -60
echo "test exit $TS"
exit $TS
