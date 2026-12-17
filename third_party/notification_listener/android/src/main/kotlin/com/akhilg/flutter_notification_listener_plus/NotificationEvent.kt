package com.akhilg.flutter_notification_listener_plus

import android.app.Notification
import android.content.Context
import android.graphics.Bitmap
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle
import android.service.notification.StatusBarNotification
import android.util.Log
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.TextView
import androidx.annotation.RequiresApi
import com.akhilg.flutter_notification_listener_plus.Utils.Companion.toBitmap
import java.io.ByteArrayOutputStream

class NotificationEvent(context: Context, sbn: StatusBarNotification) {

    var mSbn = sbn

    var data: Map<String, Any?> = fromSbn(context, sbn)

    val uid: String
        get() = data[NOTIFICATION_UNIQUE_ID] as String

    companion object {
        private const val NOTIFICATION_PACKAGE_NAME = "package_name"
        private const val NOTIFICATION_TIMESTAMP = "timestamp"
        private const val NOTIFICATION_ID = "id"
        private const val NOTIFICATION_UID = "uid"
        private const val NOTIFICATION_CHANNEL_ID = "channelId"
        private const val NOTIFICATION_ACTIONS = "actions"
        private const val NOTIFICATION_CAN_TAP = "canTap"
        private const val NOTIFICATION_KEY = "key"
        private const val NOTIFICATION_UNIQUE_ID = "_id"
        private const val NOTIFICATION_FLAGS = "flags"
        private const val NOTIFICATION_IS_GROUP = "isGroup"
        private const val NOTIFICATION_CUSTOM_VIEW_TEXTS = "customViewTexts"
        private const val NOTIFICATION_TITLE_KEY = "title"
        private const val NOTIFICATION_TEXT_KEY = "text"
        private const val TAG = "NotificationEvent"

        fun genKey(vararg items: Any?): String {
            return Utils.md5(items.joinToString(separator="-"){ "$it" }).slice(IntRange(0, 12))
        }

        // https://developer.android.com/guide/topics/ui/notifiers/notifications
        // extra more fields from docs
        fun fromSbn(context: Context, sbn: StatusBarNotification): Map<String, Any?> {
            // val map = HashMap<String, Any?>()

            // Retrieve extra object from notification to extract payload.
            val notify = sbn.notification

            val map = turnExtraToMap(context, notify?.extras)

            // add 3 sbn fields
            map[NOTIFICATION_TIMESTAMP] = sbn.postTime
            map[NOTIFICATION_PACKAGE_NAME] =  sbn.packageName
            map[NOTIFICATION_ID] = sbn.id


            map[NOTIFICATION_FLAGS] = notify.flags
            map[NOTIFICATION_IS_GROUP] = (notify.flags and Notification.FLAG_GROUP_SUMMARY) != 0

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                map[NOTIFICATION_UID] = sbn.uid
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                map[NOTIFICATION_CHANNEL_ID] = notify.channelId
            }

            // generate the unique id
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT_WATCH) {
                map[NOTIFICATION_KEY] = sbn.key
                map[NOTIFICATION_UNIQUE_ID] = genKey(sbn.key)
            } else {
                map[NOTIFICATION_UNIQUE_ID] = genKey(
                    map[NOTIFICATION_PACKAGE_NAME],
                    map[NOTIFICATION_CHANNEL_ID],
                    map[NOTIFICATION_ID]
                )
            }

            map[NOTIFICATION_CAN_TAP] = notify.contentIntent != null

            map[NOTIFICATION_ACTIONS] = getActions(context, notify)

            // Some apps (e.g. Paytm for Business) render the notification body with a
            // custom RemoteViews layout and leave EXTRA_TEXT empty, so the visible text
            // never shows up in `extras`. Pull the strings out of the custom views too.
            val customTexts = getCustomViewTexts(context, notify, map)
            if (customTexts.isNotEmpty()) {
                map[NOTIFICATION_CUSTOM_VIEW_TEXTS] = customTexts
                if ((map[NOTIFICATION_TEXT_KEY] as? String).isNullOrBlank()) {
                    map[NOTIFICATION_TEXT_KEY] = customTexts.joinToString(" ")
                }
            }

