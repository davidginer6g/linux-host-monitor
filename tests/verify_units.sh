#!/usr/bin/env bash
# Static checks of the systemd units without installing anything:
#   - systemd-analyze verify: syntax, referenced files, dependencies
#   - systemd-analyze security: sandboxing score (0 = best, 10 = worst)
# Both run against a throwaway root directory that mimics an installation.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MAX_EXPOSURE="${MAX_EXPOSURE:-2.0}"
fakeroot="$(mktemp -d)"
trap 'rm -rf "$fakeroot"' EXIT

make -s -C "$ROOT" install DESTDIR="$fakeroot" >/dev/null
# verify needs the standard targets (sysinit.target, timers.target...).
mkdir -p "$fakeroot/usr/lib/systemd/system"
cp /usr/lib/systemd/system/*.target "$fakeroot/usr/lib/systemd/system/"

systemd-analyze verify --root="$fakeroot" \
    "$fakeroot/etc/systemd/system/linux-host-monitor.service" \
    "$fakeroot/etc/systemd/system/linux-host-monitor.timer"
echo "ok   - systemd-analyze verify"

score=$(systemd-analyze security --offline=yes --root="$fakeroot" linux-host-monitor.service |
    sed -n 's/.*Overall exposure level for .*: \([0-9.]*\).*/\1/p')
if awk -v s="$score" -v max="$MAX_EXPOSURE" 'BEGIN { exit !(s <= max) }'; then
    echo "ok   - exposure score ${score} <= ${MAX_EXPOSURE}"
else
    echo "FAIL - exposure score ${score} > ${MAX_EXPOSURE}"
    exit 1
fi
