import Foundation

/// Which gesture on the send button sends with Return, when "手势发送并回车" is on. A tap always
/// sends without Return. Stored in UserDefaults by raw value; Android stores the same choice.
public enum SendWithReturnGesture: String, CaseIterable, Sendable {
    /// Hold the send button; timed by `SendButtonPressTiming`.
    case longPress
    /// Slide down from the send button; measured by `SendButtonSwipeDistance`.
    case swipeDown
}

/// How long a press on the send button means what, when the long-press gesture is chosen. A short
/// tap sends without Return; a press held past `holdArmed` can no longer send that way (releasing
/// it cancels), and one held to `returnReady` sends with Return on release. The gap is the safety
/// zone: a long press that falls short sends nothing rather than the wrong thing.
///
/// Android mirrors these values in `SendButtonPressTiming` (Kotlin); keep both in step.
public enum SendButtonPressTiming {
    /// From here on the press is a long press: the hold fill starts and releasing cancels.
    public static let holdArmed: Duration = .milliseconds(300)
    /// The hold fill completes and the bubble shows: releasing now sends with Return.
    public static let returnReady: Duration = .milliseconds(1000)
}

/// How far a slide down from the send button means what, in points (dp on Android), when the
/// swipe-down gesture is chosen. It looks exactly like the long press, only driven by distance
/// instead of time, and downward so the finger never covers the bubble above the button:
/// - Within `tapSlop` it is a tap and sends without Return.
/// - Past it the fill inside the button follows the finger frame by frame; releasing cancels.
/// - At `returnReady` the bubble shows; releasing sends with Return. It stays ready until the
///   finger rises above `leaveReady`, so a finger resting on the line does not flicker it.
/// Release always decides, never the crossing. `returnReady` is short enough to reach with the
/// keyboard hidden, when the button sits low on the screen.
///
/// Android mirrors these values in `SendButtonSwipeDistance` (Kotlin); keep both in step.
public enum SendButtonSwipeDistance {
    /// Up to here a press is still a tap; past it, releasing no longer sends without Return.
    public static let tapSlop: Double = 10
    /// The fill completes and the bubble shows: releasing now sends with Return.
    public static let returnReady: Double = 50
    /// Once ready, the finger has to rise above this to leave ready again.
    public static let leaveReady: Double = 40
    /// How far sideways past the button's edge, or up past its top, the finger may drift before
    /// the slide is abandoned. Sideways is generous: a thumb swiping down arcs.
    public static let sideSlop: Double = 40
    public static let upSlop: Double = 24

    /// The fill, 0...1, for a finger `down` points below where it went down.
    public static func progress(forDown down: Double) -> Double {
        min(max((down - tapSlop) / (returnReady - tapSlop), 0), 1)
    }
}
