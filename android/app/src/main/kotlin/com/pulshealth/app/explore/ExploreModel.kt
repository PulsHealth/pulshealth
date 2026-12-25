package com.pulshealth.app.explore

import android.os.SystemClock
import android.util.Log
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import com.pulshealth.app.BuildConfig
import com.pulshealth.sync.HealthConnectSource
import com.pulshealth.sync.HealthReader
import com.pulshealth.sync.HealthReading
import java.time.Instant
import java.time.temporal.ChronoUnit
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext

data class ExploreState(
    /** Android's names of the permissions given; null until Health Connect has answered. */
    val granted: Set<String>? = null,
    /** The newest reading of each field, by type. A type that could not be read is missing. */
    val latest: Map<String, Map<String, Instant>> = emptyMap(),
    /** Health Connect gave no answer at all. */
    val failed: Boolean = false,
) {
    fun allows(type: ExploreType) = granted?.contains(type.permission) == true

    /** Whether [latest] knows about the type yet. */
    fun knows(type: ExploreType) = type.type in latest

    val history get() = granted?.contains(HealthConnectSource.HISTORY) == true

    fun latest(type: ExploreType): Instant? = latest[type.type]?.let { fields ->
        if (type.part == null) fields.values.maxOrNull() else fields[type.part.name]
    }
}

/**
 * What Explore knows while the app is open. It is gone with the app: Explore
 * writes no reading to the phone.
 */
class ExploreModel(val reader: HealthReader) : ViewModel() {
    private val mutable = MutableStateFlow(ExploreState())
    val state: StateFlow<ExploreState> = mutable.asStateFlow()

    /** What each card last showed, so that going back and turning the phone don't blank it. */
    internal val shown = HashMap<List<Any?>, Any>()

    private class Month(val type: String, val read: Long, val readings: List<HealthReading>)

    private val turn = Mutex()
    private var month: Month? = null

    /** The readings of the last 30 days, read once for the cards that open together. */
    suspend fun lastMonth(type: ExploreType): List<HealthReading> = turn.withLock {
        month?.takeIf { it.type == type.id && SystemClock.elapsedRealtime() - it.read < 5_000 }?.readings
            ?: reader.readings(type.type, type.part?.name, Instant.now().minus(30, ChronoUnit.DAYS)).readings
                .also { month = Month(type.id, SystemClock.elapsedRealtime(), it) }
    }

    suspend fun refresh() = withContext(Dispatchers.IO) {
        val granted = attempt { reader.granted() }
        mutable.update { it.copy(granted = granted ?: it.granted, failed = granted == null) }
        if (granted == null) return@withContext
        // Health Connect answers a few at a time quickly and many at once slowly.
        val turns = Semaphore(4)
        coroutineScope {
            exploreTypes.filter { it.permission in granted }.map { it.type }.distinct().map { type ->
                async {
                    turns.withPermit { attempt { reader.latest(type) } }?.let { found ->
                        mutable.update { it.copy(latest = it.latest + (type to found)) }
                    }
                }
            }.awaitAll()
        }
    }

    private suspend fun <T> attempt(read: suspend () -> T): T? = try {
        read()
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        null
    }
}

sealed interface Loaded<out T> {
    data object Loading : Loaded<Nothing>
    /** Not [complete] while older data is still being read. */
    data class Ready<T>(val value: T, val complete: Boolean = true) : Loaded<T>
    data class Failed(val retry: () -> Unit) : Loaded<Nothing>
}

/** Reads when a card appears, when [keys] change and when the person comes back to the app. */
@Composable
fun <T : Any> rememberLoaded(model: ExploreModel, vararg keys: Any?, read: suspend HealthReader.() -> T): Loaded<T> =
    rememberLoadedInParts(model, *keys) { flow { emit(read()) } }

/** The same for what comes in parts: each is shown in place of the one before, and the last is complete. */
@Composable
fun <T : Any> rememberLoadedInParts(model: ExploreModel, vararg keys: Any?, read: HealthReader.() -> Flow<T>): Loaded<T> {
    val key = keys.toList()
    var turn by remember { mutableIntStateOf(0) }
    @Suppress("UNCHECKED_CAST")
    var loaded by remember(key) {
        mutableStateOf(model.shown[key]?.let { Loaded.Ready(it as T) } ?: Loaded.Loading)
    }
    LifecycleResumeEffect(Unit) {
        turn++
        onPauseOrDispose {}
    }
    LaunchedEffect(key, turn) {
        if (turn == 0) return@LaunchedEffect
        // For e2e/run.py; what was read is never logged.
        val started = SystemClock.elapsedRealtime()
        fun took(what: String) {
            if (BuildConfig.BUILD_TYPE != "release") Log.i("Explore", "${key.joinToString(" ")}: $what${SystemClock.elapsedRealtime() - started} ms")
        }
        try {
            var newest: T? = null
            var drawn = started
            model.reader.read().flowOn(Dispatchers.IO).collect { part ->
                newest = part
                val now = SystemClock.elapsedRealtime()
                // A quick answer is drawn once, and a complete chart is never emptied.
                if ((loaded as? Loaded.Ready)?.complete == true || now - drawn < 250) return@collect
                if (loaded !is Loaded.Ready) took("first ")
                loaded = Loaded.Ready(part, complete = false)
                drawn = now
            }
            newest?.let { value ->
                took("")
                model.shown[key] = value
                loaded = Loaded.Ready(value)
            }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            if ((loaded as? Loaded.Ready)?.complete != true) loaded = Loaded.Failed { loaded = Loaded.Loading; turn++ }
        }
    }
    return loaded
}
