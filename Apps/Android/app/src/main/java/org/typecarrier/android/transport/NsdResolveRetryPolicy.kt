package org.typecarrier.android.transport

/**
 * Retries a failed NSD resolve a couple of times before giving up on that service.
 * Android only: it recovers from the platform discovery API itself, which iOS's Bonjour browser
 * does internally, so it is not part of the shared reconnect backoff in Configs/timing.toml.
 */
internal class NsdResolveRetryPolicy(
    private val maxAttempts: Int = 3,
    private val retryDelayMillis: Long = 500,
) {
    private val attempts = linkedMapOf<String, Int>()

    fun failed(serviceName: String): Long? {
        val nextAttempt = (attempts[serviceName] ?: 0) + 1
        attempts[serviceName] = nextAttempt
        return retryDelayMillis.takeIf { nextAttempt < maxAttempts }
    }

    fun clear(serviceName: String) {
        attempts.remove(serviceName)
    }

    fun clearAll() {
        attempts.clear()
    }
}
