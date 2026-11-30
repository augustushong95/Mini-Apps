import AppKit
import CoreText
import SwiftUI

/// A small sample ("api_key = sk-…") covered in a given style, drawn with
/// the real renderer, for the style pickers.
enum StylePreview {
    private static var cache: [String: NSImage] = [:]

    static func image(_ style: CoverStyle, color: BoxColor, dark: Bool) -> NSImage {
        let key = "\(style.rawValue)-\(color.rawValue)-\(dark)"
        if let cached = cache[key] { return cached }
        let image = render(style, color: color, dark: dark) ?? NSImage()
        cache[key] = image
        return image
    }

    private static func render(_ style: CoverStyle, color: BoxColor, dark: Bool) -> NSImage? {
        let scale: CGFloat = 2
        let size = CGSize(width: 172 * scale, height: 44 * scale)
        guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let background = dark ? CGColor(srgbRed: 0.12, green: 0.12, blue: 0.14, alpha: 1) : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        let text = dark ? CGColor(srgbRed: 0.88, green: 0.88, blue: 0.9, alpha: 1) : CGColor(srgbRed: 0.12, green: 0.12, blue: 0.14, alpha: 1)
        context.setFillColor(background)
        context.fill(CGRect(origin: .zero, size: size))

        let font = NSFont.monospacedSystemFont(ofSize: 12.5 * scale, weight: .regular) as CTFont
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): text,
        ]
        let prefix = "key = "
        let secret = "sk-" + "Q7mZ2xRt9LwV"
        let prefixLine = CTLineCreateWithAttributedString(NSAttributedString(string: prefix, attributes: attributes))
        let fullLine = CTLineCreateWithAttributedString(NSAttributedString(string: prefix + secret, attributes: attributes))
        let x: CGFloat = 10 * scale
        let baseline = size.height / 2 - 4 * scale
        context.textPosition = CGPoint(x: x, y: baseline)
        CTLineDraw(fullLine, context)
        guard let image = context.makeImage() else { return nil }

        let start = x + CGFloat(CTLineGetTypographicBounds(prefixLine, nil, nil, nil))
        let end = x + CGFloat(CTLineGetTypographicBounds(fullLine, nil, nil, nil))
        let box = RedactionBox(
            id: UUID(uuidString: "6E0B9A0C-2F44-4B6B-9C1E-7D3A5B2C1F00")!,
            rect: CGRect(x: start - 2 * scale, y: size.height / 2 - 12 * scale, width: end - start + 6 * scale, height: 24 * scale),
            label: "Key", category: .secret, detector: .apiKeys, source: .detected
        )
        guard let covered = RedactionRenderer.render(image, boxes: [box], style: RenderStyle(cover: style, color: color), scale: scale) else { return nil }
        return NSImage(cgImage: covered, size: NSSize(width: size.width / scale, height: size.height / scale))
    }
}

/// The row of style cards in Settings.
struct CoverStylePicker: View {
    @Binding var style: CoverStyle
    let color: BoxColor
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 10) {
            ForEach(CoverStyle.allCases, id: \.self) { option in
                Button { style = option } label: {
                    VStack(spacing: 6) {
                        Image(nsImage: StylePreview.image(option, color: color, dark: colorScheme == .dark))
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
                        Text(option.title)
                            .font(.caption.weight(style == option ? .semibold : .regular))
                            .foregroundStyle(style == option ? Color.accentColor : Color.primary)
                    }
                    .padding(6)
                    .background(style == option ? Color.accentColor.opacity(0.1) : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(style == option ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: style == option ? 1.5 : 0.5)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(style == option ? .isSelected : [])
            }
        }
    }
}

/// "Style" as a menu, for one capture (editor toolbar, preview card).
struct CoverStyleMenu: View {
    let document: RedactionDocument

    var body: some View {
        Picker("Style", selection: Binding(
            get: { document.style.cover },
            set: { cover in
                var style = document.style
                style.cover = cover
                document.setStyle(style)
            }
        )) {
            ForEach(CoverStyle.allCases, id: \.self) { option in
                Label(option.title, systemImage: option.symbolName).tag(option)
            }
        }
    }
}
