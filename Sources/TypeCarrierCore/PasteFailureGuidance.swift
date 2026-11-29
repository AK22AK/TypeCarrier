import Foundation

public enum PasteFailureGuidance {
    public static func userFacingRecordDetail(status _: CarrierRecord.Status, detail: String?) -> String? {
        guard let detail, !detail.isEmpty else {
            return nil
        }

        return suggestion(status: detail, detail: detail)
    }

    public static func suggestion(status: String, detail: String? = nil) -> String? {
        let text = [status, detail].compactMap { $0 }.joined(separator: " ")

        if text.contains("需要辅助功能权限")
            || text.contains("Accessibility permission required")
            || text.contains("accessibilityTrusted=false") {
            return CarrierCopy.Receiver.pasteNeedsAccessibility
        }

        if text.contains("未接受 Command-V")
            || text.contains("did not accept Command-V")
            || text.contains("不是可验证的文本输入框")
            || text.contains("verification=unavailable")
            || text.contains("发送 Command-V 失败")
            || text.contains("Failed to post Command-V") {
            return CarrierCopy.Receiver.pasteNotAccepted
        }

        if text.contains("写入剪贴板失败")
            || text.contains("Failed to write clipboard")
            || text.contains("pasteboardWrite=failed") {
            return CarrierCopy.Receiver.pasteClipboardFailed
        }

        if text.contains("粘贴失败") || text.contains("paste.injection.failed") {
            return CarrierCopy.Receiver.pasteFailed
        }

        return nil
    }
}
