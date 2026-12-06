import Photos
import SwiftUI

struct ContentView: View {
    @Environment(PhotoLibraryManager.self) private var photoManager
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if photoManager.hasLibraryAccess {
                HomeDashboardView()
            } else {
                PermissionView()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                photoManager.refreshAuthorizationStatus()
            }
        }
    }
}
