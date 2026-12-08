import SwiftUI
import AppKit

/// Every project window's Project, so a folder is only open in one window, the Planner can find
/// its project, and everything is saved on quit.
final class ProjectRegistry: ObservableObject {
    static let shared = ProjectRegistry()

    private struct Entry { weak var project: Project? }
    private var entries: [Entry] = []
    /// Changes when a window opens, closes or loads a project.
    @Published private(set) var revision = 0
    /// Opens a project folder in a new window. Set by the project windows (it comes from the environment).
    var openWindow: ((URL) -> Void)?
    /// Whether a window has already reopened the last project in this launch.
    var restoredLastProject = false

    /// Projects whose windows are open.
    var projects: [Project] { entries.compactMap(\.project).filter { !$0.windowClosed } }

    func add(_ project: Project) {
        entries.removeAll { $0.project == nil }
        entries.append(Entry(project: project))
    }

    func project(for root: URL) -> Project? {
        let path = root.standardizedFileURL.path
        return projects.first { $0.root?.standardizedFileURL.path == path }
    }

    func changed() {
        DispatchQueue.main.async { self.revision += 1 }
    }

    func saveAll() { projects.forEach { $0.saveIfNeeded() } }
}

/// The project in the focused window, for the menu commands.
struct FocusedProjectKey: FocusedValueKey {
    typealias Value = Project
}

extension FocusedValues {
    var project: Project? {
        get { self[FocusedProjectKey.self] }
        set { self[FocusedProjectKey.self] = newValue }
    }
}

/// One project window. `root` is the window's scene value, so macOS reopens the same
/// project in each window after a restart.
struct ProjectWindow: View {
    @Binding var root: URL?
    @StateObject private var project = Project()
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ContentView()
            .environmentObject(project)
            .focusedSceneValue(\.project, project)
            // Small enough to sit beside Marginalia on a laptop screen.
            .frame(minWidth: 600, minHeight: 440)
            .background(ProjectWindowObserver(project: project))
            .onAppear(perform: start)
            .onChange(of: project.root) { newRoot in
                if root != newRoot { root = newRoot }
            }
    }

    private func start() {
        ProjectRegistry.shared.openWindow = { url in openWindow(id: "project", value: url) }
        if let root = root {
            if project.root == nil, FileManager.default.fileExists(atPath: root.path) { project.load(root: root) }
            return
        }
        // A fresh window: the first one in a launch reopens the last project, unless a restored
        // window already has it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            let registry = ProjectRegistry.shared
            guard !registry.restoredLastProject, project.root == nil else { return }
            registry.restoredLastProject = true
            if let path = UserDefaults.standard.string(forKey: "lastProject"),
               registry.project(for: URL(fileURLWithPath: path)) != nil { return }
            project.restoreLastProject()
        }
    }
}

/// Saves when the window loses focus (if autosave is on) and always when it closes.
struct ProjectWindowObserver: NSViewRepresentable {
    let project: Project

    func makeNSView(context: Context) -> ObserverView {
        let v = ObserverView()
        v.project = project
        return v
    }

    func updateNSView(_ v: ObserverView, context: Context) {
        v.project = project
    }

    final class ObserverView: NSView {
        weak var project: Project?
        private var observers: [NSObjectProtocol] = []

        deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach { NotificationCenter.default.removeObserver($0) }
            observers = []
            guard let window = window else { return }
            project?.window = window
            let center = NotificationCenter.default
            observers.append(center.addObserver(forName: NSWindow.didResignKeyNotification, object: window,
                                                queue: .main) { [weak self] _ in
                self?.project?.autosave()
            })
            observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: window,
                                                queue: .main) { [weak self] _ in
                guard let project = self?.project else { return }
                project.saveIfNeeded()
                project.windowClosed = true
                ProjectRegistry.shared.changed()
            })
        }
    }
}

/// A Planner window, one per project (the scene value is the project folder).
struct PlannerWindow: View {
    let root: URL?
    @ObservedObject private var registry = ProjectRegistry.shared

    var body: some View {
        let _ = registry.revision
        if let root = root, let project = registry.project(for: root) {
            PlannerView()
                .environmentObject(project)
                .focusedSceneValue(\.project, project)
                .navigationTitle("Planner — \(root.lastPathComponent)")
        } else {
            Text("Open this project in TeXDesk to see its planner.")
                .foregroundStyle(.secondary)
                .frame(minWidth: 420, maxWidth: .infinity, minHeight: 240, maxHeight: .infinity)
                .navigationTitle("Planner")
        }
    }
}
