import AppKit
import SwiftUI
import TypeCarrierCore

struct FunctionTestPage: View {
    @ObservedObject var store: MacCarrierStore
    @Environment(\.dismiss) private var dismiss
    @State private var testText = ""
    @State private var hasPressedReturn = false
    @State private var focusRequest = 0
    @State private var isRunningPasteSelfTest = false
    @State private var pasteSelfTestResult: PasteInjectionResult?
    @State private var lastPasteSelfTestText: String?


    private var didPassPasteSelfTest: Bool {
        guard let lastPasteSelfTestText else {
            return false
        }
        return testText.contains(lastPasteSelfTestText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("功能测试").font(.headline)
                Text("点一下输入框，再从手机发送一段文字；或者只测试本机粘贴。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            FunctionTestInputView(text: $testText, focusRequest: focusRequest) {
                hasPressedReturn = true
            }
            .frame(height: 170)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.separator) }
            result
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .topLeading)
            HStack {
                Button("测试本机粘贴", action: runPasteSelfTest)
                    .disabled(isRunningPasteSelfTest)
                Button("清空", action: reset)
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    @ViewBuilder private var result: some View {
        if isRunningPasteSelfTest {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("正在粘贴")
            }
        } else if let pasteSelfTestResult {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                StatusMark(didPassPasteSelfTest ? .ok : .warning, size: 12)
                Text(didPassPasteSelfTest ? "粘贴正常" : "\(pasteSelfTestResult.status)\n\(pasteSelfTestResult.fullDetail)")
                    .textSelection(.enabled)
                    .lineLimit(3)
            }
        } else if hasPressedReturn {
            Label("已收到回车", systemImage: "return")
        }
    }

    private func reset() {
        testText = ""
        hasPressedReturn = false
        pasteSelfTestResult = nil
        lastPasteSelfTestText = nil
        isRunningPasteSelfTest = false
    }

    private func runPasteSelfTest() {
        testText = ""
        hasPressedReturn = false
        pasteSelfTestResult = nil
        isRunningPasteSelfTest = true

        let testText = "TypeCarrier paste test \(Int(Date().timeIntervalSince1970))"
        lastPasteSelfTestText = testText
        focusRequest += 1

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            store.enqueuePaste(text: testText) { result in
                pasteSelfTestResult = result
                isRunningPasteSelfTest = false
            }
        }
    }
}

private struct FunctionTestInputView: NSViewRepresentable {
    @Binding var text: String
    let focusRequest: Int
    let onReturn: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false

        let textView = ReturnObservingTextView()
        textView.delegate = context.coordinator
        textView.onReturn = onReturn
        textView.string = text
        textView.font = .systemFont(ofSize: NSFont.systemFontSize)
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 10, height: 10)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? ReturnObservingTextView else {
            return
        }

        textView.onReturn = onReturn
        if textView.string != text {
            textView.string = text
        }
        context.coordinator.focusIfNeeded(
            request: focusRequest,
            textView: textView
        )
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        @Binding private var text: String
        private var lastHandledFocusRequest = 0

        init(text: Binding<String>) {
            _text = text
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else {
                return
            }

            text = textView.string
        }

        func focusIfNeeded(request: Int, textView: NSTextView) {
            guard request != lastHandledFocusRequest else {
                return
            }

            lastHandledFocusRequest = request
            DispatchQueue.main.async {
                textView.window?.makeFirstResponder(textView)
            }
        }
    }

    final class ReturnObservingTextView: NSTextView {
        var onReturn: (() -> Void)?

        override func insertNewline(_ sender: Any?) {
            onReturn?()
            super.insertNewline(sender)
        }
    }
}

