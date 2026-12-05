#!/system/bin/sh
# Hintergrund-Daemon für stündliche Deep-Sleep-E-Ink-Aktualisierung
# Nutzt Androids AlarmManager (AlarmSet) für RTC_WAKEUP und hält 01:00-04:00 Nachtruhe.

WORK_DIR="/data/local/weather"
UPDATER="$WORK_DIR/update_weather.sh"
ALARM_JAR="$WORK_DIR/alarm_set.jar"
PID_FILE="$WORK_DIR/daemon.pid"
LOG_FILE="$WORK_DIR/weather.log"
INTERVAL=3600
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

calc_sleep_sec() {
    CUR_H=$(date '+%H')
    CUR_M=$(date '+%M')
    CUR_S=$(date '+%S')
    CUR_H=${CUR_H#0}
    CUR_M=${CUR_M#0}
    CUR_S=${CUR_S#0}
    CUR_SOD=$((CUR_H * 3600 + CUR_M * 60 + CUR_S))
    NEXT_SOD=$(((CUR_SOD + INTERVAL) % 86400))
    NEXT_H=$((NEXT_SOD / 3600))
    if [ "$NEXT_H" -ge 1 ] && [ "$NEXT_H" -lt 4 ]; then
        # Nachtruhe 01:00-04:00 (Lokalzeit): direkt bis 04:00:00 durchschlafen
        echo $((INTERVAL + 14400 - NEXT_SOD))
    else
        echo "$INTERVAL"
    fi
}

trap 'unlock_wake; log "Daemon beendet (PID=$$)."; exit 0' INT TERM

echo $$ > "$PID_FILE"

PREV_EPOCH=""
PREV_UPTIME_INT=""

log "Daemon gestartet (PID=$$, INTERVAL=${INTERVAL}s, Nachtruhe=01:00-04:00)"

while true; do
    lock_wake

    NOW_EPOCH=$(get_epoch)
    NOW_UPTIME=$(get_uptime)
    NOW_UPTIME_INT="${NOW_UPTIME%%.*}"

    if [ -n "$PREV_EPOCH" ]; then
        DELTA_EPOCH=$((NOW_EPOCH - PREV_EPOCH))
        DELTA_UPTIME=$((NOW_UPTIME_INT - PREV_UPTIME_INT))
        SUSP=$(dmesg | grep 'suspend_period_time' | busybox tail -n 1 | busybox sed 's/.*\(suspend_period_time.*\)/\1/')
        if [ -n "$SUSP" ]; then
            log "Wakeup: epoch=${NOW_EPOCH} (delta=+${DELTA_EPOCH}s) uptime=${NOW_UPTIME}s (delta=+${DELTA_UPTIME}s) | ${SUSP}"
        else
            log "Wakeup: epoch=${NOW_EPOCH} (delta=+${DELTA_EPOCH}s) uptime=${NOW_UPTIME}s (delta=+${DELTA_UPTIME}s)"
        fi
    else
        log "Start-Zyklus: epoch=${NOW_EPOCH} uptime=${NOW_UPTIME}s"
    fi

    "$UPDATER"

    SLEEP_EPOCH=$(get_epoch)
    SLEEP_UPTIME=$(get_uptime)
    PREV_EPOCH="$SLEEP_EPOCH"
    PREV_UPTIME_INT="${SLEEP_UPTIME%%.*}"

    SLEEP_SEC=$(calc_sleep_sec)
    TARGET_EPOCH=$((SLEEP_EPOCH + SLEEP_SEC))
    ALARM_DELAY=$((SLEEP_SEC + 1))

    ANDROID_DATA=/data CLASSPATH="$ALARM_JAR" app_process /system/bin AlarmSet "$ALARM_DELAY" >> "$LOG_FILE" 2>&1
    RC=$?
    if [ "$RC" -eq 0 ]; then
        log "Sleep: epoch=${SLEEP_EPOCH} uptime=${SLEEP_UPTIME}s -> AlarmSet +${ALARM_DELAY}s (target=${TARGET_EPOCH}, sleep=${SLEEP_SEC}s)"
    else
        log "WARNUNG: AlarmSet fehlgeschlagen (RC=${RC}), schlafe ohne AlarmManager (target=${TARGET_EPOCH}, sleep=${SLEEP_SEC}s)"
    fi

    unlock_wake

    if [ -r /sys/class/rtc/rtc0/since_epoch ]; then
        while [ "$(cat /sys/class/rtc/rtc0/since_epoch)" -lt "$TARGET_EPOCH" ]; do
            busybox usleep 250000 2>/dev/null || sleep 1
        done
    else
        sleep "$SLEEP_SEC"
    fi

    # Sofort nach dem Aufwachen aus dem Deep-Sleep Wakelock sichern, bevor Android wieder suspendet
    echo "$WAKELOCK_NAME" > /sys/power/wake_lock 2>/dev/null
done
