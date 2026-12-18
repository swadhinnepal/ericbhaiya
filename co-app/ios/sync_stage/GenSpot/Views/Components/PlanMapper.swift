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
        // A view not laid out yet (0 x 0) or a plan box that isn't a real size would give a scale
        // of 0, below 0 or NaN, and toWorld(_:) divides by it: a tap would then put the generator
        // at NaN, which traps in Int(...) and CoreGraphics. Such a view shows nothing useful
        // anyway, so it gets scale 1. A normal view keeps exactly the scale it had.
        let fit = min(sx, sy)
        scale = fit.isFinite && fit > 0 ? fit : 1
        let ox = (size.width - world.width * scale) / 2 - world.minX * scale
        let oy = (size.height - world.height * scale) / 2 - world.minY * scale
        offset = CGPoint(x: ox.isFinite ? ox : 0, y: oy.isFinite ? oy : 0)
    }

    func toView(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * scale + offset.x, y: p.y * scale + offset.y) }
    func toWorld(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - offset.x) / scale, y: (p.y - offset.y) / scale) }
    func len(_ metres: Double) -> CGFloat { CGFloat(metres) * scale }

    /// The house plus a yard margin around it.
    static func worldRect(for house: HouseModel, margin: Double = 12) -> CGRect {
        house.bounds.insetBy(dx: -margin, dy: -margin)
    }
}
