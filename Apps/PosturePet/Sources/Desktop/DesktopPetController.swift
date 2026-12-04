import AppKit
import MenuBarKit

/// Mochi on the desktop: a small transparent panel the user can drag
/// anywhere, on any display. Its position is remembered per screen setup
/// and always kept on a visible screen.
final class DesktopPetController {
    var onClick: (() -> Void)?
    var menuProvider: (() -> NSMenu)?

    private let panel: FloatingPanel
    private let petView: DesktopPetView
    private let preferences: Preferences
    private var screenObserver: NSObjectProtocol?
    private var moveObserver: NSObjectProtocol?
    private var settleWork: DispatchWorkItem?

    static let size = NSSize(width: 112, height: 112)

    init(preferences: Preferences) {
        self.preferences = preferences
        panel = FloatingPanel(size: Self.size, canBecomeKey: false, level: .floating)
        panel.hasShadow = false
        petView = DesktopPetView(frame: NSRect(origin: .zero, size: Self.size))
        panel.contentView = petView

        petView.onClick = { [weak self] in self?.onClick?() }
        petView.onRightClick = { [weak self] event in
            guard let self, let menu = menuProvider?() else { return }
            NSMenu.popUpContextMenu(menu, with: event, for: petView)
        }
        petView.onDragStart = { [weak self] in self?.cancelWander() }
        petView.onDragEnded = { [weak self] in self?.scheduleSettle() }
        // Saves once the window stops moving, whether or not the drag call
        // returned before the drag finished.
        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.wanderMoving else { return }
                self.scheduleSettle()
            }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.panel.isVisible else { return }
                self.panel.setFrameOrigin(self.restoredOrigin())
            }
        }
    }

    var isVisible: Bool { panel.isVisible }
    var frame: NSRect { panel.frame }

    /// Moves the pet window. The move notification settles and saves it, the
    /// same as a drag. Used by debug launch arguments to place test cases.
    func move(to origin: NSPoint) {
        panel.setFrameOrigin(origin)
    }

    /// Mochi's mouth flaps for this long: it's saying something out loud.
    func talk(for duration: TimeInterval) {
        petView.talk(for: duration)
    }

    // MARK: Wandering

    /// Whether Mochi may roam right now: nothing on screen, the user is
    /// present, it isn't quiet and Reduce Motion is off. The app model owns
    /// the answer; the controller just asks.
    var wanderGate: (() -> Bool)?

    private var wanderTimer: Timer?
    /// The spot the user left Mochi at; wandering roams around it.
    private var wanderHome: NSPoint?
    /// True while a wander animation owns the window, so the settle handler
    /// doesn't save the roamed position as Mochi's real spot.
    private var wanderMoving = false

    func startWandering() {
        scheduleWander()
    }

    private func scheduleWander() {
        wanderTimer?.invalidate()
        let timer = Timer(timeInterval: .random(in: 12...25), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.wanderStep() }
        }
        timer.tolerance = 4
        RunLoop.main.add(timer, forMode: .common)
        wanderTimer = timer
    }

    /// One small roam: glance toward the destination ("눈치보는 인상"), move
    /// along one axis only — sideways waddling or up/down crawling like an
    /// inchworm — then settle with a relieved smile ("안도감").
    /// One leg of a wander: sideways waddle or vertical inchworm crawl.
    private enum WanderMoveKind {
        case waddle, inchworm
    }

    private var pendingMoves: [WanderMoveKind] = []

    /// One small roam: glance toward the destination ("눈치보는 인상"), then
    /// move — sometimes one leg, sometimes two in either order, always one
    /// axis at a time, never diagonally — then settle with a relieved smile.
    private func wanderStep() {
        scheduleWander()
        guard wanderGate?() ?? false, panel.isVisible, !wanderMoving, !petView.isUserDragging else { return }
        // ~40% waddle, ~30% inchworm, ~30% both legs in a random order.
        let roll = Double.random(in: 0...1)
        let moves: [WanderMoveKind]
        if roll < 0.4 {
            moves = [.waddle]
        } else if roll < 0.7 {
            moves = [.inchworm]
        } else {
            moves = Bool.random() ? [.waddle, .inchworm] : [.inchworm, .waddle]
        }
        pendingMoves = moves
        wanderMoving = true
        runNextMove()
    }

    /// Runs the next leg of the wander, or settles when they're all done.
    private func runNextMove() {
        guard let kind = pendingMoves.first else {
            wanderMoving = false
            arrive()
            return
        }
        pendingMoves.removeFirst()
        let origin = panel.frame.origin
        let home = wanderHome ?? origin
        var target = origin
        switch kind {
        case .waddle:
            target.x += (Bool.random() ? 1 : -1) * CGFloat.random(in: 60...110)
        case .inchworm:
            // Vertical crawls are small steps, taken quickly.
            target.y += (Bool.random() ? 1 : -1) * CGFloat.random(in: 24...44)
        }
        // Stay inside the small region around home, and never off screen.
        target.x = min(max(target.x, home.x - 140), home.x + 140)
        target.y = min(max(target.y, home.y - 60), home.y + 60)
        target = clamped(target)
        let stepX = target.x - origin.x
        let stepY = target.y - origin.y
        guard abs(kind == .waddle ? stepX : stepY) > 6 else {
            runNextMove()
            return
        }
        switch kind {
        case .waddle: glance(dx: stepX > 0 ? 1 : -1)
        case .inchworm: glance(dy: stepY > 0 ? 1 : -1)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.wanderMoving else { return }
                self.petView.perform(kind == .waddle ? .waddle : .inchworm)
                self.moveWindow(to: target, duration: kind == .waddle ? 3.2 : 2.0) {
                    self.runNextMove()
                }
            }
        }
    }

    /// Glance toward the destination before moving off; the engine's next
    /// pose publish resets it.
    private func glance(dx: CGFloat = 0, dy: CGFloat = 0) {
        var pose = petView.basePose
        pose.gaze = CGVector(dx: dx, dy: dy)
        petView.basePose = pose
    }

    /// The hand grabbed Mochi: drop every pending leg and stop stepping, so
    /// the wander never fights a drag.
    private func cancelWander() {
        pendingMoves.removeAll()
        wanderMoving = false
    }

    /// Moves the window smoothly. The pet panel disables window animations
    /// (`animationBehavior = .none`), so the animator proxy silently does
    /// nothing — the origin is stepped manually instead, with an ease-in-out
    /// curve so the walk reads like walking, not sliding. Steps run on
    /// absolute deadlines from the walk's start, so main-thread lag delays a
    /// step without stretching the walk: the waddle act is timed to finish
    /// with the move, and a late-ending slide with no rocking in it is
    /// exactly what must not happen.
    private func moveWindow(to target: NSPoint, duration: TimeInterval, completion: @MainActor @escaping () -> Void) {
        let start = panel.frame.origin
        let steps = max(4, Int(duration / 0.12))
        let interval = duration / Double(steps)
        let began = DispatchTime.now()
        var index = 0
        func step() {
            // A drag cancel means the hand owns the window now; don't move
            // another point and don't run the completion.
            guard wanderMoving else { return }
            index += 1
            let t = Double(index) / Double(steps)
            let eased = 0.5 - 0.5 * cos(t * .pi)
            panel.setFrameOrigin(NSPoint(
                x: start.x + (target.x - start.x) * eased,
                y: start.y + (target.y - start.y) * eased
            ))
            if index < steps {
                DispatchQueue.main.asyncAfter(deadline: began + interval * Double(index + 1)) { step() }
            } else {
                completion()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: began + interval) { step() }
    }

    /// Settled: look forward again and smile with relief.
    private func arrive() {
        wanderMoving = false
        glance()
        petView.perform(.relievedSmile)
    }

    /// Where Mochi's body actually is (the panel has room around it).
    var petFrame: NSRect {
        panel.frame.insetBy(dx: 14, dy: 10)
    }

    func apply(_ pose: PetPose, mood: PetMood, rung: Rung) {
        petView.mood = mood
        petView.rung = rung
        petView.basePose = pose
    }

    func react(_ reaction: PetReaction) {
        petView.perform(reaction.act)
    }

    func setVisible(_ visible: Bool, animated: Bool = true) {
        if visible, !panel.isVisible {
            panel.setFrameOrigin(restoredOrigin())
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                panel.animator().alphaValue = 1
            }
            petView.perform(.happyLand)
        } else if !visible, panel.isVisible {
            panel.dismiss(animated: animated)
        }
    }

    // MARK: Position

    private func restoredOrigin() -> NSPoint {
        let arrangement = DisplayArrangement.current()
        if let saved = preferences.desktopPetOrigin(for: arrangement) {
            return clamped(saved)
        }
        // First time on this setup: bottom-right of the main screen.
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return panel.frame.origin }
        let visible = screen.visibleFrame
        return NSPoint(x: visible.maxX - Self.size.width - 40, y: visible.minY + 24)
    }

    /// Keeps the whole pet on whichever screen holds most of it.
    private func clamped(_ origin: NSPoint) -> NSPoint {
        let frame = NSRect(origin: origin, size: Self.size)
        let screen = NSScreen.screens.max { a, b in
            a.visibleFrame.intersection(frame).area < b.visibleFrame.intersection(frame).area
        }
        let visible = (screen?.visibleFrame.intersects(frame) == true ? screen : NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(
            x: min(max(origin.x, visible.minX), visible.maxX - Self.size.width),
            y: min(max(origin.y, visible.minY), visible.maxY - Self.size.height)
        )
    }

    private func scheduleSettle() {
        settleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.settle() }
        }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func settle() {
        guard panel.isVisible, NSEvent.pressedMouseButtons == 0 else {
            if panel.isVisible { scheduleSettle() }
            return
        }
        let target = clamped(panel.frame.origin)
        if target != panel.frame.origin {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrameOrigin(target)
            }
        }
        // The user's settled spot becomes the centre of Mochi's roam area.
        wanderHome = target
        let saved = preferences.desktopPetOrigin(for: DisplayArrangement.current())
        preferences.setDesktopPetOrigin(target, for: DisplayArrangement.current())
        petView.land(moved: saved != target)
    }
}

