MODPATH="${0%/*}"
. $MODPATH/common_func.sh
# Our settings/state/logs live in one directory (as_store.sh). This is the
# earliest thing the module runs, so it is also where a pre-1.0.5 layout -
# a loose marker file per toggle - gets imported and cleared away.
[ -f "$MODPATH/as_store.sh" ] && . "$MODPATH/as_store.sh" && as_init && as_migrate
# scratch from before the reboot: a download killed mid-flight leaves its work
# directory behind, and nothing else ever cleans it up. The loop pids in state
# belong to processes that died with the last boot, and a line that outlives
# the process it names only makes a log harder to read.
[ -n "$AS_TMP" ] && rm -rf "$AS_TMP"/* 2>/dev/null
command -v st_del >/dev/null 2>&1 && { st_del refresh; st_del ts_loop; st_del teesim_loop; }

# Our PIF zygisk binary is binary-patched at build time to read its dex/config
# from /data/adb/modules/tricky_store (our module dir) instead of the upstream
# hardcoded /data/adb/modules/playintegrityfix. So there is NO separate
# playintegrityfix folder to create here — everything lives under our module.
[ -f "$MODPATH/common_setup.sh" ] && . $MODPATH/common_setup.sh

# --- DenyList: intentionally NOT managed ---------------------------------
# We must never force "Enforce DenyList" on. With Zygisk Next / ReZygisk /
# NeoZygisk (the recommended setup) plus a hider like Shamiko, enforcement is
# meant to stay OFF — the Zygisk implementation does the hiding, and turning
# Magisk's enforcement on can actually break it. A previous version called
# `magisk --denylist enable` here, which flipped a toggle users deliberately
# keep off. Leave the user's DenyList state exactly as they set it.

# --- Security patch level (attestation + Build consistency) ---------------
# Writes /data/adb/tricky_store/security_patch.txt for the TEE attestation and
# pins ro.build.version.security_patch to match the spoofed fingerprint.
[ -f "$MODPATH/sync_patch.sh" ] && sh "$MODPATH/sync_patch.sh" boot 2>/dev/null

# --- Bootloader / verified boot props ---
# Fenrir owns the green/locked state; we do not touch lock props here.
# The VBMeta digest is different: this device has no androidboot.* digest in its
# cmdline, so ro.boot.vbmeta.digest stays empty while attestation carries a
# verifiedBootHash. That contradiction is flagged as a tampered boot state.
# Mirror the hash TEESimulator already uses so both sides agree.
_digest=""
if command -v st_get >/dev/null 2>&1; then
    _digest=$(st_get boot_hash 2>/dev/null | tr 'A-F' 'a-f' | tr -d ' \t\r\n')
fi
case "$_digest" in ''|*[!0-9a-f]*) _digest="" ;; esac
if [ -z "$_digest" ] && [ -f /data/adb/tricky_store/boot_hash.bin ]; then
    _digest=$(od -An -tx1 /data/adb/tricky_store/boot_hash.bin 2>/dev/null | tr -d ' \t\r\n')
fi
case "$_digest" in
    ''|*[!0-9a-f]*) ;;
    *) [ "${#_digest}" -eq 64 ] && resetprop -n ro.boot.vbmeta.digest "$_digest" 2>/dev/null ;;
esac
unset _digest

resetprop_if_diff ro.crypto.state encrypted

# Build tags / type — all variants (system, vendor, product, system_ext, etc.)
for PROP in $(resetprop | grep -oE 'ro.*.build.tags'); do
    resetprop_if_diff $PROP release-keys
done
for PROP in $(resetprop | grep -oE 'ro.*.build.type'); do
    resetprop_if_diff $PROP user
done

resetprop_if_diff ro.adb.secure 1
# Bootloader verified-boot error/verity props are left untouched (Fenrir owns them).
resetprop_if_diff ro.debuggable 0
resetprop_if_diff ro.force.debuggable 0
resetprop_if_diff ro.secure 1

# Strip custom-ROM build leaks (LineageOS, crDroid, etc.). These props are a
# tell to PI, BUT they are also what Settings → About phone reads to show the
# ROM version. Play Integrity relies on the fingerprint / bootloader / keybox
# and the zygisk's per-process Build.* spoof — NOT on these globally-visible
# props — so deleting them device-wide buys almost no integrity while it breaks
# the ROM-version display (shows "unknown"). Preserve them by default; only
# scrub when the user opts in via the WebUI Advanced tab.
#   Opt-in:  hide_rom_markers=1 in alwaysstrong/config (WebUI Advanced tab)
if as_on hide_rom_markers; then
    # Keep ro.lineage.build.version and ro.lineage.version: the LineageOS OTA
    # Updater reads ro.lineage.build.version (Constants.PROP_BUILD_VERSION) and
    # compares it in isCompatible() / canInstall(), so deleting it blanks the ROM
    # version AND makes every OTA vanish ("no updates" / dead Install button). PI
    # never reads these props (it uses the fingerprint / bootloader / keybox and
    # the per-process Build.* spoof), so hiding them buys no integrity. Only the
    # purely cosmetic markers below, which no updater reads, are scrubbed.
    for PROP in ro.lineage.display.version \
                ro.modversion ro.cm.version \
                ro.crdroid.version ro.crdroid.display.version ro.crdroid.build.version; do
        delprop_if_exist "$PROP" 2>/dev/null || true
    done
fi

# Disable ROM-level spoof engines (PixelPropsUtils / pihooks / entryhooks)
# before GMS starts. Gated by rom_spoof_block in alwaysstrong/config.
if [ -x "$MODPATH/rom_spoof_block.sh" ]; then
    sh "$MODPATH/rom_spoof_block.sh" 2>/dev/null || true
fi
