// LINUX SHIM (not app code): CoreML API surface used by CoreMLPredictor.swift, so it type-checks.
// Nothing here runs a model; MLModel(contentsOf:) always throws.
import Foundation

public enum MLComputeUnits: Int { case cpuOnly, cpuAndGPU, all, cpuAndNeuralEngine }
open class MLModelConfiguration { public init() {}; public var computeUnits: MLComputeUnits = .all }
public struct MLModelMetadataKey: Hashable, RawRepresentable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let author = MLModelMetadataKey(rawValue: "author")
    public static let description = MLModelMetadataKey(rawValue: "description")
    public static let versionString = MLModelMetadataKey(rawValue: "version")
    public static let license = MLModelMetadataKey(rawValue: "license")
    public static let creatorDefinedKey = MLModelMetadataKey(rawValue: "creatorDefined")
}
open class MLFeatureDescription { public var name: String = "" }
open class MLModelDescription {
    public var metadata: [MLModelMetadataKey: Any] = [:]
    public var inputDescriptionsByName: [String: MLFeatureDescription] = [:]
    public var outputDescriptionsByName: [String: MLFeatureDescription] = [:]
}
open class MLFeatureValue {
    public let doubleValue: Double
    public init(double: Double) { doubleValue = double }
    public var int64Value: Int64 { Int64(doubleValue) }
}
public protocol MLFeatureProvider {
    var featureNames: Set<String> { get }
    func featureValue(for featureName: String) -> MLFeatureValue?
}
open class MLDictionaryFeatureProvider: MLFeatureProvider {
    public let dictionary: [String: MLFeatureValue]
    public init(dictionary: [String: Any]) throws {
        self.dictionary = dictionary.compactMapValues { $0 as? MLFeatureValue }
    }
    public var featureNames: Set<String> { Set(dictionary.keys) }
    public func featureValue(for featureName: String) -> MLFeatureValue? { dictionary[featureName] }
}
public protocol MLBatchProvider {
    var count: Int { get }
    func features(at index: Int) -> MLFeatureProvider
}
open class MLArrayBatchProvider: MLBatchProvider {
    public let array: [MLFeatureProvider]
    public init(array: [MLFeatureProvider]) { self.array = array }
    public var count: Int { array.count }
    public func features(at index: Int) -> MLFeatureProvider { array[index] }
}
open class MLPredictionOptions { public init() {} }
public struct LinuxShimError: Error, CustomStringConvertible {
    public let description: String
    public init(_ d: String = "CoreML shim: no model") { description = d }
}

/// Evaluates the tree ensemble that harness/mlmodel_to_json.py dumped from GenSpotCO.mlmodel into
/// <name>.mlmodelc/linux_trees.json (run.sh puts it next to the test binary). Same maths as CoreML's
/// TreeEnsembleRegressor with no post-transform: base + sum of the leaves reached.
final class LinuxTreeEnsemble {
    struct Tree: Decodable { let f: [Int]; let x: [Double]; let l: [Int]; let r: [Int]; let v: [Double]; let m: [String] }
    struct File: Decodable {
        let inputs: [String]; let outputs: [String]; let base: [Double]; let trees: [Tree]
        let author: String; let shortDescription: String; let versionString: String; let license: String
        let userDefined: [String: String]
    }
    let file: File
    init(url: URL) throws {
        let json = url.appendingPathComponent("linux_trees.json")
        guard let data = try? Data(contentsOf: json) else { throw LinuxShimError("CoreML shim: no \(json.path)") }
        file = try JSONDecoder().decode(File.self, from: data)
    }
    func predict(_ x: [Double]) -> Double {
        var sum = file.base.first ?? 0
        for t in file.trees {
            var i = 0
            while t.f[i] >= 0 {
                let a = x[t.f[i]], b = t.x[i]
                let go: Bool
                switch t.m[i] {
                case "LT": go = a < b
                case "LE": go = a <= b
                case "GE": go = a >= b
                case "GT": go = a > b
                case "EQ": go = a == b
                default:   go = a != b
                }
                i = go ? t.l[i] : t.r[i]
            }
            sum += t.v[i]
        }
        return sum
    }
}

open class MLModel {
    public let modelDescription = MLModelDescription()
    let ensemble: LinuxTreeEnsemble
    public convenience init(contentsOf url: URL) throws { try self.init(contentsOf: url, configuration: MLModelConfiguration()) }
    public init(contentsOf url: URL, configuration: MLModelConfiguration) throws {
        ensemble = try LinuxTreeEnsemble(url: url)
        let f = ensemble.file
        modelDescription.metadata = [.author: f.author, .description: f.shortDescription,
                                     .versionString: f.versionString, .license: f.license,
                                     .creatorDefinedKey: f.userDefined]
        for n in f.inputs { let d = MLFeatureDescription(); d.name = n; modelDescription.inputDescriptionsByName[n] = d }
        for n in f.outputs { let d = MLFeatureDescription(); d.name = n; modelDescription.outputDescriptionsByName[n] = d }
    }
    open func prediction(from input: MLFeatureProvider) throws -> MLFeatureProvider {
        try prediction(from: input, options: MLPredictionOptions())
    }
    open func prediction(from input: MLFeatureProvider, options: MLPredictionOptions) throws -> MLFeatureProvider {
        var x: [Double] = []
        for n in ensemble.file.inputs {
            guard let v = input.featureValue(for: n) else { throw LinuxShimError("CoreML shim: missing input \(n)") }
            x.append(v.doubleValue)
        }
        return try MLDictionaryFeatureProvider(dictionary: [ensemble.file.outputs[0]: MLFeatureValue(double: ensemble.predict(x))])
    }
    open func predictions(from inputs: MLBatchProvider, options: MLPredictionOptions) throws -> MLBatchProvider {
        MLArrayBatchProvider(array: try (0..<inputs.count).map { try prediction(from: inputs.features(at: $0), options: options) })
    }
    public static func compileModel(at url: URL) throws -> URL { throw LinuxShimError("CoreML shim: compileModel not supported") }
}
