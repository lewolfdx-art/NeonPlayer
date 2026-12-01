package com.neonplayer.app

import android.provider.MediaStore
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

// AudioServiceActivity keeps the Flutter engine shared with the background
// playback service, so music continues with the screen off.
class MainActivity : AudioServiceActivity() {

    private var channel: MethodChannel? = null

    /** The app was opened by the musical alarm and Dart hasn't asked yet. */
    private var alarmPending = false

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        handleAlarm(intent, appRunning = false)
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        handleAlarm(intent, appRunning = true)
    }

    /** Wakes the screen over the lock screen and tells the app to start the music. */
    private fun handleAlarm(intent: android.content.Intent?, appRunning: Boolean) {
        if (intent?.getBooleanExtra(NeonAlarm.EXTRA, false) != true) return
        intent.removeExtra(NeonAlarm.EXTRA)
        if (android.os.Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        }
        NeonAlarm.rang(this)
        if (appRunning && channel != null) channel?.invokeMethod("alarm", null) else alarmPending = true
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Asks Android which songs and pictures the phone has, so the user never
        // has to hunt for their music or photo folders.
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "neonplayer/media")
        channel!!.setMethodCallHandler { call, result ->
                when (call.method) {
                    "updateWidget" -> {
                        NeonWidget.update(this, call.argument<String>("title") ?: "NeonPlayer",
                            call.argument<String>("artist") ?: "", call.argument<Boolean>("playing") ?: false,
                            call.argument<String>("cover"))
                        result.success(null)
                    }
                    "scheduleAlarm" -> {
                        if (!NeonAlarm.canSchedule(this)) {
                            // Android 12+: the user allows "Alarms & reminders" once, in Settings.
                            startActivity(android.content.Intent(android.provider.Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM)
                                .setData(android.net.Uri.parse("package:$packageName")))
                            result.success("needs_permission")
                        } else {
                            NeonAlarm.schedule(this, call.argument<Number>("at")!!.toLong(), call.argument<Boolean>("daily") ?: false)
                            result.success("ok")
                        }
                    }
                    "cancelAlarm" -> {
                        NeonAlarm.cancel(this)
                        result.success(null)
                    }
                    "openUrl" -> {
                        try {
                            startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW,
                                android.net.Uri.parse(call.argument<String>("url") ?: "")))
                        } catch (_: Exception) {}
                        result.success(null)
                    }
                    "takeAlarm" -> {
                        result.success(alarmPending)
                        alarmPending = false
                    }
                    "audio" -> query(result, MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, MediaStore.Audio.Media.DATA, null)
                    "images" -> query(result, MediaStore.Images.Media.EXTERNAL_CONTENT_URI, MediaStore.Images.Media.DATA,
                        "${MediaStore.Images.Media.DATE_ADDED} DESC")
                    "saveRingtone" -> saveRingtone(
                        result,
                        call.argument<String>("path") ?: "",
                        call.argument<String>("title") ?: "NeonPlayer",
                        call.argument<String>("kind") ?: "ringtone",
                        call.argument<Boolean>("setDefault") ?: false,
                    )
                    "deleteFiles" -> deleteFiles(result, call.argument<List<String>>("paths") ?: emptyList())
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Copies the clip into the phone's Ringtones / Alarms / Notifications and,
     * if asked, makes it the default sound. Changing the default needs the
     * "modify system settings" permission; without it the settings screen
     * opens and "needs_permission" comes back (the clip is saved anyway).
     */
    private fun saveRingtone(result: MethodChannel.Result, path: String, title: String, kind: String, setDefault: Boolean) {
        try {
            val (dir, flag, type) = when (kind) {
                "alarm" -> Triple(android.os.Environment.DIRECTORY_ALARMS, MediaStore.Audio.Media.IS_ALARM, android.media.RingtoneManager.TYPE_ALARM)
                "notification" -> Triple(android.os.Environment.DIRECTORY_NOTIFICATIONS, MediaStore.Audio.Media.IS_NOTIFICATION, android.media.RingtoneManager.TYPE_NOTIFICATION)
                else -> Triple(android.os.Environment.DIRECTORY_RINGTONES, MediaStore.Audio.Media.IS_RINGTONE, android.media.RingtoneManager.TYPE_RINGTONE)
            }
            val values = android.content.ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, "$title.m4a")
                put(MediaStore.MediaColumns.TITLE, title)
                put(MediaStore.MediaColumns.MIME_TYPE, "audio/mp4")
                put(flag, true)
                put(MediaStore.Audio.Media.IS_MUSIC, false)
                if (android.os.Build.VERSION.SDK_INT >= 29) put(MediaStore.MediaColumns.RELATIVE_PATH, dir)
            }
            val uri: android.net.Uri
            if (android.os.Build.VERSION.SDK_INT >= 29) {
                uri = contentResolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values)!!
                contentResolver.openOutputStream(uri)!!.use { out -> java.io.File(path).inputStream().use { it.copyTo(out) } }
            } else {
                val folder = android.os.Environment.getExternalStoragePublicDirectory(dir).apply { mkdirs() }
                val dest = java.io.File(folder, "$title.m4a")
                java.io.File(path).copyTo(dest, overwrite = true)
                values.put(MediaStore.MediaColumns.DATA, dest.absolutePath)
                uri = contentResolver.insert(MediaStore.Audio.Media.getContentUriForPath(dest.absolutePath)!!, values)!!
            }
            if (!setDefault) return result.success("saved")
            if (!android.provider.Settings.System.canWrite(this)) {
                startActivity(android.content.Intent(android.provider.Settings.ACTION_MANAGE_WRITE_SETTINGS)
                    .setData(android.net.Uri.parse("package:$packageName")))
                return result.success("needs_permission")
            }
            android.media.RingtoneManager.setActualDefaultRingtoneUri(this, type, uri)
            result.success("default")
        } catch (e: Exception) {
            result.success("error:${e.message}")
        }
    }

    private var pendingDelete: MethodChannel.Result? = null

    /**
     * Deletes music files for good. Android 11+ shows its own "Allow NeonPlayer
     * to delete these?" dialog; the answer comes back in onActivityResult.
     */
    private fun deleteFiles(result: MethodChannel.Result, paths: List<String>) {
        try {
            val uris = ArrayList<android.net.Uri>()
            for (p in paths) {
                contentResolver.query(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, arrayOf(MediaStore.Audio.Media._ID),
                    "${MediaStore.Audio.Media.DATA}=?", arrayOf(p), null)?.use { c ->
                    if (c.moveToFirst()) uris.add(android.content.ContentUris.withAppendedId(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, c.getLong(0)))
                }
            }
            if (uris.isEmpty()) return result.success(false)
            if (android.os.Build.VERSION.SDK_INT >= 30) {
                pendingDelete = result
                val req = MediaStore.createDeleteRequest(contentResolver, uris)
                startIntentSenderForResult(req.intentSender, DELETE_REQUEST, null, 0, 0, 0)
            } else {
                for (u in uris) contentResolver.delete(u, null, null)
                result.success(true)
            }
        } catch (e: Exception) {
            result.success(false)
        }
    }

    @Deprecated("Needed for the system delete dialog result")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == DELETE_REQUEST) {
            pendingDelete?.success(resultCode == RESULT_OK)
            pendingDelete = null
        }
    }

    companion object {
        private const val DELETE_REQUEST = 4711
    }

    /** File paths of every item in [uri]; an empty list if the permission is missing. */
    private fun query(result: MethodChannel.Result, uri: android.net.Uri, column: String, order: String?) {
        thread {
            val paths = ArrayList<String>()
            try {
                contentResolver.query(uri, arrayOf(column), null, null, order)?.use { c ->
                    val i = c.getColumnIndexOrThrow(column)
                    while (c.moveToNext()) c.getString(i)?.let { paths.add(it) }
                }
            } catch (_: Exception) {
                // No permission yet, or the media database is busy: Dart falls back to walking folders.
            }
            runOnUiThread { result.success(paths) }
        }
    }
}
