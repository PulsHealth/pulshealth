package com.pulshealth.app.requests

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.core.Account
import com.pulshealth.core.RecordType
import com.pulshealth.core.ServerException
import com.pulshealth.core.sharing.Enrollment
import com.pulshealth.core.sharing.SharedLink
import com.pulshealth.core.sharing.SharedMetric
import com.pulshealth.core.sharing.SharedRequest
import com.pulshealth.sync.HealthConnectSource
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/** A request that the PulsHealth server collects, from opening its link to the answer. Nothing is sent before Continue. */
class SharingReview(private val app: PulsHealthApp, private val link: SharedLink) {
    val offered: Collection<RecordType> = HealthConnectSource.offered(app)
    var request by mutableStateOf<SharedRequest?>(null)
    var problem by mutableStateOf<Joining.Problem?>(null)
        private set
    var busy by mutableStateOf(false)
        private set

    /** What the account said yes to before, on another phone or before the app was installed again. */
    var earlier by mutableStateOf<Enrollment?>(null)

    /** The connection it led to. */
    var joined by mutableStateOf<Long?>(null)
        private set
    private var chosen by mutableStateOf(emptySet<String>())
    private var job: Job? = null

    val isSignedIn get() = app.account.session != null

    fun read() = work(R.string.join_unreachable) {
        // Opened from outside, the app may not know its own connections yet.
        app.sync.refresh()
        val existing = app.sync.state.value.sharings.find { it.sharing.request.id == link.id && !it.sharing.isOver }
        if (existing != null) {
            joined = existing.id
            return@work
        }
        val request = request ?: app.sync.sharings.open(link)
        if (request == null) {
            problem = Joining.Problem(null, R.string.sharing_closed)
            return@work
        }
        app.account.session?.let { earlier = app.sync.sharings.answer(it, request) }
        this.request = request
    }

    fun signedIn(done: Boolean) {
        if (done) read() else problem = Joining.Problem(null, R.string.sharing_sign_in_failed)
    }

    fun isAvailable(metric: SharedMetric) = metric.source(offered) != null

    /** The switch, or null for one that has none. Nothing that may be left out is chosen beforehand. */
    fun isOn(metric: SharedMetric): Boolean? = if (metric.required || !isAvailable(metric)) null else metric.key in chosen

    fun set(metric: SharedMetric, on: Boolean) {
        chosen = if (on) chosen + metric.key else chosen - metric.key
    }

    /** What is asked for whatever this phone has belongs to the yes, also when it never comes. */
    val metrics: List<SharedMetric>
        get() = earlier?.metrics ?: request?.metrics.orEmpty().filter { it.required || (it.key in chosen && isAvailable(it)) }

    /** What to ask Health Connect for before saying yes. */
    val types get() = metrics.mapNotNullTo(LinkedHashSet()) { it.source(offered) }

    fun join() = work(R.string.sharing_failed) {
        val request = request ?: return@work
        val session = app.account.session ?: throw Account.SignedOut()
        val earlier = earlier
        val id = if (earlier != null) app.sync.sharings.moveHere(session, earlier)
        else app.sync.sharings.join(session, link, request, metrics)
        joined = id
        app.scope.launch { app.sync.syncSharing(id) }
    }

    fun close() {
        // Not while joining: its answer is what lets this phone send.
        if (request == null) job?.cancel()
    }

    private fun work(otherwise: Int, action: suspend () -> Unit) {
        if (busy) return
        busy = true
        problem = null
        job = app.mainScope.launch {
            try {
                action()
            } catch (_: Account.SignedOut) {
                app.account.session = null
            } catch (e: Account.Refused) {
                problem = Joining.Problem(e.reason, otherwise)
            } catch (_: ServerException) {
                problem = Joining.Problem(null, otherwise)
            } finally {
                busy = false
            }
        }
    }
}
