package org.typecarrier.android.transport

/**
 * Restarts NSD discovery after it failed to start. Android only, like
 * [NsdResolveRetryPolicy]: iOS's Bonjour browser recovers internally, so this is not part of the
 * shared reconnect backoff in Configs/timing.toml.
 */
class NsdServiceRecovery(
    private val retryDelayMillis: Long = 2_000,
) {
    private var pendingRetry = false

    fun failed(): Long {
        pendingRetry = true
        return retryDelayMillis
    }

    fun started() {
        pendingRetry = false
    }

    fun userRestarted() {
        pendingRetry = false
    }

    fun shouldRunScheduledRetry(): Boolean = pendingRetry
}
