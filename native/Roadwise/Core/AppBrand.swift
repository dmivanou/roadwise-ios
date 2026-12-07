import Foundation

/// Display branding is separate from persisted IDs, translation keys and source fingerprints.
enum AppBrand {
    static let name = "RoadWit."
    static let plusName = name + " Plus"

    static func display(_ text: String) -> String {
        var result = text
        // Keep the brand's final period outside Kazakh and Uzbek case suffixes.
        for (old, replacement) in [
            ("Roadwise-тың", name + " қолданбасының"),
            ("Roadwise-қа", name + " қолданбасына"),
            ("Roadwise-ты", name + " қолданбасын"),
            ("Roadwise’ning", name + " ilovasining"),
            ("Roadwise’ni", name + " ilovasini"),
            ("Roadwise’ga", name + " ilovasiga"),
            ("Roadwise’da", name + " ilovasida")
        ] { result = result.replacingOccurrences(of: old, with: replacement) }
        // An existing sentence period already serves as the period in the new name.
        for old in ["Roadwise.", "RoadWise.", "ROADWISE."] {
            result = result.replacingOccurrences(of: old, with: name)
        }
        for old in ["Roadwise", "RoadWise", "ROADWISE"] {
            result = result.replacingOccurrences(of: old, with: name)
        }
        return result
    }
}
