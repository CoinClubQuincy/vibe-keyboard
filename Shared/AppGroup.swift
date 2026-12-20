import Foundation

/// The app group the app and keyboard share, from the build settings
/// (`group.$(BUNDLE_ID_PREFIX).vibecoderkeyboard`, see Config/Base.xcconfig).
enum AppGroup {
    static let id = Bundle.main.object(forInfoDictionaryKey: "VibeAppGroup") as? String ?? ""

    static var container: URL? {
        id.isEmpty ? nil : FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }
}
