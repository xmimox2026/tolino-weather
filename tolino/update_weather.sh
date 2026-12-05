#!/system/bin/sh
# Tolino Vision 3 HD (Android 4.4.2, ntx_6sl) E-Ink Weather Updater
# Erfordert Root-Rechte (über gerootetes boot.img).

# --- Konfiguration ---
WEATHER_HOST="xmimox2026.github.io"
WEATHER_URL="https://xmimox2026.github.io/tolino-weather/weather.png"
WORK_DIR="/data/local/weather"
CURL_BIN="$WORK_DIR/curl"
CA_BUNDLE="$WORK_DIR/cacert.pem"
IMG_OUT="$WORK_DIR/weather.png"
IMG_TMP="$WORK_DIR/weather.png.tmp"
HTML_VIEW="$WORK_DIR/view.html"
LOG_FILE="$WORK_DIR/weather.log"

WIFI_TIMEOUT_SEC=30
SLEEP_INTERVAL_SEC=3600

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $1" >> "$LOG_FILE"
}

# Wakelock setzen, damit das Gerät während des Updates nicht einschläft
if [ -w /sys/power/wake_lock ]; then
    echo "tolino_weather" > /sys/power/wake_lock 2>/dev/null
fi

log "=== Starte Wetter-Update ==="

# 0. Dauerbetrieb: Frontbeleuchtung aus & Display-Timeout auf Maximum (kein Screensaver)
settings put system screen_brightness_mode 0 2>/dev/null
settings put system screen_brightness 0 2>/dev/null
for bl in /sys/class/backlight/*/brightness; do
    [ -w "$bl" ] && echo 0 > "$bl" 2>/dev/null
done
settings put system screen_off_timeout 2147483647 2>/dev/null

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

if [ "$CONNECTED" -eq 0 ]; then
    log "FEHLER: Keine WLAN-/DNS-Verbindung nach ${WIFI_TIMEOUT_SEC}s."
else
    # 2. weather.png per statischem ARMv7-curl herunterladen (mit --resolve wegen fehlender /etc/resolv.conf)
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
        mv "$IMG_TMP" "$IMG_OUT"
        chmod 644 "$IMG_OUT"
        log "OK: weather.png aktualisiert ($HOST_IP)."

        # 3. Vollbild-HTML-Ansicht erzeugen & im Android HTMLViewer anzeigen
        cat << 'EOF' > "$HTML_VIEW"
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
<style>
html, body { margin: 0; padding: 0; width: 100%; height: 100%; background: #fff; overflow: hidden; }
img { width: 100%; height: 100%; object-fit: contain; display: block; }
</style>
</head>
<body><img src="file:///data/local/weather/weather.png"></body>
</html>
EOF
        chmod 644 "$HTML_VIEW"

        am force-stop de.telekom.epub >/dev/null 2>&1
        am force-stop com.android.htmlviewer >/dev/null 2>&1
        am start --activity-new-task --activity-clear-top -n com.android.htmlviewer/.HTMLViewerActivity -d "file://${HTML_VIEW}" >/dev/null 2>&1
        sleep 2

        # Frontbeleuchtung nach Launcher-Stopp erneut sicher auf 0 setzen
        settings put system screen_brightness_mode 0 2>/dev/null
        settings put system screen_brightness 0 2>/dev/null
        for bl in /sys/class/backlight/*/brightness; do
            [ -w "$bl" ] && echo 0 > "$bl" 2>/dev/null
        done

        # Full-Refresh über i.MX6 EPDC Framebuffer (GC16 Waveform) gegen Ghosting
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

# Wakelock wieder freigeben, damit der Tolino in den Deep-Sleep gehen kann
if [ -w /sys/power/wake_unlock ]; then
    echo "tolino_weather" > /sys/power/wake_unlock 2>/dev/null
fi
