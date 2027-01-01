package com.afrizal1211.dash_manager

import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import java.io.ByteArrayOutputStream

/** Installed-app list for the Per-App profile picker. */
object AppsChannel {
    fun identity(context: Context, packageName: String): Map<String, Any>? {
        val manager = context.packageManager
        val info = try {
            manager.getApplicationInfo(packageName, 0)
        } catch (_: PackageManager.NameNotFoundException) {
            return null
        }
        val bitmap = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
        val icon = try {
            val drawable = info.loadIcon(manager)
            drawable.setBounds(0, 0, bitmap.width, bitmap.height)
            drawable.draw(Canvas(bitmap))
            ByteArrayOutputStream().use { stream ->
                bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)
                stream.toByteArray()
            }
        } finally {
            bitmap.recycle()
        }
        return mapOf(
            "label" to info.loadLabel(manager).toString(),
            "icon" to icon,
        )
    }

    fun list(context: Context): List<Map<String, String>> {
        val manager = context.packageManager
        return manager
            .getInstalledApplications(PackageManager.GET_META_DATA)
            .map { info ->
                mapOf(
                    "package" to info.packageName,
                    "label" to info.loadLabel(manager).toString(),
                )
            }
            .sortedBy { it["label"]?.lowercase() ?: "" }
    }
}
