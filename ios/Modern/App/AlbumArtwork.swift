import SwiftUI

let ink = Color(red: 0.055, green: 0.058, blue: 0.075)
let panel = Color(red: 0.105, green: 0.110, blue: 0.139)
let lime = Color(red: 0.84, green: 0.98, blue: 0.55)
let quiet = Color(red: 0.69, green: 0.70, blue: 0.75)

struct AlbumArtwork: View {
    var artwork: UIImage?
    var cornerRadius: CGFloat = 24

    var body: some View {
        Group {
            if let artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .scaledToFill()
            } else {
                Canvas { context, size in
                    let unit = min(size.width, size.height)
                    let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                    let purple = Color(red: 0.52, green: 0.40, blue: 0.88)
                    let violet = Color(red: 0.19, green: 0.16, blue: 0.32)
                    let bounds = CGRect(origin: .zero, size: size)
                    context.fill(Path(bounds), with: .linearGradient(
                        Gradient(colors: [violet, ink]), startPoint: .zero,
                        endPoint: CGPoint(x: size.width, y: size.height)
                    ))
                    let radius = unit * 0.39
                    let disc = CGRect(x: center.x - radius, y: center.y - radius,
                                      width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: disc), with: .linearGradient(
                        Gradient(colors: [purple, violet]),
                        startPoint: CGPoint(x: disc.minX, y: disc.maxY),
                        endPoint: CGPoint(x: disc.maxX, y: disc.minY)
                    ))
                    for index in 1...11 {
                        let inset = CGFloat(index) * radius * 0.068
                        context.stroke(Path(ellipseIn: disc.insetBy(dx: inset, dy: inset)),
                                       with: .color(.white.opacity(index.isMultiple(of: 3) ? 0.27 : 0.10)),
                                       lineWidth: max(0.5, unit * 0.003))
                    }
                    let label = unit * 0.20
                    context.fill(Path(ellipseIn: CGRect(x: center.x - label / 2, y: center.y - label / 2,
                                                        width: label, height: label)), with: .color(lime))
                    let spindle = unit * 0.023
                    context.fill(Path(ellipseIn: CGRect(x: center.x - spindle / 2, y: center.y - spindle / 2,
                                                        width: spindle, height: spindle)), with: .color(ink))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(.rect(cornerRadius: cornerRadius))
        .accessibilityHidden(true)
    }
}
