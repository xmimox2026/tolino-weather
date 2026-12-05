import java.lang.reflect.Constructor;
import java.lang.reflect.Method;

/**
 * Fire-and-forget Android 4.4.2 AlarmManager RTC_WAKEUP helper for app_process.
 *
 * Usage: app_process /system/bin AlarmSet <seconds>
 * Schedules an exact RTC_WAKEUP broadcast alarm via IAlarmManager.set() and exits 0.
 */
public class AlarmSet {
    private static final String ACTION = "de.tolino.weather.ALARM_WAKEUP";
    private static final int INTENT_SENDER_BROADCAST = 1;
    private static final int FLAG_UPDATE_CURRENT = 0x08000000;
    private static final int RTC_WAKEUP = 0;

    private static Method findMethod(Class<?> cls, String name, int paramCount) throws NoSuchMethodException {
        for (Method m : cls.getMethods()) {
            if (m.getName().equals(name) && m.getParameterTypes().length == paramCount) {
                return m;
            }
        }
        throw new NoSuchMethodException(cls.getName() + "." + name + "/" + paramCount);
    }

    public static void main(String[] args) {
        if (args.length < 1) {
            System.err.println("usage: AlarmSet <seconds>");
            System.exit(1);
        }

        long delaySec = 0;
        try {
            delaySec = Long.parseLong(args[0]);
        } catch (NumberFormatException e) {
            System.err.println("invalid seconds: " + args[0]);
            System.exit(1);
        }
        if (delaySec <= 0) {
            System.err.println("seconds must be > 0");
            System.exit(1);
        }

        try {
            Class<?> amnClass = Class.forName("android.app.ActivityManagerNative");
            Object am = amnClass.getMethod("getDefault").invoke(null);

            Class<?> smClass = Class.forName("android.os.ServiceManager");
            Object alarmBinder = smClass.getMethod("getService", String.class).invoke(null, "alarm");
            if (alarmBinder == null) {
                throw new IllegalStateException("ServiceManager.getService(\"alarm\") returned null");
            }

            Class<?> iamStubClass = Class.forName("android.app.IAlarmManager$Stub");
            Class<?> iBinderClass = Class.forName("android.os.IBinder");
            Object alarmMgr = iamStubClass.getMethod("asInterface", iBinderClass).invoke(null, alarmBinder);

            Class<?> intentClass = Class.forName("android.content.Intent");
            Object broadcastIntent = intentClass.getConstructor(String.class).newInstance(ACTION);
            Object intentsArray = java.lang.reflect.Array.newInstance(intentClass, 1);
            java.lang.reflect.Array.set(intentsArray, 0, broadcastIntent);

            Method getSenderMethod = findMethod(am.getClass(), "getIntentSender", 10);
            Object sender = getSenderMethod.invoke(
                    am,
                    Integer.valueOf(INTENT_SENDER_BROADCAST),
                    "android",
                    null,
                    null,
                    Integer.valueOf(0),
                    intentsArray,
                    null,
                    Integer.valueOf(FLAG_UPDATE_CURRENT),
                    null,
                    Integer.valueOf(0)
            );

            Class<?> piClass = Class.forName("android.app.PendingIntent");
            Class<?> iSenderClass = Class.forName("android.content.IIntentSender");
            Constructor<?> piCtor = piClass.getDeclaredConstructor(iSenderClass);
            piCtor.setAccessible(true);
            Object pendingIntent = piCtor.newInstance(sender);

            long triggerAt = System.currentTimeMillis() + delaySec * 1000L;
            Method setMethod = findMethod(alarmMgr.getClass(), "set", 6);
            setMethod.invoke(
                    alarmMgr,
                    Integer.valueOf(RTC_WAKEUP),
                    Long.valueOf(triggerAt),
                    Long.valueOf(0L),
                    Long.valueOf(0L),
                    pendingIntent,
                    null
            );
        } catch (Throwable t) {
            t.printStackTrace(System.err);
            System.exit(1);
        }

        System.exit(0);
    }
}
