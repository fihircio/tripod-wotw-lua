#!/usr/bin/env bash
# Run one or more Luau spec files under the stock Luau CLI.
# Pure modules only: Vector3 is polyfilled in tests/support.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

bin=tools/bin/luau
[ -x "$bin" ] || { echo "missing $bin (see README)"; exit 1; }

files=("$@")
# macOS ships bash 3.2: no mapfile, so read the spec list by hand.
if [ ${#files[@]} -eq 0 ]; then
  while IFS= read -r f; do files+=("$f"); done < <(find tests -name "*.spec.luau" | sort)
fi

fail=0
for f in "${files[@]}"; do
  if out=$("$bin" "$f" 2>&1); then
    echo "PASS  $f"
  else
    echo "FAIL  $f"
    printf "%s\n" "$out" | sed "s/^/      /"
    fail=1
  fi
done
exit "$fail"
