package org.typecarrier.android.domain

/** The save rule for this device's name, the same as DeviceNameEditState in TypeCarrierCore. */
object DeviceNameEdit {
    /**
     * What to store for [draft]: the custom name, "" for the system name, or null when nothing
     * changes. A blank draft, the untouched system name, or the system name put in with
     * "使用系统名称" ([systemSelected]) means the system name.
     */
    fun nameToSave(draft: String, customName: String, systemName: String, systemSelected: Boolean = false): String? {
        val name = draft.trim()
        val isSystem = name.isEmpty() || (name == systemName.trim() && (customName.isEmpty() || systemSelected))
        val next = if (isSystem) "" else name
        return next.takeIf { it != customName }
    }
}
