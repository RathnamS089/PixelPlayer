import SwiftUI

enum PixelColors {
    static let ink = Color(red: 0.09, green: 0.08, blue: 0.05)
    static let surface = Color(red: 0.16, green: 0.14, blue: 0.09)
    static let chip = Color(red: 0.24, green: 0.21, blue: 0.13)
    static let gold = Color(red: 0.94, green: 0.82, blue: 0.52)
    static let text = Color(red: 0.96, green: 0.92, blue: 0.85)
    static let muted = Color(red: 0.76, green: 0.71, blue: 0.60)
    static let green = Color(red: 0.68, green: 0.82, blue: 0.71)
    static let greenSurface = Color(red: 0.17, green: 0.28, blue: 0.21)
    static let player = Color(red: 0.31, green: 0.26, blue: 0.02)
    static let playerControl = Color(red: 0.23, green: 0.19, blue: 0.04)
}

struct AlbumArtwork: View {
    var artwork: UIImage?
    var cornerRadius: CGFloat = 14

    var body: some View {
        Rectangle()
            .fill(PixelColors.chip)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    if let artwork {
                        Image(uiImage: artwork)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height)
                    } else {
                        ZStack {
                            LinearGradient(colors: [PixelColors.chip, PixelColors.ink],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                            Image(systemName: "music.note")
                                .font(.system(size: geometry.size.width * 0.36, weight: .medium))
                                .foregroundStyle(PixelColors.gold)
                        }
                    }
                }
            }
            .clipShape(.rect(cornerRadius: cornerRadius))
            .accessibilityHidden(true)
    }
}
