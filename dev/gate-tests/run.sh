#!/usr/bin/env bash
# Gate scene tests: the cut (斬, blade, defeat, "you lost", laugh), a plea pending at the cut, the surrender
# ending. The plugin's QML runs offscreen against stub Quickshell/Omarchy modules: nothing runs for real,
# every command and sound is only recorded. Run before every release: dev/gate-tests/run.sh
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); REPO=${GATE_REPO:-$(cd "$HERE/../.." && pwd)}   # GATE_REPO: test another checkout
QTR=${QMLTESTRUNNER:-/usr/lib/qt6/bin/qmltestrunner}
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
cp -a "$HERE/stubs" "$HERE/tests" "$W/"
python3 "$HERE/prep.py" "$REPO" "$W/work" || exit 1
fail=0
for t in "$W"/tests/tst_*.qml; do
  out=$(cd "$W" && QT_QPA_PLATFORM=offscreen QML_XHR_ALLOW_FILE_READ=1 QT_FORCE_STDERR_LOGGING=1 \
        QT_LOGGING_RULES="*.debug=false;qt.*=false" timeout 300 "$QTR" -import "$W/stubs" -input "$t" 2>&1)
  rc=$?
  echo "$(basename "$t"): $(grep -o 'Totals:.*passed, [0-9]* failed' <<<"$out" || echo "did not finish")"
  if (( rc != 0 )); then fail=1; grep -E "^FAIL|Loc:" <<<"$out"; fi
done
exit $fail
