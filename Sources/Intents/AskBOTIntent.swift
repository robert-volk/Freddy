import AppIntents
import Foundation

/// "Hey Siri, ask Freddy": a quick question that works with the phone locked. Siri speaks the answer in its own voice.
/// Only safe topics are answered here. Freddy's memory, calendar, email, notes and documents are never read.
/// House status can be asked for (it works in the car), but nothing in the houses can be changed from here.
struct AskBOTIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Freddy"
    static let description = IntentDescription("Ask Freddy a quick question without unlocking your iPhone, including the status of your houses. Private things (email, calendar, notes, documents) and house controls need you to unlock and open Freddy.")
    static let openAppWhenRun: Bool = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Question", requestValueDialog: "What would you like to ask Freddy?")
    var question: String

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let reply = await QuickAsk.answer(question)
        return .result(value: reply, dialog: "\(reply)")
    }
}

/// The locked-phone answer path: reminders, and general questions to the brain with no personal data attached.
@MainActor
enum QuickAsk {
    static let privateReply = "That one is private, so unlock your phone and open Freddy."

    private static let privateTopics = #"\b(e-?mails?|inbox|messages?|texts?|calendar|schedule|meetings?|appointments?|agenda|documents?|files?|notes?|journal|lists?|photos?|pictures?|contacts?|passwords?|parked|parking|call|dial|what do you know about me|remember)\b"#

    static let controlReply = "I can only report on the houses from here. To change something, unlock your phone and open Freddy."

    // Which questions are about the houses. "Home Depot" and "the White House" shouldn't count, so a bare
    // "home" or "house" isn't enough.
    private static let housePlaces = #"\b(hawkins|hawking|view ?mount|few mount|lake ?house|cottage|at home|my home|both homes|my house|the house(?! of)|houses|both houses|house status|home status)\b"#
    private static let houseTopics = #"\b(status|armed|disarmed|alarm|security|doors?|locks?|locked|unlocked|garages?|thermostat|heat|temperature|open|closed|okay|ok|alright|all good|check)\b"#
    private static let houseAlone = #"^(quick )?status\b|\b(alarm (armed|disarmed|on|off|set)|(is|are) (the |my )?((front|back|van|spare|bmw) )?(doors?|garages?|garage doors?) (open|closed|locked|unlocked)|am i locked up)\b"#
    private static let notTheHouse = #"\b(weather|forecast|outside|depot|white house)\b"#
    private static let houseCommand = #"^((hey|please|can you|could you|will you) )*(lock|unlock|arm|disarm|open|close|shut|turn|switch|set|raise|lower|dim|reboot|run|activate)\b.*\b(alarm|doors?|locks?|garages?|gate|thermostat|heat|lights?|lamps?|plugs?|cameras?|house|home|hawkins|view ?mount|lake ?house|cottage|starlink)\b"#

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func answer(_ raw: String) async -> String {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return "I didn't catch a question." }

        let isReminder = ReminderParser.isReminderRequest(q)
        if !isReminder, !matches(q, notTheHouse) {
            if matches(q, houseCommand) { return controlReply }
            if matches(q, houseAlone) || (matches(q, housePlaces) && matches(q, houseTopics)) {
                return await houseStatus(q)
            }
        }
        if !isReminder, matches(q, privateTopics) {
            return privateReply
        }
        let prefs = AppSettings().prefs
        if isReminder { return await remind(q, prefs) }
        return await ask(q, prefs)
    }

    /// Asks the home dashboard for its "quick status". What was said is never sent on, only one of these fixed
    /// phrases, so a locked phone can't arm, unlock or open anything.
    private static func houseStatus(_ q: String) async -> String {
        let hawkins = matches(q, #"\b(hawkins|hawking|lake ?house|cottage)\b"#)
        let viewmount = matches(q, #"\b(view ?mount|few mount|at home)\b"#)
        let phrase = hawkins == viewmount ? "quick status" : hawkins ? "quick status at hawkins" : "quick status at viewmount"
        do {
            let reply = try await HomeSecurity().ask(phrase)
            return reply.handled && !reply.say.isEmpty ? reply.say : "The home dashboard didn't give me a status."
        } catch {
            return error.localizedDescription
        }
    }

    private static func remind(_ q: String, _ prefs: Preferences) async -> String {
        let parsed = ReminderParser.parse(q)
        guard let task = parsed.task else { return "I didn't catch what to remind you about." }
        guard let when = parsed.date else { return "I didn't catch when. Try saying: remind me to call Mom at 5." }
        let resolved = ReminderParser.finalizeRepeat(rule: parsed.repeatRule, date: when)
        let center = ReminderCenter.shared
        center.backgroundSpeech = prefs.speakInBackground
        let outcome = await center.schedule(task: task, fire: resolved.date, voiceID: prefs.voiceID,
                                            rate: Float(prefs.rate), pitch: Float(prefs.pitch), repeatRule: resolved.rule)
        switch outcome {
        case .needsPermission:
            return "I need notification permission first. Open Freddy and allow notifications."
        case .scheduled:
            let whenText = resolved.rule.map { ReminderParser.repeatPhrase($0, at: resolved.date) } ?? ReminderParser.whenPhrase(resolved.date)
            return task == ReminderParser.timerTask
                ? "Okay, timer set \(whenText)."
                : "Got it. I'll remind you \(whenText): \(ReminderParser.secondPerson(task))."
        }
    }

    private static func ask(_ q: String, _ prefs: Preferences) async -> String {
        let brain = BrainFactory.make(choice: prefs.brain, claudeKey: Keychain.get(ConversationEngine.claudeKeyAccount),
                                      webSearch: prefs.webSearch)
        if brain is BasicBrain { return "I need my Claude key to answer that. Open Freddy and add it in Customize." }

        let system = PromptBuilder.system(prefs: prefs, facts: "", userName: nil)
            + " This is a quick answer given through Siri on a locked phone: reply in one or two short sentences, never use [[ ]] tags, and don't ask a follow-up question."
            + " If answering would need their private information (email, calendar, notes, documents, photos), tell them to unlock the phone and open Freddy."
        var filter = VisualTagFilter()
        var out = ""
        do {
            for try await delta in brain.respond(system: system, history: [], user: q, maxTokens: 220) {
                out += filter.feed(delta)
            }
            out += filter.flush()
        } catch {
            return "I couldn't reach my brain just now."
        }
        let text = out.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "Sorry, I don't have an answer for that." : text
    }
}
