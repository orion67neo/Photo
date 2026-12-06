import Photos
import SwiftData
import SwiftUI

struct SafeListView: View {
    @Environment(PhotoLibraryManager.self) private var photoManager
    @Query(sort: \SafeAssetRecord.dateAdded, order: .reverse) private var safeRecords: [SafeAssetRecord]

    @State private var assetsByID: [String: PHAsset] = [:]
    @State private var selectedRecordToUnmark: SafeAssetRecord?
    @State private var showUnmarkAllConfirm: Bool = false

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        Group {
            if safeRecords.isEmpty {
                emptyStateView
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Các mục bên dưới luôn được giữ an toàn và tự động ẩn khỏi danh sách dọn dẹp. Chạm vào mục bất kỳ nếu muốn bỏ đánh dấu.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 16)
                            .padding(.top, 8)

                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(safeRecords) { record in
                                safeGridCell(for: record)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 20)
                    }
                }
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Đã đánh dấu an toàn")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !safeRecords.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Bỏ tất cả", role: .destructive) {
                        showUnmarkAllConfirm = true
                    }
                    .foregroundStyle(.red)
                }
            }
        }
        .onAppear {
            loadAssets()
        }
        .onChange(of: safeRecords.count) { _, _ in
            loadAssets()
        }
        .confirmationDialog(
            "Bỏ đánh dấu an toàn?",
            isPresented: Binding(
                get: { selectedRecordToUnmark != nil },
                set: { if !$0 { selectedRecordToUnmark = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let record = selectedRecordToUnmark {
                Button("Bỏ đánh dấu (Cho phép dọn lại)", role: .destructive) {
                    photoManager.unmarkAsSafe(localIdentifier: record.localIdentifier)
                    HapticManager.shared.tap()
                    selectedRecordToUnmark = nil
                }
            }
            Button("Hủy", role: .cancel) {
                selectedRecordToUnmark = nil
            }
        } message: {
            Text("Mục này sẽ xuất hiện trở lại trong các bộ lọc dọn dẹp.")
        }
        .confirmationDialog(
            "Bỏ đánh dấu tất cả \(safeRecords.count) mục?",
            isPresented: $showUnmarkAllConfirm,
            titleVisibility: .visible
        ) {
            Button("Bỏ đánh dấu tất cả", role: .destructive) {
                photoManager.unmarkAllSafe()
                HapticManager.shared.undo()
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Toàn bộ ảnh và video trong danh sách an toàn sẽ có thể được duyệt dọn lại.")
        }
    }

    private func safeGridCell(for record: SafeAssetRecord) -> some View {
        let asset = assetsByID[record.localIdentifier]

        return Button {
            selectedRecordToUnmark = record
        } label: {
            ZStack {
                if let asset {
                    AssetThumbnailView(
                        asset: asset,
                        targetSize: CGSize(width: 240, height: 240)
                    )
                } else {
                    ZStack {
                        Color(.tertiarySystemFill)
                        VStack(spacing: 4) {
                            Image(systemName: "photo.badge.minus")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                            Text("Đã xóa khỏi Ảnh")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 4)
                        }
                    }
                }

                VStack {
                    HStack {
                        if let asset, asset.isVideo {
                            Text(asset.formattedDuration ?? "VIDEO")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 3)
                                .background(.black.opacity(0.65), in: Capsule())
                        }
                        Spacer()
                        Image(systemName: "checkmark.shield.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(5)
                            .background(Color.orange, in: Circle())
                    }
                    .padding(6)

                    Spacer()

                    if record.byteSize > 0 {
                        HStack {
                            Text(CleanupFormatters.formatBytes(record.byteSize))
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(.black.opacity(0.65), in: Capsule())
                            Spacer()
                        }
                        .padding(6)
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.orange.opacity(0.55), lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }

    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.shield")
                .font(.system(size: 46))
                .foregroundStyle(.orange)
            Text("Chưa có mục nào trong Danh sách an toàn")
                .font(.headline)
                .multilineTextAlignment(.center)
            Text("Khi đang dọn dẹp, hãy vuốt lên hoặc chạm icon Khiên để giữ vĩnh viễn những kỷ niệm quan trọng.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func loadAssets() {
        let identifiers = safeRecords.map(\.localIdentifier)
        assetsByID = photoManager.fetchAssets(forLocalIdentifiers: identifiers)
    }
}
