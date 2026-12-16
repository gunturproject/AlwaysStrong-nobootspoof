#!/system/bin/sh
# PIF pin: this mod always uses the fingerprint shipped in pif.default.prop.
# Upstream autopif.sh and our native fetcher are replaced by this script so a
# boot Action, the hourly loop, or the PIF engine itself cannot swap in a
# freshly crawled Pixel Canary fingerprint.
MODDIR=${0%/*}
[ -n "$MODDIR" ] || MODDIR=/data/adb/modules/tricky_store
SRC="$MODDIR/pif.default.prop"
[ -f "$SRC" ] || SRC="$MODDIR/pif.prop"
[ -f "$SRC" ] || exit 1
cp -f "$SRC" "$MODDIR/pif.prop" 2>/dev/null || exit 1
cp -f "$SRC" /data/adb/pif.prop 2>/dev/null || true
exit 0
