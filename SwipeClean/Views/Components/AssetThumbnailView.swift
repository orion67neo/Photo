import Photos
import SwiftUI
import UIKit

/// Reusable async thumbnail loader for grid cells and month summaries.
struct AssetThumbnailView: View {
    let asset: PHAsset?
    var targetSize: CGSize = CGSize(width: 240, height: 240)
    var contentMode: ContentMode = .fill

    @Environment(PhotoLibraryManager.self) private var photoManager
    @Environment(\.displayScale) private var displayScale

    @State private var image: UIImage?
    @State private var requestID: PHImageRequestID = PHInvalidImageRequestID

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color(.tertiarySystemFill)

                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                } else {
                    Image(systemName: asset?.isVideo == true ? "video" : "photo")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .task(id: asset?.localIdentifier) {
            loadThumbnail()
        }
        .onDisappear {
            cancelPendingRequest()
        }
    }

    private func loadThumbnail() {
        cancelPendingRequest()
        guard let asset else {
            image = nil
            return
        }

        let pixelSize = CGSize(
            width: max(targetSize.width * displayScale, 120),
            height: max(targetSize.height * displayScale, 120)
        )

        requestID = photoManager.requestThumbnail(for: asset, targetSize: pixelSize) { loadedImage in
            if let loadedImage {
                self.image = loadedImage
            }
        }
    }

    private func cancelPendingRequest() {
        if requestID != PHInvalidImageRequestID {
            photoManager.cancelImageRequest(requestID)
            requestID = PHInvalidImageRequestID
        }
    }
}
