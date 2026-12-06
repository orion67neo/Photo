import SwiftUI

struct MonthGroupRowView: View {
    let summary: MonthGroupSummary

    var body: some View {
        HStack(spacing: 14) {
            AssetThumbnailView(
                asset: summary.representativeAsset,
                targetSize: CGSize(width: 112, height: 112)
            )
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(summary.bucket.title)
                    .font(.headline)
                    .foregroundStyle(.primary)

                Text("\(summary.assetCount.formatted()) mục chưa dọn")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
