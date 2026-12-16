import Foundation

/// The languages the app speaks.
///
/// Fixed UI text lives in the String Catalog. Text that is put together in code (coach answers,
/// voice cues, counted nouns) is written here in Swift for both languages, because the grammar
/// differs and tests can then check each language without the app bundle.
public enum AppLanguage: String, Sendable, Codable, CaseIterable {
    case russian = "ru"
    case english = "en"

    /// Lets a test run a piece of code in a given language.
    @TaskLocal public static var override: AppLanguage?

    /// The language the interface is shown in.
    public static var current: AppLanguage { override ?? ofMainBundle }

    private static let ofMainBundle = AppLanguage(
        available: Bundle.main.localizations, preferred: Bundle.main.preferredLocalizations
    )

    /// Russian, the language of the source strings, when the bundle is not localized, as in unit tests.
    init(available: [String], preferred: [String]) {
        let isLocalized = available.contains(Self.russian.rawValue)
        self = isLocalized && preferred.first?.hasPrefix(Self.english.rawValue) == true ? .english : .russian
    }

    /// For dates and spelled-out numbers. British English has day-month order and 24-hour time.
    public var locale: Locale { Locale(identifier: self == .english ? "en_GB" : "ru_RU") }

    /// Identifier for speech synthesis.
    public var voiceLanguage: String { self == .english ? "en-US" : "ru-RU" }
}

/// Picks the text for the current language.
public func localized(ru: @autoclosure () -> String, en: @autoclosure () -> String) -> String {
    switch AppLanguage.current {
    case .russian: ru()
    case .english: en()
    }
}

/// Counted nouns, such as "5 reps", without which Russian and English both read wrong.
public enum CountText {
    public static func reps(_ n: Int) -> String { "\(n) \(repsNoun(n))" }
    public static func sets(_ n: Int) -> String {
        "\(n) \(noun(n, ru: ("подход", "подхода", "подходов"), en: ("set", "sets")))"
    }
    public static func points(_ n: Int) -> String {
        "\(n) \(noun(n, ru: ("балл", "балла", "баллов"), en: ("point", "points")))"
    }
    public static func times(_ n: Int) -> String {
        "\(n) \(noun(n, ru: ("раз", "раза", "раз"), en: ("time", "times")))"
    }
    public static func minutes(_ n: Int) -> String {
        "\(n) \(noun(n, ru: ("минута", "минуты", "минут"), en: ("minute", "minutes")))"
    }

    /// "reps" without the number, for layouts that show the number separately.
    public static func repsNoun(_ n: Int) -> String {
        noun(n, ru: ("повторение", "повторения", "повторений"), en: ("rep", "reps"))
    }

    /// "weeks in a row" without the number.
    public static func weeksInARowNoun(_ n: Int) -> String {
        noun(n, ru: ("неделя подряд", "недели подряд", "недель подряд"), en: ("week in a row", "weeks in a row"))
    }

    public static func noun(
        _ n: Int,
        ru: (one: String, few: String, many: String),
        en: (one: String, other: String)
    ) -> String {
        localized(ru: RussianPlural.form(n, one: ru.one, few: ru.few, many: ru.many), en: abs(n) == 1 ? en.one : en.other)
    }
}
