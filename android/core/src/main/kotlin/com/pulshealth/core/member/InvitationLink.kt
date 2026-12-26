package com.pulshealth.core.member

import com.pulshealth.core.ServerAddress
import java.net.URI

/**
 * An invitation from a business, a study or a team (`docs/business.md`):
 *
 * ```
 * https://app.pulshealth.com/join/7KQ2M4XY
 * puls://join?code=7KQ2M4XY&host=app.pulshealth.com
 * ```
 *
 * The name and "Verified" on an invitation are its host's word, so only
 * PulsHealth's own are opened.
 */
data class InvitationLink(val host: String, val code: String) {
    enum class Failure { INCOMPLETE, UNTRUSTED }

    class Invalid(val failure: Failure) : Exception(failure.name)

    companion object {
        /** Whether [text] is meant to be one, complete or not. */
        fun isOne(text: String) = try {
            parse(text) != null
        } catch (_: Invalid) {
            true
        }

        /**
         * Whether [text] comes from the page a business sends to someone whose data
         * stopped arriving. Its code is the page's own.
         */
        fun isFix(text: String): Boolean {
            val uri = runCatching { URI(text.trim()) }.getOrNull() ?: return false
            val host = uri.host?.lowercase() ?: return false
            return when (uri.scheme?.lowercase()) {
                "puls", "pulsshare" -> host == "fix"
                "https" -> uri.port < 0 && uri.userInfo == null && trusts(host, false) &&
                    uri.path.split('/').filter { it.isNotEmpty() }.let { it.size == 2 && it[0] == "fix" }
                else -> false
            }
        }

        /** Null when [text] is something else. [local] also trusts a server on this network, for trying things out. */
        fun parse(text: String, local: Boolean = false): InvitationLink? {
            val uri = runCatching { URI(text.trim()) }.getOrNull() ?: return null
            val host = uri.host?.lowercase() ?: return null
            when (uri.scheme?.lowercase()) {
                // PulsHealth Share's links are the same but for their scheme.
                "puls", "pulsshare" -> {
                    if (host != "join") return null
                    val values = uri.rawQuery.orEmpty().split('&').associate { it.substringBefore('=') to it.substringAfter('=', "") }
                    val code = code(values["code"].orEmpty()) ?: throw Invalid(Failure.INCOMPLETE)
                    val server = values["host"]?.replace("%3A", ":", ignoreCase = true)?.lowercase()
                        ?: throw Invalid(Failure.INCOMPLETE)
                    // Nothing but a name and a port, so that no address in it can lead elsewhere.
                    if (!Regex("[a-z0-9.-]+(:[0-9]{1,5})?").matches(server) || !trusts(server, local)) {
                        throw Invalid(Failure.UNTRUSTED)
                    }
                    return InvitationLink(server, code)
                }
                "https" -> {
                    val path = uri.path.split('/').filter { it.isNotEmpty() }
                    if (path.size != 2 || path[0] != "join" || uri.port >= 0 || uri.userInfo != null || !trusts(host, false)) return null
                    return InvitationLink(host, code(path[1]) ?: throw Invalid(Failure.INCOMPLETE))
                }
                else -> return null
            }
        }

        private fun trusts(host: String, local: Boolean) = host.endsWith(".pulshealth.com") ||
            (local && ServerAddress.isLocalNetworkHost(host.substringBefore(':')))

        /** As the server reads a code someone typed from a poster: `7kq2-m4xy`. */
        private fun code(text: String): String? =
            text.uppercase().filter { it in 'A'..'Z' || it in '0'..'9' }.takeIf { it.length in 4..64 }
    }

    internal val address get() = if (host.endsWith(".pulshealth.com")) "https://$host" else "http://$host"
}
