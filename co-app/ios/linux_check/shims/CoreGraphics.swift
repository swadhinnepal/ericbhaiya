// LINUX SHIM (not app code). On Linux, CGFloat/CGPoint/CGSize/CGRect live in Foundation.
// CGVector does not exist there, so it is declared here with Apple's shape
// (Equatable + Codable; NOT Hashable, matching Apple).
@_exported import Foundation

public struct CGVector: Equatable, Codable, Sendable, CustomDebugStringConvertible {
    public var dx: CGFloat
    public var dy: CGFloat
    public init() { dx = 0; dy = 0 }
    public init(dx: CGFloat, dy: CGFloat) { self.dx = dx; self.dy = dy }
    public init(dx: Double, dy: Double) { self.dx = CGFloat(dx); self.dy = CGFloat(dy) }
    public init(dx: Int, dy: Int) { self.dx = CGFloat(dx); self.dy = CGFloat(dy) }
    public static var zero: CGVector { CGVector() }
    public var debugDescription: String { "(\(dx), \(dy))" }
    // Apple encodes CGVector as an unkeyed [dx, dy] array.
    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        dx = try c.decode(CGFloat.self); dy = try c.decode(CGFloat.self)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(dx); try c.encode(dy)
    }
}

// Minimal CGImage stand-in (SpotHeat.makeImage builds one; tests never draw).
public struct CGBitmapInfo: OptionSet, Sendable { public let rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue } }
public enum CGImageAlphaInfo: UInt32, Sendable { case none, premultipliedLast, premultipliedFirst, last, first, noneSkipLast, noneSkipFirst, alphaOnly }
public enum CGColorRenderingIntent: Int32, Sendable { case defaultIntent, absoluteColorimetric, relativeColorimetric, perceptual, saturation }
public final class CGColorSpace: @unchecked Sendable {
    public init() {}
    public init?(name: CFStringOrString) {}
    public static let sRGB: CFStringOrString = "sRGB"
}
public typealias CFStringOrString = String
public func CGColorSpaceCreateDeviceRGB() -> CGColorSpace { CGColorSpace() }
public final class CGDataProvider: @unchecked Sendable {
    public init?(data: NSData) {}
    public init?(data: CFDataOrData) {}
}
public typealias CFDataOrData = Data
public final class CGImage: @unchecked Sendable {
    public let width: Int, height: Int
    public init?(width: Int, height: Int, bitsPerComponent: Int, bitsPerPixel: Int, bytesPerRow: Int,
                 space: CGColorSpace, bitmapInfo: CGBitmapInfo, provider: CGDataProvider,
                 decode: UnsafePointer<CGFloat>?, shouldInterpolate: Bool, intent: CGColorRenderingIntent) {
        self.width = width; self.height = height
    }
}
public typealias CFData = Data
