import SwiftUI

/// Primeira abertura: o que a app faz e que permissões vai pedir, e quando.
struct WelcomeView: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84).accessibilityHidden(true)
                Text("Welcome to \(AppInfo.name)").font(.largeTitle.bold())
                Text("A panel of keys and widgets that controls your Mac, in a window, in the menu bar or on your iPad.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 14) {
                Text("Permissions are asked only when needed").font(.headline)
                PermissionList(model: model)
                Text("The app never asks to record the screen, to use Accessibility or for an account.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .padding(18)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 16))
            HStack(spacing: 12) {
                Button("Use on This Mac") { finish(.main) }
                Button("Pair iPad…") { finish(.pairing) }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(32)
        .frame(width: 540)
        .onDisappear { model.finishWelcome() }
    }

    private func finish(_ next: WindowID) {
        model.show(next)
        dismiss()
    }
}
