package org.typecarrier.android.domain

/**
 * Which gesture on the send button sends with Return, when "手势发送并回车" is on. A tap always
 * sends without Return. Stored by [storageValue]; iOS stores the same choice as
 * `SendWithReturnGesture`.
 */
enum class SendWithReturnGesture(val storageValue: String) {
    /** Hold the send button; timed by `SendButtonPressTiming`. */
    LongPress("longPress"),

    /** Slide down from the send button; measured by `SendButtonSwipeDistance`. */
    SwipeDown("swipeDown"),
    ;

    companion object {
        fun fromStorage(value: String?): SendWithReturnGesture =
            entries.firstOrNull { it.storageValue == value } ?: LongPress
    }
}
