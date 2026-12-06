import Photos
import SwiftUI

/// Displays capture date, pixel resolution, and exact byte size cleanly at the bottom of a card.
struct MetadataOverlayView: View {
    let asset: PHAsset
    let byteSize: Int64?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label(CleanupFormatters.formatDate(asset.creationDate), systemImage: "calendar")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.92))

                Spacer(minLength: 8)

                if let byteSize {
                    Text(CleanupFormatters.formatBytes(byteSize))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.white.opacity(0.18), in: Capsule())
                }
            }

            HStack(spacing: 10) {
                Label(asset.resolutionText, systemImage: "aspectratio")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.78))

                if let durationText = asset.formattedDuration {
                    Label(durationText, systemImage: "timer")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.78))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 26)
        .padding(.bottom, 14)
        .background(
            LinearGradient(
                colors: [.clear, .black.opacity(0.55), .black.opacity(0.84)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
}
