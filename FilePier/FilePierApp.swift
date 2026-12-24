import SwiftUI

@main
struct FilePierApp: App {
    init() {
        AppConfiguration.validate()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .defaultSize(width: 1440, height: 900)
        .windowResizability(.contentSize)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands { WorkspaceTabCommands() }
    }
}

private struct WorkspaceTabCommands: Commands {
    @FocusedValue(\.workspaceTabs) private var tabs

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("New Tab") { tabs?.window.addTab() }
                .keyboardShortcut("t")
                .disabled(tabs == nil)
            Button("Close Tab") { _ = tabs?.window.closeActiveTab() }
                .disabled((tabs?.count ?? 0) < 2)
        }

        CommandMenu("Tabs") {
            ForEach(1...9, id: \.self) { number in
                Button("Select Tab \(number)") { tabs?.window.select(at: number - 1) }
                    .keyboardShortcut(KeyEquivalent(Character(String(number))))
                    .disabled((tabs?.count ?? 0) < number)
            }
        }
    }
}
