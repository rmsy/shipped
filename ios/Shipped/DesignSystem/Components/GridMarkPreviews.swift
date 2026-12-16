// GridMarkPreviews.swift
// Previews of the commit-grid mark (drawn in SharedKit) as the app, the
// widgets and the shield use it.
import SwiftUI
import SharedKit

#if DEBUG
struct GridMarkPreview: View {
    var body: some View {
        HStack(alignment: .center, spacing: Spacing.l) {
            GridMarkView()
                .frame(width: 15)
            GridMarkView(.textPrimary)
                .frame(width: 30)
            GridMarkView(.onBrand)
                .frame(width: 40)
                .padding(18)
                .background(.brand, in: RoundedRectangle(cornerRadius: Radius.iconTile, style: .continuous))
            Image(uiImage: GridMark.shieldIcon())
                .accessibilityHidden(true)
        }
    }
}

#Preview("Light") { DesignSystemPreview(.light) { GridMarkPreview() } }
#Preview("Dark") { DesignSystemPreview(.dark) { GridMarkPreview() } }
#Preview("Largest text") { DesignSystemPreview(.largestText) { GridMarkPreview() } }
#endif
