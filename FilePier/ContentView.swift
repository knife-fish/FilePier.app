import AppKit
import Combine
import SwiftUI

struct ContentView: View {
    @StateObject private var window: WorkspaceTabs
    @State private var windowWidth: CGFloat = 1440
    @State private var sidebarWidth: CGFloat = 260
    private let toolbarControlsWidth: CGFloat = 240

    init() {
        _window = StateObject(wrappedValue: Self.makeTabs())
    }

    private static func makeTabs() -> WorkspaceTabs {
        let fixtureCoordinator = TransferCoordinator(store: InMemoryTransferQueueStore())
        let fixtureCredentials = InMemoryServerCredentialStore()
        return WorkspaceTabs { initial in
            Self.makeState(initial: initial, fixtureCoordinator: fixtureCoordinator, fixtureCredentials: fixtureCredentials)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            FilePierWorkspaceView(
                state: window.active.state,
                openSiteInNewTab: { window.addTab(connectingTo: $0) },
                siteConnectionState: window.connectionState(for:),
                pendingTransferConflicts: window.pendingTransferConflicts,
                selectTransferConflict: { window.select($0) },
                onSidebarWidthChange: { sidebarWidth = $0 }
            )
            .id(window.active.id)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { windowWidth = $0 }
        .toolbar {
            if #available(macOS 26.0, *) {
                titlebarTabs.sharedBackgroundVisibility(.hidden)
            } else {
                titlebarTabs
            }
        }
        .background(WindowTabShortcuts(closeTab: window.closeActiveTab))
        .focusedSceneValue(\.workspaceTabs, WorkspaceTabActions(window: window, count: window.tabs.count))
        .onAppear { window.registerWorkspaces() }
        .onDisappear { window.unregisterWorkspaces() }
    }

