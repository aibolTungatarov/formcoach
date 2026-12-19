#!/bin/bash
# Records the demo clips: one mp4 and a few stills per scene of UITests/DemoRecordingTests.swift.
#
#   scripts/record-demo.sh <simulator udid> <output folder> [scene number ...]
#
# Without scene numbers it records all scenes from a fresh install; 11 goes before 10, because its
# widgets make a nicer home screen for the Live Activity. Scene 01 reinstalls the app,
# so use a simulator made only for this. Nothing is played aloud: the scenes turn the voice off,
# and this script turns off the simulator's keyboard and lock sounds.
set -euo pipefail
cd "$(dirname "$0")/.."

udid=${1:?simulator udid}
output=${2:?output folder}
shift 2
scenes=("$@")
[ ${#scenes[@]} -gt 0 ] || scenes=(01 02 03 04 05 06 07 08 09 11 10 12)

app=dev.aibol.formcoach
derived=DerivedData/Demo
work=$(mktemp -d)
recorder=
trap '[ -z "$recorder" ] || kill -INT "$recorder" 2>/dev/null || true; rm -rf "$work"' EXIT
mkdir -p "$output"
signing=(CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=)

if [ "$(xcrun simctl spawn "$udid" defaults read -g AppleLocale 2>/dev/null || true)" != ru_RU ]; then
    # The home screen and the widgets follow the system language.
    xcrun simctl bootstatus "$udid" -b >/dev/null
    xcrun simctl spawn "$udid" defaults write -g AppleLanguages -array ru en
    xcrun simctl spawn "$udid" defaults write -g AppleLocale -string ru_RU
    xcrun simctl spawn "$udid" defaults write com.apple.preferences.sounds keyboard-audio -bool NO
    xcrun simctl spawn "$udid" defaults write com.apple.preferences.sounds lock-audio -bool NO
    xcrun simctl shutdown "$udid"
fi
xcrun simctl bootstatus "$udid" -b >/dev/null
xcrun simctl status_bar "$udid" override \
    --time "$(date -u -r "$(date -j -f %T 09:41:00 +%s)" +%Y-%m-%dT%T.000Z)" --operatorName "" --batteryState charged --batteryLevel 100 \
    --cellularBars 4 --wifiBars 3

xcodegen generate --quiet
xcodebuild build-for-testing -quiet -scheme FormCoach -destination "id=$udid" \
    -derivedDataPath "$derived" "${signing[@]}"

wait_for() { # file, seconds, process that must stay alive
    for ((i = 0; i < $2 * 10; i++)); do
        [ -e "$1" ] && return 0
        kill -0 "$3" 2>/dev/null || return 1
        sleep 0.1
    done
    return 1
}

failed=()
for scene in "${scenes[@]}"; do
    test=$(grep -o "func test${scene}[A-Za-z]*" UITests/DemoRecordingTests.swift | cut -c6-)
    rm -rf "$work"/*
    [ "$scene" != 01 ] || xcrun simctl uninstall "$udid" "$app"
    TEST_RUNNER_DEMO_DIR="$work" xcodebuild test-without-building -scheme FormCoach \
        -destination "id=$udid" -derivedDataPath "$derived" \
        -only-testing:"FormCoachUITests/DemoRecordingTests/$test" >"$output/$scene.log" 2>&1 &
    runner=$!
    if wait_for "$work/ready" 240 $runner; then
        name=$(cat "$work/ready")
        xcrun simctl io "$udid" recordVideo --codec=h264 --force "$work/raw.mp4" 2>"$work/recorder.log" &
        recorder=$!
        until grep -q "Recording started" "$work/recorder.log"; do
            kill -0 $recorder || exit 1
            sleep 0.1
        done
        started=$(date +%s)
        touch "$work/go"
        wait_for "$work/done" 300 $runner || true
        length=$(($(date +%s) - started))
        kill -INT $recorder
        wait $recorder || true
        recorder=
    fi
    if wait $runner && [ -s "$work/raw.mp4" ]; then
        # The recorder writes a frame only when the screen changes, so a still end is lost:
        # hold the last frame until then, and give editors a steady frame rate.
        ffmpeg -nostdin -v error -y -i "$work/raw.mp4" -t "$length" \
            -vf "fps=60,tpad=stop_mode=clone:stop_duration=$length,scale=trunc(iw/2)*2:trunc(ih/2)*2" \
            -c:v libx264 -preset slow -crf 20 -maxrate 4M -bufsize 8M -pix_fmt yuv420p -an \
            -movflags +faststart "$output/$name.mp4"
        cp "$work"/*.png "$output/"
        rm "$output/$scene.log"
        echo "$name.mp4 $(ffprobe -v error -show_entries format=duration -of csv=p=0 "$output/$name.mp4") s"
    else
        failed+=("$scene")
        echo "scene $scene failed, see $output/$scene.log" >&2
    fi
    # Charts and the streak need weeks of history, which a fresh install doesn't have.
    [ "$scene" != 01 ] || python3 scripts/seed-demo-history.py "$udid"
done
[ ${#failed[@]} -eq 0 ] || { echo "Failed: ${failed[*]}" >&2; exit 1; }
