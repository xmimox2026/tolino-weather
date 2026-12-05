#!/system/bin/sh
# Hintergrund-Daemon für Deep-Sleep-E-Ink-Aktualisierung per RTC-Wakealarm (2-Minuten-Test)

WORK_DIR="/data/local/weather"
UPDATER="$WORK_DIR/update_weather.sh"
PID_FILE="$WORK_DIR/daemon.pid"
LOG_FILE="$WORK_DIR/weather.log"
INTERVAL=120
WAKELOCK_NAME="tolino_weather_daemon"

get_epoch() {
    if [ -r /sys/class/rtc/rtc0/since_epoch ]; then
        cat /sys/class/rtc/rtc0/since_epoch
    else
        date +%s
    fi
}

get_uptime() {
    read up _ < /proc/uptime
    echo "$up"
}

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') [daemon] $1" >> "$LOG_FILE"
}

lock_wake() {
    if [ -w /sys/power/wake_lock ]; then
        echo "$WAKELOCK_NAME" > /sys/power/wake_lock 2>/dev/null
    fi
}

unlock_wake() {
    if [ -w /sys/power/wake_unlock ]; then
        echo "$WAKELOCK_NAME" > /sys/power/wake_unlock 2>/dev/null
    fi
}

trap 'unlock_wake; log "Daemon beendet (PID=$$)."; exit 0' INT TERM

echo $$ > "$PID_FILE"

PREV_EPOCH=""
PREV_UPTIME_INT=""

log "Daemon gestartet (PID=$$, INTERVAL=${INTERVAL}s)"

while true; do
    lock_wake

    NOW_EPOCH=$(get_epoch)
    NOW_UPTIME=$(get_uptime)
    NOW_UPTIME_INT="${NOW_UPTIME%%.*}"

    if [ -n "$PREV_EPOCH" ]; then
        DELTA_EPOCH=$((NOW_EPOCH - PREV_EPOCH))
        DELTA_UPTIME=$((NOW_UPTIME_INT - PREV_UPTIME_INT))
        log "Wakeup: epoch=${NOW_EPOCH} (delta=+${DELTA_EPOCH}s) uptime=${NOW_UPTIME}s (delta=+${DELTA_UPTIME}s)"
    else
        log "Start-Zyklus: epoch=${NOW_EPOCH} uptime=${NOW_UPTIME}s"
    fi

    "$UPDATER"

    SLEEP_EPOCH=$(get_epoch)
    SLEEP_UPTIME=$(get_uptime)
    PREV_EPOCH="$SLEEP_EPOCH"
    PREV_UPTIME_INT="${SLEEP_UPTIME%%.*}"
    TARGET_EPOCH=$((SLEEP_EPOCH + INTERVAL))

    if [ -w /sys/class/rtc/rtc0/wakealarm ]; then
        echo 0 > /sys/class/rtc/rtc0/wakealarm
        echo "$TARGET_EPOCH" > /sys/class/rtc/rtc0/wakealarm
        ARMED=$(cat /sys/class/rtc/rtc0/wakealarm 2>/dev/null)
        log "Sleep: epoch=${SLEEP_EPOCH} uptime=${SLEEP_UPTIME}s -> RTC wakealarm=${ARMED} (target=${TARGET_EPOCH}, +${INTERVAL}s)"
    else
        log "WARNUNG: /sys/class/rtc/rtc0/wakealarm nicht beschreibbar (epoch=${SLEEP_EPOCH} uptime=${SLEEP_UPTIME}s)"
    fi

    unlock_wake

    if [ -r /sys/class/rtc/rtc0/since_epoch ]; then
        while [ "$(cat /sys/class/rtc/rtc0/since_epoch)" -lt "$TARGET_EPOCH" ]; do
            busybox usleep 500000 2>/dev/null || sleep 1
        done
    else
        sleep "$INTERVAL"
    fi
done
