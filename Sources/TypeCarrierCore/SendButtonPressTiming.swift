import Foundation

/// How long a press on the send button means what, when "长按发送并回车" is on. A short tap
/// sends without Return; a press held past `holdArmed` can no longer send that way (releasing
/// it cancels), and one held to `returnReady` sends with Return on release. The gap is the
/// safety zone: a long press that falls short sends nothing rather than the wrong thing.
///
/// Android mirrors these values in `SendButtonPressTiming` (Kotlin); keep both in step.
public enum SendButtonPressTiming {
    /// From here on the press is a long press: the hold fill starts and releasing cancels.
    public static let holdArmed: Duration = .milliseconds(300)
    /// The hold fill completes and the bubble shows: releasing now sends with Return.
    public static let returnReady: Duration = .milliseconds(1000)
}