    private var titlebarTabs: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            TitlebarTabStrip(
                window: window,
                maxWidth: max(100, windowWidth - sidebarWidth - toolbarControlsWidth)
            )
        }
    }

    private static func makeState(
        initial: Bool,
        fixtureCoordinator: TransferCoordinator,
        fixtureCredentials: InMemoryServerCredentialStore
    ) -> FilePierWorkspaceState {
        let processInfo = ProcessInfo.processInfo
        guard processInfo.arguments.contains("--ui-testing-fixture") else {
            return FilePierWorkspaceState()
        }

        let environment = processInfo.environment
        let fileManager = FileManager.default
        let localRoot = environment["FILEPIER_UI_LOCAL_ROOT"].flatMap { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? fileManager.temporaryDirectory.appendingPathComponent("FilePierUITests/Local", isDirectory: true)
        let remoteRoot = environment["FILEPIER_UI_REMOTE_ROOT"].flatMap { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? fileManager.temporaryDirectory.appendingPathComponent("FilePierUITests/Remote", isDirectory: true)
        let stateRoot = environment["FILEPIER_UI_STATE_ROOT"].flatMap { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? fileManager.temporaryDirectory.appendingPathComponent("FilePierUITests/State", isDirectory: true)

        try? fileManager.createDirectory(at: localRoot, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: remoteRoot, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: stateRoot, withIntermediateDirectories: true)

        let state = FilePierWorkspaceState(
            localFileBrowser: LocalFileBrowserService(),
            localFileTransfer: LocalFileTransferService(),
            savedServerStore: JSONSavedServerStore(
                fileURL: stateRoot.appendingPathComponent("SavedServers.json", isDirectory: false)
            ),
            favoritePlaceStore: JSONFavoritePlaceStore(
                fileURL: stateRoot.appendingPathComponent("FavoritePlaces.json", isDirectory: false)
            ),
            workspacePreferenceStore: JSONWorkspacePreferenceStore(
                fileURL: stateRoot.appendingPathComponent("WorkspacePreferences.json", isDirectory: false)
            ),
            transferCoordinator: fixtureCoordinator,
            siteUsageStore: JSONSiteUsageStore(
                fileURL: stateRoot.appendingPathComponent("SiteUsage.json", isDirectory: false)
            ),
            credentialStore: fixtureCredentials,
            initialLocalDirectoryURL: localRoot,
            initialRemoteDirectoryURL: remoteRoot
        )
        if initial { state.remoteSessionStatus = .connected("UI fixture") }
        return state
    }
}

private struct TitlebarTabStrip: View {
    @ObservedObject var window: WorkspaceTabs
    let maxWidth: CGFloat
    @State private var tabsWidth: CGFloat = 160
    @State private var editingTabID: WorkspaceTabs.Tab.ID?

    var body: some View {
        HStack(spacing: 6) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(window.tabs.enumerated()), id: \.element.id) { index, tab in
                            let selected = window.active.id == tab.id
                            HStack(spacing: 4) {
                                tabLabel(tab, index: index, selected: selected)
                                if window.tabs.count > 1 {
                                    Button { window.close(tab.id) } label: {
                                        Image(systemName: "xmark")
                                            .font(.caption2)
                                            .padding(5)
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel("Close \(tab.title) Tab")
                                    .help("Close Tab")
                                }
                            }
                            .padding(.trailing, 5)
                            .background(
                                Color.primary.opacity(selected && window.tabs.count > 1 ? 0.1 : 0),
                                in: RoundedRectangle(cornerRadius: 4)
                            )
                            .background(TabContextMenu(actions: tabMenu(tab)))
                            .id(tab.id)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { tabsWidth = $0 }
                }
                .frame(width: min(max(tabsWidth, 1), maxWidth), height: 28)
                .onChange(of: window.active.id) { _, id in
                    if editingTabID != id { editingTabID = nil }
                    proxy.scrollTo(id)
                }
                .onChange(of: window.tabs.count) { _, count in
                    if count == 1 { editingTabID = nil }
                }
            }
            Button { window.addTab() } label: {
                Image(systemName: "plus")
                    .padding(5)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("New Tab")
            .accessibilityIdentifier("workspace-add-tab")
            .help("New Tab")
        }
    }

    private func tabLabel(_ tab: WorkspaceTabs.Tab, index: Int, selected: Bool) -> some View {
        let isSingleTab = window.tabs.count == 1
        let isEditing = editingTabID == tab.id && !isSingleTab
        return Button { window.select(tab.id) } label: {
            HStack(spacing: 5) {
                if !isSingleTab {
                    Image(systemName: statusIcon(for: tab.state))
                }
                Text(isSingleTab ? "FilePier" : tab.title)
                    .lineLimit(1)
            }
            .frame(minWidth: isSingleTab ? nil : 90, maxWidth: 180, alignment: .leading)
            .padding(.leading, 8)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("workspace-tab-\(index + 1)")
        .highPriorityGesture(
            TapGesture(count: 2).exclusively(before: TapGesture()).onEnded { tap in
                switch tap {
                case .first: beginRenaming(tab)
                case .second: window.select(tab.id)
                }
            }
        )
        .accessibilityActions {
            if !isSingleTab {
                Button("Rename Tab") { beginRenaming(tab) }
            }
        }
        .opacity(isEditing ? 0 : 1)
        .allowsHitTesting(!isEditing)
        .accessibilityHidden(isEditing)
        .overlay {
            if isEditing {
                InlineTabNameField(
                    title: tab.title,
                    onCommit: { name in
                        if window.tabs.count > 1 { tab.state.setCustomTabTitle(name) }
                        editingTabID = nil
                    },
                    onCancel: { editingTabID = nil }
                )
                .frame(height: 22)
            }
        }
    }

    private func tabMenu(_ tab: WorkspaceTabs.Tab) -> [TabContextMenu.Action] {
        let tabs = window.tabs
        let activeID = window.active.id
        let activeIndex = tabs.firstIndex { $0.id == activeID } ?? 0
        let hasMultipleTabs = tabs.count > 1
        return [
            .init(String(localized: "Rename Tab"), enabled: hasMultipleTabs) { beginRenaming(tab) },
            .separator,
            .init(String(localized: "Close Tab"), enabled: hasMultipleTabs) { window.close(tab.id) },
            .init(String(localized: "Close Other Tabs"), enabled: hasMultipleTabs) {
                window.closeTabs(tabs.filter { $0.id != activeID }.map(\.id))
            },
            .init(String(localized: "Close Tabs to the Left"), enabled: activeIndex > 0) {
                window.closeTabs(tabs.prefix(activeIndex).map(\.id))
            },
            .init(String(localized: "Close Tabs to the Right"), enabled: activeIndex < tabs.count - 1) {
                window.closeTabs(tabs.dropFirst(activeIndex + 1).map(\.id))
            },
            .init(String(localized: "Close All Tabs")) { window.resetToFirstTab() }
        ]
    }

    private func beginRenaming(_ tab: WorkspaceTabs.Tab) {
        guard window.tabs.count > 1 else { return }
        editingTabID = tab.id
    }

    private func statusIcon(for state: FilePierWorkspaceState) -> String {
        switch state.remoteSessionStatus {
        case .idle: return "rectangle"
        case .connecting: return "arrow.trianglehead.clockwise"
        case .failed: return "exclamationmark.circle"
        case .connected: return state.isRemoteConnected ? "bolt.horizontal.circle.fill" : "exclamationmark.circle"
        }
    }
}

/// The native toolbar consumes right-clicks for its display-mode menu.
private struct TabContextMenu: NSViewRepresentable {
    struct Action {
        let title: String
        let enabled: Bool
        let perform: (() -> Void)?

        static let separator = Action("", enabled: false, perform: nil)

        init(_ title: String, enabled: Bool = true, perform: (() -> Void)?) {
            self.title = title
            self.enabled = enabled
            self.perform = perform
        }
    }

    let actions: [Action]

    func makeNSView(context: Context) -> Region {
        Region()
    }

    func updateNSView(_ view: Region, context: Context) {
        view.actions = actions
    }

    static func dismantleNSView(_ view: Region, coordinator: Void) {
        view.removeMonitor()
    }

    final class Region: NSView {
        var actions: [Action] = []
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeMonitor()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      event.type == .rightMouseDown || event.modifierFlags.contains(.control),
                      !self.isHiddenOrHasHiddenAncestor,
                      let superview = self.superview,
                      superview.visibleRect.contains(superview.convert(event.locationInWindow, from: nil)),
                      self.visibleRect.contains(self.convert(event.locationInWindow, from: nil)) else { return event }
                let location = self.convert(event.locationInWindow, from: nil)
                DispatchQueue.main.async { [weak self] in self?.showMenu(at: location) }
                return nil
            }
        }

        func removeMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        private func showMenu(at location: NSPoint) {
            guard window != nil else { return }
            let menu = NSMenu()
            menu.autoenablesItems = false
            for action in actions {
                guard action.perform != nil else {
                    menu.addItem(.separator())
                    continue
                }
                let item = NSMenuItem(title: action.title, action: #selector(performAction(_:)), keyEquivalent: "")
                item.target = self
                item.isEnabled = action.enabled
                item.representedObject = action
                menu.addItem(item)
            }
            menu.popUp(positioning: nil, at: location, in: self)
        }

        @objc private func performAction(_ sender: NSMenuItem) {
            (sender.representedObject as? Action)?.perform?()
        }
    }
}

private struct InlineTabNameField: NSViewRepresentable {
    let title: String
    let onCommit: (String) -> Void
    let onCancel: () -> Void

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: title)
        field.focusRingType = .none
        field.setAccessibilityLabel(String(localized: "Tab Name"))
        field.setAccessibilityIdentifier("workspace-inline-tab-name")
        context.coordinator.monitorKeys(in: field)
        DispatchQueue.main.async { [weak field] in
            guard let field, field.window?.makeFirstResponder(field) == true else { return }
            field.selectText(nil)
        }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.onCommit = onCommit
        context.coordinator.onCancel = onCancel
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onCommit: onCommit, onCancel: onCancel)
    }

    static func dismantleNSView(_ field: NSTextField, coordinator: Coordinator) {
        coordinator.removeMonitor()
    }

    final class Coordinator {
        var onCommit: (String) -> Void
        var onCancel: () -> Void
        private var monitor: Any?

        init(onCommit: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
            self.onCommit = onCommit
            self.onCancel = onCancel
        }

        func monitorKeys(in field: NSTextField) {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak field] event in
                guard let self, let field, let window = field.window, event.window === window,
                      let editor = field.currentEditor() as? NSTextView,
                      window.firstResponder === editor, !editor.hasMarkedText() else { return event }
                switch event.keyCode {
                case 36, 76: // Return and keypad Enter
                    self.onCommit(editor.string)
                case 53: // Escape
                    self.onCancel()
                default:
                    return event
                }
                return nil
            }
        }

        func removeMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }
    }
}

