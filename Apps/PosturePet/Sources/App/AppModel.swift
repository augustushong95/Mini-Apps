import AppKit
import MenuBarKit
import Observation
import SwiftUI

/// The composition root: creates the app's long-lived objects, wires them
/// together, and decides which window is on screen.
///
/// At most one of the panel, a game and onboarding is open at a time, and
/// bubbles wait while any of them is.
final class AppModel {
    let preferences: Preferences
    let motion = MotionHub()
    let engine: PetEngine
    let pro = ProStore(productID: ProductIDs.pro)
    let updates = AppStoreUpdates(appStoreID: ProductIDs.appStoreID)
    let router = PanelRouter()

    private let statusItem = StatusItemController(autosaveName: "PosturePet", placeholderSymbol: "leaf.fill")
    private let bubbles = BubbleController()
    private let desktopPet: DesktopPetController
    private lazy var panel = makePanel()
    private var arcade: ArcadeController?
    private var onboarding: OnboardingController?
    private var observers: [NSObjectProtocol] = []
    private var lastReaction: PetReaction?
    /// The menu bar icon's occasional blink or glance.
    private var iconLifeTimer: Timer?
    private var iconMoment: PetPose?
    private var bubbleLines = PetLines.Rotator()

    #if DEBUG
    private lazy var debug = DebugTools(model: self)
    #endif

    private enum Source {
        case menuBar, desktop
    }

    init() {
        #if DEBUG
        // `-EphemeralState YES`: a throwaway data folder and settings, so a
        // second copy (smoke test, AirPods demo) can't touch the real Mochi.
        if UserDefaults.standard.bool(forKey: "EphemeralState") {
            let suite = "PosturePetEphemeral"
            UserDefaults.standard.removePersistentDomain(forName: suite)
            preferences = Preferences(defaults: UserDefaults(suiteName: suite) ?? .standard)
            let folder = FileManager.default.temporaryDirectory.appending(path: "PosturePetEphemeral-\(UUID().uuidString)")
            engine = PetEngine(settings: preferences, motion: motion, store: StateStore(folder: folder))
        } else {
            preferences = Preferences()
            engine = PetEngine(settings: preferences, motion: motion)
        }
        #else
        preferences = Preferences()
        engine = PetEngine(settings: preferences, motion: motion)
        #endif
        desktopPet = DesktopPetController(preferences: preferences)
        wire()

        #if DEBUG
        let smokeTest = UserDefaults.standard.bool(forKey: "SmokeTest")
            || UserDefaults.standard.bool(forKey: "AirPodsDemo")
        #else
        let smokeTest = false
        #endif
        if !engine.isOnboarded, !smokeTest {
            showOnboarding()
        }

        #if DEBUG
        debug.handleLaunchArguments()
        #endif
    }

    // MARK: Wiring

    private func wire() {
        statusItem.onPrimaryClick = { [unowned self] in togglePanel(from: .menuBar) }
        statusItem.menuProvider = { [unowned self] in makeMenu() }
        desktopPet.onClick = { [unowned self] in
            engine.react(to: .tapped)
            togglePanel(from: .desktop)
        }
        desktopPet.menuProvider = { [unowned self] in makeMenu() }
        desktopPet.wanderGate = { [unowned self] in
            // Wandering is a delight, not a nudge: it runs while the user
            // just watches the screen, and pauses only when the desktop is
            // hidden or asleep (calls, full-screen apps, display asleep are
            // all inside `quiet`). A struggling Mochi rests instead.
            arcade == nil && onboarding == nil && !panel.isVisible && !bubbles.isVisible
                && engine.hasEnergyToWander
                && !engine.quiet.isQuiet
                && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        }
        desktopPet.startWandering()

        engine.onPoseChange = { [unowned self] pose, due in
            updateIcon()
            desktopPet.apply(pose, mood: engine.mood, rung: engine.feeling)
        }
        scheduleIconLife()
        scheduleMoodVoice(initial: true)
        engine.onNudge = { [unowned self] kind in showBubble(kind) }
        engine.publishPose()

        bubbles.onAction = { [unowned self] nudge, action in
            switch action {
            case .play: play(suggestedGame())
            case .snooze: engine.snoozeBreak()
            case .tookBreak: engine.recordBreak(.manual)
            case .dismiss, .timedOut: break
            }
        }

        observers.append(NotificationCenter.default.addObserver(forName: .openPanelSettings, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.openPanel(tab: .settings) }
        })

