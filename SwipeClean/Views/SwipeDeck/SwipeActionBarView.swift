import SwiftUI

struct SwipeActionBarView: View {
    let canUndo: Bool
    let isDisabled: Bool
    let onUndo: () -> Void
    let onTrash: () -> Void
    let onMarkSafe: () -> Void
    let onKeep: () -> Void

    var body: some View {
        HStack(spacing: 18) {
            // Undo
            Button(action: onUndo) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(canUndo ? .white : .white.opacity(0.32))
                    .frame(width: 48, height: 48)
                    .background(.white.opacity(canUndo ? 0.14 : 0.06), in: Circle())
                    .overlay(
                        Circle()
                            .strokeBorder(.white.opacity(canUndo ? 0.22 : 0.08), lineWidth: 1)
                    )
            }
            .disabled(!canUndo)
            .accessibilityLabel("Hoàn tác")

            // Swipe Left -> Trash Queue
            Button(action: onTrash) {
                Image(systemName: "xmark")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 66, height: 66)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 0.98, green: 0.27, blue: 0.30), Color(red: 0.85, green: 0.15, blue: 0.25)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: Circle()
                    )
                    .shadow(color: Color.red.opacity(0.38), radius: 10, x: 0, y: 5)
            }
            .disabled(isDisabled)
            .accessibilityLabel("Đưa vào hàng chờ xóa")

            // Swipe Up -> Always Keep / Safe
            Button(action: onMarkSafe) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 1.0, green: 0.74, blue: 0.18), Color(red: 0.94, green: 0.54, blue: 0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: Circle()
                    )
                    .shadow(color: Color.orange.opacity(0.35), radius: 8, x: 0, y: 4)
            }
            .disabled(isDisabled)
            .accessibilityLabel("Đánh dấu luôn giữ an toàn")

            // Swipe Right -> Keep
            Button(action: onKeep) {
                Image(systemName: "checkmark")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 66, height: 66)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 0.14, green: 0.84, blue: 0.45), Color(red: 0.06, green: 0.66, blue: 0.36)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: Circle()
                    )
                    .shadow(color: Color.green.opacity(0.38), radius: 10, x: 0, y: 5)
            }
            .disabled(isDisabled)
            .accessibilityLabel("Giữ lại")
        }
        .opacity(isDisabled ? 0.55 : 1)
    }
}
