public struct ObjectWillChange { public func send() {} }
public protocol ObservableObject: AnyObject {}
public extension ObservableObject { var objectWillChange: ObjectWillChange { ObjectWillChange() } }
@propertyWrapper public struct Published<Value> { public var wrappedValue: Value; public init(wrappedValue: Value) { self.wrappedValue = wrappedValue } }
