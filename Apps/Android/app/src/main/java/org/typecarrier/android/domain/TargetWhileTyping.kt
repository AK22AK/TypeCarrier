package org.typecarrier.android.domain

/** Where the home screen puts the send target while the keyboard is up; same values as iOS. */
enum class TargetWhileTyping(val storageValue: String) {
    /** Folds into a computer button in the header, its badge the app's first letter. */
    Button("button"),

    /** The full-width capsule stays above the editor, which is a capsule shorter. */
    Bar("bar"),
    ;

    companion object {
        fun fromStorage(value: String?): TargetWhileTyping =
            entries.firstOrNull { it.storageValue == value } ?: Button
    }
}