            return map
        }

        // Inflate the notification's custom content views (if any) with the public
        // RemoteViews.apply() API and collect the text of every TextView, in layout
        // order, de-duplicated and without the title (which is already in `title`).
        @Suppress("DEPRECATION")
        private fun getCustomViewTexts(
            context: Context,
            n: Notification?,
            map: Map<String, Any?>
        ): List<String> {
            if (n == null) return emptyList()

            val hasText = !(map[NOTIFICATION_TEXT_KEY] as? String).isNullOrBlank()
            // Below N the system always fills contentView, even for plain notifications;
            // only pay the inflation cost there when the standard text is missing.
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N && hasText) return emptyList()

            val views = listOfNotNull(n.contentView, n.bigContentView, n.headsUpContentView)
            if (views.isEmpty()) return emptyList()

            val title = (map[NOTIFICATION_TITLE_KEY] as? String)?.trim()
            val out = LinkedHashSet<String>()
            for (rv in views) {
                try {
                    val view = rv.apply(context, FrameLayout(context))
                    collectTexts(view, out)
                } catch (e: Throwable) {
                    // Foreign package resources can fail to inflate; never let that
                    // break delivery of the rest of the notification.
                    Log.w(TAG, "custom view text extraction failed: $e")
                }
            }
            if (title != null) out.remove(title)
            return out.toList()
        }

        private fun collectTexts(v: View, out: MutableSet<String>) {
            if (v is TextView) {
                val t = v.text?.toString()?.trim()
                if (!t.isNullOrEmpty()) out.add(t)
            }
            if (v is ViewGroup) {
                for (i in 0 until v.childCount) collectTexts(v.getChildAt(i), out)
            }
        }

        private val EXTRA_KEYS_WHITE_LIST = arrayOf(
            Notification.EXTRA_TITLE,
            Notification.EXTRA_TEXT,
            Notification.EXTRA_SUB_TEXT,
            Notification.EXTRA_SUMMARY_TEXT,
            Notification.EXTRA_TEXT_LINES,
            Notification.EXTRA_BIG_TEXT,
            Notification.EXTRA_INFO_TEXT,
            Notification.EXTRA_SHOW_WHEN,
            Notification.EXTRA_LARGE_ICON
            // Notification.EXTRA_LARGE_ICON_BIG
        )

        private fun turnExtraToMap(context: Context, extras: Bundle?): HashMap<String, Any?> {
            val map = HashMap<String, Any?>()
            if (extras == null) return map
            val ks: Set<String> = extras.keySet()
            val iterator = ks.iterator()
            while (iterator.hasNext()) {
                val key = iterator.next()
                if (!EXTRA_KEYS_WHITE_LIST.contains(key)) continue

                val bits = key.split(".")
                val nKey = bits[bits.size - 1]

                map[nKey] = marshalled(context, extras.get(key))
            }
            return map
        }

        private fun marshalled(context: Context, v: Any?): Any? {
            return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                when (v) {
                    is Icon -> {
                        convertIconToByteArray(context, v)
                    }
                    else -> internalMarshalled(context, v)
                }
            } else {
                internalMarshalled(context, v)
            }
        }

        private fun internalMarshalled(context: Context, v: Any?): Any? {
            return when (v) {
                is CharSequence -> v.toString()
                is Array<*> -> v.map { marshalled(context, it) }
                is Bitmap -> convertBitmapToByteArray(v)
                // TODO: turn other types which cause exception
                else -> v
            }
        }

        @RequiresApi(Build.VERSION_CODES.M)
        private fun convertIconToByteArray(context: Context, icon: Icon): ByteArray? {
            // loadDrawable can return null on some devices/icons; guard against NPE.
            val drawable = icon.loadDrawable(context) ?: return null
            return convertBitmapToByteArray(drawable.toBitmap())
        }

        private fun convertBitmapToByteArray(bitmap: Bitmap): ByteArray {
            val stream = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)
            return stream.toByteArray()
        }

        private fun getActions(context: Context, n: Notification?): List<*>? {
            if (n?.actions == null) return null
            var items: List<Map<String, Any>?> = mutableListOf()
            n.actions.forEachIndexed { idx, act ->
                val map = HashMap<String, Any>()
                map["id"] = idx
                map["title"] = act.title.toString()
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    map["semantic"] = act.semanticAction
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT_WATCH) {
                    var ins: List<Map<String, Any>?> = mutableListOf()
                    if (act.remoteInputs != null) {
                        act.remoteInputs.forEach {
                            val input = HashMap<String, Any>()
                            input["label"] = it.label?.toString() ?: ""
                            input["key"] = it.resultKey
                            // input["choices"] = it.choices
                            ins = ins + input
                        }
                    }
                    map["inputs"] = ins

                    // val iterator = act.extras.keySet().iterator()
                    // while (iterator.hasNext()) {
                    //     val key = iterator.next()
                    //     Log.d("=====>", "action extra key: $key, value: ${act.extras.get(key)}")
                    // }
                }
                items = items.plus(map)
            }
            return items
        }
    }

}
