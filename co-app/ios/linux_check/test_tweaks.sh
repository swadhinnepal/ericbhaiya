#!/bin/bash
# Linux-check-only patches to the SCRATCH copies of the tests, for compile errors already reported
# in REPORT.md (so the remaining tests can still run). Each sed is a no-op once the real file is fixed.
D=$1
sed -i 's/^\(\s*\)for e in bundled.models + fixture().models {/\1for e in try bundled.models + fixture().models {   \/\/ LINUX-CHECK TWEAK/' $D/GeneratorCatalogTests.swift
sed -i 's/^\(\s*\)for t in \[band.first ?? 0, band.last ?? 0\] {/\1for t in [band.first ?? 0, band.last ?? 0] as [Double] {   \/\/ LINUX-CHECK TWEAK/' $D/GreenGateTests.swift
grep -l "LINUX-CHECK TWEAK" $D/*.swift 2>/dev/null | sed 's#.*/#  test tweak applied in scratch copy: #'
