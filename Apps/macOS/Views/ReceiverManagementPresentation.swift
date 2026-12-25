import TypeCarrierCore

/// Shared presentation for the windows and menu; paste permission never blocks receiving.
struct ReceiverManagementPresentation: Equatable {
    let canReceive: Bool
    let level: StatusLevel
    /// One line for the menu and the main window, only when something needs attention.
    let issueTitle: String?

    init(summary: ReceiverStatusSummary, accessibilityTrusted: Bool) {
        canReceive = summary.hasUsableEndpoint && !summary.requiresGlobalAttention
        // Cannot receive is an error; partly working or no paste permission is a warning.
        if !canReceive {
            level = .error
            issueTitle = "暂时无法接收"
        } else if summary.overallHealth != .ok {
            level = .warning
            issueTitle = "部分接收入口异常"
        } else if !accessibilityTrusted {
            level = .warning
            issueTitle = "自动粘贴需要授权"
        } else {
            level = .ok
            issueTitle = nil
        }
    }

    var needsAttention: Bool { issueTitle != nil }
}
