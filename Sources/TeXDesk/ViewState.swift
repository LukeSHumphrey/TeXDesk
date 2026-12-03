import SwiftUI

/// Drop-in replacement for `@State`.
/// In the macOS 26 SDK, `@State` expands through a compiler plugin that ships with Xcode
/// but not with the Command Line Tools. Storing `State<Value>` as a plain property avoids
/// the macro; SwiftUI still finds and manages it because this wrapper is a DynamicProperty.
@propertyWrapper
struct ViewState<Value>: DynamicProperty {
    private let storage: State<Value>

    init(wrappedValue: Value) {
        storage = State(initialValue: wrappedValue)
    }

    var wrappedValue: Value {
        get { storage.wrappedValue }
        nonmutating set { storage.wrappedValue = newValue }
    }

    var projectedValue: Binding<Value> { storage.projectedValue }
}