        // Noticing a new version on the App Store is a background nicety:
        // the first check waits until launch settles, and waking the Mac is
        // the other natural moment to look again.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            await self?.updates.checkIfDue()
        }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            _ = MainActor.assumeIsolated { Task { await self?.updates.checkIfDue() } }
        })

        observeChanges { [weak self] in self?.updateDesktopPet() }
        observeChanges { [weak self] in self?.forwardReaction() }
    }

    // MARK: Menu bar icon

    private func updateIcon() {
        let pose = iconMoment ?? engine.pose
        let label = "\(AppInfo.name): \(engine.pet.name) is \(engine.mood.title.lowercased())"
        // Sound waves while Mochi's voice plays; the waiting dot otherwise,
        // or a tiny AirPods pair while they're connected.
        let badge: MenuBarIconRenderer.Badge
        if speakingUntil != nil {
            badge = .waves
        } else if engine.breaks.phase != .sitting {
            badge = .dot
        } else {
            badge = engine.motion.connection == .connected ? .connected : .none
        }
        statusItem.setImage(MenuBarIconRenderer.image(for: pose, badge: badge), accessibilityLabel: label)
    }

    /// Every 20–40 s the menu bar Mochi blinks or glances to one side. Just a
    /// cached image swap, so it costs nothing.
    private func scheduleIconLife() {
        iconLifeTimer?.invalidate()
        let timer = Timer(timeInterval: .random(in: 20...40), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                defer { self.scheduleIconLife() }
                guard self.engine.pose.eyes == .open, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
                var moment = self.engine.pose
                let glance = Bool.random()
                if glance {
                    moment.gaze = CGVector(dx: Bool.random() ? 1 : -1, dy: 0)
                } else {
                    moment.eyes = .closed
                }
                self.iconMoment = moment
                self.updateIcon()
                DispatchQueue.main.asyncAfter(deadline: .now() + (glance ? 0.9 : 0.16)) { [weak self] in
                    self?.iconMoment = nil
                    self?.updateIcon()
                }
            }
        }
        timer.tolerance = 3
        RunLoop.main.add(timer, forMode: .common)
        iconLifeTimer = timer
    }

    /// Re-runs `body` whenever anything it read from an `@Observable` changes.
    private func observeChanges(_ body: @escaping @MainActor () -> Void) {
        withObservationTracking(body) { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.observeChanges(body) }
            }
        }
    }

    private func updateDesktopPet() {
        let hiddenForQuiet = preferences.hideDesktopPetWhenQuiet && engine.quiet.isQuiet
        let visible = preferences.desktopPetEnabled
            && engine.isOnboarded
            && !hiddenForQuiet
            && arcadeIsOpen == false
        desktopPet.setVisible(visible)
    }

    private func forwardReaction() {
        guard let reaction = engine.reaction, reaction != lastReaction else { return }
        lastReaction = reaction
        desktopPet.react(reaction)
    }

    private var arcadeIsOpen: Bool { arcade != nil }

    private func updateBusy() {
        engine.isBusy = panel.isVisible || arcade != nil || onboarding != nil
    }

    // MARK: Panel

    private func makePanel() -> PanelController {
        let actions = PanelActions(
            play: { [unowned self] game in play(game) },
            playSuggested: { [unowned self] in play(suggestedGame()) },
            snooze: { [unowned self] in engine.snoozeBreak() },
            tookBreak: { [unowned self] in engine.recordBreak(.manual) },
            recenter: { [unowned self] in recenter() },
            quit: { NSApp.terminate(nil) }
        )
        // The view reports size changes before the controller exists, so the
        // call goes through a bridge the controller fills in (weakly) after.
        let resizeBridge = PanelResizeBridge()
        let controller = PanelController(
            size: PanelRootView.size,
            content: PanelRootView(
                engine: engine, pro: pro, updates: updates, router: router, actions: actions,
                onResize: { resizeBridge.resize?() }
            )
        )
        resizeBridge.resize = { [weak controller] in controller?.resizeToFit() }
        controller.onClose = { [unowned self] in
            router.showsPaywall = false
            updateBusy()
            updateDesktopPet()
        }
        return controller
    }

    private func togglePanel(from source: Source) {
        if panel.isVisible {
            panel.close()
            return
        }
        openPanel(tab: nil, from: source)
    }

    /// Opens the panel (on `tab`, or where it was). Games and onboarding
    /// take precedence: they're brought forward instead.
    func openPanel(tab: PanelTab? = nil) {
        openPanel(tab: tab, from: desktopPet.isVisible && statusItem.screenFrame == nil ? .desktop : .menuBar)
    }

    private func openPanel(tab: PanelTab?, from source: Source) {
        if let arcade {
            arcade.bringToFront()
            return
        }
        if let onboarding {
            onboarding.bringToFront()
            return
        }
        bubbles.hide()
        if let tab {
            router.tab = tab
        } else if !panel.isVisible {
            router.tab = .home
        }
        // Place with the panel's real current size, so the open animation
        // lands exactly where the panel will stay; a stale static size put
        // most of the window off screen before the resize caught up.
        let size = panel.panel.frame.size
        let origin: NSPoint
        if source == .desktop, desktopPet.isVisible {
            let pet = desktopPet.petFrame
            // Bottom-half Mochi: panel's bottom edge at its eye level, growing
            // upward on resize. Top-half Mochi: the top edge. Left/right half:
            // the panel goes to the other side, toward the screen's middle.
            let eyeLevel = pet.minY + pet.height * 0.55
            origin = PanelPlacement.beside(pet, size: size, eyeLevel: eyeLevel)
            let visible = (NSScreen.screens.first { $0.frame.intersects(pet) } ?? NSScreen.main)?.visibleFrame
            panel.resizeAnchor = pet.midY < (visible?.midY ?? pet.midY) ? .bottom : .top
        } else {
            panel.resizeAnchor = .top
            origin = PanelPlacement.below(statusItem.screenFrame ?? PanelPlacement.fallbackAnchor(), size: size)
        }
        panel.show(at: origin)
        #if DEBUG
        DebugLog.log("[Panel] source=\(source) origin=(\(origin.x), \(origin.y)) size=(\(size.width), \(size.height))")
        #endif
        updateBusy()
    }

    /// Relaunching the app (Finder, Spotlight) opens the panel.
    func showMain() {
        if engine.isOnboarded {
            openPanel(tab: nil, from: .menuBar)
        } else {
            showOnboarding()
        }
    }

    // MARK: Bubbles

    func showBubble(_ kind: NudgeKind) {
        guard arcade == nil, onboarding == nil, !panel.isVisible else { return }
        let nudge = Nudge(kind: kind, title: bubbleLines.next(from: PetLines.bubbleTitles(for: kind)))
        // Always under the menu bar icon. The desktop pet never gets a
        // dialog beside it — out there Mochi talks with its voice and mouth
        // only.
        bubbles.show(nudge, pose: engine.pose, anchor: statusItem.screenFrame ?? PanelPlacement.fallbackAnchor())
        speak(.nudge(kind))
        if kind == .breakInvite {
            engine.react(to: .breakDue)
        }
    }

    // MARK: Mochi's voice

    private var moodVoiceTimer: Timer?
    /// Until when Mochi's voice plays: the tray icon shows sound waves and
    /// Mochi's mouth moves like it's talking for exactly that long.
    private var speakingUntil: Date?

    /// Plays a voice cue and shows the talking indicators for its duration.
    /// The chirps are short; the indicators linger a little so they're
    /// actually noticeable.
    private func speak(_ cue: PetVoice.Cue) {
        let duration = PetVoice.play(cue, enabled: engine.settings.soundsEnabled)
        guard duration > 0 else { return }
        let shown = max(duration, 0.7)
        speakingUntil = Date.now.addingTimeInterval(shown)
        desktopPet.talk(for: duration)
        updateIcon()
        DispatchQueue.main.asyncAfter(deadline: .now() + shown + 0.05) { [unowned self] in
            self.speakingUntil = nil
            self.updateIcon()
        }
    }

    /// Mochi speaks up about how it feels every 9–18 minutes (3–5 after
    /// launch, so it's heard early), filling the quiet stretches between
    /// policy nudges. Voice only: no dialog, just the chirp and the mouth.
    private func scheduleMoodVoice(initial: Bool = false) {
        moodVoiceTimer?.invalidate()
        let range: ClosedRange<TimeInterval> = initial ? 3 * 60 ... 5 * 60 : 9 * 60 ... 18 * 60
        let timer = Timer(timeInterval: .random(in: range), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.speakMood() }
        }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        moodVoiceTimer = timer
    }

    func speakMood() {
        defer { scheduleMoodVoice() }
        guard arcade == nil, onboarding == nil, !panel.isVisible else { return }
        guard engine.isPresent, !engine.quiet.isQuiet, !engine.line.isEmpty else { return }
        speak(.mood(engine.mood, engine.feeling))
        #if DEBUG
        DebugLog.log("[MoodVoice] spoke: \(engine.line)")
        #endif
    }

    /// Moves the desktop pet (debug launch arguments drive it).
    func debugMoveDesktopPet(to origin: NSPoint) {
        desktopPet.move(to: origin)
    }

    /// Opens the re-centre window (debug launch arguments drive it).
    func debugRecenter() {
        recenter()
    }

    // MARK: Games

    /// The game a bubble's "Play" starts: a different unlocked game each day.
    private func suggestedGame() -> ArcadeGame {
        let unlocked = ArcadeGame.allCases.filter { !$0.isPro || pro.isPro }
        let index = (engine.today.day.day + engine.today.gamesPlayed) % unlocked.count
        return unlocked[index]
    }

    func play(_ game: ArcadeGame) {
        if let arcade {
            arcade.bringToFront()
            return
        }
        if let onboarding {
            onboarding.bringToFront()
            return
        }
        if game.isPro, !pro.isPro {
            openPanel(tab: .arcade)
            router.showsPaywall = true
            return
        }

        let controller = ArcadeController(game: game, engine: engine)
        controller.onRoundFinished = { [unowned self] game, result in
            finishGame(game, result: result)
        }
        controller.onClose = { [unowned self] in
            arcade = nil
            engine.isPostureSuspended = false
            updateBusy()
            updateDesktopPet()
        }
        // Registered before the panel closes, so the handoff never looks
        // "not busy" long enough for a bubble to slip in.
        arcade = controller
        engine.isPostureSuspended = true
        updateBusy()
        panel.close(animated: false)
        bubbles.hide()
        updateDesktopPet()
        controller.show()
    }

    private func finishGame(_ game: ArcadeGame, result: GameResult) {
        engine.addTreats(result.treats)
        if result.completed {
            engine.recordBreak(.game)
        }
        engine.recordScore(result.score, for: game.rawValue)
        engine.react(to: .celebrate)
    }

    // MARK: Onboarding

    private func showOnboarding() {
        guard onboarding == nil else {
            onboarding?.bringToFront()
            return
        }
        let controller = OnboardingController(engine: engine, preferences: preferences)
        controller.onFinish = { [unowned self] in
            onboarding = nil
            updateBusy()
            updateDesktopPet()
            engine.react(to: .celebrate)
        }
        onboarding = controller
        updateBusy()
        panel.close(animated: false)
        bubbles.hide()
        controller.show()
    }

    private func recenter() {
        if let onboarding {
            onboarding.bringToFront()
            return
        }
        let controller = OnboardingController(engine: engine, preferences: preferences, recenterOnly: true)
        controller.onFinish = { [unowned self] in
            onboarding = nil
            updateBusy()
        }
        onboarding = controller
        updateBusy()
        panel.close(animated: false)
        bubbles.hide()
        controller.show()
    }

    // MARK: Menu

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        let name = engine.pet.name

        let header = NSMenuItem(title: "\(name) is \(engine.mood.title.lowercased())", action: nil, keyEquivalent: "")
        header.image = NSImage(systemSymbolName: engine.mood.symbol, accessibilityDescription: nil)
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        menu.addItem(ClosureMenuItem("Open \(name)") { [unowned self] in openPanel(tab: .home) })
        menu.addItem(ClosureMenuItem("Neck Arcade…") { [unowned self] in openPanel(tab: .arcade) })
        menu.addItem(.separator())

        if case .manual = engine.quiet.reason {
            menu.addItem(ClosureMenuItem("End Quiet") { [unowned self] in engine.setQuiet(until: nil) })
        } else {
            menu.addItem(ClosureMenuItem("Quiet for 1 Hour") { [unowned self] in
                engine.setQuiet(until: .now.addingTimeInterval(3600))
            })
            menu.addItem(ClosureMenuItem("Quiet Until Tomorrow") { [unowned self] in
                engine.setQuiet(until: PetDay(containing: .now).adding(days: 1).start())
            })
        }
        if preferences.desktopPetEnabled {
            menu.addItem(ClosureMenuItem("Hide from Desktop") { [unowned self] in
                preferences.desktopPetEnabled = false
            })
        } else {
            menu.addItem(ClosureMenuItem("Show \(name) on Desktop") { [unowned self] in
                preferences.desktopPetEnabled = true
            })
        }
        menu.addItem(.separator())

        menu.addItem(ClosureMenuItem("Settings…", key: ",") { [unowned self] in openPanel(tab: .settings) })
        if !updates.appStoreID.isEmpty {
            menu.addItem(ClosureMenuItem("Check for Updates…") { [unowned self] in
                Task { await updates.checkNow() }
            })
        }
        menu.addItem(ClosureMenuItem("About \(AppInfo.name)") {
            NSApp.activate()
            NSApp.orderFrontStandardAboutPanel(nil)
        })
        #if DEBUG
        menu.addItem(debug.menuItem())
        #endif
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Quit \(AppInfo.name)", key: "q") {
            NSApp.terminate(nil)
        })
        return menu
    }

    func prepareForTermination() {
        engine.flush()
    }

    #if DEBUG
    var debugStatusItemFrame: NSRect? { statusItem.screenFrame }
    var debugPanelVisible: Bool { panel.isVisible }
    var debugBubbleVisible: Bool { bubbles.isVisible }
    var debugArcade: ArcadeController? { arcade }
    func debugClosePanel() { panel.close(animated: false) }
    func debugHideBubble() { bubbles.hide() }
    func debugShowOnboarding() {
        engine.debugResetOnboarding()
        showOnboarding()
    }
    #endif
}

/// Lets `PanelRootView` report size changes before its `PanelController`
/// exists; the controller fills in `resize` (weakly) once created.
private final class PanelResizeBridge {
    var resize: (() -> Void)?
}
