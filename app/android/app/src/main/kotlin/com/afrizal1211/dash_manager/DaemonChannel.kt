package com.afrizal1211.dash_manager

import android.net.LocalSocket
import android.net.LocalSocketAddress
import java.io.BufferedReader
import java.io.InputStreamReader

/**
 * The only Android-specific part of the app: one request line to the
 * Dash Manager daemon over its abstract Unix socket, one answer line back.
 *
 * The daemon checks this app's UID with SO_PEERCRED, so the app never needs
 * root and never touches a hardware node itself.
 */
object DaemonChannel {
    private const val SOCKET = "dash-manager-dashd"

    /** Send [line] and return the daemon's answer, or an ERR line. */
    fun exchange(line: String): String {
        val socket = LocalSocket()
        return try {
            socket.connect(LocalSocketAddress(SOCKET, LocalSocketAddress.Namespace.ABSTRACT))
            socket.outputStream.use { out ->
                out.write((line + "\n").toByteArray())
                out.flush()
            }
            BufferedReader(InputStreamReader(socket.inputStream)).readLine()
                ?: "ERR daemon closed the connection"
        } catch (error: Exception) {
            "ERR ${error.javaClass.simpleName}: ${error.message}"
        } finally {
            runCatching { socket.close() }
        }
    }
}
