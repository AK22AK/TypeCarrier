package org.typecarrier.android.domain

/** The 外观 setting; same choices, order and stored values as `AppAppearance.swift`. */
enum class AppAppearance(val storageValue: String, val title: String) {
    System("system", "跟随系统"),
    Light("light", "浅色"),
    Dark("dark", "深色"),
    ;

    fun isDark(systemIsDark: Boolean): Boolean = when (this) {
        System -> systemIsDark
        Light -> false
        Dark -> true
    }

    companion object {
        /** An unset or unknown stored value follows the system. */
        fun fromStorage(value: String?): AppAppearance =
            entries.firstOrNull { it.storageValue == value } ?: System
    }
}
