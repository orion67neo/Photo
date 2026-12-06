import SwiftData
import SwiftUI

@main
struct SwipeCleanApp: App {
    let modelContainer: ModelContainer
    @State private var photoManager = PhotoLibraryManager()

    init() {
        let schema = Schema([
            SafeAssetRecord.self,
            CleanupSessionRecord.self
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            self.modelContainer = try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Failed to initialize SwiftData ModelContainer: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(photoManager)
                .onAppear {
                    photoManager.configure(modelContext: modelContainer.mainContext)
                }
        }
        .modelContainer(modelContainer)
    }
}
