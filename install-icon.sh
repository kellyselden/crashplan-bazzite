#!/usr/bin/env bash

# ------------------------------------------------------------
# Install the real CrashPlan icon on the host.
#
# Distrobox generates ~/.local/share/applications/<name>.desktop with
# a generic distrobox icon. The real CrashPlan icon lives inside the
# container at ${CONTAINER_ICON}. This script:
#
#   1. extracts that icon from the container into the hicolor icon
#      theme (~/.local/share/icons/hicolor/<size>/apps/<icon>.png)
#   2. points the generated desktop entry at it (Icon=<ICON_NAME>)
#
# The icon copies are independent of the container: they survive
# rebuilds, but will not auto-update if CrashPlan changes its icon.
# Idempotent: safe to re-run, e.g. after recreating the container.
# ------------------------------------------------------------

set -e

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/common.sh"

DESKTOP_ENTRY="${HOME}/.local/share/applications/${CONTAINER_NAME}.desktop"
ICON_BASE="${HOME}/.local/share/icons/hicolor"
SIZES=(16 22 32 48 64 128 256 512)

if [[ ! -f "${DESKTOP_ENTRY}" ]]; then
  echo "ERROR: ${DESKTOP_ENTRY} not found — run install-distrobox.sh first" >&2
  exit 1
fi

# ------------------------------------------------------------
# Extract icon from container.
# podman exec avoids distrobox-enter's TTY requirement; running as
# our own uid keeps the extracted file owned by us, not root.
# ------------------------------------------------------------
if ! podman exec --user "$(id -u):$(id -g)" "${CONTAINER_NAME}" \
     test -r "${CONTAINER_ICON}"; then
  echo "ERROR: cannot read ${CONTAINER_ICON} in container '${CONTAINER_NAME}'" >&2
  exit 1
fi

TMP_ICON="$(mktemp "${HOME}/.crashplan-icon-XXXXXX")"
trap 'rm -f -- "${TMP_ICON}"' EXIT

podman exec --user "$(id -u):$(id -g)" "${CONTAINER_NAME}" \
  cp "${CONTAINER_ICON}" "${TMP_ICON}"
chmod 644 -- "${TMP_ICON}"
echo "==> Extracted icon from container: ${CONTAINER_ICON}"

# Native PNG dimensions (IHDR chunk: width at byte 16, height at byte 20)
ICON_W="$(od -An -t u4 -j 16 -N 4 --endian=big -- "${TMP_ICON}" | tr -d ' ')"
ICON_H="$(od -An -t u4 -j 20 -N 4 --endian=big -- "${TMP_ICON}" | tr -d ' ')"

# ------------------------------------------------------------
# Install into hicolor icon theme
# ------------------------------------------------------------
if command -v python3 >/dev/null 2>&1 && python3 -c 'import PIL' >/dev/null 2>&1; then
  python3 - "${TMP_ICON}" "${ICON_BASE}" "${ICON_NAME}" "${SIZES[@]}" <<'PYEOF'
import os, sys
from PIL import Image
src, icon_base, name = sys.argv[1], sys.argv[2], sys.argv[3]
img = Image.open(src)
for size in map(int, sys.argv[4:]):
    d = os.path.join(icon_base, f"{size}x{size}", "apps")
    os.makedirs(d, exist_ok=True)
    img.resize((size, size), Image.LANCZOS).save(os.path.join(d, f"{name}.png"))
PYEOF
  echo "==> Installed resized icons (${ICON_W}x${ICON_H} source): ${SIZES[*]}"
elif command -v magick >/dev/null 2>&1 || command -v convert >/dev/null 2>&1; then
  MAGICK="$(command -v magick || command -v convert)"
  for size in "${SIZES[@]}"; do
    mkdir -p "${ICON_BASE}/${size}x${size}/apps"
    "${MAGICK}" "${TMP_ICON}" -resize "${size}x${size}" \
      "${ICON_BASE}/${size}x${size}/apps/${ICON_NAME}.png"
  done
  echo "==> Installed resized icons (ImageMagick): ${SIZES[*]}"
else
  # No resizer available: install the original at its native size.
  mkdir -p "${ICON_BASE}/${ICON_W}x${ICON_H}/apps"
  cp -- "${TMP_ICON}" "${ICON_BASE}/${ICON_W}x${ICON_H}/apps/${ICON_NAME}.png"
  echo "==> No PIL/ImageMagick found; installed original ${ICON_W}x${ICON_H} icon"
fi

# ------------------------------------------------------------
# Point the generated desktop entry at the theme icon
# ------------------------------------------------------------
if grep -q "^Icon=${ICON_NAME}$" "${DESKTOP_ENTRY}"; then
  echo "==> Desktop entry already uses Icon=${ICON_NAME}"
else
  NOTE="$(printf '%s\n' \
    "# Icon note: '${ICON_NAME}' resolves via the icon theme to copies of the real" \
    "# CrashPlan icon (${ICON_W}x${ICON_H} PNG extracted from inside this distrobox container" \
    "# at ${CONTAINER_ICON}), installed at" \
    "# ~/.local/share/icons/hicolor/<size>/apps/${ICON_NAME}.png for sizes ${SIZES[0]}-${SIZES[-1]}." \
    "# These copies are DISCONNECTED from the container: they are independent" \
    "# files, so they survive container rebuilds/removals, but they will NOT" \
    "# auto-update if CrashPlan ever changes its icon." \
    "# Cleanup if CrashPlan is ever removed (e.g. after 'distrobox rm ${CONTAINER_NAME}'):" \
    "#   rm ~/.local/share/icons/hicolor/*/apps/${ICON_NAME}.png" \
    "#   rm ~/.local/share/applications/${CONTAINER_NAME}.desktop" \
    "#   kbuildsycoca6 --noincremental")"
  awk -v icon="${ICON_NAME}" -v note="${NOTE}" '
    /^Icon=/ && !patched {
      print note
      print "Icon=" icon
      patched = 1
      next
    }
    { print }
  ' "${DESKTOP_ENTRY}" > "${DESKTOP_ENTRY}.tmp"
  mv -- "${DESKTOP_ENTRY}.tmp" "${DESKTOP_ENTRY}"
  echo "==> Patched ${DESKTOP_ENTRY}: Icon=${ICON_NAME}"
fi

# ------------------------------------------------------------
# Best-effort KDE cache refresh so the icon shows up promptly
# ------------------------------------------------------------
rm -f -- "${HOME}/.cache/icon-cache.kcache"
if command -v kbuildsycoca6 >/dev/null 2>&1; then
  kbuildsycoca6 --noincremental >/dev/null 2>&1 || true
fi

echo "==> Icon install complete"