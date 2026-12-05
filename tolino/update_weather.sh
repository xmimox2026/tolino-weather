#!/system/bin/sh
# Tolino Vision 3 HD (Firmware 15.2.0, Android 4.4.2, ntx_6sl)
# Native Standby-Bild Wetter-Updater (ohne HTMLViewerActivity).
# Erfordert Root-Rechte (über gerootetes boot.img).

# --- Konfiguration ---
WEATHER_HOST="xmimox2026.github.io"
WEATHER_URL="https://xmimox2026.github.io/tolino-weather/weather.jpg"
WORK_DIR="/data/local/weather"
CURL_BIN="$WORK_DIR/curl"
CA_BUNDLE="$WORK_DIR/cacert.pem"
IMG_OUT="$WORK_DIR/weather.jpg"
IMG_TMP="$WORK_DIR/weather.jpg.tmp"
LOG_FILE="$WORK_DIR/weather.log"
EPUB_FILES="/data/data/de.telekom.epub/files"

WIFI_TIMEOUT_SEC=30
WAKELOCK_NAME="tolino_weather"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') [update] $1" >> "$LOG_FILE"
}

set_frontlight_off() {
    settings put system screen_brightness_mode 0 2>/dev/null
    settings put system screen_brightness 0 2>/dev/null
    for bl in /sys/class/backlight/*/brightness; do
        [ -w "$bl" ] && echo 0 > "$bl" 2>/dev/null
    done
}

atomic_install() {
    src="$1"
    dst="$2"
    dir="${dst%/*}"
    tmp="${dir}/.suspend_weather.tmp"

    if [ ! -d "$dir" ]; then
        return 1
    fi

    if busybox cp "$src" "$tmp" 2>/dev/null; then
        chmod 644 "$tmp" 2>/dev/null
        if busybox mv -f "$tmp" "$dst" 2>/dev/null; then
            chmod 644 "$dst" 2>/dev/null
            return 0
        fi
    fi

    rm -f "$tmp" 2>/dev/null
    return 1
}

release_wakelock() {
    if [ -w /sys/power/wake_unlock ]; then
        echo "$WAKELOCK_NAME" > /sys/power/wake_unlock 2>/dev/null
    fi
}

trap 'release_wakelock' EXIT INT TERM

# Wakelock setzen, damit das Gerät während des Updates nicht einschläft
if [ -w /sys/power/wake_lock ]; then
    echo "$WAKELOCK_NAME" > /sys/power/wake_lock 2>/dev/null
fi

log "=== Starte Wetter-Update ==="

# 0. Display-Timeout auf 15s zurücksetzen & Frontbeleuchtung aus
settings put system screen_off_timeout 15000 2>/dev/null
set_frontlight_off

# 1. WLAN einschalten und auf Verbindung warten (mit Timeout)
svc wifi enable
CONNECTED=0
HOST_IP=""
i=0
while [ "$i" -lt "$WIFI_TIMEOUT_SEC" ]; do
    HOST_IP=$(ping -c 1 -W 2 "$WEATHER_HOST" 2>/dev/null | busybox sed -n '1s/^PING [^ ]* (\([0-9.]*\)).*/\1/p')
    if [ -n "$HOST_IP" ]; then
        CONNECTED=1
        break
    fi
    sleep 1
    i=$((i + 1))
done

UPDATED=0
if [ "$CONNECTED" -eq 0 ]; then
    log "FEHLER: Keine WLAN-/DNS-Verbindung nach ${WIFI_TIMEOUT_SEC}s."
else
    # 2. weather.jpg per statischem ARMv7-curl herunterladen (mit --resolve wegen fehlender /etc/resolv.conf)
    if [ -f "$CA_BUNDLE" ]; then
        "$CURL_BIN" --resolve "${WEATHER_HOST}:443:${HOST_IP}" -fsSL --connect-timeout 15 --max-time 30 \
            --cacert "$CA_BUNDLE" "$WEATHER_URL" -o "$IMG_TMP"
    else
        "$CURL_BIN" --resolve "${WEATHER_HOST}:443:${HOST_IP}" -fsSL --connect-timeout 15 --max-time 30 \
            "$WEATHER_URL" -o "$IMG_TMP"
    fi

    # Fallback mit --insecure, falls die Systemuhr des Tolino verstellt ist
    if [ $? -ne 0 ]; then
        log "WARNUNG: TLS-Download fehlgeschlagen, versuche --insecure Fallback..."
        "$CURL_BIN" --resolve "${WEATHER_HOST}:443:${HOST_IP}" -fsSLk --connect-timeout 15 --max-time 30 \
            "$WEATHER_URL" -o "$IMG_TMP"
    fi

    if [ -s "$IMG_TMP" ]; then
        busybox mv -f "$IMG_TMP" "$IMG_OUT"
        chmod 644 "$IMG_OUT"
        UPDATED=1
        log "OK: weather.jpg aktualisiert ($HOST_IP)."

        # 3. Atomar in die nativen Standby-Ziele installieren
        if grep -qE ' (/mnt/media_rw/sdcard1|/storage/sdcard1|/sdcard) ' /proc/mounts; then
            if atomic_install "$IMG_OUT" "/sdcard/suspend.jpg"; then
                log "OK: /sdcard/suspend.jpg aktualisiert."
            else
                log "WARNUNG: /sdcard/suspend.jpg konnte nicht geschrieben werden."
            fi
        else
            log "HINWEIS: /sdcard nicht gemountet (USB aktiv?), /sdcard/suspend.jpg übersprungen."
        fi

        INSTALL_OK=0
        INSTALL_FAIL=0
        for target in \
            "$EPUB_FILES/suspend.jpg" \
            "$EPUB_FILES/suspend_charging.jpg" \
            "$EPUB_FILES/suspend_batteryfull.jpg"
        do
            if atomic_install "$IMG_OUT" "$target"; then
                INSTALL_OK=$((INSTALL_OK + 1))
            else
                INSTALL_FAIL=$((INSTALL_FAIL + 1))
                log "FEHLER: Konnte $target nicht schreiben."
            fi
        done
        log "Standby-Ziele in $EPUB_FILES: ${INSTALL_OK} OK, ${INSTALL_FAIL} Fehler."
    else
        rm -f "$IMG_TMP"
        log "FEHLER: Download fehlgeschlagen oder leere Datei."
    fi
fi

# 4. WLAN sofort wieder deaktivieren, um Akku zu sparen
svc wifi disable
log "WLAN deaktiviert."

# 5. Standby-Refresh auslösen (kurz wecken + schlafenlegen, damit suspend.jpg auf E-Ink erscheint)
if [ "$UPDATED" -eq 1 ]; then
    if dumpsys power 2>/dev/null | grep -q 'mWakefulness=Awake'; then
        log "Standby-Refresh: Gerät bereits wach, lege schlafen..."
        set_frontlight_off
    else
        log "Standby-Refresh: Wecke Gerät kurz auf..."
        input keyevent 26
        w=0
        while [ "$w" -lt 5 ]; do
            sleep 1
            set_frontlight_off
            if dumpsys power 2>/dev/null | grep -q 'mWakefulness=Awake'; then
                break
            fi
            w=$((w + 1))
        done
    fi

    input keyevent 26
    sleep 3
    set_frontlight_off
    log "Standby-Refresh ausgelöst."
fi

log "=== Fertig ==="

# Wakelock explizit freigeben (zusätzlich zum EXIT-Trap)
release_wakelock
