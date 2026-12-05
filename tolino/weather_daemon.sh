#!/system/bin/sh
# Hintergrund-Daemon für stündliche E-Ink-Aktualisierung mit Deep-Sleep-Support

WORK_DIR="/data/local/weather"
UPDATER="$WORK_DIR/update_weather.sh"
PID_FILE="$WORK_DIR/daemon.pid"
INTERVAL=3600

echo $$ > "$PID_FILE"

while true; do
    "$UPDATER"

    if [ -r /sys/class/rtc/rtc0/since_epoch ]; then
        TARGET_EPOCH=$(( $(cat /sys/class/rtc/rtc0/since_epoch) + INTERVAL ))
        while [ "$(cat /sys/class/rtc/rtc0/since_epoch)" -lt "$TARGET_EPOCH" ]; do
            sleep 60
        done
    else
        sleep "$INTERVAL"
    fi
done