private extension NSRect {
    var area: CGFloat { isNull ? 0 : width * height }
}

/// Hosts Mochi and turns mouse input into click, drag and context menu.
final class DesktopPetView: NSView {
    var onClick: (() -> Void)?
    var onRightClick: ((NSEvent) -> Void)?
    var onDragEnded: (() -> Void)?
    /// Fired when a drag starts, so a running wander can yield to the hand.
    var onDragStart: (() -> Void)?

    /// The pose from the engine; hovering adds a glance at the cursor.
    var basePose = PetPose() {
        didSet { updatePose() }
    }

    var mood: PetMood {
        get { pet.mood }
        set { pet.mood = newValue }
    }

    var rung: Rung {
        get { pet.rung }
        set { pet.rung = newValue }
    }

    private let pet: PetLayerView
    /// Landings are local to the desktop pet, so they get their own director.
    private var landings = BehaviorDirector()
    private var heldWhileDragging = false
    private var mouseDownLocation: NSPoint?
    private var isDragging = false
    /// The user has it by the hand: wandering holds off.
    var isUserDragging: Bool { isDragging }
    private var hoverGaze: CGVector?

    override init(frame frameRect: NSRect) {
        pet = PetLayerView(frame: NSRect(origin: .zero, size: frameRect.size))
        super.init(frame: frameRect)
        pet.autoresizingMask = [.width, .height]
        addSubview(pet)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Posture Pet")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    func perform(_ act: PetAct) {
        pet.perform(act)
    }

