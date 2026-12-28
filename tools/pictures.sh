#!/bin/bash
# Runs on a GitHub Mac: photographs DuoSpeed with example results on a simulated iPad and iPhone. The pictures are left in
# pictures/ and also written to the log, base64 on lines that begin with PICTURE.
set -uo pipefail
cd "$(dirname "$0")/.."
say() { echo "[${SECONDS}s] $*"; }
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
app=com.derekdefense.duospeed
mkdir -p pictures

# The newest iOS first: the first iPad Pro 13-inch and the first iPhone Pro there.
pick() {
	xcrun simctl list devices available -j | python3 -c '
import json, re, sys
runtimes = json.load(sys.stdin)["devices"]
newest = sorted((r for r in runtimes if ".iOS-" in r), key=lambda r: [int(n) for n in re.findall(r"\d+", r)], reverse=True)
print(next(d["udid"] for r in newest for d in runtimes[r] if re.match(sys.argv[1], d["name"])))' "$1"
}
ipad=$(pick 'iPad Pro 13-inch') || exit 1
iphone=$(pick 'iPhone \d+ Pro$') || exit 1

xcodebuild -project DuoSpeed.xcodeproj -scheme DuoSpeed -configuration Release -destination 'generic/platform=iOS Simulator' \
	-derivedDataPath build-sim CODE_SIGNING_ALLOWED=NO build >build-sim.log 2>&1 ||
	{ grep -A6 'error: ' build-sim.log | cut -c1-300 | head -60; exit 1; }
say "built"

start() { # device
	xcrun simctl boot "$1" &
	limit 300 xcrun simctl bootstatus "$1" -b >/dev/null || return 1
	limit 60 xcrun simctl status_bar "$1" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
	limit 120 xcrun simctl install "$1" build-sim/Build/Products/Release-iphonesimulator/DuoSpeed.app
}
picture() { # device, name, stage, light or dark
	limit 60 xcrun simctl ui "$1" appearance "$4"
	limit 60 xcrun simctl terminate "$1" $app >/dev/null 2>&1
	limit 120 xcrun simctl launch "$1" $app -stage "$3" >/dev/null || return
	sleep 10
	limit 60 xcrun simctl io "$1" screenshot "$2.png" >/dev/null 2>&1 &&
		sips -s format jpeg -s formatOptions 80 -Z 1600 "$2.png" --out "pictures/$2.jpg" >/dev/null &&
		base64 -i "pictures/$2.jpg" | fold -w 400 | sed "s/^/PICTURE $2 /"
	say "picture $2"
}

if start "$ipad"; then
	say "the iPad is on"
	picture "$ipad" ipad-results results light
	picture "$ipad" ipad-results-dark results dark
	limit 60 xcrun simctl shutdown "$ipad"
fi
if start "$iphone"; then
	say "the iPhone is on"
	picture "$iphone" iphone-results results light
	picture "$iphone" iphone-running-dark running dark
fi
[[ $(ls pictures | wc -l) -eq 4 ]]
