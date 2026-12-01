package com.neonplayer.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.view.KeyEvent
import android.widget.RemoteViews
import com.ryanheise.audioservice.MediaButtonReceiver

/**
 * Home-screen widget: cover, title, artist and ⏮ ⏯ ⏭. The buttons send the
 * same "media button" a Bluetooth headset sends, so they work while the music
 * plays in the background; tapping the rest opens the app.
 */
class NeonWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, views(context))
    }

    companion object {
        private const val PREFS = "neon_widget"

        /** Called from the app whenever the song or play/pause changes. */
        fun update(context: Context, title: String, artist: String, playing: Boolean, cover: String?) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString("title", title).putString("artist", artist)
                .putBoolean("playing", playing).putString("cover", cover).apply()
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, NeonWidget::class.java))
            if (ids.isNotEmpty()) manager.updateAppWidget(ids, views(context))
        }

        private fun views(context: Context): RemoteViews {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val v = RemoteViews(context.packageName, R.layout.neon_widget)
            v.setTextViewText(R.id.widget_title, prefs.getString("title", "NeonPlayer"))
            v.setTextViewText(R.id.widget_artist, prefs.getString("artist", "Toca para abrir"))
            v.setImageViewResource(R.id.widget_play, if (prefs.getBoolean("playing", false)) R.drawable.ic_w_pause else R.drawable.ic_w_play)
            val cover = prefs.getString("cover", null)
            val bmp = cover?.let {
                // Small copy: widgets have a tight memory limit.
                val o = BitmapFactory.Options().apply { inSampleSize = 4 }
                try { BitmapFactory.decodeFile(it, o) } catch (_: Exception) { null }
            }
            if (bmp != null) v.setImageViewBitmap(R.id.widget_cover, bmp) else v.setImageViewResource(R.id.widget_cover, R.mipmap.ic_launcher)

            val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            v.setOnClickPendingIntent(R.id.widget_root, open)
            v.setOnClickPendingIntent(R.id.widget_prev, button(context, KeyEvent.KEYCODE_MEDIA_PREVIOUS))
            v.setOnClickPendingIntent(R.id.widget_play, button(context, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE))
            v.setOnClickPendingIntent(R.id.widget_next, button(context, KeyEvent.KEYCODE_MEDIA_NEXT))
            return v
        }

        private fun button(context: Context, key: Int): PendingIntent {
            val i = Intent(Intent.ACTION_MEDIA_BUTTON)
                .setComponent(ComponentName(context, MediaButtonReceiver::class.java))
                .putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_DOWN, key))
            return PendingIntent.getBroadcast(context, key, i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        }
    }
}
