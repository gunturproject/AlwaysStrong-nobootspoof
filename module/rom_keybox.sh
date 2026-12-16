#!/system/bin/sh
# Import the device/ROM's own keybox into AlwaysStrong's attestation engine.
#
# The auto-fetch path uses the public mirror keybox. This script instead copies
# a keybox XML that ships with the ROM (or one the user drops at a known path)
# into the engine's keybox.xml and switches the module to custom-keybox mode so
# the mirror fetch never overwrites it.
#
# Exit codes: 0 installed, 2 no valid ROM keybox found, 1 error.
MODPATH="${MODPATH:-/data/adb/modules/tricky_store}"
CONFIG_DIR=/data/adb/tricky_store
TARGET="$CONFIG_DIR/keybox.xml"
BACKUP="$CONFIG_DIR/keybox.mirror.bak"

log() { echo "rom_keybox: $*"; }

[ -f "$MODPATH/as_store.sh" ] || { log "as_store.sh missing"; exit 1; }
. "$MODPATH/as_store.sh"

# Candidate locations. ROM_KEYBOX_PATH wins; the rest are common vendor / ODM /
# persist locations on MediaTek and Transsion builds.
CANDIDATES="$ROM_KEYBOX_PATH
/vendor/etc/keybox.xml
/vendor/etc/keymaster/keybox.xml
/vendor/etc/attestation/keybox.xml
/vendor/firmware/keybox.xml
/odm/etc/keybox.xml
/system_ext/etc/keybox.xml
/mnt/vendor/persist/keybox.xml
/mnt/vendor/persist/keymaster/keybox.xml
/mnt/vendor/persist/trustonic/keybox.xml
/data/vendor/keymaster/keybox.xml
/data/vendor/trustonic/keybox.xml
/data/vendor/tee/keybox.xml"

valid_keybox() {
    [ -f "$1" ] || return 1
    [ "$(wc -c < "$1" 2>/dev/null)" -gt 120 ] || return 1
    head -c 8192 "$1" 2>/dev/null | grep -q '<Keybox' || return 1
    return 0
}

SRC=""
for p in $CANDIDATES; do
    [ -n "$p" ] || continue
    if valid_keybox "$p"; then SRC="$p"; break; fi
done
if [ -z "$SRC" ]; then
    log "no valid ROM keybox found; mirror keybox untouched"
    exit 2
fi

mkdir -p "$CONFIG_DIR" || exit 1

# Keep the previous mirror keybox so toggling the feature off can restore it.
if [ -s "$TARGET" ] && [ ! -s "$BACKUP" ]; then
    cp -f "$TARGET" "$BACKUP" 2>/dev/null || true
fi

TMP="$CONFIG_DIR/.rom_keybox.$$"
if ! cp -f "$SRC" "$TMP" 2>/dev/null; then log "copy failed: $SRC"; exit 1; fi
chmod 600 "$TMP" 2>/dev/null
if ! mv -f "$TMP" "$TARGET"; then log "install failed"; rm -f "$TMP"; exit 1; fi

# Custom-keybox mode stops keybox_fetch.sh from replacing this file on later
# Action / hourly runs.
as_set custom_keybox 1
as_set rom_keybox 1
as_set keybox_name "rom-keybox"

# Tell the attestation engine to reload the keybox.
_md=$(cd "${0%/*}" 2>/dev/null && pwd)
[ -f "$_md/attest.sh" ] || _md=/data/adb/modules/tricky_store
if [ -f "$_md/attest.sh" ]; then
    ( MODPATH="$_md"; . "$_md/attest.sh" 2>/dev/null
      command -v attest_notify >/dev/null 2>&1 && attest_notify ) >/dev/null 2>&1
fi

log "installed ROM keybox from $SRC ($(wc -c < "$TARGET") bytes)"
exit 0
