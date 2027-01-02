package com.aikido.phone

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor.DartEntrypoint

private const val TAG = "PhoneAlarms"
private const val EXTRA_ID = "id"

/** Android allows a broadcast about ten seconds of work; past this, it is closed anyway. */
private const val TIME_LIMIT_MILLIS = 9_000L

/**
 * One-shot alarms that run a Dart function. The work starts in the receiver itself: handed to a job,
 * as android_alarm_manager_plus does, it waits until the phone leaves Doze.
 *
 * Each alarm is remembered until it rings, so it can be armed again after a restart or an update.
 * The function is kept by name, which, unlike a callback handle, survives a new build.
 */
internal object Alarms {
    private fun prefs(context: Context) = context.getSharedPreferences("phone_alarms", Context.MODE_PRIVATE)

    /** Replaces the alarm with the same [id]. */
    fun set(context: Context, id: Int, at: Long, library: String, function: String) {
        prefs(context).edit().putString(id.toString(), "$at\n$library\n$function").apply()
        arm(context, id, at)
    }

    fun cancel(context: Context, id: Int) {
        prefs(context).edit().remove(id.toString()).apply()
        context.getSystemService(AlarmManager::class.java).cancel(intent(context, id))
    }

    fun rearm(context: Context) {
        for ((key, value) in prefs(context).all) {
            arm(context, key.toInt(), (value as String).substringBefore('\n').toLong())
        }
    }

    /** The library and function of a ringing alarm, which is then forgotten. */
    fun take(context: Context, id: Int): Pair<String, String>? {
        val value = prefs(context).getString(id.toString(), null) ?: return null
        prefs(context).edit().remove(id.toString()).apply()
        val (_, library, function) = value.split('\n')
        return library to function
    }

    private fun arm(context: Context, id: Int, at: Long) {
        context.getSystemService(AlarmManager::class.java)
            .setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent(context, id))
    }

    private fun intent(context: Context, id: Int): PendingIntent = PendingIntent.getBroadcast(
        context,
        id,
        Intent(context, AlarmReceiver::class.java).putExtra(EXTRA_ID, id),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
}

/** Runs the alarm's Dart function in an engine of its own, until it calls alarmDone. */
class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getIntExtra(EXTRA_ID, -1)
        val (library, function) = Alarms.take(context, id) ?: return

        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(context.applicationContext)
        loader.ensureInitializationComplete(context.applicationContext, null)
        val engine = FlutterEngine(context.applicationContext)

        val pending = goAsync()
        val handler = Handler(Looper.getMainLooper())
        var finished = false
        val finish = Runnable {
            if (!finished) {
                finished = true
                pending.finish()
                engine.destroy()
            }
        }
        // Posted, so the engine isn't destroyed while it is still delivering the call.
        (engine.plugins.get(PhonePlugin::class.java) as PhonePlugin).onAlarmDone = { handler.post(finish) }
        handler.postDelayed({
            if (!finished) Log.w(TAG, "Alarm $id did not finish in time")
            finish.run()
        }, TIME_LIMIT_MILLIS)

        engine.dartExecutor.executeDartEntrypoint(
            DartEntrypoint(loader.findAppBundlePath(), library, function),
            listOf(id.toString()),
        )
    }
}

/** A restart or an update drops the armed alarms. */
class RearmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED || intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            Alarms.rearm(context)
        }
    }
}
