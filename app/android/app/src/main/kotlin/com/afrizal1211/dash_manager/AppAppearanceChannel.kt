package com.afrizal1211.dash_manager

import android.content.Context
import android.os.Build

/** Read-only system dynamic colors for the Flutter application theme. */
object AppAppearanceChannel {
    fun palette(context: Context): Map<String, Int>? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return null
        return mapOf(
            "lightPrimary" to context.getColor(android.R.color.system_accent1_600),
            "darkPrimary" to context.getColor(android.R.color.system_accent1_200),
            "lightSecondary" to context.getColor(android.R.color.system_accent2_600),
            "darkSecondary" to context.getColor(android.R.color.system_accent2_200),
        )
    }
}
