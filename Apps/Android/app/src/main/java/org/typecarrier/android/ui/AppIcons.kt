package org.typecarrier.android.ui

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.automirrored.outlined.Redo
import androidx.compose.material.icons.automirrored.outlined.Send
import androidx.compose.material.icons.automirrored.outlined.Undo
import androidx.compose.material.icons.filled.LightMode
import androidx.compose.material.icons.outlined.Build
import androidx.compose.material.icons.outlined.Computer
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.History
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.IosShare
import androidx.compose.material.icons.outlined.LightMode
import androidx.compose.material.icons.outlined.KeyboardHide
import androidx.compose.material.icons.outlined.MoreHoriz
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.unit.dp

/**
 * One icon per meaning, matched to the SF Symbol the iOS app uses (docs/ui-guidelines.md, 图标).
 * Outlined like SF Symbols' line glyphs; filled only where iOS uses a `.fill` symbol or a toggle
 * is on. Use these instead of picking an icon at the call site.
 */
object AppIcons {
    /** `tray.and.arrow.down`, drawn after the SF Symbol: Material has no tray with an arrow above it. */
    val SaveDraft: ImageVector by lazy {
        lineIcon(
            "SaveDraft",
            // Tray, open at the top where the arrow goes in.
            "M8.6,9.4 H7 C6.4,9.4 5.9,9.7 5.5,10.1 L3.5,12.7 C3.2,13.1 3,13.6 3,14.1 V18 " +
                "C3,19.4 4.1,20.5 5.5,20.5 H18.5 C19.9,20.5 21,19.4 21,18 V14.1 C21,13.6 20.8,13.1 20.5,12.7 " +
                "L18.5,10.1 C18.1,9.7 17.6,9.4 17,9.4 H15.4",
            TRAY_LIP,
            // Arrow down into the tray.
            "M12,3.2 V13 M8.9,9.9 L12,13 L15.1,9.9",
        )
    }

    /** `tray` — empty drafts, drawn to match [SaveDraft]. */
    val Drafts: ImageVector by lazy {
        lineIcon(
            "Drafts",
            "M7,6.5 H17 C17.6,6.5 18.1,6.8 18.5,7.2 L20.5,10.4 C20.8,10.8 21,11.3 21,11.8 V16.5 " +
                "C21,17.9 19.9,19 18.5,19 H5.5 C4.1,19 3,17.9 3,16.5 V11.8 C3,11.3 3.2,10.8 3.5,10.4 " +
                "L5.5,7.2 C5.9,6.8 6.4,6.5 7,6.5 Z",
            "M3.2,12.3 H9.3 C9.7,12.3 10,12.6 10,13 A2,2 0 0,0 14,13 C14,12.6 14.3,12.3 14.7,12.3 H20.8",
        )
    }

    /** `clock.arrow.circlepath` — history and drafts entry. */
    val History: ImageVector = Icons.Outlined.History

    /** `paperplane.fill` */
    val Send: ImageVector = Icons.AutoMirrored.Filled.Send

    /** `paperplane` — empty send history. */
    val SentHistory: ImageVector = Icons.AutoMirrored.Outlined.Send

    /** `arrow.uturn.backward` */
    val Undo: ImageVector = Icons.AutoMirrored.Outlined.Undo

    /** `arrow.uturn.forward` */
    val Redo: ImageVector = Icons.AutoMirrored.Outlined.Redo

    /** `doc.on.doc` */
    val Copy: ImageVector = Icons.Outlined.ContentCopy

    /** `magnifyingglass` — history search. */
    val Search: ImageVector = Icons.Outlined.Search

    /** `trash` — clearing text, deleting a record, clearing a list. */
    val Delete: ImageVector = Icons.Outlined.Delete

    /** `square.and.pencil` */
    val LoadIntoEditor: ImageVector = Icons.Outlined.Edit

    /** `desktopcomputer` */
    val Device: ImageVector = Icons.Outlined.Computer

    /** `gearshape` */
    val Settings: ImageVector = Icons.Outlined.Settings

    /** `info.circle` */
    val About: ImageVector = Icons.Outlined.Info

    /** `wrench.and.screwdriver` */
    val Debug: ImageVector = Icons.Outlined.Build

    /** `ellipsis` / `ellipsis.circle` */
    val More: ImageVector = Icons.Outlined.MoreHoriz

    /** Hides the keyboard; iOS uses keyboard.chevron.compact.down. */
    val HideKeyboard: ImageVector = Icons.Outlined.KeyboardHide

    /** `square.and.arrow.up` */
    val Export: ImageVector = Icons.Outlined.IosShare

    /** `sun.max.fill` / `sun.max` */
    val KeepScreenOn: ImageVector = Icons.Filled.LightMode
    val KeepScreenOff: ImageVector = Icons.Outlined.LightMode
}

/** The tray's front lip with the notch, shared by both tray icons. */
private const val TRAY_LIP =
    "M3.2,13.8 H9.3 C9.7,13.8 10,14.1 10,14.5 A2,2 0 0,0 14,14.5 C14,14.1 14.3,13.8 14.7,13.8 H20.8"

/** A 24dp line icon in the weight of the Material outlined set; `Icon` tints it. */
private fun lineIcon(name: String, vararg paths: String): ImageVector =
    ImageVector.Builder(name = name, defaultWidth = 24.dp, defaultHeight = 24.dp, viewportWidth = 24f, viewportHeight = 24f)
        .apply {
            paths.forEach {
                addPath(
                    pathData = addPathNodes(it),
                    stroke = SolidColor(Color.Black),
                    strokeLineWidth = 1.9f,
                    strokeLineCap = StrokeCap.Round,
                    strokeLineJoin = StrokeJoin.Round,
                )
            }
        }
        .build()
