import SwiftUI

struct BrandWordmark: View {
    var font: Font = .title3.bold()
    var markSize: CGFloat = 26

    var body: some View {
        HStack(spacing: 7) {
            Image("BrandMark").resizable().scaledToFit()
                .frame(width: markSize, height: markSize)
                .clipShape(RoundedRectangle(cornerRadius: markSize * 0.23, style: .continuous))
                .accessibilityHidden(true)
            Text(AppBrand.name).font(font).lineLimit(1).fixedSize(horizontal: true, vertical: false)
        }.accessibilityElement(children: .ignore).accessibilityLabel(AppBrand.name)
    }
}
