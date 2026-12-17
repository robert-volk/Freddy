import Foundation

/// Email was removed from Freddy (user asked 2026-12-17). The first launch after that forgets any accounts that were
/// set up: the saved settings file and each account's password in the Keychain.
enum EmailCleanup {
    private struct SavedAccount: Decodable { var id: UUID }

    static func forgetAccounts() {
        let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BOT", isDirectory: true)
            .appendingPathComponent("email-accounts.json")
        guard let data = try? Data(contentsOf: file) else { return }
        if let accounts = try? JSONDecoder().decode([SavedAccount].self, from: data) {
            for account in accounts {
                Keychain.set("", for: "mail-\(account.id.uuidString)")
            }
        }
        try? FileManager.default.removeItem(at: file)
    }
}
