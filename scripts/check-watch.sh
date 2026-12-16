#!/bin/bash
# Compiles and links the watch app with the watchOS SDKs alone. Xcode itself refuses to build it
# until the watchOS platform is installed, so this is the check that works everywhere.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
for pair in "watchos arm64_32-apple-watchos26.0" "watchsimulator arm64-apple-watchos26.0-simulator"; do
  read -r sdk target <<< "$pair"
  flags=(-sdk "$(xcrun --sdk "$sdk" --show-sdk-path)" -target "$target" -swift-version 6 -warnings-as-errors -I "$out" -L "$out")
  for module in FormEngine WorkoutLink; do
    libs=(); [ "$module" = WorkoutLink ] && libs=(-lFormEngine)
    xcrun swiftc "${flags[@]}" ${libs[@]+"${libs[@]}"} -emit-library -static -emit-module -parse-as-library \
      -module-name "$module" -emit-module-path "$out/$module.swiftmodule" -o "$out/lib$module.a" \
      Packages/FormCoachKit/Sources/"$module"/*.swift
  done
  xcrun swiftc "${flags[@]}" -parse-as-library -module-name FormCoachWatch -lFormEngine -lWorkoutLink \
    -o "$out/FormCoachWatch" Watch/*.swift
  echo "watch app compiles for $sdk"
done
