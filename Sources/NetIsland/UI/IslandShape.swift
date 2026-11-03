import SwiftUI

/// The notch silhouette: concave "ears" where the island meets the menu bar
/// line, convex bottom corners (Radius.islandEar / Radius.islandBottom).
/// Fills the whole island panel; geometry comes from the window, never here.
nonisolated struct IslandShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let ear = Radius.islandEar
        let bottom = min(Radius.islandBottom, h / 2)
        var path = Path()
        path.move(to: CGPoint(x: ear, y: 0))
        path.addLine(to: CGPoint(x: w - ear, y: 0))
        // Top-right ear: a bite out of the corner, centred on the corner itself.
        path.addArc(center: CGPoint(x: w, y: 0), radius: ear,
                    startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
        path.addLine(to: CGPoint(x: w, y: h - bottom))
        path.addArc(center: CGPoint(x: w - bottom, y: h - bottom), radius: bottom,
                    startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        path.addLine(to: CGPoint(x: bottom, y: h))
        path.addArc(center: CGPoint(x: bottom, y: h - bottom), radius: bottom,
                    startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        path.addLine(to: CGPoint(x: 0, y: ear))
        path.addArc(center: CGPoint(x: 0, y: 0), radius: ear,
                    startAngle: .degrees(90), endAngle: .degrees(0), clockwise: true)
        path.closeSubpath()
        return path
    }
}
