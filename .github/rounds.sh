#!/bin/bash
# Twenty rounds of the tests that depend on timing, on the simulator $1, with the machine kept busy. In gallery-ios.
id=$(xcrun simctl list devices | grep "    $1 (" | head -1 | sed -E "s/.*\(([0-9A-F-]{36})\).*/\1/"); [ -n "$id" ] || { echo "no simulator $1"; exit 0; }
for i in 1 2 3 4 5 6; do yes > /dev/null & done
T=BenchTests/ViewerTests
xcodebuild -project GalleryPreview.xcodeproj -scheme GalleryBench -configuration Debug -destination "platform=iOS Simulator,id=$id" -derivedDataPath build/tests ARCHS=arm64 -test-iterations 20 \
  -only-testing:$T/testDetailsUsedAgainAreAllOfTheOtherPhoto -only-testing:$T/testClosedAndOpenedAgainEachPageHasDetailsOfItsOwn \
  -only-testing:$T/testOpenedOverAndOverTheDetailsStayOpen -only-testing:$T/testReadToTheirEndTheDetailsEndThereTurnedToo \
  test-without-building > "build/rounds-$1.log" 2>&1
killall yes
echo "rounds on $1:"; grep -oE "Test [Cc]ase '-\[[^]]*\]' (passed|failed)" "build/rounds-$1.log" | sort | uniq -c
grep -E "error: -" "build/rounds-$1.log" | sed -E 's/^.*ViewerTests.swift/ViewerTests.swift/' | cut -c1-300 | sort | uniq -c | head -40
grep -E "TEST EXECUTE|Testing failed|error:" "build/rounds-$1.log" | grep -v "error: -" | sort -u | head -5
exit 0
