#!/usr/bin/env bash
# Runs every headless suite and fails if any suite exits non-zero, prints a [FAIL] line,
# or hits a GDScript/shader error. Used by CI and by agents before opening a PR.
#   GODOT=godot tests/run_all.sh        (defaults to `godot` on PATH)
set -u
GODOT="${GODOT:-godot}"
cd "$(dirname "$0")/.."
LOG_DIR="${LOG_DIR:-build/test-logs}"
mkdir -p "$LOG_DIR"
"$GODOT" --headless --import >/dev/null 2>&1 || true
status=0
for t in run_smoke_tests run_progression_tests run_controls_tests run_playtest_audit run_stress_audit; do
  log="$LOG_DIR/$t.log"
  timeout 600 "$GODOT" --headless --script "tests/$t.gd" >"$log" 2>&1
  code=$?
  fails=$(grep -c '\[FAIL\]' "$log" || true)
  errs=$(grep -cE 'SCRIPT ERROR|Parse Error|SHADER ERROR' "$log" || true)
  printf '%-24s exit=%s fails=%s errors=%s\n' "$t" "$code" "$fails" "$errs"
  if [ "$code" -ne 0 ] || [ "$fails" -ne 0 ] || [ "$errs" -ne 0 ]; then
    status=1
    grep -E '\[FAIL\]|SCRIPT ERROR|Parse Error|SHADER ERROR' -A2 "$log" | head -40
  fi
done
exit $status
