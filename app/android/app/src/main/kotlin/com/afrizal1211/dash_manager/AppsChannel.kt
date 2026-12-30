package com.afrizal1211.dash_manager

import android.content.Context
import android.content.pm.PackageManager

/** Installed-app list for the Per-App profile picker. */
object AppsChannel {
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
