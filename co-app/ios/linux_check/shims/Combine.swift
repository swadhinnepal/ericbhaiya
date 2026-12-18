// LINUX SHIM (not app code): the tiny subset of Combine the pure files/tests use.
// On Apple platforms `import Foundation` also makes these visible; here the GenSpot target is
// compiled with `-import-module Combine` to mimic that.
import Foundation

public protocol ObservableObject: AnyObject {}
public final class ObservableObjectPublisher {
    public init() {}
    public func send() {}
}
private var willChangeKey = 0
extension ObservableObject {
    public var objectWillChange: ObservableObjectPublisher { ObservableObjectPublisher() }
}

public final class AnyCancellable: Hashable {
    private var onCancel: (() -> Void)?
    public init(_ cancel: @escaping () -> Void) { onCancel = cancel }
    public func cancel() { onCancel?(); onCancel = nil }
    deinit { cancel() }
    public static func == (a: AnyCancellable, b: AnyCancellable) -> Bool { a === b }
    public func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(self)) }
    public func store(in set: inout Set<AnyCancellable>) { set.insert(self) }
}

public final class PublishedSubject<Value> {
    var current: Value
    var subs: [UUID: (Value) -> Void] = [:]
    init(_ v: Value) { current = v }
    public func sink(receiveValue: @escaping (Value) -> Void) -> AnyCancellable {
        let id = UUID(); subs[id] = receiveValue
        receiveValue(current)                       // Published emits the current value on subscribe
        return AnyCancellable { [weak self] in self?.subs[id] = nil }
    }
    func send(_ v: Value) { for s in subs.values { s(v) } }
}

@propertyWrapper
public struct Published<Value> {
    private let subject: PublishedSubject<Value>
    public init(wrappedValue: Value) { subject = PublishedSubject(wrappedValue) }
    public var wrappedValue: Value {
        get { subject.current }
        nonmutating set { subject.send(newValue); subject.current = newValue }   // willSet semantics
    }
    public var projectedValue: PublishedSubject<Value> { subject }
}
