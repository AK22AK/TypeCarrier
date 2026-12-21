package org.typecarrier.android

import android.os.Bundle
import android.view.WindowManager
import androidx.activity.SystemBarStyle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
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
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.light(
                scrim = android.graphics.Color.TRANSPARENT,
                darkScrim = android.graphics.Color.TRANSPARENT,
            ),
            navigationBarStyle = SystemBarStyle.light(
                scrim = android.graphics.Color.TRANSPARENT,
                darkScrim = android.graphics.Color.TRANSPARENT,
            ),
        )
        val viewModel = holder.composer
        setContent {
            TypeCarrierTheme {
                TypeCarrierApp(viewModel = viewModel)
            }
        }
    }
}
