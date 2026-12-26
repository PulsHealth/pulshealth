package com.pulshealth.core

import java.net.URI
import java.net.URISyntaxException

/**
 * The rules for a server's address, the same as in the iPhone app
 * (`ServerURLValidation.swift`): https everywhere, and plain http only for a
 * host on the local network. Android itself would allow http to any host here,
 * because its settings cannot name address ranges, so this check is the only
 * thing that refuses it.
 */
object ServerAddress {
    sealed interface Result {
        /** Without a slash at the end. */
        data class Valid(val url: String) : Result
        data class Invalid(val reason: Reason) : Result
    }

    enum class Reason { EMPTY, MALFORMED, MISSING_SCHEME, UNSUPPORTED_SCHEME, MISSING_HOST, HAS_PASSWORD, NOT_ENCRYPTED }

    /** [localHttp] false refuses plain http on the local network too, as the store version does. */
    fun validate(text: String, localHttp: Boolean = true): Result {
        val trimmed = text.trim()
        if (trimmed.isEmpty()) return Result.Invalid(Reason.EMPTY)
        if ("://" !in trimmed) return Result.Invalid(Reason.MISSING_SCHEME)
        val uri = try {
            URI(trimmed)
        } catch (_: URISyntaxException) {
            return Result.Invalid(Reason.MALFORMED)
        }
        val scheme = uri.scheme?.lowercase()
        if (scheme != "http" && scheme != "https") return Result.Invalid(Reason.UNSUPPORTED_SCHEME)
        if (uri.rawUserInfo != null || uri.rawAuthority?.contains('@') == true) {
            return Result.Invalid(Reason.HAS_PASSWORD)
        }
        val host = uri.host
        if (host.isNullOrEmpty()) return Result.Invalid(Reason.MISSING_HOST)
        if (uri.rawQuery != null || uri.rawFragment != null) return Result.Invalid(Reason.MALFORMED)
        if (scheme == "http" && !(localHttp && isLocalNetworkHost(host))) return Result.Invalid(Reason.NOT_ENCRYPTED)
        val port = if (uri.port >= 0) ":${uri.port}" else ""
        return Result.Valid("$scheme://$host$port${uri.rawPath.orEmpty().trimEnd('/')}")
    }

    fun isLocalNetworkHost(host: String): Boolean {
        val name = host.lowercase().removePrefix("[").removeSuffix("]").trimEnd('.')
        if (name == "localhost" || name.endsWith(".localhost") || name.endsWith(".local")) return true
        ipv4(name)?.let { (a, b) ->
            return a == 10 || a == 127 || (a == 192 && b == 168) || (a == 169 && b == 254) || (a == 172 && b in 16..31)
        }
        if (':' in name) {
            val address = name.substringBefore('%')
            return address == "::1" || Regex("^(fe[89ab]|fc|fd)").containsMatchIn(address)
        }
        return false
    }

    private fun ipv4(name: String): List<Int>? {
        val parts = name.split('.')
        if (parts.size != 4) return null
        return parts.map { part ->
            part.takeIf { it.isNotEmpty() && it.all { c -> c in '0'..'9' } }?.toIntOrNull()?.takeIf { it <= 255 }
                ?: return null
        }
    }
}
