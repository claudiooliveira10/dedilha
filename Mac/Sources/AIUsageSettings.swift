import PainelModel
import SwiftUI

struct AIUsageSettings: View {
    let model: AppModel
    @State private var isCopied = false

    var body: some View {
        Form {
            Section {
                row(.codex, "Codex")
            } footer: {
                Text("Codex writes its limits on this Mac each time you use it. The value shown is from the last time.")
            }
            Section {
                LabeledContent {
                    Button(isCopied ? "Copied" : "Copy") {
                        NSPasteboard.general.clearContents()
                        isCopied = NSPasteboard.general.setString(AIUsageSource.claudeCommand, forType: .string)
                    }
                } label: {
                    Text("1. Set this command as the status line of Claude Code")
                    Text(verbatim: AIUsageSource.claudeCommand).font(.caption.monospaced()).textSelection(.enabled)
                }
                row(.claude, "2. Claude")
            } footer: {
                Text("Claude Code gives its limits to its status line in Terminal, on Pro and Max plans, after the first answer. Use it once there before choosing the folder. The values update only when you use it in Terminal.")
            }
            Section {
                Text("The app only reads the percentages and reset times in these folders. It never uses your sign-in to these services. Your iPad receives the percentages.")
                Text("“At this pace” is an estimate by this app, from your average use since the limit last reset.")
            }
        }
        .formStyle(.grouped)
        // Sem um widget no painel, ainda ninguém leu as pastas.
        .task { await model.refreshAIUsage() }
    }

    private func row(_ service: AIUsage.Service, _ title: LocalizedStringKey) -> some View {
        LabeledContent {
            if model.aiUsage.folders[service] == nil {
                Button("Choose Folder…") { Task { await model.aiUsage.choose(service); await model.refreshAIUsage() } }
            } else {
                Button("Turn Off") { model.aiUsage.turnOff(service); Task { await model.refreshAIUsage() } }
            }
        } label: {
            Text(title)
            if model.aiUsage.folders[service] == nil { Text("Off") }
            else if let usage = model.aiUsage.latest[service] { Text("On. Last reading: \(usage.readAt.formatted(date: .abbreviated, time: .shortened))") }
            else { Text("On, but there are no limits in this folder yet") }
        }
    }
}
