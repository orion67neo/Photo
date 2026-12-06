import Photos
import SwiftData
import SwiftUI

struct HomeDashboardView: View {
    @Environment(PhotoLibraryManager.self) private var photoManager
    @Query(sort: \CleanupSessionRecord.deletedAt, order: .reverse) private var cleanupSessions: [CleanupSessionRecord]
    @Query private var safeRecords: [SafeAssetRecord]

    @State private var viewModel = DashboardViewModel()

    private let gridColumns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if photoManager.authorizationStatus == .limited {
                        LimitedAccessBannerView()
                    }

                    if let banner = viewModel.batchBannerMessage {
                        successToastView(message: banner)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    statsHeroCard

                    if photoManager.trashQueueCount > 0 {
                        pendingTrashBanner
                    }

                    categoriesSection

                    monthsSection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("SwipeClean")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        if photoManager.trashQueueCount > 0 {
                            Button {
                                viewModel.showingTrashReview = true
                            } label: {
                                Label("\(photoManager.trashQueueCount)", systemImage: "trash.fill")
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color.red.opacity(0.14), in: Capsule())
                                    .foregroundStyle(.red)
                            }
                        }

                        Button {
                            viewModel.showingSettings = true
                        } label: {
                            Image(systemName: "gearshape.fill")
                                .font(.body.weight(.semibold))
                        }
                        .accessibilityLabel("Cài đặt")
                    }
                }
            }
            .refreshable {
                await photoManager.reloadLibrary()
            }
            .navigationDestination(for: CleanupCategory.self) { category in
                SwipeDeckView(category: category, photoManager: photoManager)
            }
            .sheet(isPresented: $viewModel.showingSettings) {
                SettingsView()
            }
            .sheet(isPresented: $viewModel.showingTrashReview) {
                TrashReviewSheet { count, freedBytes in
                    viewModel.showDeleteSuccessBanner(count: count, freedBytes: freedBytes)
                }
            }
            .onAppear {
                viewModel.syncSortOrder(from: photoManager)
                photoManager.loadLibraryIfNeeded()
                photoManager.rebuildCategoriesIfNeeded()
            }
        }
    }

    // MARK: - Subviews

    private func successToastView(message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(.green)

            Text(message)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)

            Spacer()
        }
        .padding(14)
        .background(Color.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.green.opacity(0.3), lineWidth: 1)
        )
    }

    private var statsHeroCard: some View {
        let totalFreed = viewModel.totalFreedBytes(from: cleanupSessions)
        let totalDeleted = viewModel.totalDeletedCount(from: cleanupSessions)

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Dung lượng đã giải phóng")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                    Text(CleanupFormatters.formatBytes(totalFreed))
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                }

                Spacer()

                ZStack {
                    Circle()
                        .fill(Color.accentColor.opacity(0.14))
                        .frame(width: 50, height: 50)
                    Image(systemName: "internaldrive.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }

            Divider()

            HStack(spacing: 0) {
                statMiniItem(
                    title: "Đã xóa",
                    value: "\(totalDeleted.formatted()) mục",
                    icon: "trash.fill",
                    color: .red
                )

                Divider()
                    .frame(height: 28)

                statMiniItem(
                    title: "Luôn giữ",
                    value: "\(safeRecords.count.formatted()) mục",
                    icon: "checkmark.shield.fill",
                    color: .orange
                )

                Divider()
                    .frame(height: 28)

                statMiniItem(
                    title: "Cần dọn",
                    value: "\(photoManager.allMediaAssets.count.formatted())",
                    icon: "photo.stack.fill",
                    color: .blue
                )
            }
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func statMiniItem(title: String, value: String, icon: String, color: Color) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption2)
                    .foregroundStyle(color)
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.subheadline.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }

    private var pendingTrashBanner: some View {
        Button {
            viewModel.showingTrashReview = true
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "trash.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.white)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Thùng rác tạm · \(photoManager.trashQueueCount) mục")
                        .font(.headline)
                        .foregroundStyle(.white)

                    Text("Sẽ tiết kiệm \(photoManager.formattedTrashQueueSize) · Chạm để duyệt & xóa")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.9))
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .padding(16)
            .background(
                LinearGradient(
                    colors: [Color(red: 0.94, green: 0.24, blue: 0.28), Color(red: 0.80, green: 0.14, blue: 0.26)],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            .shadow(color: Color.red.opacity(0.24), radius: 8, x: 0, y: 4)
        }
        .buttonStyle(.plain)
    }

    private var categoriesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Bộ sưu tập")
                    .font(.title3.bold())

                Spacer()

                Menu {
                    Picker("Sắp xếp Video", selection: Binding(
                        get: { viewModel.selectedVideoSortOrder },
                        set: { newOrder in
                            viewModel.selectedVideoSortOrder = newOrder
                            photoManager.videoSortOrder = newOrder
                        }
                    )) {
                        ForEach(VideoSortOrder.allCases) { order in
                            Label(order.title, systemImage: order.systemImage).tag(order)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up.arrow.down")
                        Text("Video: \(viewModel.selectedVideoSortOrder.shortLabel)")
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                }
            }

            LazyVGrid(columns: gridColumns, spacing: 14) {
                NavigationLink(value: CleanupCategory.allMedia) {
                    CategoryCardView(
                        category: .allMedia,
                        count: photoManager.count(for: .allMedia)
                    )
                }
                .buttonStyle(.plain)

                NavigationLink(value: CleanupCategory.photosOnly) {
                    CategoryCardView(
                        category: .photosOnly,
                        count: photoManager.count(for: .photosOnly),
                        badgeText: "LIVE"
                    )
                }
                .buttonStyle(.plain)

                NavigationLink(value: CleanupCategory.videosOnly) {
                    CategoryCardView(
                        category: .videosOnly,
                        count: photoManager.count(for: .videosOnly),
                        badgeText: viewModel.selectedVideoSortOrder.shortLabel
                    )
                }
                .buttonStyle(.plain)

                NavigationLink(value: CleanupCategory.screenshots) {
                    CategoryCardView(
                        category: .screenshots,
                        count: photoManager.count(for: .screenshots)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var monthsSection: some View {
        let groups = viewModel.filteredMonthGroups(from: photoManager.monthGroups)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Theo Tháng / Năm")
                    .font(.title3.bold())

                Spacer()

                if photoManager.isLoadingLibrary {
                    ProgressView()
                        .scaleEffect(0.85)
                } else if !photoManager.monthGroups.isEmpty {
                    Text("\(photoManager.monthGroups.count) tháng")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }

            if photoManager.monthGroups.isEmpty {
                if photoManager.isLoadingLibrary {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Đang phân tích thư viện ảnh...")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(24)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.green)
                        Text("Thư viện đã gọn gàng!")
                            .font(.headline)
                        Text("Tất cả ảnh và video đều đã được giữ an toàn hoặc đưa vào thùng rác.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(24)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            } else {
                ForEach(groups) { group in
                    NavigationLink(value: CleanupCategory.month(group.bucket)) {
                        MonthGroupRowView(summary: group)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
