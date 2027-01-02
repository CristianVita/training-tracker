package com.aikido.phone

import android.Manifest
import android.app.Activity
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.CalendarContract.Attendees
import android.provider.CalendarContract.Events
import android.provider.CalendarContract.Instances
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import io.flutter.plugin.common.PluginRegistry

private const val PERMISSION_REQUEST = 4201
private const val CREATE_REQUEST = 4202
private const val READ_WRITE = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION

/** Calendar reading and the automatic backup file, ported from the Kotlin app, and the alarms. */
class PhonePlugin :
    FlutterPlugin,
    MethodCallHandler,
    ActivityAware,
    PluginRegistry.ActivityResultListener,
    PluginRegistry.RequestPermissionsResultListener {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private var activity: ActivityPluginBinding? = null
    private var permissionResult: Result? = null
    private var createResult: Result? = null

    /** Set by [AlarmReceiver] on the engine it starts. */
    internal var onAlarmDone: (() -> Unit)? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "phone")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding
        binding.addActivityResultListener(this)
        binding.addRequestPermissionsResultListener(this)
    }

    override fun onDetachedFromActivity() {
        activity?.removeActivityResultListener(this)
        activity?.removeRequestPermissionsResultListener(this)
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onMethodCall(call: MethodCall, result: Result) {
        try {
            when (call.method) {
                "hasCalendarPermission" -> result.success(hasCalendarPermission())
                "requestCalendarPermission" -> requestCalendarPermission(result)
                "calendarEvents" -> result.success(
                    events(call.argument<Number>("from")!!.toLong(), call.argument<Number>("to")!!.toLong()),
                )
                "createBackupFile" -> createBackupFile(call.argument("name")!!, result)
                "writeFile" -> {
                    context.contentResolver.openOutputStream(Uri.parse(call.argument("uri")!!), "wt")!!
                        .bufferedWriter()
                        .use { it.write(call.argument<String>("text")!!) }
                    result.success(null)
                }
                "releaseFile" -> {
                    runCatching {
                        context.contentResolver.releasePersistableUriPermission(
                            Uri.parse(call.argument("uri")!!),
                            READ_WRITE,
                        )
                    }
                    result.success(null)
                }
                "setAlarm" -> {
                    Alarms.set(
                        context,
                        call.argument<Int>("id")!!,
                        call.argument<Number>("at")!!.toLong(),
                        call.argument("library")!!,
                        call.argument("function")!!,
                    )
                    result.success(null)
                }
                "cancelAlarm" -> {
                    Alarms.cancel(context, call.argument<Int>("id")!!)
                    result.success(null)
                }
                "alarmDone" -> {
                    result.success(null)
                    onAlarmDone?.invoke()
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("failed", e.message, null)
        }
    }

    private fun hasCalendarPermission(): Boolean =
        context.checkSelfPermission(Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED

    private fun requestCalendarPermission(result: Result) {
        val current = activity?.activity
        when {
            hasCalendarPermission() -> result.success(true)
            current == null || permissionResult != null -> result.success(false)
            else -> {
                permissionResult = result
                current.requestPermissions(arrayOf(Manifest.permission.READ_CALENDAR), PERMISSION_REQUEST)
            }
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray): Boolean {
        if (requestCode != PERMISSION_REQUEST) return false
        permissionResult?.success(hasCalendarPermission())
        permissionResult = null
        return true
    }

    /** Timed events between [from] and [to]; all-day, cancelled and declined events are left out. */
    private fun events(from: Long, to: Long): List<Map<String, Any?>> {
        if (!hasCalendarPermission()) return emptyList()
        val uri = Instances.CONTENT_URI.buildUpon().also {
            ContentUris.appendId(it, from)
            ContentUris.appendId(it, to)
        }.build()
        val selection = "${Instances.ALL_DAY} = 0" +
            " AND (${Instances.STATUS} IS NULL OR ${Instances.STATUS} != ${Events.STATUS_CANCELED})" +
            " AND (${Instances.SELF_ATTENDEE_STATUS} IS NULL" +
            " OR ${Instances.SELF_ATTENDEE_STATUS} != ${Attendees.ATTENDEE_STATUS_DECLINED})"
        val projection = arrayOf(Instances.TITLE, Instances.BEGIN, Instances.END)
        return context.contentResolver.query(uri, projection, selection, null, null)?.use { cursor ->
            buildList {
                while (cursor.moveToNext()) {
                    add(mapOf("title" to cursor.getString(0), "start" to cursor.getLong(1), "end" to cursor.getLong(2)))
                }
            }
        }.orEmpty()
    }

    private fun createBackupFile(name: String, result: Result) {
        val current = activity?.activity
        if (current == null || createResult != null) {
            result.success(null)
            return
        }
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("application/json")
            .putExtra(Intent.EXTRA_TITLE, name)
        current.startActivityForResult(intent, CREATE_REQUEST)
        createResult = result
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != CREATE_REQUEST) return false
        val result = createResult ?: return true
        createResult = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return true
        }
        try {
            context.contentResolver.takePersistableUriPermission(uri, READ_WRITE)
            result.success(uri.toString())
        } catch (e: SecurityException) {
            result.error("not_persistable", e.message, null)
        }
        return true
    }
}
