import AppKit
import UniformTypeIdentifiers
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let output = URL(fileURLWithPath: CommandLine.arguments[1])
DispatchQueue.main.async {
    app.activate(ignoringOtherApps: true)
    let panel = NSOpenPanel()
    panel.title = "Choose a HomeView photo"
    panel.prompt = "Choose"
    panel.allowedContentTypes = [.image]
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    if panel.runModal() == .OK, let url = panel.url {
        do {
            let data = try Data(contentsOf: url)
            if data.count <= 75_000_000 { try data.write(to: output, options: .atomic) }
        } catch { }
    }
    app.terminate(nil)
}
app.run()
