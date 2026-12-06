import Photos
import SwiftUI

struct SwipeDeckView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(PhotoLibraryManager.self) private var photoManager

    @State private var viewModel: CardStackViewModel

    init(category: CleanupCategory, photoManager: PhotoLibraryManager) {
        _viewModel = State(initialValue: CardStackViewModel(category: category, photoManager: photoManager))
    }

    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.07)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                headerProgressView

                if let banner = viewModel.completionBannerMessage {
                    deletedSuccessBanner(banner)
                }

                if viewModel.isLoadingDeck || (viewModel.isVideoCategory && photoManager.isSortingVideos) {
                    loadingStateView
                } else if viewModel.isFinished {
                    completedStateView
                } else {
                    deckContentView
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .navigationTitle(viewModel.category.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if viewModel.isVideoCategory {
                    Menu {
                        Picker("Sắp xếp Video", selection: Binding(
                            get: { viewModel.videoSortOrder },
                            set: { newOrder in
                                Task {
                                    await viewModel.switchVideoSortOrder(to: newOrder)
                                }
                            }
                        )) {
                            ForEach(VideoSortOrder.allCases) { order in
                                Label(order.title, systemImage: order.systemImage).tag(order)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down.circle")
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel("Sắp xếp video")
                }

                Button {
                    viewModel.toggleMetadataOverlay()
                } label: {
                    Image(systemName: viewModel.showMetadataOverlay ? "info.circle.fill" : "info.circle")
                        .foregroundStyle(.white)
                }
                .accessibilityLabel("Thông tin ảnh")
            }
        }
        .task {
            await viewModel.loadDeck()
        }
        .onDisappear {
            viewModel.cleanupOnDisappear()
        }
        .sheet(isPresented: $viewModel.showingTrashReview) {
            TrashReviewSheet(categoryTitle: viewModel.category.title) { count, freedBytes in
                viewModel.showSuccessBanner(count: count, freedBytes: freedBytes)
            }
        }
    }

    // MARK: - Header & Progress

    private var headerProgressView: some View {
        VStack(spacing: 8) {
            HStack {
                Text(viewModel.isFinished ? "Đã duyệt xong" : "Còn \(viewModel.remainingCount.formatted()) / \(viewModel.totalAssetsCount.formatted()) mục")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.78))

                Spacer()

                HStack(spacing: 10) {
                    Label("\(viewModel.keptCount)", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Label("\(viewModel.markedSafeCount)", systemImage: "checkmark.shield.fill")
                        .foregroundStyle(.orange)
                    Label("\(viewModel.queuedTrashCount)", systemImage: "trash.fill")
                        .foregroundStyle(.red)
                }
                .font(.caption.weight(.bold))
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.14))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color.accentColor, .cyan],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(0, geo.size.width * viewModel.progressFraction))
                }
            }
            .frame(height: 4)
        }
        .padding(.top, 4)
    }

    private func deletedSuccessBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
            Text(text)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.green.opacity(0.22), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.green.opacity(0.45), lineWidth: 1)
        )
    }

    // MARK: - Deck Area

    private var deckContentView: some View {
        VStack(spacing: 16) {
            ZStack {
                ForEach(viewModel.visibleCards.reversed(), id: \.localIdentifier) { asset in
                    let stackIndex = viewModel.visibleCards.firstIndex(where: { $0.localIdentifier == asset.localIdentifier }) ?? 0
                    SwipeCardView(
                        asset: asset,
                        stackPosition: stackIndex,
                        isMuted: viewModel.isMuted,
                        showMetadataOverlay: viewModel.showMetadataOverlay,
                        programmaticRequest: viewModel.pendingProgrammaticSwipe,
                        isZoomed: stackIndex == 0 ? $viewModel.isTopCardZoomed : .constant(false),
                        onToggleMute: {
                            viewModel.toggleMute()
                        },
                        onCommitSwipe: { decision in
                            viewModel.commitSwipe(decision, for: asset)
                        }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Group {
                SwipeActionBarView(
                    canUndo: viewModel.canUndo,
                    isDisabled: viewModel.topAsset == nil || viewModel.isAnimatingExit || viewModel.isTopCardZoomed,
                    onUndo: {
                        viewModel.undoLastSwipe()
                    },
                    onTrash: {
                        viewModel.triggerButtonSwipe(.trash)
                    },
                    onMarkSafe: {
                        viewModel.triggerButtonSwipe(.markSafe)
                    },
                    onKeep: {
                        viewModel.triggerButtonSwipe(.keep)
                    }
                )

                if photoManager.trashQueueCount > 0 {
                    trashQueueBarButton
                } else {
                    swipeHintsCaption
                }
            }
            .opacity(viewModel.isTopCardZoomed ? 0 : 1)
            .allowsHitTesting(!viewModel.isTopCardZoomed)
            .animation(.easeInOut(duration: 0.18), value: viewModel.isTopCardZoomed)
        }
    }

    private var trashQueueBarButton: some View {
        Button {
            viewModel.showingTrashReview = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "trash.fill")
                Text("Xóa \(photoManager.trashQueueCount) mục (\(photoManager.formattedTrashQueueSize))")
                    .fontWeight(.bold)
                Spacer()
                Text("Duyệt lại")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.22), in: Capsule())
            }
            .font(.subheadline)
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(
                LinearGradient(
                    colors: [Color(red: 0.94, green: 0.24, blue: 0.28), Color(red: 0.80, green: 0.14, blue: 0.25)],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .shadow(color: .red.opacity(0.32), radius: 8, x: 0, y: 4)
        }
        .buttonStyle(.plain)
    }

    private var swipeHintsCaption: some View {
        HStack(spacing: 14) {
            Text("← Xóa")
                .foregroundStyle(.red.opacity(0.85))
            Text("↑ Luôn giữ")
                .foregroundStyle(.orange.opacity(0.9))
            Text("Giữ lại →")
                .foregroundStyle(.green.opacity(0.85))
        }
        .font(.caption2.weight(.semibold))
        .padding(.vertical, 6)
    }

    // MARK: - Loading & Finished States

    private var loadingStateView: some View {
        VStack(spacing: 16) {
            Spacer()
            ProgressView()
                .controlSize(.large)
                .tint(.white)

            if viewModel.isVideoCategory && photoManager.isSortingVideos {
                Text("Đang đo dung lượng video để xếp nặng nhất trước...")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)

                ProgressView(value: photoManager.videoSortProgress)
                    .tint(.orange)
                    .frame(maxWidth: 220)
            } else {
                Text("Đang chuẩn bị thẻ ảnh...")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.8))
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var completedStateView: some View {
        VStack(spacing: 22) {
            Spacer()

            ZStack {
                Circle()
                    .fill(Color.green.opacity(0.18))
                    .frame(width: 96, height: 96)
                Image(systemName: "sparkles")
                    .font(.system(size: 42, weight: .semibold))
                    .foregroundStyle(.green)
            }

            VStack(spacing: 8) {
                Text(viewModel.totalAssetsCount == 0 ? "Không còn mục nào cần dọn" : "Hoàn thành phiên dọn dẹp!")
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)

                Text(
                    viewModel.totalAssetsCount == 0
                    ? "Nhóm này hiện không có ảnh hoặc video nào chưa được xử lý."
                    : "Bạn đã duyệt xong toàn bộ \(viewModel.totalAssetsCount.formatted()) mục trong nhóm \(viewModel.category.title)."
                )
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.72))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
            }

            if viewModel.totalAssetsCount > 0 {
                HStack(spacing: 12) {
                    summaryPill(title: "Giữ lại", count: viewModel.keptCount, color: .green)
                    summaryPill(title: "Luôn giữ", count: viewModel.markedSafeCount, color: .orange)
                    summaryPill(title: "Chờ xóa", count: viewModel.queuedTrashCount, color: .red)
                }
            }

            VStack(spacing: 12) {
                if photoManager.trashQueueCount > 0 {
                    trashQueueBarButton
                }

                if viewModel.canUndo {
                    Button {
                        viewModel.undoLastSwipe()
                    } label: {
                        Label("Hoàn tác thao tác cuối", systemImage: "arrow.uturn.backward")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    dismiss()
                } label: {
                    Text("Quay lại Trang chủ")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 8)

            Spacer()
        }
    }

    private func summaryPill(title: String, count: Int, color: Color) -> some View {
        VStack(spacing: 4) {
            Text("\(count)")
                .font(.title3.bold())
                .foregroundStyle(color)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.72))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
