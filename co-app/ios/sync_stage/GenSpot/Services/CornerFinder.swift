import Foundation
import CoreGraphics

/// Finds the plan corner + wall direction the user picked for the AR alignment (ARPlaceView).
///
/// The point is always a REAL vertex of the house outline, never a bounding-box corner that may hang
/// in the air on an L-shaped house: the vertices are the ends of the outside walls plus the corners
/// of an attached garage (the garage is part of the outline Heme measures the 20 ft distance from,
/// HouseModel.buildingBounds / RoomFeatures.buildingRect). The one nearest to the chosen corner of
/// that outline box wins. The direction is the outline edge leaving that vertex that points closest
/// to the ideal wall direction (along the chosen wall, toward the rest of the house).
/// Foundation and CoreGraphics only, so it is unit-tested on Linux (CornerFinderTests).
enum CornerFinder {

    /// `east` / `south`: the chosen corner is on the right / bottom of the plan (y runs down).
    /// `wallRunsLeftRight`: the second mark is along the wall that runs left-right on the plan.
    static func find(house: HouseModel, east: Bool, south: Bool,
                     wallRunsLeftRight: Bool) -> (point: CGPoint, dir: CGVector) {
        // The box the corner is chosen from: walls plus garage (what the 20 ft rule uses).
        let b = house.buildingBounds
        let boxCorner = CGPoint(x: east ? b.maxX : b.minX, y: south ? b.maxY : b.minY)
        // The ideal direction: from the corner along the chosen wall, toward the rest of the house.
        let ideal: CGVector = wallRunsLeftRight
            ? CGVector(dx: east ? -1 : 1, dy: 0)
            : CGVector(dx: 0, dy: south ? -1 : 1)

        // The outline's edges (outside walls, and the four sides of each garage rectangle).
        var edges: [(CGPoint, CGPoint)] = house.walls.filter { $0.isExterior }.map { ($0.start, $0.end) }
        for g in house.garageRects where !g.isNull && !g.isEmpty {
            let p0 = CGPoint(x: g.minX, y: g.minY), p1 = CGPoint(x: g.maxX, y: g.minY)
            let p2 = CGPoint(x: g.maxX, y: g.maxY), p3 = CGPoint(x: g.minX, y: g.maxY)
            edges += [(p0, p1), (p1, p2), (p2, p3), (p3, p0)]
        }
        // With no outside walls marked, any wall is the best outline there is.
        if edges.isEmpty { edges = house.walls.map { ($0.start, $0.end) } }
        let vertices = edges.flatMap { [$0.0, $0.1] }.filter { $0.x.isFinite && $0.y.isFinite }
        guard let point = vertices.min(by: { dist($0, boxCorner) < dist($1, boxCorner) }) else {
            return (boxCorner, ideal)     // an empty plan: nothing real to snap to
        }

        // The outline edge leaving this vertex closest to the ideal direction.
        var dir = ideal
        var bestDot = -2.0
        for (a, c) in edges {
            for (from, to) in [(a, c), (c, a)] where dist(from, point) < 0.3 {
                let len = dist(from, to)
                guard len > 0.3 else { continue }
                let d = CGVector(dx: (to.x - from.x) / len, dy: (to.y - from.y) / len)
                let dot = d.dx * ideal.dx + d.dy * ideal.dy
                if dot > bestDot { bestDot = dot; dir = d }
            }
        }
        return (point, dir)
    }

    private static func dist(_ a: CGPoint, _ b: CGPoint) -> Double {
        hypot(Double(a.x - b.x), Double(a.y - b.y))
    }
}
