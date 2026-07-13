import SwiftUI

@main
@MainActor
struct FramelyApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
                .frame(minWidth: 1080, minHeight: 620)
                .preferredColorScheme(.light)
                .background(Theme.bg)
                .onAppear {
                    // hiddenTitleBar windows are movable by background drags and
                    // zoom on background double-clicks — both fire while using
                    // in-window drag controls (the trim slider), moving/resizing
                    // the window mid-scrub. Kill background-drag handling entirely.
                    for window in NSApplication.shared.windows {
                        window.isMovableByWindowBackground = false
                    }
                    Notifier.shared.setup()
                    // Interactive edits (trim/format/quality pickers) mutate
                    // VideoItem.settings directly via bindings, bypassing
                    // AppModel's own methods — catch those on the way out
                    // rather than only saving at explicit add/remove points.
                    NotificationCenter.default.addObserver(
                        forName: NSApplication.willTerminateNotification, object: nil, queue: .main
                    ) { _ in
                        Persistence.save(items: model.items, records: model.records)
                    }
                    // `Framely --open <path>` preloads files (used for CLI testing).
                    let args = CommandLine.arguments
                    if let flag = args.firstIndex(of: "--open") {
                        let urls = args[(flag + 1)...].map { URL(fileURLWithPath: $0) }
                        model.addVideos(urls: urls)
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        // Without this, SwiftUI's default `.automatic` resizability keeps
        // trying to resize the window to match the content's *ideal* size on
        // every re-render — so any transient content-size change (the trim
        // slider's nested GeometryReaders re-laying-out on every drag update,
        // Extract Audio's reveal content) could visibly grow/shrink the
        // window. `.contentMinSize` uses the content once to set the
        // window's minimum size, then lets the user resize freely without
        // the window chasing content afterward.
        .windowResizability(.contentMinSize)
    }
}
