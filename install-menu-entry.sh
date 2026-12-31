#!/usr/bin/env bash

# ------------------------------------------------------------
# Fix up the distrobox-generated menu entry so it actually
# launches CrashPlan's GUI.
#
# distrobox-generate-entry writes ~/.local/share/applications/
# <name>.desktop with Exec=distrobox enter <name> and Terminal=true
# — i.e. "open a shell inside the container". This script rewrites
# those fields to run the repo's launcher (which ensures the backup
# service is up and shows the GUI), and adds StartupWMClass so KDE
# matches the running window to this entry (taskbar icon, Alt+Tab).
#
# Idempotent: safe to re-run, e.g. after recreating the container.
# ------------------------------------------------------------

set -e

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/common.sh"

DESKTOP_ENTRY="${HOME}/.local/share/applications/${CONTAINER_NAME}.desktop"

# The Electron app's window class (WM_CLASS / Wayland app-id), which KDE
# uses to group the running window under this entry. Derived from the app's
# package.json ("name": "CrashPlan", app version 12.2.0 as of writing; the
# crashpad annotations confirm _productName=CrashPlan). To re-verify after a
# CrashPlan update:
#   podman exec <container> grep -a -o '"name"[[:space:]]*:[[:space:]]*"[^"]*"' \
#     /usr/local/crashplan/electron/resources/app.asar | sort -u
WM_CLASS="CrashPlan"

if [[ ! -f "${DESKTOP_ENTRY}" ]]; then
  echo "ERROR: ${DESKTOP_ENTRY} not found — run install-distrobox.sh first" >&2
  exit 1
fi

if grep -q "^Exec=${LAUNCHER_PATH}$" "${DESKTOP_ENTRY}"; then
  echo "==> Menu entry already fixed: ${DESKTOP_ENTRY}"
  exit 0
fi

NOTE="$(printf '%s\n' \
  "# Menu entry note: rewritten by install-menu-entry.sh. Distrobox generates" \
  "# this entry as 'open a shell in the container'; it now runs the repo's" \
  "# launcher instead, which ensures the CrashPlan service is running and" \
  "# shows the GUI. StartupWMClass=${WM_CLASS} lets KDE match the running" \
  "# window to this entry (taskbar icon, Alt+Tab grouping).")"

awk -v exec_cmd="${LAUNCHER_PATH}" -v wmclass="${WM_CLASS}" -v note="${NOTE}" '
  /^Name=/        && !patched { print "Name=CrashPlan"; next }
  /^GenericName=/ && !patched { print "GenericName=CrashPlan backup client"; next }
  /^Comment=/     && !patched { print "Comment=Ensure the backup service is running and show the CrashPlan GUI"; next }
  /^Exec=/        && !patched { print note; print "Exec=" exec_cmd; print "StartupWMClass=" wmclass; patched=1; next }
  /^Terminal=/ && patched && !term { print "Terminal=false"; term=1; next }
  { print }
' "${DESKTOP_ENTRY}" > "${DESKTOP_ENTRY}.tmp"
mv -- "${DESKTOP_ENTRY}.tmp" "${DESKTOP_ENTRY}"

echo "==> Patched ${DESKTOP_ENTRY}:"
echo "    Exec=${LAUNCHER_PATH}"
echo "    Terminal=false, StartupWMClass=${WM_CLASS}"
echo "    Name/GenericName/Comment updated"

# Best-effort refresh so the change shows up in the app menu promptly
if command -v kbuildsycoca6 >/dev/null 2>&1; then
  kbuildsycoca6 --noincremental >/dev/null 2>&1 || true
fi

echo "==> Menu entry fix complete"