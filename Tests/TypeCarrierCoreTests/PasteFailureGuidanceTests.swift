import Testing
@testable import TypeCarrierCore

@Suite("PasteFailureGuidance")
struct PasteFailureGuidanceTests {
    @Test("Accessibility failures tell the user to grant permission and retry")
    func accessibilityFailureGuidance() {
        let guidance = PasteFailureGuidance.suggestion(
            status: "需要辅助功能权限",
            detail: "accessibilityTrusted=false"
        )

        #expect(guidance == CarrierCopy.Receiver.pasteNeedsAccessibility)
    }

    @Test("Focus failures explain that the target input may not accept Command-V")
    func focusFailureGuidance() {
        let guidance = PasteFailureGuidance.suggestion(
            status: "当前焦点 TextEdit AXTextArea 未接受 Command-V",
            detail: "commandVPosted=true"
        )

        #expect(guidance == CarrierCopy.Receiver.pasteNotAccepted)
    }

    @Test("Unverified focus failures tell the user to use a text input or manual paste")
    func unverifiedFocusFailureGuidance() {
        let guidance = PasteFailureGuidance.suggestion(
            status: "当前焦点不是可验证的文本输入框",
            detail: "verification=unavailable"
        )

        #expect(guidance == CarrierCopy.Receiver.pasteNotAccepted)
    }

    @Test("Clipboard failures tell the user to retry after checking clipboard access")
    func clipboardFailureGuidance() {
        let guidance = PasteFailureGuidance.suggestion(
            status: "写入剪贴板失败",
            detail: "pasteboardWrite=failed"
        )

        #expect(guidance == CarrierCopy.Receiver.pasteClipboardFailed)
    }

    @Test("Successful paste results do not show recovery guidance")
    func successfulPasteHasNoGuidance() {
        let guidance = PasteFailureGuidance.suggestion(
            status: "已插入 4 个字符到 TextEdit AXTextArea",
            detail: "pasteboardWrite=success"
        )

        #expect(guidance == nil)
    }

    @Test("Successful paste diagnostics are hidden from record detail")
    func successfulPasteDiagnosticsAreHiddenFromRecordDetail() {
        let detail = PasteFailureGuidance.userFacingRecordDetail(
            status: .received,
            detail: "已发送粘贴指令，但无法验证目标输入框 | textChars=256; pasteboardWrite=success; commandVPosted=true"
        )

        #expect(detail == nil)
    }

    @Test("Failure diagnostics become recovery guidance in record detail")
    func failureDiagnosticsBecomeRecoveryGuidanceInRecordDetail() {
        let detail = PasteFailureGuidance.userFacingRecordDetail(
            status: .pasteFailed,
            detail: "已接收文本，但需要辅助功能权限才能自动粘贴 | accessibilityTrusted=false"
        )

        #expect(detail == CarrierCopy.Receiver.pasteNeedsAccessibility)
    }
}
