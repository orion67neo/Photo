import Photos
import SwiftUI

struct PermissionView: View {
    @Environment(PhotoLibraryManager.self) private var photoManager

    private var isDeniedOrRestricted: Bool {
        photoManager.authorizationStatus == .denied || photoManager.authorizationStatus == .restricted
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                Spacer(minLength: 24)

                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.29, green: 0.42, blue: 0.96).opacity(0.18),
                                    Color(red: 0.54, green: 0.28, blue: 0.94).opacity(0.10)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 120, height: 120)

                    Image(systemName: isDeniedOrRestricted ? "photo.badge.exclamationmark" : "sparkles.rectangle.stack.fill")
                        .font(.system(size: 48, weight: .semibold))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.29, green: 0.42, blue: 0.96),
                                    Color(red: 0.56, green: 0.28, blue: 0.95)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }

                VStack(spacing: 10) {
                    Text(isDeniedOrRestricted ? "Cần quyền truy cập Thư viện ảnh" : "Chào mừng đến với SwipeClean")
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)

                    Text(
                        isDeniedOrRestricted
                        ? "SwipeClean hiện chưa được cấp quyền đọc và dọn dẹp Thư viện ảnh. Hãy mở Cài đặt iOS để cấp quyền cho ứng dụng."
                        : "Dọn dẹp ảnh, Live Photo và video nặng theo phong cách vuốt trực quan. Toàn bộ xử lý diễn ra 100% cục bộ trên iPhone của bạn."
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                }

                VStack(spacing: 14) {
                    featureRow(
                        icon: "hand.draw.fill",
                        color: .blue,
                        title: "Vuốt nhanh 60fps",
                        description: "Vuốt phải để giữ, vuốt trái đưa vào hàng chờ xóa, vuốt lên đánh dấu an toàn."
                    )
                    featureRow(
                        icon: "trash.slash.fill",
                        color: .red,
                        title: "Xóa hàng loạt 1 lần",
                        description: "Duyệt lại thùng rác tạm trước khi xóa vĩnh viễn, không bị hỏi xác nhận liên tục."
                    )
                    featureRow(
                        icon: "checkmark.shield.fill",
                        color: .orange,
                        title: "Bảo vệ ảnh quan trọng",
                        description: "Ảnh đánh dấu Luôn giữ sẽ tự động được ẩn ở mọi lần dọn tiếp theo."
                    )
                }
                .padding(18)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                VStack(spacing: 12) {
                    if isDeniedOrRestricted {
                        Button {
                            photoManager.openAppSettings()
                        } label: {
                            Label("Mở Cài đặt", systemImage: "gearshape.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                        }
                        .buttonStyle(.borderedProminent)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                        Button {
                            photoManager.refreshAuthorizationStatus()
                        } label: {
                            Text("Kiểm tra lại quyền")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    } else {
                        Button {
                            Task {
                                await photoManager.requestAuthorization()
                            }
                        } label: {
                            Label("Cho phép truy cập Thư viện ảnh", systemImage: "photo.on.rectangle.angled")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                        }
                        .buttonStyle(.borderedProminent)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .padding(.top, 8)
            }
            .padding(20)
        }
        .background(Color(.systemGroupedBackground))
    }

    private func featureRow(icon: String, color: Color, title: String, description: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
    }
}

struct LimitedAccessBannerView: View {
    @Environment(PhotoLibraryManager.self) private var photoManager

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "photo.badge.plus")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.orange)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Quyền truy cập bị giới hạn")
                        .font(.subheadline.weight(.semibold))
                    Text("Bạn đang cho phép SwipeClean đọc một số ảnh được chọn.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)
            }

            HStack(spacing: 10) {
                Button {
                    photoManager.presentLimitedLibraryPicker()
                } label: {
                    Label("Chọn thêm ảnh", systemImage: "plus.circle.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)

                Button {
                    photoManager.openAppSettings()
                } label: {
                    Label("Cho phép toàn bộ", systemImage: "gearshape")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(14)
        .background(Color.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.28), lineWidth: 1)
        )
    }
}
