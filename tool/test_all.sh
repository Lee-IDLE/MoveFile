#!/usr/bin/env bash
# L4 runner: analyze → unit/integration → widget → apk → activity superclass → windows.
# Stage lines go to the console. Full output goes to .l-stack/test_run.log.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$ROOT/.l-stack"
LOG="$ROOT/.l-stack/test_run.log"
: > "$LOG"
fail=0

echo "started $(date -Iseconds)" | tee -a "$LOG"

stage() {
  local name="$1"
  shift
  local start end dur code
  echo "STAGE $name" | tee -a "$LOG"
  start=$(date +%s)
  set +e
  "$@" >>"$LOG" 2>&1
  code=$?
  set -e
  end=$(date +%s)
  dur=$((end - start))
  if [ "$code" -eq 0 ]; then
    echo "RESULT $name PASS ${dur}s" | tee -a "$LOG"
  else
    echo "RESULT $name FAIL ${dur}s exit=$code" | tee -a "$LOG"
    echo "----- $name tail -----"
    tail -n 40 "$LOG"
    fail=1
  fi
}

stage analyze_fd_core bash -c "cd '$ROOT/packages/fd_core' && dart analyze --fatal-infos"
stage analyze_app bash -c "cd '$ROOT/app' && flutter analyze --fatal-infos"
stage relay bash -c "cd '$ROOT/relay' && npm ci && npx tsc --noEmit && npx vitest run --max-workers=1 --no-isolate"
stage dart_test bash -c "cd '$ROOT/packages/fd_core' && dart test --reporter=compact"
stage flutter_test bash -c "cd '$ROOT/app' && flutter test --reporter=compact"
# ubuntu CI에는 USERPROFILE이 없다(§17.4 기본 받는 위치). 같은 스위트를 환경 변수 없이 한 번 더 돌린다.
stage flutter_test_no_userprofile bash -c "cd '$ROOT/app' && env -u USERPROFILE flutter test --reporter=compact"
stage build_apk bash -c "cd '$ROOT/app' && flutter build apk --debug"
stage android_activity python "$ROOT/tool/check_android_activity.py"
stage saf_parent python "$ROOT/tool/check_saf_parent.py"
stage error_report_net python "$ROOT/tool/check_error_report_net.py"
stage crash_recorder python "$ROOT/tool/check_crash_recorder.py"
stage single_instance python "$ROOT/tool/check_single_instance.py"
stage build_windows bash -c "cd '$ROOT/app' && flutter build windows --debug"

echo "finished $(date -Iseconds) fail=$fail" | tee -a "$LOG"
exit "$fail"
