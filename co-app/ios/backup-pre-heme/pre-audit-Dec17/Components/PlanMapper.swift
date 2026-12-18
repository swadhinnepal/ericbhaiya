import SwiftUI

/// Maps plan coordinates (metres) to screen points so the house + yard fit the view.
struct PlanMapper {
    let world: CGRect
    let size: CGSize
    let scale: CGFloat
    let offset: CGPoint

    init(world: CGRect, size: CGSize, padding: CGFloat = 12) {
        self.world = world
        self.size = size
        let sx = (size.width - 2 * padding) / max(world.width, 0.1)
        let sy = (size.height - 2 * padding) / max(world.height, 0.1)
        scale = min(sx, sy)
        offset = CGPoint(x: (size.width - world.width * scale) / 2 - world.minX * scale,
                         y: (size.height - world.height * scale) / 2 - world.minY * scale)
    }

    func toView(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * scale + offset.x, y: p.y * scale + offset.y) }
    func toWorld(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - offset.x) / scale, y: (p.y - offset.y) / scale) }
    func len(_ metres: Double) -> CGFloat { CGFloat(metres) * scale }

    /// The house plus a yard margin around it.
    static func worldRect(for house: HouseModel, margin: Double = 12) -> CGRect {
        house.bounds.insetBy(dx: -margin, dy: -margin)
    }
}
