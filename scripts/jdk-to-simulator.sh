#!/bin/sh
# Java for the iOS Simulator: copies of app/jdk/lib's static libraries (OpenJDK Mobile, built
# for iPhone by scripts/openjdk-ios.sh) marked as the Simulator's, in app/jdk/lib-sim.
#
# An iPhone and the Simulator on an Apple silicon Mac run the same arm64 code; the linker
# only refuses objects whose build-version load command names the other platform. Rebuilding
# OpenJDK for the Simulator takes about an hour, so each object's platform is rewritten in
# place instead (iOS, 2 -> iOS Simulator, 7: scripts/macho-to-simulator.py). For testing layouts in the
# Simulator, never for a build that ships.
#
#   scripts/jdk-to-simulator.sh            (from the repository's root)
#
# Copyright (C) 2026 Frost Studios. GNU AGPL v3 or later.
set -eu
cd "$(dirname "$0")/.."
src=app/jdk/lib
out=app/jdk/lib-sim
[ -d "$src" ] || { echo "No $src: run scripts/build-local.sh first" >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
rm -rf "$out"
mkdir -p "$out"
for archive in "$src"/*.a; do
  name=$(basename "$archive")
  dir="$work/${name%.a}"
  mkdir -p "$dir"
  (cd "$dir" && ar x "$OLDPWD/$archive")
  rm -f "$dir/__.SYMDEF" "$dir/__.SYMDEF SORTED"
  python3 scripts/macho-to-simulator.py "$dir"/*.o
  # Members in the archive's own order: a static library's order can matter to the linker.
  (cd "$dir" && ar t "$OLDPWD/$archive" | grep -v '^__\.SYMDEF' | xargs xcrun libtool -static -no_warning_for_no_symbols -o "$OLDPWD/$out/$name")
  echo "  $name"
done
echo "Java for the Simulator in $out"