@MainActor
final class WorkspaceTabs: ObservableObject {
    struct Tab: Identifiable {
        let id = UUID()
        let state: FilePierWorkspaceState
        var title: String { state.tabTitle }
    }

    @Published private(set) var tabs: [Tab]
    @Published private var selectedID: Tab.ID
    private let makeState: (Bool) -> FilePierWorkspaceState
    private var observations: [Tab.ID: AnyCancellable] = [:]

    init(makeState: @escaping (Bool) -> FilePierWorkspaceState) {
        self.makeState = makeState
        let tab = Tab(state: makeState(true))
        tabs = [tab]
        selectedID = tab.id
        observe(tab)
    }

    var active: Tab { tabs.first { $0.id == selectedID } ?? tabs[0] }

    var pendingTransferConflicts: [Tab] {
        tabs.filter { $0.state.transferConflictResolutionRequest != nil }
    }

    func select(_ id: Tab.ID) {
        guard tabs.contains(where: { $0.id == id }) else { return }
        selectedID = id
    }

    func select(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        select(tabs[index].id)
    }

    func addTab(connectingTo server: ServerProfile? = nil) {
        let tab = Tab(state: makeState(false))
        tab.state.transferCoordinator.registerWorkspace(tab.state)
        observe(tab)
        tabs.append(tab)
        select(tab.id)
        if let server {
            tab.state.selectServer(server)
            tab.state.connectRemoteSession()
        }
    }

