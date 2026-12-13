import SpeedEditorKit
import SwiftUI

/// Disposition du Speed Editor, relevée sur la photo de l'appareil
/// (coordonnées en pixels de la photo, origine au coin du boîtier).
enum SpeedEditorGeometry {
    static let size = CGSize(width: 1146, height: 732)
    static let origin = CGPoint(x: 160, y: 130)
    static let wheelCenter = CGPoint(x: 1112, y: 658)
    static let wheelRadius: CGFloat = 143

    private static func k(_ cx: CGFloat, _ cy: CGFloat, _ w: CGFloat = 84, _ h: CGFloat = 82) -> CGRect {
        CGRect(x: cx - w / 2 - origin.x, y: cy - h / 2 - origin.y, width: w, height: h)
    }

    static let frames: [Key: CGRect] = [
        .smartInsert: k(264, 264), .append: k(354, 264), .rippleOverwrite: k(443, 264),
        .closeUp: k(264, 359), .placeOnTop: k(354, 359), .sourceOverwrite: k(443, 359),
        .escape: k(598, 264), .syncBin: k(688, 264), .audioLevel: k(778, 264), .fullView: k(867, 264),
        .transition: k(598, 359), .split: k(688, 359), .snap: k(778, 359), .rippleDelete: k(867, 359),
        .source: k(1045, 264, 130), .timeline: k(1180, 264, 130),
        .shuttle: k(1022, 394, 72, 80), .jog: k(1111, 394, 72, 80), .scroll: k(1200, 394, 72, 80),
        .markIn: k(287, 479, 124, 78), .markOut: k(421, 479, 124, 78),
        .trimIn: k(264, 568), .trimOut: k(354, 568), .roll: k(443, 568),
        .slipSource: k(264, 658), .slipDestination: k(354, 658), .transitionDuration: k(443, 658),
        .cut: k(264, 753), .dissolve: k(354, 753), .smoothCut: k(443, 753),
        .cam7: k(598, 479), .cam8: k(688, 479), .cam9: k(778, 479), .liveOverwrite: k(867, 479),
        .cam4: k(598, 568), .cam5: k(688, 568), .cam6: k(778, 568), .videoOnly: k(867, 568),
        .cam1: k(598, 658), .cam2: k(688, 658), .cam3: k(778, 658), .audioOnly: k(867, 658),
        .stopPlay: k(733, 753, 325, 72),
    ]

    enum Tone { case light, mid, dark }

    static func tone(_ key: Key) -> Tone {
        switch key {
        case .markIn, .markOut, .shuttle, .jog, .scroll: .light
        case .smartInsert, .append, .rippleOverwrite, .closeUp, .placeOnTop, .sourceOverwrite,
             .escape, .syncBin, .audioLevel, .fullView, .transition, .split, .snap, .rippleDelete,
             .source, .timeline, .stopPlay, .cut, .dissolve, .smoothCut: .mid
        default: .dark
        }
    }
}

/// Le boîtier du Speed Editor, touches à leur place. `cap` dessine chaque touche
/// dans le rectangle qui lui revient ; `wheel` se pose au centre de la molette.
struct SpeedEditorLayout<Cap: View, Wheel: View>: View {
    let scale: CGFloat
    let cap: (Key, CGSize) -> Cap
    let wheel: Wheel

    init(scale: CGFloat, @ViewBuilder wheel: () -> Wheel, @ViewBuilder cap: @escaping (Key, CGSize) -> Cap) {
        self.scale = scale
        self.wheel = wheel()
        self.cap = cap
    }

    var body: some View {
        let g = SpeedEditorGeometry.self
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 70 * scale)
                .fill(Color(white: 0.27))
                .overlay(RoundedRectangle(cornerRadius: 70 * scale).stroke(Color(white: 0.4), lineWidth: 2))
            Circle().fill(Color(white: 0.07))
                .overlay(Circle().stroke(Color(white: 0.2), lineWidth: 2))
                .frame(width: g.wheelRadius * 2 * scale, height: g.wheelRadius * 2 * scale)
                .position(x: (g.wheelCenter.x - g.origin.x) * scale, y: (g.wheelCenter.y - g.origin.y) * scale)
            wheel
                .frame(width: g.wheelRadius * 1.6 * scale)
                .position(x: (g.wheelCenter.x - g.origin.x) * scale, y: (g.wheelCenter.y - g.origin.y) * scale)
            ForEach(Key.allCases, id: \.rawValue) { key in
                if let f = g.frames[key] {
                    let size = CGSize(width: f.width * scale, height: f.height * scale)
                    cap(key, size)
                        .frame(width: size.width, height: size.height)
                        .position(x: f.midX * scale, y: f.midY * scale)
                }
            }
        }
        .frame(width: g.size.width * scale, height: g.size.height * scale)
    }
}

/// Une touche : son nom en petit, l'action en blanc, puis en jaune dessous
/// ce qu'elle fait en double appui, appui long ou tenue.
struct KeyCap: View {
    let key: Key
    let size: CGSize
    var main = ""
    var extra: String?
    var hold = false
    var selected = false
    /// Agrandissement du texte (la carte plein écran).
    var zoom: CGFloat = 1

    var body: some View {
        let tone = SpeedEditorGeometry.tone(key)
        let free = main.isEmpty && extra == nil
        let light = tone == .light
        let fill: Color = switch tone {
        case .light: Color(white: 0.9)
        case .mid: Color(white: 0.36)
        case .dark: Color(white: 0.16)
        }
        let ink = light ? Color(white: 0.1) : Color.white
        let accent = light ? Color(red: 0.62, green: 0.45, blue: 0.0) : Color(red: 1.0, green: 0.84, blue: 0.04)
        VStack(alignment: .leading, spacing: 1) {
            Text(key.label).font(.system(size: 8 * zoom, design: .monospaced)).opacity(0.55).lineLimit(1)
            Text(free ? "" : main).font(.system(size: 11 * zoom, weight: .medium)).lineLimit(2)
                .minimumScaleFactor(0.8)
            if let e = extra {
                Text(e).font(.system(size: 9 * zoom)).foregroundStyle(accent).lineLimit(2).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 6).padding(.vertical, 5)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 9).fill(fill))
        .overlay(RoundedRectangle(cornerRadius: 9)
            .stroke(selected ? Color(red: 0.04, green: 0.52, blue: 1.0) : (hold ? accent : Color.black.opacity(0.35)),
                    lineWidth: selected ? 3 : (hold ? 1.5 : 1)))
        .opacity(free && !selected ? 0.62 : 1)
        .contentShape(Rectangle())
    }
}
