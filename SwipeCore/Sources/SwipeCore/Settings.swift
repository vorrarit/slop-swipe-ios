import Foundation

/// All user-facing options, in a UserDefaults suite shared by the app and the keyboard (an App Group). Read fresh by the keyboard each time it appears.
public final class SharedSettings {
    public static let appGroup = "group.com.bitfactory.slopswipekeyboard"
    private let d: UserDefaults
    public init(defaults: UserDefaults? = nil) { d = defaults ?? UserDefaults(suiteName: Self.appGroup) ?? .standard }

    private func bool(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) == nil ? def : d.bool(forKey: k) }
    private func int(_ k: String, _ def: Int) -> Int { d.object(forKey: k) == nil ? def : d.integer(forKey: k) }

    public var spaceAfterSwipeThai: Bool { get { bool("space_after_swipe", false) } set { d.set(newValue, forKey: "space_after_swipe") } }
    public var spaceAfterSwipeEnglish: Bool { get { bool("space_after_swipe_en", true) } set { d.set(newValue, forKey: "space_after_swipe_en") } }
    public var hand: Hand { get { Hand(rawValue: int("handedness", 0)) ?? .center } set { d.set(newValue.rawValue, forKey: "handedness") } }
    public var haptic: Bool { get { bool("haptic", true) } set { d.set(newValue, forKey: "haptic") } }
    public var showTrail: Bool { get { bool("show_trail", true) } set { d.set(newValue, forKey: "show_trail") } }
    public var debugScores: Bool { get { bool("debug_scores", false) } set { d.set(newValue, forKey: "debug_scores") } }
    /// 80...140 (%)
    public var heightPercent: Int { get { int("height_percent", 115) } set { d.set(min(140, max(80, newValue)), forKey: "height_percent") } }
    public var defaultBoost: Double { get { d.object(forKey: "default_boost") == nil ? 4 : d.double(forKey: "default_boost") } set { d.set(newValue, forKey: "default_boost") } }

    /// Folder shared by the app and the keyboard for the user dictionary.
    public static func sharedDirectory() -> URL {
        if let u = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) { return u }
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]   // simulator without entitlements: keyboard and app won't share
    }
}
