package org.typecarrier.android

import android.app.UiModeManager
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.SystemBarStyle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.platform.LocalConfiguration
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import org.typecarrier.android.domain.AppAppearance
import org.typecarrier.android.ui.TypeCarrierApp
import org.typecarrier.android.ui.TypeCarrierTheme
import org.typecarrier.android.viewmodel.AndroidComposerHolder

class MainActivity : ComponentActivity() {
    private val holder: AndroidComposerHolder by viewModels {
        viewModelFactory {
            // Debug builds can start in a fake scenario (see DebugMultiDeviceRepository).
            initializer {
                AndroidComposerHolder(applicationContext, intent.getStringExtra("debugScenario").takeIf { BuildConfig.DEBUG })
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        super.onCreate(savedInstanceState)
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        val viewModel = holder.composer
        val appearances = viewModel.uiState.map { it.appearance }.distinctUntilChanged()
        setContent {
            val appearance by appearances.collectAsState(viewModel.uiState.value.appearance)
            val dark = appearance.isDark(systemIsDark = isSystemInDarkTheme())
            LaunchedEffect(appearance) { applyToSystem(appearance) }
            // Before the first frame, and again on a change: the manifest keeps this activity
            // through light and dark, so nothing else updates the bars. The system's own switch
            // arrives after the choice and resets them, hence the second key.
            DisposableEffect(dark, LocalConfiguration.current.uiMode) {
                showSystemBars(dark)
                onDispose {}
            }
            TypeCarrierTheme(dark = dark) {
                TypeCarrierApp(viewModel = viewModel)
            }
        }
    }

    private fun showSystemBars(dark: Boolean) {
        val transparent = android.graphics.Color.TRANSPARENT
        val style = if (dark) SystemBarStyle.dark(transparent) else SystemBarStyle.light(transparent, transparent)
        enableEdgeToEdge(statusBarStyle = style, navigationBarStyle = style)
    }

    /** Lets the splash screen, which the system draws, use the same choice (Android 12 and later). */
    private fun applyToSystem(appearance: AppAppearance) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        getSystemService(UiModeManager::class.java).setApplicationNightMode(
            when (appearance) {
                AppAppearance.System -> UiModeManager.MODE_NIGHT_AUTO
                AppAppearance.Light -> UiModeManager.MODE_NIGHT_NO
                AppAppearance.Dark -> UiModeManager.MODE_NIGHT_YES
            },
        )
    }
}
