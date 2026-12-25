package org.typecarrier.android.domain

import org.junit.Assert.assertEquals
import org.junit.Test

class AppAppearanceTest {
    @Test
    fun unsetOrUnknownValueFollowsTheSystem() {
        assertEquals(AppAppearance.System, AppAppearance.fromStorage(null))
        assertEquals(AppAppearance.System, AppAppearance.fromStorage("sepia"))
    }

    @Test
    fun everyChoiceSurvivesStorage() {
        AppAppearance.entries.forEach { assertEquals(it, AppAppearance.fromStorage(it.storageValue)) }
    }

    @Test
    fun onlySystemDependsOnTheSystem() {
        listOf(true, false).forEach { system ->
            assertEquals(system, AppAppearance.System.isDark(system))
            assertEquals(false, AppAppearance.Light.isDark(system))
            assertEquals(true, AppAppearance.Dark.isDark(system))
        }
    }
}
