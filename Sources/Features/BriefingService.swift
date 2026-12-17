import Foundation

/// Pieces of the daily briefing: the trigger phrases and the greeting (the news feeds were removed 2026-12-17).
enum BriefingService {
    static func isBriefingRequest(_ text: String) -> Bool {
        let pattern = #"^(?:hey |ok |okay )?(?:good morning|good afternoon|good evening|morning|brief me|give me (?:my |the )?(?:daily )?(?:briefing|brief|rundown|update)|(?:daily|morning) briefing|what'?s my day (?:look like|looking like)|what does my day look like|catch me up)\b"#
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
            .range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func greeting(name: String?) -> String {
        let hour = Calendar.current.component(.hour, from: Date())
        let part = hour < 12 ? "Good morning" : (hour < 17 ? "Good afternoon" : "Good evening")
        return name.map { "\(part), \($0)." } ?? "\(part)."
    }
}
