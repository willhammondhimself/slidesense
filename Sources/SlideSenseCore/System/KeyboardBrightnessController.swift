import Darwin
import Foundation
import ObjectiveC

/// Backlight level of the built-in keyboard.
///
/// Uses `KeyboardBrightnessClient` from Apple's private `CoreBrightness`
/// framework, the same class open-source command line tools drive. When it is
/// missing (no backlit keyboard, or Apple changes it) this does nothing.
public final class KeyboardBrightnessController: LevelController {
    public static let shared = KeyboardBrightnessController()

    private typealias GetFn = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias SetFn = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool
    private typealias BuiltInFn = @convention(c) (AnyObject, Selector, UInt64) -> Bool

    private static let getSelector = NSSelectorFromString("brightnessForKeyboard:")
    private static let setSelector = NSSelectorFromString("setBrightness:forKeyboard:")
    private static let idsSelector = NSSelectorFromString("copyKeyboardBacklightIDs")
    private static let builtInSelector = NSSelectorFromString("isKeyboardBuiltIn:")

    private var client: NSObject?
    private var keyboard: UInt64?
    private var cachedLevel: Double = 0.5

    public init() {
        _ = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW)
        if let type = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type {
            client = type.init()
        }
        refresh()
    }

    /// Whether a backlit keyboard can be controlled on this Mac.
    public var isAvailable: Bool { client != nil && keyboard != nil }

    public var level: Double { cachedLevel }

    /// A backlight has no mute.
    public var isMuted: Bool { false }

    public func refresh() {
        guard let client else { return }
        keyboard = Self.builtInKeyboard(of: client)
        guard let keyboard, let get: GetFn = Self.method(client, Self.getSelector) else { return }
        let value = get(client, Self.getSelector, keyboard)
        cachedLevel = Double(min(max(value, 0), 1))
    }

    public func setLevel(_ level: Double) {
        let clamped = min(max(level, 0), 1)
        guard let client, let keyboard, let set: SetFn = Self.method(client, Self.setSelector) else { return }
        if set(client, Self.setSelector, Float(clamped), keyboard) {
            cachedLevel = clamped
        }
    }

    public func toggleMute() {}

    private static func method<T>(_ object: NSObject, _ selector: Selector) -> T? {
        guard object.responds(to: selector),
              let implementation = class_getMethodImplementation(Swift.type(of: object), selector)
        else { return nil }
        return unsafeBitCast(implementation, to: T.self)
    }

    private static func builtInKeyboard(of client: NSObject) -> UInt64? {
        guard client.responds(to: idsSelector),
              let ids = client.perform(idsSelector)?.takeRetainedValue() as? [NSNumber]
        else { return nil }
        let builtIn: BuiltInFn? = method(client, builtInSelector)
        let match = ids.first { builtIn?(client, builtInSelector, $0.uint64Value) == true }
        return (match ?? ids.first)?.uint64Value
    }
}
