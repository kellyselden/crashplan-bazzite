#!/usr/bin/env bash

set -e

# ------------------------------------------------------------
# Resolve the real path of this script (follows symlinks)
# ------------------------------------------------------------
SOURCE="${BASH_SOURCE[0]}"

while [ -h "$SOURCE" ]; do
  DIR="$(cd -P -- "$(dirname -- "$SOURCE")" && pwd)"
  SOURCE="$(readlink -- "$SOURCE")"
  [[ "$SOURCE" != /* ]] && SOURCE="${DIR}/${SOURCE}"
done

SCRIPT_DIR="$(cd -P -- "$(dirname -- "$SOURCE")" && pwd)"
source "${SCRIPT_DIR}/common.sh"

echo "[crashplan] Ensuring service is running"

run_in_container '
set -e

LOG_FILE="/tmp/crashplan-startup.log"
mkdir -p "$(dirname "$LOG_FILE")"

echo "[crashplan] before service" >> "$LOG_FILE"

sudo /usr/local/crashplan/bin/service.sh start >> "$LOG_FILE" 2>&1 || true

echo "[crashplan] after service" >> "$LOG_FILE"
'

# ------------------------------------------------------------
# Only launch the GUI if one isn't already running. The container
# and its processes outlive logout/login, and the app has no
# single-instance lock, so a second launch would open a duplicate
# window. (pgrep --exact matches the Electron processes' comm
# 'crashplan'; the backup service runs as 'CrashPlanService' and
# does not match.)
# ------------------------------------------------------------
if run_in_container "pgrep --exact crashplan" >/dev/null 2>&1; then
  echo "[crashplan] GUI already running — skipping launch (find it via the taskbar, Alt+Tab, or the KDE window list; the app has no tray icon)"
  exit 0
fi

echo "[crashplan] Launching GUI"

distrobox enter \
  --name crashplan \
  -- \
  bash --login -c "
    /usr/local/crashplan/bin/desktop.sh
  " &
