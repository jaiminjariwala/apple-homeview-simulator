#!/bin/sh
# Keep the Simulator-only chooser alive independently of Xcode/terminal processes.
set -eu
TOOLS_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
LABEL=com.jaimin.homeview.simulator-photo-picker
LOG_PATH="${TMPDIR:-/tmp/}homeview-simulator-photo-picker.log"
if /usr/bin/curl --silent --fail --max-time 1 http://127.0.0.1:49731/health >/dev/null 2>&1; then
    exit 0
fi
SERVICE_DIR="${TMPDIR:-/tmp/}HomeViewPickerService"
/bin/mkdir -p "$SERVICE_DIR"
/bin/cp "$TOOLS_DIR/SimulatorPhotoPicker.py" "$TOOLS_DIR/MacPhotoPicker.swift" "$SERVICE_DIR/"
if /bin/launchctl print "gui/$(/usr/bin/id -u)/$LABEL" >/dev/null 2>&1; then
    /bin/launchctl kickstart "gui/$(/usr/bin/id -u)/$LABEL"
else
    /bin/launchctl submit -l "$LABEL" -o "$LOG_PATH" -e "$LOG_PATH" -- /usr/bin/python3 "$SERVICE_DIR/SimulatorPhotoPicker.py"
fi
ATTEMPT=0
while [ "$ATTEMPT" -lt 40 ]; do
    if /usr/bin/curl --silent --fail --max-time 1 http://127.0.0.1:49731/health >/dev/null 2>&1; then
        exit 0
    fi
    ATTEMPT=$((ATTEMPT + 1))
    /bin/sleep 0.25
done
printf '%s\n' "HomeView Mac photo chooser failed to start. See $LOG_PATH" >&2
exit 1
