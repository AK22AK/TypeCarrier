package org.typecarrier.android.viewmodel

import org.typecarrier.android.debug.DebugScenarioRepository
import android.content.Context
import androidx.lifecycle.ViewModel
import java.io.File
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import org.typecarrier.android.diagnostics.AndroidDiagnosticLogStore
import org.typecarrier.android.storage.AndroidEditorAutosaveStore
import org.typecarrier.android.storage.AndroidRecordStore
import org.typecarrier.android.transport.AndroidCarrierRepositoryImpl

/**
 * Keeps the sender alive while the Activity is re-created (rotation, dark mode, font size, a
 * foldable folding or unfolding, a split-screen resize), so the editor text, its undo history and
 * the connection to the receiver survive. It is closed only when the Activity finishes for good.
 */
class AndroidComposerHolder(context: Context, debugScenario: String? = null) : ViewModel() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    val composer = AndroidComposerViewModel(
        repository = AndroidCarrierRepositoryImpl(context).let { real ->
            DebugScenarioRepository.Scenario.named(debugScenario)?.let { DebugScenarioRepository(real, it) } ?: real
        },
        recordStore = AndroidRecordStore(file = File(context.filesDir, "android-records.json")),
        diagnosticLogStore = AndroidDiagnosticLogStore(file = File(context.filesDir, "android-debug-events.jsonl")),
        scope = scope,
        editorAutosaveStore = AndroidEditorAutosaveStore(file = File(context.filesDir, "android-editor-text.txt")),
    ).also { it.start() }

    override fun onCleared() {
        composer.close()
        scope.cancel()
    }
}
