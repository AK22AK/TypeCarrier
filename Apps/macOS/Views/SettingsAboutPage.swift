import AppKit
import SwiftUI

struct SettingsAboutPage: View {
    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 88, height: 88)
                .accessibilityHidden(true)
            Text("TypeCarrier")
                .font(.title2.weight(.semibold))
                .padding(.top, 10)
            Text("手机输入，Mac 接收。")
                .foregroundStyle(.secondary)
                .padding(.top, 4)
            Text("版本 \(appVersionText)")
                .font(.callout)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .padding(.top, 12)
            HStack(spacing: 20) {
                Link("下载其他平台", destination: URL(string: "https://github.com/AK22AK/TypeCarrier/releases")!)
                Link("项目源码", destination: URL(string: "https://github.com/AK22AK/TypeCarrier")!)
            }
            .font(.callout)
            .padding(.top, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var appVersionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "未知"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        return build.map { "\(version) (\($0))" } ?? version
    }
}
