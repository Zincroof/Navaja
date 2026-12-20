#!/bin/bash
# Idle cost of a running process: CPU time and wakeups over a window, plus footprint.
#   ./scripts/measure-idle.sh <pid> [seconds]
set -euo pipefail
PID=$1; SECS=${2:-60}
# top's first sample is since launch; the second covers exactly the window.
LINE=$(top -l 2 -s "$SECS" -pid "$PID" -stats pid,cpu,idlew,power,mem,threads | tail -1)
echo "window ${SECS}s | pid cpu% idle-wakeups power mem threads: $LINE"
footprint "$PID" 2>/dev/null | grep -m1 -i 'phys_footprint\|Footprint:' || true
