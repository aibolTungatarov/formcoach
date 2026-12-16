import Foundation

/// The user's feedback choices, stored in `UserDefaults`.
struct FeedbackSettings: Equatable {
    var speaks = true
    var countsReps = true
    var vibrates = true
    var restDuration: TimeInterval = 60

    static let restDurations: [TimeInterval] = [30, 60, 90, 120, 180]

    init() {}

    init(defaults: UserDefaults) {
        speaks = defaults.object(forKey: AppStorageKeys.voiceCues) as? Bool ?? speaks
        countsReps = defaults.object(forKey: AppStorageKeys.countsRepsAloud) as? Bool ?? countsReps
        vibrates = defaults.object(forKey: AppStorageKeys.haptics) as? Bool ?? vibrates
        if let rest = defaults.object(forKey: AppStorageKeys.restDuration) as? Double, rest > 0 {
            restDuration = rest
        }
    }
}

extension AppStorageKeys {
    static let voiceCues = "voiceCues"
    static let countsRepsAloud = "countsRepsAloud"
    static let haptics = "haptics"
    static let restDuration = "restDuration"
}
