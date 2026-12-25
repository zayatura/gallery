#!/bin/bash
# $2 rounds of tests that depend on timing (the names after it), on the simulator $1, with the machine kept busy. In gallery-ios.
sim=$1; n=$2; shift 2
id=$(xcrun simctl list devices | grep "    $sim (" | head -1 | sed -E "s/.*\(([0-9A-F-]{36})\).*/\1/"); [ -n "$id" ] || { echo "no simulator $sim"; exit 0; }
only=""; for t in "$@"; do only="$only -only-testing:BenchTests/ViewerTests/$t"; done
for i in 1 2 3 4; do yes > /dev/null & done
# shellcheck disable=SC2086
xcodebuild -project GalleryPreview.xcodeproj -scheme GalleryBench -configuration Debug -destination "platform=iOS Simulator,id=$id" -derivedDataPath build/tests ARCHS=arm64 -test-iterations "$n" $only \
  test-without-building > "build/rounds-$sim.log" 2>&1
killall yes
echo "rounds on $sim:"; grep -oE "Test [Cc]ase '-\[[^]]*\]' (passed|failed)" "build/rounds-$sim.log" | sort | uniq -c
grep -E "error: -" "build/rounds-$sim.log" | sed -E 's/^.*ViewerTests.swift/ViewerTests.swift/' | cut -c1-300 | sort | uniq -c | head -40
grep -E "TEST EXECUTE" "build/rounds-$sim.log" | sort -u
exit 0