    /// After a drag: lets go of the "wheee" face and, if Mochi actually
    /// moved, lands with one of several landings.
    func land(moved: Bool) {
        guard heldWhileDragging else { return }
        heldWhileDragging = false
        pet.hold(nil)
        guard moved else { return }
        landings.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if let act = landings.pick(.dropped, now: Date.now.timeIntervalSinceReferenceDate) {
            pet.perform(act)
        }
    }

    private var talkTimer: Timer?
    private var talkUntil: Date?
    private var talkFlaps = 0

    /// The mouth opens and closes while the voice plays, like Mochi is
    /// actually saying the line.
    func talk(for duration: TimeInterval) {
        talkUntil = Date.now.addingTimeInterval(duration)
        talkTimer?.invalidate()
        talkFlaps = 0
        let timer = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.talkTick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        talkTimer = timer
    }

    private func talkTick() {
        guard let until = talkUntil else { return }
        if Date.now >= until {
            talkTimer?.invalidate()
            talkTimer = nil
            talkUntil = nil
            updatePose()
            return
        }
        talkFlaps += 1
        var pose = basePose
        pose.mouth = talkFlaps % 2 == 1 ? .oh : .smile
        pet.apply(pose, animated: true)
    }

    private func updatePose() {
        var pose = basePose
        if let hoverGaze, pose.eyes == .open {
            pose.gaze = hoverGaze
        }
        if pose != pet.pose {
            pet.apply(pose, animated: true)
        }
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        mouseDownLocation = event.locationInWindow
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownLocation, !isDragging else { return }
        let location = event.locationInWindow
        if hypot(location.x - start.x, location.y - start.y) > 3 {
            isDragging = true
            heldWhileDragging = true
            onDragStart?()
            pet.hold(PetFace(eyes: .wide, mouth: .oh))
            // The system moves the window, smoothly and across displays.
            window?.performDrag(with: event)
            isDragging = false
            mouseDownLocation = nil
            onDragEnded?()
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { mouseDownLocation = nil }
        guard mouseDownLocation != nil, !isDragging else { return }
        onClick?()
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event)
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let dx = (point.x - bounds.midX) / (bounds.width / 2)
        let dy = (point.y - bounds.midY) / (bounds.height / 2)
        hoverGaze = CGVector(dx: max(-1, min(1, dx)), dy: max(-1, min(1, dy)))
        updatePose()
    }

    override func mouseExited(with event: NSEvent) {
        hoverGaze = nil
        updatePose()
    }
}
