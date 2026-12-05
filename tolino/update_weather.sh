#!/system/bin/sh
# Tolino Vision 3 HD (Android 4.4.2, ntx_6sl) E-Ink Weather Updater
# Erfordert Root-Rechte (über gerootetes boot.img).

# --- Konfiguration ---
WEATHER_URL="https://DEIN-GITHUB-USER.github.io/tolino-weather/weather.png"
WORK_DIR="/data/local/tmp"
CURL_BIN="$WORK_DIR/curl"
CA_BUNDLE="$WORK_DIR/cacert.pem"
IMG_OUT="/sdcard/weather.png"
IMG_TMP="$WORK_DIR/weather.png.tmp"
LOG_FILE="$WORK_DIR/weather.log"

WIFI_TIMEOUT_SEC=30
SLEEP_INTERVAL_SEC=3600

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $1" >> "$LOG_FILE"
}

log "=== Starte Wetter-Update ==="

# 1. WLAN einschalten und auf Verbindung warten (mit Timeout)
svc wifi enable
CONNECTED=0
i=0
while [ "$i" -lt "$WIFI_TIMEOUT_SEC" ]; do
    if ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1; then
        CONNECTED=1
        break
    fi
    sleep 1
    i=$((i + 1))
done

if [ "$CONNECTED" -eq 0 ]; then
    log "FEHLER: Keine WLAN-Verbindung nach ${WIFI_TIMEOUT_SEC}s."
else
    # 2. weather.png per statischem ARMv7-curl herunterladen
    if [ -f "$CA_BUNDLE" ]; then
        "$CURL_BIN" -fsSL --connect-timeout 15 --max-time 30 \
            --cacert "$CA_BUNDLE" "$WEATHER_URL" -o "$IMG_TMP"
    else
        "$CURL_BIN" -fsSL --connect-timeout 15 --max-time 30 \
            "$WEATHER_URL" -o "$IMG_TMP"
    fi

    # Fallback mit --insecure, falls die Systemuhr des Tolino verstellt ist
    if [ $? -ne 0 ]; then
        log "WARNUNG: TLS-Download fehlgeschlagen, versuche --insecure Fallback..."
        "$CURL_BIN" -fsSLk --connect-timeout 15 --max-time 30 \
            "$WEATHER_URL" -o "$IMG_TMP"
    fi

    if [ -s "$IMG_TMP" ]; then
        mv "$IMG_TMP" "$IMG_OUT"
        chmod 644 "$IMG_OUT"
        log "OK: weather.png aktualisiert."

        # 3. E-Ink-Display aktualisieren + Full-Refresh gegen Ghosting
        # Bild im Android-Viewer anzeigen
        am start -a android.intent.action.VIEW \
            -d "file://$IMG_OUT" \
            -t "image/png" \
            --activity-clear-top >/dev/null 2>&1
        sleep 2

        # Full-Refresh über i.MX6 EPDC Framebuffer (GC16 Waveform) anstoßen
        if [ -w /sys/class/graphics/fb0/waveform_mode_gc16 ] && [ -w /sys/class/graphics/fb0/update ]; then
            echo 1 > /sys/class/graphics/fb0/update 2>/dev/null
        elif [ -w /sys/class/graphics/fb0/blank ]; then
            echo 1 > /sys/class/graphics/fb0/blank 2>/dev/null
            sleep 1
            echo 0 > /sys/class/graphics/fb0/blank 2>/dev/null
        fi
    else
        rm -f "$IMG_TMP"
        log "FEHLER: Download fehlgeschlagen oder leere Datei."
    fi
fi

# 4. WLAN sofort wieder deaktivieren, um Akku zu sparen
svc wifi disable
log "WLAN deaktiviert."

# 5. Nächsten Hardware-Wakeup in 60 Minuten planen (RTC)
if [ -w /sys/class/rtc/rtc0/wakealarm ] && [ -r /sys/class/rtc/rtc0/since_epoch ]; then
    NOW_EPOCH=$(cat /sys/class/rtc/rtc0/since_epoch)
    NEXT_EPOCH=$((NOW_EPOCH + SLEEP_INTERVAL_SEC))
    echo 0 > /sys/class/rtc/rtc0/wakealarm
    echo "$NEXT_EPOCH" > /sys/class/rtc/rtc0/wakealarm
    log "RTC Wakealarm gesetzt auf Epoch $NEXT_EPOCH (+${SLEEP_INTERVAL_SEC}s)."
else
    log "HINWEIS: /sys/class/rtc/rtc0/wakealarm nicht beschreibbar (Root prüfen)."
fi

log "=== Fertig ==="
