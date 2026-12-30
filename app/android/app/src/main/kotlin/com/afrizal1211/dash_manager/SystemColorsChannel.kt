package com.afrizal1211.dash_manager

import android.content.Context
import android.provider.Settings

/**
 * Writes Android's Material You palette setting as this app's own user.
 *
 * The daemon runs as root and can read the setting, but a theme change has to
 * be written for the logged-in user, and the secure setting is what SystemUI
 * watches. The daemon validates the choice and builds the JSON value; this
 * channel only stores the final string.
 */
object SystemColorsChannel {
    private const val PALETTE = "theme_customization_overlay_packages"
    private val allowed = setOf(PALETTE, "contrast_level")

    /** Store [value] in secure [setting]; null deletes it. */
    fun write(context: Context, setting: String, value: String?): Boolean {
        require(setting in allowed) { "setting $setting is not writable" }
        return if (value == null) {
            Settings.Secure.putString(context.contentResolver, setting, null)
        } else {
            Settings.Secure.putString(context.contentResolver, setting, value)
        }
    }

    /** The palette setting as stored, or null when it was never written. */
    fun read(context: Context): String? =
        Settings.Secure.getString(context.contentResolver, PALETTE)
}
