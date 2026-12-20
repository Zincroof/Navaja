import AppKit
import SwiftUI

/// The system view under the menu bar icon, for a right click, a two-finger tap or a
/// Control-click. Made when it opens and gone when it closes, so it reads nothing meanwhile.
@MainActor
final class SystemPopover: NSObject, NSPopoverDelegate {
    private var popover: NSPopover?
    private var resignObserver: NSObjectProtocol?
    private let openPage: (SettingsPage) -> Void
    private let onChange: () -> Void

    var isShown: Bool { popover != nil }

    init(openPage: @escaping (SettingsPage) -> Void, onChange: @escaping () -> Void) {
        self.openPage = openPage
        self.onChange = onChange
    }

    func show(from button: NSStatusBarButton) {
        let height = (button.window?.screen ?? NSScreen.main)?.visibleFrame.height ?? 800
        let controller = NSHostingController(rootView: SystemPopoverView(maxHeight: height - 40) { [weak self] page in
            self?.close()
            self?.openPage(page)
        })
        controller.sizingOptions = .preferredContentSize
        let popover = NSPopover()
        popover.contentViewController = controller
        popover.behavior = .transient
        popover.delegate = self
        self.popover = popover
        // An app without a Dock icon is not in front, and a transient popover closes only for one that is.
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.close() } }
        onChange()
    }

    func close() { popover?.close() }

    func popoverDidClose(_ notification: Notification) {
        resignObserver.map(NotificationCenter.default.removeObserver)
        resignObserver = nil
        popover = nil
        onChange()
    }
}

struct SystemPopoverView: View {
    let maxHeight: CGFloat
    let openPage: (SettingsPage) -> Void
    @StateObject private var model = SystemStatsModel()

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .frame(width: 360)
        .frame(maxHeight: maxHeight)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { model.showsPorts = true }
        .task { await model.run() }
    }

    private var content: some View {
        VStack(spacing: 10) {
            SystemTiles(model: model)
            HStack {
                Button("Power and USB Details…") { openPage(.power) }
                Spacer()
                Button("Settings…") { openPage(.general) }
            }
            .buttonStyle(.link)
            .font(.callout)
        }
        .padding(14)
    }
}
