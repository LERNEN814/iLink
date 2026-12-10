#!/bin/sh
# One-click package upgrade with service restoration.
# Firmware is never touched here: iLink only links to LuCI for that.
LOCK="/tmp/ilink-upgrade.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
    echo "ERROR: another upgrade is already running"
    echo "ILINK_STATUS:ERROR"
    exit 1
fi
trap 'rmdir "$LOCK" 2>/dev/null || true' EXIT

RUNNING=$(cat /tmp/ilink-upgrade.services 2>/dev/null || true)
echo "START $(date)"
if ! /bin/opkg update >/dev/null 2>&1; then
    echo "ERROR: opkg update failed"
    echo "ILINK_STATUS:ERROR"
    exit 1
fi

HELD=$(awk '
    /^Package:/ { pkg=$2 }
    /^Status:.*hold/ { if (pkg != "") print pkg }
' /usr/lib/opkg/status 2>/dev/null || true)

NAMES=$(/bin/opkg list-upgradable 2>/dev/null | awk '
    { if ($1 != "" && $1 != "Multiple") print $1 }
' | sort -u | while IFS= read -r name; do
    skip=0
    for h in $HELD; do
        if [ "$name" = "$h" ]; then
            skip=1
            break
        fi
    done
    [ "$skip" = 0 ] && printf '%s ' "$name"
done)

if [ -z "$NAMES" ]; then
    echo "NOTHING TO UPGRADE"
    echo "ILINK_STATUS:DONE"
    exit 0
fi

echo "UPGRADING: $NAMES"
FAILED=0
# shellcheck disable=SC2086
if /bin/opkg upgrade $NAMES; then
    echo "UPGRADE OK"
else
    echo "ERROR: opkg upgrade reported a failure"
    FAILED=1
fi

for s in $RUNNING; do
    /etc/init.d/"$s" restart >/dev/null 2>&1 || /etc/init.d/"$s" start >/dev/null 2>&1 || true
    echo "RESTARTED: $s"
done

if [ "$FAILED" = 0 ]; then
    echo "ILINK_STATUS:DONE"
else
    echo "ILINK_STATUS:ERROR"
    exit 1
fi
