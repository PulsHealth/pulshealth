package com.pulshealth.sync

import android.content.Context
import android.util.Base64
import androidx.core.content.edit

/** The signed-in PulsHealth account's session, encrypted like a server's token. It can't send health data. */
class SessionStore(context: Context) {
    private val file = context.getSharedPreferences("account", Context.MODE_PRIVATE)

    /** Null when nobody is signed in, or the phone's key for it is gone. */
    var session: String?
        get() = file.getString(KEY, null)?.let { TokenVault.open(Base64.decode(it, Base64.NO_WRAP)) }
        set(value) = file.edit(commit = true) {
            if (value == null) remove(KEY) else putString(KEY, Base64.encodeToString(TokenVault.seal(value), Base64.NO_WRAP))
        }

    private companion object {
        const val KEY = "session"
    }
}
