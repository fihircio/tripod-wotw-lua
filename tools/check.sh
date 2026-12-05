#!/usr/bin/env bash
# Parse gate: every Luau file must at least compile. No type check —
# Roblox globals (game, workspace, Instance) are not known to the CLI.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

bin=tools/bin
[ -x "$bin/luau-compile" ] || { echo "missing $bin/luau-compile (see README)"; exit 1; }

fail=0
count=0
while IFS= read -r f; do
  count=$((count + 1))
  if ! err=$("$bin/luau-compile" --null "$f" 2>&1 >/dev/null); then
    echo "SYNTAX FAIL  $f"
    printf "%s\n" "$err" | sed "s/^/    /"
    fail=1
  fi
done < <(find src tests -type f \( -name "*.luau" -o -name "*.lua" \) | sort)

if [ "$fail" -eq 0 ]; then
  echo "parse ok: $count files"
fi

# Enum members the parser cannot know about.
./tools/lint-roblox.sh || fail=1

exit "$fail"