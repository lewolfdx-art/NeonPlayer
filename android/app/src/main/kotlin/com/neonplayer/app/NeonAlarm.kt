package com.neonplayer.app

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

/**
 * Musical alarm clock. Uses the system "alarm clock" slot (the clock icon in
 * the status bar), which may wake the phone and open the app over the lock
 * screen. The choice survives a restart of the phone.
 */
object NeonAlarm {
    private const val PREFS = "neon_alarm"
    const val EXTRA = "neon_alarm"

    fun canSchedule(context: Context): Boolean {
        val am = context.getSystemService(AlarmManager::class.java)
        return Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms()
    }

    /** [atMillis] is the next ring; [daily] repeats every day at that time. */
    fun schedule(context: Context, atMillis: Long, daily: Boolean) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putLong("at", atMillis).putBoolean("daily", daily).apply()
        val am = context.getSystemService(AlarmManager::class.java)
        val info = AlarmManager.AlarmClockInfo(atMillis, openApp(context, 1))
        am.setAlarmClock(info, openApp(context, 0, ring = true))
    }

    fun cancel(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().clear().apply()
        context.getSystemService(AlarmManager::class.java).cancel(openApp(context, 0, ring = true))
    }

    /** After it rang: schedule tomorrow if daily, otherwise forget it. */
    fun rang(context: Context) {
        val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val at = p.getLong("at", 0)
        if (p.getBoolean("daily", false) && at > 0) {
            var next = at
            while (next <= System.currentTimeMillis()) next += 24L * 60 * 60 * 1000
            schedule(context, next, true)
        } else {
            p.edit().clear().apply()
        }
    }

    /** After a reboot alarms are lost: put it back. */
    fun restore(context: Context) {
        val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val at = p.getLong("at", 0)
        if (at == 0L || !canSchedule(context)) return
        if (at > System.currentTimeMillis()) schedule(context, at, p.getBoolean("daily", false)) else rang(context)
    }

    private fun openApp(context: Context, code: Int, ring: Boolean = false): PendingIntent {
        val i = Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        if (ring) i.putExtra(EXTRA, true)
        return PendingIntent.getActivity(context, code, i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }
}

class NeonBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED) NeonAlarm.restore(context)
    }
}
