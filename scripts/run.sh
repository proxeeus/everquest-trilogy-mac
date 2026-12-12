#!/bin/bash
# Run the converted client. usage: run.sh <seconds|0 = until quit> [extra args]; log goes to logs/last.log
D="$(cd "$(dirname "$0")/.." && pwd)"; T=${1:-0}; shift
export PE2_ROOT="$D/run" PE2_WINDOWED=${PE2_WINDOWED-1} PE2_TRACE=${PE2_TRACE-1}
cd "$D/run"; "$D/build/eqgame" patchme "$@" > "$D/logs/last.log" 2>&1 & P=$!; echo "pid $P"
if [ "$T" -gt 0 ]; then for ((i=0;i<T;i++)); do kill -0 $P 2>/dev/null || break; /bin/sleep 1; done
  if kill -0 $P 2>/dev/null; then echo "still running after ${T}s"; [ -n "$KEEP" ] || { kill -USR1 $P; /bin/sleep 1; kill $P; }; else wait $P; echo "exited with $?"; fi
else wait $P; fi
