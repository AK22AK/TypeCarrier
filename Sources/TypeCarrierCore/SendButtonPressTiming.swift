import Foundation

/// How long a press on the send button means what. The send button only sends on a short tap;
/// a press held past `holdArmed` can never send (releasing it cancels), and one held to
/// `menuOpens` opens the send-mode menu. The gap is the safety zone: a long press that falls
/// short must not send in the very mode the person was trying to switch away from.
///
/// Android mirrors these values in `SendButtonPressTiming` (Kotlin); keep both in step.
public enum SendButtonPressTiming {
    /// From here on the press is a long press: the button shows the hold ring and releasing cancels.
    public static let holdArmed: Duration = .milliseconds(300)
    /// The hold ring completes and the send-mode menu opens.
    public static let menuOpens: Duration = .milliseconds(1000)
}
