import SwiftUI

@main
struct VideoHubApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
                .frame(minWidth: 1080, minHeight: 620)
                .preferredColorScheme(.light)
                .background(Theme.bg)
                .onAppear {
                    Notifier.shared.setup()
                    // `VideoHub --open <path>` preloads files (used for CLI testing).
                    let args = CommandLine.arguments
                    if let flag = args.firstIndex(of: "--open") {
                        let urls = args[(flag + 1)...].map { URL(fileURLWithPath: $0) }
                        model.addVideos(urls: urls)
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
    }
}
