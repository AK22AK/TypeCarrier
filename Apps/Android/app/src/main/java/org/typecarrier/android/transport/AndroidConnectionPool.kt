package org.typecarrier.android.transport

import java.io.Closeable
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import org.typecarrier.android.protocol.CarrierDeliveryReceipt
import org.typecarrier.android.protocol.CarrierDeliveryTarget
import org.typecarrier.android.protocol.CarrierPostPasteAction

interface CarrierConnection : Closeable {
    val isOpen: Boolean get() = true
    /** Wall-clock time anything (data or a heartbeat) last arrived on this connection. */
    val lastReceivedAtMillis: Long get() = System.currentTimeMillis()
    suspend fun sendText(text: String, deviceName: String, postPasteAction: CarrierPostPasteAction? = null): CarrierDeliveryReceipt?
    /** The receiver's last reported target; null until it reports one (older receivers never do). */
    val latestTarget: CarrierDeliveryTarget? get() = null
    /** Called with each target the receiver reports from now on. */
    var onTargetChange: ((CarrierDeliveryTarget) -> Unit)?
        get() = null
        set(_) {}
    /** Tells the receiver whether to read its focus (input sensing); ignored by receivers that can't. */
    fun setWatchesFocus(watches: Boolean) {}
}

/** Each authenticated receiver owns a separate connection. Selection never broadcasts or falls back. */
class AndroidConnectionPool : Closeable {
    private data class Entry(val service: MacService, val connection: CarrierConnection)
    private val entries = linkedMapOf<String, Entry>()
    private val _connectedServices = MutableStateFlow<List<MacService>>(emptyList())
    val connectedServices: StateFlow<List<MacService>> = _connectedServices
    private val _targets = MutableStateFlow<Map<String, CarrierDeliveryTarget>>(emptyMap())
    /** Each connected receiver's front app or locked screen, by service ID; absent until reported. */
    val targets: StateFlow<Map<String, CarrierDeliveryTarget>> = _targets
    /** Whether receivers should read their focus; told to each connection now and as it joins. */
    @set:Synchronized
    var watchesFocus: Boolean = false
        set(value) {
            if (field == value) return
            field = value
            entries.values.forEach { it.connection.setWatchesFocus(value) }
        }

    @Synchronized
    fun addAuthenticated(service: MacService, connection: CarrierConnection) {
        check(connection.isOpen) { "设备连接已关闭" }
        val old = entries.put(service.id, Entry(service, connection))
        connection.onTargetChange = { updateTarget(connection) }
        connection.setWatchesFocus(watchesFocus)
        publish()
        old?.connection?.close()
    }

    @Synchronized
    fun refreshDisplayNames(discovered: List<MacService>) {
        var changed = false
        discovered.filter { !it.macID.isNullOrBlank() }.forEach { service ->
            val entry = entries[service.id] ?: return@forEach
            if (entry.service.name != service.name) {
                entries[service.id] = entry.copy(service = entry.service.copy(name = service.name))
                changed = true
            }
        }
        if (changed) publish()
    }

    suspend fun send(service: MacService, text: String, deviceName: String, action: CarrierPostPasteAction?): CarrierDeliveryReceipt? {
        val entry = synchronized(this) { entry(service) } ?: throw CarrierConnectionClosedException()
        return try {
            entry.connection.sendText(text, deviceName, action)
        } catch (error: Exception) {
            remove(entry.connection)
            entry.connection.close()
            throw error
        }
    }

    @Synchronized
    fun disconnect(service: MacService) {
        val entry = entry(service) ?: return
        entries.remove(entry.service.id)
        publish()
        entry.connection.close()
    }

    @Synchronized
    fun remove(connection: CarrierConnection) {
        entries.entries.removeAll { it.value.connection === connection }
        publish()
    }

    @Synchronized
    override fun close() {
        val previous = entries.values.toList()
        entries.clear()
        publish()
        previous.forEach { it.connection.close() }
    }

    @Synchronized
    fun lastReceivedAt(service: MacService): Long? = entry(service)?.connection?.lastReceivedAtMillis

    private fun entry(service: MacService): Entry? = entries[service.id]
        ?: entries.values.firstOrNull { service.macID == null && it.service.host == service.host && it.service.port == service.port }

    @Synchronized
    private fun updateTarget(connection: CarrierConnection) {
        if (entries.values.any { it.connection === connection }) publish()
    }

    private fun publish() {
        _connectedServices.value = entries.values.map { it.service }
        _targets.value = entries.mapNotNull { (id, entry) -> entry.connection.latestTarget?.let { id to it } }.toMap()
    }
}
