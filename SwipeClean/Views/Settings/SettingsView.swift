import Photos
import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(PhotoLibraryManager.self) private var photoManager

    @Query private var safeRecords: [SafeAssetRecord]
    @Query private var cleanupSessions: [CleanupSessionRecord]

    @AppStorage("defaultVideoMuted") private var defaultVideoMuted: Bool = true
    @AppStorage("hapticsEnabled") private var hapticsEnabled: Bool = true

    @State private var showResetStatsConfirm: Bool = false

    private var totalFreedBytes: Int64 {
        cleanupSessions.reduce(0) { $0 + $1.freedBytes }
    }

    private var totalDeletedCount: Int {
        cleanupSessions.reduce(0) { $0 + $1.deletedCount }
    }

    private var permissionLabel: (text: String, color: Color) {
        switch photoManager.authorizationStatus {
        case .authorized:
            return ("Toàn bộ thư viện", .green)
        case .limited:
            return ("Giới hạn ảnh đã chọn", .orange)
        case .denied, .restricted:
            return ("Chưa cấp quyền", .red)
        case .notDetermined:
            return ("Chưa thiết lập", .secondary)
        @unknown default:
            return ("Không xác định", .secondary)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Bảo vệ ảnh quan trọng") {
                    NavigationLink {
                        SafeListView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark.shield.fill")
                                .font(.title3)
                                .foregroundStyle(.orange)
                                .frame(width: 30)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Đã đánh dấu an toàn")
                                    .font(.body)
                                Text("Xem lại hoặc bỏ đánh dấu các mục luôn giữ")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Text("\(safeRecords.count)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Thống kê giải phóng bộ nhớ") {
                    LabeledContent("Tổng dung lượng đã dọn") {
                        Text(CleanupFormatters.formatBytes(totalFreedBytes))
                            .fontWeight(.semibold)
                    }

                    LabeledContent("Tổng số mục đã xóa") {
                        Text("\(totalDeletedCount.formatted()) mục")
                            .fontWeight(.semibold)
                    }

                    LabeledContent("Số lần xóa hàng loạt") {
                        Text("\(cleanupSessions.count.formatted()) lần")
                            .fontWeight(.semibold)
                    }

                    if !cleanupSessions.isEmpty {
                        Button("Đặt lại thống kê", role: .destructive) {
                            showResetStatsConfirm = true
                        }
                    }
                }

                Section("Trải nghiệm vuốt & Media") {
                    Toggle(isOn: $defaultVideoMuted) {
                        Label("Mặc định tắt tiếng Video", systemImage: "speaker.slash.fill")
                    }

                    Toggle(isOn: $hapticsEnabled) {
                        Label("Phản hồi rung (Haptics)", systemImage: "waveform")
                    }
                }

                Section("Quyền truy cập Thư viện ảnh") {
                    LabeledContent("Trạng thái") {
                        Text(permissionLabel.text)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(permissionLabel.color)
                    }

                    if photoManager.authorizationStatus == .limited {
                        Button {
                            photoManager.presentLimitedLibraryPicker()
                        } label: {
                            Label("Chọn thêm ảnh được phép truy cập", systemImage: "photo.badge.plus")
                        }
                    }

                    Button {
                        photoManager.openAppSettings()
                    } label: {
                        Label("Mở Cài đặt iOS", systemImage: "gearshape")
                    }
                }

                Section("Về SwipeClean") {
                    LabeledContent("Quyền riêng tư") {
                        Text("100% xử lý cục bộ")
                            .foregroundStyle(.secondary)
                    }
                    LabeledContent("Phiên bản") {
                        Text("1.0.0")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .confirmationDialog(
                "Đặt lại thống kê dọn dẹp?",
                isPresented: $showResetStatsConfirm,
                titleVisibility: .visible
            ) {
                Button("Xóa lịch sử thống kê", role: .destructive) {
                    resetCleanupStats()
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Thao tác này chỉ xóa số liệu thống kê trong SwipeClean, không ảnh hưởng đến ảnh hay danh sách an toàn.")
            }
        }
    }

    private func resetCleanupStats() {
        for session in cleanupSessions {
            modelContext.delete(session)
        }
        try? modelContext.save()
        HapticManager.shared.undo()
    }
}
