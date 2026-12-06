import Photos
import SwiftUI

struct TrashGridCellView: View {
    let asset: PHAsset
    let isSelectedForDeletion: Bool
    let byteSize: Int64?
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            ZStack {
                AssetThumbnailView(
                    asset: asset,
                    targetSize: CGSize(width: 240, height: 240),
                    contentMode: .fill
                )
                .opacity(isSelectedForDeletion ? 1.0 : 0.42)

                VStack {
                    HStack {
                        mediaBadge
                        Spacer()
                        selectionIndicator
                    }
                    .padding(6)

                    Spacer()

                    HStack {
                        if let byteSize {
                            Text(CleanupFormatters.formatBytes(byteSize))
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(.black.opacity(0.68), in: Capsule())
                        }
                        Spacer()
                    }
                    .padding(6)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isSelectedForDeletion ? Color.red : Color.secondary.opacity(0.35),
                        lineWidth: isSelectedForDeletion ? 2.5 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isSelectedForDeletion ? "Đang chọn xóa, chạm để giữ lại" : "Đã bỏ chọn, chạm để chọn xóa")
    }

    @ViewBuilder
    private var mediaBadge: some View {
        if asset.isVideo {
            HStack(spacing: 3) {
                Image(systemName: "video.fill")
                if let duration = asset.formattedDuration {
                    Text(duration)
                }
            }
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background(.black.opacity(0.65), in: Capsule())
        } else if asset.isLivePhoto {
            Image(systemName: "livephoto")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .padding(4)
                .background(.black.opacity(0.65), in: Circle())
        }
    }

    private var selectionIndicator: some View {
        ZStack {
            Circle()
                .fill(isSelectedForDeletion ? Color.red : Color.black.opacity(0.55))
                .frame(width: 24, height: 24)

            if isSelectedForDeletion {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
            } else {
                Circle()
                    .strokeBorder(.white.opacity(0.85), lineWidth: 1.5)
                    .frame(width: 22, height: 22)
            }
        }
    }
}
