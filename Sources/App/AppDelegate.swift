import AppCore
import AppKit
import AppUI
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let composer = AppComposer()
    private let appUpdater = AppUpdater()
    private var statusItem: NSStatusItem?
    private let menuBarStatusView = MenuBarStatusView()
    private let popoverWindow = ArrowlessPopoverPanel()
    private lazy var fallbackStatusImage = makeFallbackStatusImage()
    private lazy var router = PopoverRouter(initialFeatureId: composer.features.first?.id ?? "")
    private lazy var statusMenu = makeStatusMenu()
    private var cancellables = Set<AnyCancellable>()
    private var focusLossDismissalTime: TimeInterval?
    private var pressBeganWithPopoverOpen = false

    private var localization: AppLocalization {
        AppLocalization(selection: composer.generalSettings.settings.language)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        configureStatusItem()
        configurePopover()
        bindStatusItem()
        composer.cleanDriveReminderService.start()
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.title = ""
            button.imagePosition = .imageOnly
            button.toolTip = localization("System Utilities")
            button.setAccessibilityLabel(localization("System Utilities"))
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseDown, .leftMouseUp, .rightMouseUp])
            button.addSubview(menuBarStatusView)
            menuBarStatusView.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                menuBarStatusView.leadingAnchor.constraint(equalTo: button.leadingAnchor),
                menuBarStatusView.trailingAnchor.constraint(equalTo: button.trailingAnchor),
                menuBarStatusView.topAnchor.constraint(equalTo: button.topAnchor),
                menuBarStatusView.bottomAnchor.constraint(equalTo: button.bottomAnchor)
            ])
        }
        statusItem = item
        updateStatusItem()
    }

    private func configurePopover() {
        updatePopoverContentSize()
        popoverWindow.delegate = self
        popoverWindow.contentViewController = NSHostingController(
            rootView: RootPopoverView(
                router: router,
                generalSettings: composer.generalSettings,
                launchAtLoginModel: composer.launchAtLoginModel,
                updateState: appUpdater.updateState,
                checkForUpdates: appUpdater.checkForUpdates,
                features: composer.features
            )
        )
    }

    private func updatePopoverContentSize() {
        let size = PopoverLayout.contentSize
        let contentSize = NSSize(width: size.width, height: size.height)
        guard popoverWindow.frame.size != contentSize else {
            return
        }

        let oldSize = popoverWindow.frame.size
        popoverWindow.setContentSize(contentSize)
        popoverWindow.contentViewController?.preferredContentSize = contentSize

        guard
            popoverWindow.isVisible
        else {
            return
        }

        var frame = popoverWindow.frame
        let widthDelta = contentSize.width - oldSize.width
        let heightDelta = contentSize.height - oldSize.height
        frame.origin.y -= heightDelta
        frame.size.width += widthDelta
        frame.size.height += heightDelta
        popoverWindow.setFrame(frame, display: true)
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        guard let button = statusItem?.button else {
            return
        }

        switch NSApp.currentEvent?.type {
        case .rightMouseUp:
            showStatusMenu(from: button)
        case .leftMouseDown:
            pressBeganWithPopoverOpen = popoverWindow.isVisible || wasJustDismissedByFocusLoss()
        default:
            togglePopover(from: button)
        }
    }

    private func togglePopover(from button: NSStatusBarButton) {
        let shouldHide = popoverWindow.isVisible || pressBeganWithPopoverOpen
        pressBeganWithPopoverOpen = false

        if shouldHide {
            hidePopover()
        } else {
            showPopover(from: button)
        }
    }

    /// macOS 27 deactivates the app before it delivers a press on the status item, so the
    /// popover is already hidden when the press arrives. Without this check the same click
    /// would open it again.
    private func wasJustDismissedByFocusLoss() -> Bool {
        defer { focusLossDismissalTime = nil }
        guard let focusLossDismissalTime else {
            return false
        }

        return ProcessInfo.processInfo.systemUptime - focusLossDismissalTime < 0.25
    }

    private func showStatusMenu(from button: NSStatusBarButton) {
        statusItem?.menu = statusMenu
        button.performClick(nil)
        statusItem?.menu = nil
    }

    private func makeStatusMenu(localization: AppLocalization? = nil) -> NSMenu {
        let localization = localization ?? self.localization
        let menu = NSMenu()
        let preferencesItem = NSMenuItem(
            title: localization("Preferences..."),
            action: #selector(openPreferences),
            keyEquivalent: ","
        )
        preferencesItem.target = self
        menu.addItem(preferencesItem)

        let updateItem = NSMenuItem(
            title: localization("Check for Updates..."),
            action: nil,
            keyEquivalent: ""
        )
        appUpdater.configureCheckForUpdatesMenuItem(updateItem)
        menu.addItem(updateItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(
            title: localization("Quit System Utilities"),
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
        return menu
    }

    private func makeFallbackStatusImage() -> NSImage {
        let image = Bundle.main.image(forResource: "AppIcon")
            ?? NSApp.applicationIconImage
            ?? NSImage(
                systemSymbolName: "gauge.with.dots.needle.67percent",
                accessibilityDescription: localization("System Utilities")
            )
            ?? NSImage(size: NSSize(width: 18, height: 18))
        let copy = image.copy() as? NSImage ?? image
        copy.size = NSSize(width: 18, height: 18)
        copy.isTemplate = true
        return copy
    }

    @objc private func openPreferences() {
        guard let button = statusItem?.button else {
            return
        }

        router.showSettings()
        showPopover(from: button)
    }

    private func showPopover(from button: NSStatusBarButton) {
        updatePopoverContentSize()

        NSApp.activate(ignoringOtherApps: true)

        if !popoverWindow.isVisible {
            positionPopoverWindow(relativeTo: button)
            popoverWindow.makeKeyAndOrderFront(nil)
        }

        focusPopoverWindow()
        Task { @MainActor [weak self] in
            await Task.yield()
            self?.focusPopoverWindow()
        }
    }

    private func positionPopoverWindow(relativeTo button: NSStatusBarButton) {
        guard let buttonWindow = button.window else {
            return
        }

        let buttonFrame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let size = PopoverLayout.contentSize
        let screenFrame = (buttonWindow.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let margin: CGFloat = 8
        var x = buttonFrame.midX - size.width / 2
        x = min(max(x, screenFrame.minX + margin), screenFrame.maxX - size.width - margin)

        let y = max(screenFrame.minY + margin, buttonFrame.minY - size.height - margin)
        popoverWindow.setFrame(
            NSRect(x: x, y: y, width: size.width, height: size.height),
            display: true
        )
    }

    private func focusPopoverWindow() {
        NSApp.activate(ignoringOtherApps: true)
        popoverWindow.makeKeyAndOrderFront(nil)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func hidePopover() {
        guard popoverWindow.isVisible else {
            return
        }

        popoverWindow.orderOut(nil)
        updateFeatureVisibility()
    }

    private func bindStatusItem() {
        let menuBarFeatures = composer.features.compactMap { $0 as? any MenuBarFeature }

        if menuBarFeatures.isEmpty {
            updateStatusItem()
        } else {
            let publishers = menuBarFeatures.map(\.menuBarLinesPublisher)
            Publishers.MergeMany(publishers)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in
                    self?.updateStatusItem()
                }
                .store(in: &cancellables)
        }

        router.$route
            .sink { [weak self] route in
                self?.updatePopoverContentSize()
                self?.updateFeatureVisibility(route: route)
            }
            .store(in: &cancellables)

        composer.generalSettings.publisher
            .map(\.language)
            .removeDuplicates()
            .sink { [weak self] language in
                self?.updateAppLanguage(selection: language)
            }
            .store(in: &cancellables)
    }

    private func updateAppLanguage(selection: AppLanguage? = nil) {
        let localization = AppLocalization(
            selection: selection ?? composer.generalSettings.settings.language
        )
        if let button = statusItem?.button {
            button.toolTip = localization("System Utilities")
            button.setAccessibilityLabel(localization("System Utilities"))
        }
        statusMenu = makeStatusMenu(localization: localization)
    }

    /// `$route` emits before `router.route` changes, so its subscriber must pass the new route.
    private func updateFeatureVisibility(route: PopoverRoute? = nil) {
        let isShown = popoverWindow.isVisible
        let activeId: String? = {
            if case .feature(let id) = route ?? router.route {
                return id
            }
            return nil
        }()
        for feature in composer.features {
            feature.setActive(isShown && activeId == feature.id)
        }
    }

    private func updateStatusItem() {
        let lines = composer.features
            .compactMap { $0 as? any MenuBarFeature }
            .flatMap(\.currentMenuBarLines)
        menuBarStatusView.update(lines: lines)
        guard let statusItem else {
            return
        }

        if let button = statusItem.button {
            let showsFallbackIcon = lines.isEmpty
            let image = showsFallbackIcon ? fallbackStatusImage : nil
            if button.image !== image {
                button.image = image
            }
            if menuBarStatusView.isHidden != showsFallbackIcon {
                menuBarStatusView.isHidden = showsFallbackIcon
            }
        }

        let preferredLength = lines.isEmpty
            ? NSStatusItem.squareLength
            : menuBarStatusView.preferredWidth

        if statusItem.length != preferredLength {
            statusItem.length = preferredLength
        }
    }
}

extension AppDelegate: NSWindowDelegate {
    func windowDidBecomeKey(_ notification: Notification) {
        updateFeatureVisibility()
    }

    func windowDidResignKey(_ notification: Notification) {
        if popoverWindow.isVisible {
            focusLossDismissalTime = ProcessInfo.processInfo.systemUptime
        }
        hidePopover()
    }

    func windowWillClose(_ notification: Notification) {
        for feature in composer.features {
            feature.setActive(false)
        }
    }
}

private final class ArrowlessPopoverPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.transient, .ignoresCycle]
    }

    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        true
    }
}
