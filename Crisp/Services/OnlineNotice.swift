import Foundation

/// Navaja works offline. A feature that goes online asks here first, says where it connects
/// and what it sends, and does nothing until the user agrees. Asked once for each feature.
@MainActor
enum OnlineNotice: String, CaseIterable {
    case navajaUpdate, appUpdates, homebrew, speedTest, dnsTest, wallpapers, lyrics
    case screenshotShare, spotify, youtube, podcasts, aiUsage

    // Under this name so that a settings file never carries an answer to another Mac.
    private var key: String { "crisp.acceptedNotice.online.\(rawValue)" }
    var isAccepted: Bool { UserDefaults.standard.bool(forKey: key) }
    static var hasAccepted: Bool { allCases.contains(where: \.isAccepted) }

    /// True once the user has agreed.
    func accept() -> Bool {
        Notice.ask(key: key, title: title, text: text, button: String(localized: "Go Online"))
    }

    static func askAgain() { allCases.forEach { UserDefaults.standard.removeObject(forKey: $0.key) } }

    var title: String {
        switch self {
        case .navajaUpdate: String(localized: "Go Online to Check for a New Navaja?")
        case .appUpdates: String(localized: "Go Online to Check Your Apps?")
        case .homebrew: String(localized: "Let Homebrew Go Online?")
        case .speedTest: String(localized: "Go Online to Test Your Speed?")
        case .dnsTest: String(localized: "Go Online to Test DNS Services?")
        case .wallpapers: String(localized: "Go Online to Find Wallpapers?")
        case .lyrics: String(localized: "Go Online to Find Lyrics?")
        case .screenshotShare: String(localized: "Upload This Screenshot?")
        case .spotify: String(localized: "Go Online to Use Spotify?")
        case .youtube: String(localized: "Go Online to Use YouTube?")
        case .podcasts: String(localized: "Go Online for Podcasts?")
        case .aiUsage: String(localized: "Go Online to Check API Costs?")
        }
    }

    var text: String {
        let facts = switch self {
        case .navajaUpdate:
            String(localized: "Connects to:\n• GitHub (api.github.com)\n\nIt sends the version of Navaja you have.")
        case .appUpdates:
            String(localized: "Connects to:\n• Homebrew (formulae.brew.sh), for its public list of apps\n• Apple (itunes.apple.com), which is told your App Store apps and your country\n• The makers of some of your other apps, for their latest version")
        case .homebrew:
            String(localized: "Connects to:\n• Homebrew (brew.sh) and GitHub\n• The makers of the apps you install or update\n\nThey can see what you download. Homebrew's usage statistics stay off when Navaja runs it.")
        case .speedTest:
            String(localized: "Connects to:\n• Apple's speed test servers\n\nIt downloads and uploads test data, 300 MB or more on a fast connection.")
        case .dnsTest:
            String(localized: "Connects to:\n• \(DNSPickerService.presets.filter { $0.testHost != nil }.map(\.name).joined(separator: "\n• "))\n\nIt only times how fast each one answers.")
        case .wallpapers:
            String(localized: "Connects to:\n• NASA (images.nasa.gov)\n• Wikimedia Commons (commons.wikimedia.org)\n\nIt connects only to the one you choose, which can see what you search for and download. Pictures you use are saved on this Mac.")
        case .lyrics:
            String(localized: "Connects to:\n• LRCLIB (lrclib.net), a free lyrics site\n\nIt sends the title, artist, album and length of the song that plays, and only while the lyrics are open. Outside music players, such as in a browser, it waits until you click Find Lyrics.")
        case .screenshotShare:
            String(localized: "Connects to:\n• Litterbox (litterbox.catbox.moe), a free file sharing site, or your own server if you set one up\n\nIt uploads the screenshot you chose. Anyone with the link can see it until the link expires.")
        case .spotify:
            String(localized: "Connects to:\n• Spotify (accounts.spotify.com and api.spotify.com)\n\nYou sign in on Spotify's own page. It then loads your playlists and queue, and sends the songs you like or play.")
        case .youtube:
            String(localized: "Connects to:\n• Google (accounts.google.com, oauth2.googleapis.com and www.googleapis.com)\n\nYou sign in on Google's own page. It then loads your subscriptions and playlists.")
        case .podcasts:
            String(localized: "Connects to:\n• The websites of the podcasts you add, and the servers they keep their episodes on\n\nThey can see which episodes you play or download.")
        case .aiUsage:
            String(localized: "Connects to:\n• OpenAI (api.openai.com)\n\nIt sends your admin key to load what your account has spent. Your local logs are never sent.")
        }
        return facts + "\n\n" + String(localized: "As with any website, they can see your IP address. Navaja asks once for each feature. To be asked again, go to Settings > About.")
    }
}