    func close(_ id: Tab.ID) {
        closeTabs([id])
    }

    func closeTabs(_ ids: [Tab.ID]) {
        let closingIDs = Set(ids)
        let remaining = tabs.filter { !closingIDs.contains($0.id) }
        guard !remaining.isEmpty, remaining.count < tabs.count else { return }
        if closingIDs.contains(selectedID) {
            let precedingTab = tabs.prefix { $0.id != selectedID }.last { !closingIDs.contains($0.id) }
            selectedID = (precedingTab ?? remaining[0]).id
        }
        for tab in tabs where closingIDs.contains(tab.id) {
            observations.removeValue(forKey: tab.id)
            tab.state.transferCoordinator.unregisterWorkspace(tab.state)
            tab.state.disconnectRemoteSession()
        }
        tabs = remaining
    }

    func resetToFirstTab() {
        let first = tabs[0]
        closeTabs(tabs.dropFirst().map(\.id))
        select(first.id)
        first.state.setCustomTabTitle("")
    }

    func closeActiveTab() -> Bool {
        guard tabs.count > 1 else { return false }
        close(active.id)
        return true
    }

    func registerWorkspaces() {
        for tab in tabs { tab.state.transferCoordinator.registerWorkspace(tab.state) }
    }

    func unregisterWorkspaces() {
        for tab in tabs { tab.state.transferCoordinator.unregisterWorkspace(tab.state) }
    }

    func connectionState(for server: ServerProfile) -> SiteConnectionState {
        var status = active.state.connectionState(for: server)
        for tab in tabs {
            switch tab.state.connectionState(for: server) {
            case .connected(let details): return .connected(details)
            case .connecting: status = .connecting
            case .idle, .failed: break
            }
        }
        return status
    }

    private func observe(_ tab: Tab) {
        observations[tab.id] = tab.state.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }
}

struct WorkspaceTabActions {
    let window: WorkspaceTabs
    let count: Int
}

extension FocusedValues {
    @Entry var workspaceTabs: WorkspaceTabActions?
}

/// Let AppKit handle Close Window when there is only one workspace tab.
private struct WindowTabShortcuts: NSViewRepresentable {
    let closeTab: () -> Bool

    func makeNSView(context: Context) -> ShortcutView {
        ShortcutView()
    }

    func updateNSView(_ view: ShortcutView, context: Context) {
        view.closeTab = closeTab
    }

    static func dismantleNSView(_ view: ShortcutView, coordinator: Void) {
        view.removeMonitor()
    }

    final class ShortcutView: NSView {
        var closeTab: (() -> Bool)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeMonitor()
            guard let window else { return }
            window.tabbingMode = .disallowed
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      window.attachedSheet == nil,
                      event.modifierFlags.intersection([.command, .option, .shift, .control]) == .command,
                      event.charactersIgnoringModifiers == "w",
                      self.closeTab?() == true else { return event }
                return nil
            }
        }

        func removeMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }
    }
}

#Preview {
    ContentView()
}
