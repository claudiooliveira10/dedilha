import PainelModel
import SwiftUI

struct AIUsageSettings: View {
    let model: AppModel
    @State private var isCopied = false
    @State private var isScriptCopied = false
    @State private var hasScript = false

    var body: some View {
        Form {
            Section {
                Picker("Update", selection: Binding { model.aiUsage.minutes } set: { model.setAIUsageMinutes($0) }) {
                    ForEach(AIUsageSource.choices, id: \.self) { Text("Every \($0) min").tag($0) }
                    Divider()
                    Text("Only when the files change").tag(0)
                }
                if hasScript {
                    LabeledContent("Claude and Codex answer directly") {
                        Button("Update Now") { Task { await model.askAIUsage() } }.disabled(model.aiUsage.isAsking || model.aiUsage.minutes == 0)
                    }
                } else {
                    LabeledContent {
                        Button(isScriptCopied ? "Copied" : "Copy") {
                            NSPasteboard.general.clearContents()
                            isScriptCopied = NSPasteboard.general.setString(AIUsageSource.installCommand, forType: .string)
                        }
                    } label: {
                        Text("Paste this command in Terminal once")
                        Text("It saves a small script that lets the app ask Claude Code and Codex.")
                    }
                }
            } footer: {
                Text("The app asks Claude Code and Codex on this Mac how much you have used. This uses no tokens. It asks only while the widget is on a panel.")
            }
            Section {
                row(.codex, "Codex")
            } footer: {
                Text("Codex writes its limits on this Mac each time you use it. Without the direct answer above, the value shown is from the last time.")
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
                Text("Claude Code gives its limits to its status line in Terminal, on Pro and Max plans, after the first answer. Use it once there before choosing the folder. Without the direct answer above, the values update only when you use it in Terminal.")
            }
            Section {
                Text("The app only reads the percentages and reset times in these folders. It never uses your sign-in to these services. Your iPad receives the percentages.")
                Text("“At this pace” is an estimate by this app, from your average use since the limit last reset.")
            }
        }
        .formStyle(.grouped)
        // Sem um widget no painel, ainda ninguém leu as pastas.
        .task { await model.refreshAIUsage() }
        .task {
            while !Task.isCancelled {
                hasScript = model.aiUsage.hasScript
                try? await Task.sleep(for: .seconds(2))
            }
        }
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
