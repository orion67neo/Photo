import Photos
import SwiftUI

struct TrashReviewSheet: View {
    var categoryTitle: String = "Dọn dẹp thư viện"
    var onDeleteSuccess: ((Int, Int64) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(PhotoLibraryManager.self) private var photoManager

    @State private var deselectedIDs: Set<String> = []
    @State private var resolvedSizes: [String: Int64] = [:]
    @State private var errorMessage: String?
    @State private var showRestoreAllConfirm: Bool = false

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    private var selectedAssets: [PHAsset] {
        photoManager.trashQueue.filter { !deselectedIDs.contains($0.localIdentifier) }
    }

    private var selectedTotalBytes: Int64 {
        selectedAssets.reduce(0) { sum, asset in
            let size = resolvedSizes[asset.localIdentifier]
                ?? photoManager.sizeCache.cachedSize(for: asset.localIdentifier)
                ?? 0
            return sum + size
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if photoManager.trashQueue.isEmpty {
                    emptyQueueView
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(photoManager.trashQueue, id: \.localIdentifier) { asset in
                                let isSelected = !deselectedIDs.contains(asset.localIdentifier)
                                TrashGridCellView(
                                    asset: asset,
                                    isSelectedForDeletion: isSelected,
                                    byteSize: resolvedSizes[asset.localIdentifier] ?? photoManager.sizeCache.cachedSize(for: asset.localIdentifier)
                                ) {
                                    toggleSelection(for: asset)
                                }
                            }
                        }
                        .padding(12)
                    }
                    .safeAreaInset(edge: .bottom) {
                        bottomDeleteDock
                    }
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Duyệt lại thùng rác")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Đóng") {
                        commitDeselectedRestoresIfAny()
                        dismiss()
                    }
                    .disabled(photoManager.isDeletingBatch)
                }

                if !photoManager.trashQueue.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            if deselectedIDs.isEmpty {
                                Button {
                                    deselectedIDs = Set(photoManager.trashQueue.map(\.localIdentifier))
                                    HapticManager.shared.tap()
                                } label: {
                                    Label("Bỏ chọn tất cả", systemImage: "circle")
                                }
                            } else {
                                Button {
                                    deselectedIDs.removeAll()
                                    HapticManager.shared.tap()
                                } label: {
                                    Label("Chọn lại tất cả", systemImage: "checkmark.circle.fill")
                                }
                            }

                            Button(role: .destructive) {
                                showRestoreAllConfirm = true
                            } label: {
                                Label("Dọn sạch hàng chờ (Giữ tất cả)", systemImage: "arrow.uturn.backward")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .disabled(photoManager.isDeletingBatch)
                    }
                }
            }
            .task {
                let sizes = await photoManager.sizeCache.resolveSizes(for: photoManager.trashQueue)
                resolvedSizes = sizes
            }
            .confirmationDialog(
                "Khôi phục toàn bộ hàng chờ?",
                isPresented: $showRestoreAllConfirm,
                titleVisibility: .visible
            ) {
                Button("Giữ lại tất cả (\(photoManager.trashQueueCount) mục)", role: .destructive) {
                    photoManager.clearTrashQueue()
                    HapticManager.shared.undo()
                    dismiss()
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Các mục trong thùng rác tạm sẽ được đưa ra ngoài và không bị xóa.")
            }
            .alert("Không thể xóa", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .interactiveDismissDisabled(photoManager.isDeletingBatch)
    }

    // MARK: - Subviews

    private var emptyQueueView: some View {
        VStack(spacing: 14) {
            Image(systemName: "trash.slash")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("Thùng rác tạm đang trống")
                .font(.headline)
            Text("Vuốt sang trái trên các ảnh hoặc video không cần thiết để đưa vào đây.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var bottomDeleteDock: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Chạm ảnh để bỏ chọn nếu lỡ vuốt nhầm")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                if !deselectedIDs.isEmpty {
                    Text("Giữ lại \(deselectedIDs.count)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                }
            }

            Button {
                Task {
                    await executeDelete()
                }
            } label: {
                HStack(spacing: 10) {
                    if photoManager.isDeletingBatch {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "trash.fill")
                    }

                    Text(
                        selectedAssets.isEmpty
                        ? "Chưa chọn mục nào để xóa"
                        : "Xóa \(selectedAssets.count) mục (\(CleanupFormatters.formatBytes(selectedTotalBytes)))"
                    )
                    .fontWeight(.bold)
                }
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(
                    selectedAssets.isEmpty || photoManager.isDeletingBatch
                    ? Color.gray.opacity(0.5)
                    : Color.red,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            }
            .disabled(selectedAssets.isEmpty || photoManager.isDeletingBatch)

            Text("Ảnh sau khi xóa sẽ chuyển vào \"Đã xóa gần đây\" của iOS trong 30 ngày.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(.ultraThinMaterial)
    }

    // MARK: - Actions

    private func toggleSelection(for asset: PHAsset) {
        let identifier = asset.localIdentifier
        if deselectedIDs.contains(identifier) {
            deselectedIDs.remove(identifier)
        } else {
            deselectedIDs.insert(identifier)
        }
        HapticManager.shared.tap()
    }

    private func commitDeselectedRestoresIfAny() {
        if !deselectedIDs.isEmpty {
            photoManager.removeFromTrash(identifiers: deselectedIDs)
        }
    }

    private func executeDelete() async {
        let outcome = await photoManager.executeBatchDelete(
            selectedAssets: selectedAssets,
            restoredAssetIDs: deselectedIDs,
            categoryTitle: categoryTitle
        )

        switch outcome {
        case .success(let count, let freedBytes, _):
            onDeleteSuccess?(count, freedBytes)
            dismiss()
        case .cancelled:
            break
        case .failure(let message):
            errorMessage = message
        }
    }
}
