import SwiftUI

struct ArcadeView: View {
    let session: GameSession
    let engine: PetEngine
    let close: () -> Void

    static let size = NSSize(width: 664, height: 470)

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                GameCanvas(session: session)
                    .frame(width: World.width, height: World.height)
                    .offset(x: shakeX, y: 0)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityLabel("\(session.game.title) game")

                if session.phase == .playing || isPaused {
                    HUD(session: session)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(10)
                }

                // First-time guide: glyphs only, gone as soon as they do it.
                // The guide always shows head movement — that's the point of
                // the games, whatever the input device is.
                if session.phase == .playing, session.sim.stats.moves == 0, session.sim.elapsed < 45 {
                    BoxedGuide(game: session.game)
                        .transition(.opacity)
                }

                overlay
                    .animation(Theme.Motion.spring, value: session.phase)
            }
            .frame(width: World.width, height: World.height)
            .padding(.top, 12)

            footer
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(PanelBackground())
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08))
        }
        .fontDesign(.rounded)
    }

    private var isPaused: Bool {
        if case .paused = session.phase { return true }
        return false
    }

    /// The screen shakes briefly after a hit.
    private var shakeX: CGFloat {
        guard let hitAt = session.lastHitAt else { return 0 }
        let age = session.time - hitAt
        guard age < 0.35 else { return 0 }
        return sin(age * 44) * 6 * (1 - age / 0.35)
    }

    @ViewBuilder
    private var overlay: some View {
        switch session.phase {
        case .rangeCheck(let step):
            RangeCheckCard(session: session, step: step)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
        case .countdown(let count):
            CountdownCard(session: session, engine: engine, count: count)
                .transition(.opacity)
        case .paused(let reason):
            PausedCard(session: session, reason: reason, close: close)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
        case .finished(let result):
            ResultsCard(session: session, engine: engine, result: result, close: close)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
        case .playing:
            EmptyView()
        }
    }

    /// The controls, only while playing (the countdown says them itself).
    private var footer: some View {
        HStack(spacing: 8) {
            if session.phase == .playing || isPaused {
                Image(systemName: session.usesHead ? "airpods" : "keyboard")
                    .foregroundStyle(Theme.accent)
                Text(session.usesHead ? session.game.headControl : session.game.keyControl)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Esc: pause")
                    .foregroundStyle(.tertiary)
            }
        }
        .font(.rounded(11.5, .medium))
        .padding(.horizontal, 18)
        .frame(maxHeight: .infinity)
    }
}

/// Draws the game world, scaled to fit.
private struct GameCanvas: View {
    let session: GameSession

    var body: some View {
        Canvas { context, size in
            var ctx = context
            ctx.scaleBy(x: size.width / World.width, y: size.height / World.height)
            session.sim.draw(in: ctx, time: session.time)
        }
    }
}

private struct HUD: View {
    let session: GameSession

    var body: some View {
        HStack(spacing: 8) {
            InfoChip(text: session.game.title, symbol: session.game.symbol, tint: .primary)
            Spacer()
            InfoChip(text: "\(session.sim.score)", symbol: session.game == .starFloat ? "star.fill" : "drop.fill",
                     tint: session.game == .starFloat ? Color(Palette.sun) : Color(Palette.sky))
                .contentTransition(.numericText())
                .animation(Theme.Motion.quick, value: session.sim.score)
            TimerChip(remaining: session.sim.remaining, total: type(of: session.sim).duration)
            Button {
                session.pause()
            } label: {
                Image(systemName: "pause.fill")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 26, height: 26)
                    .background(.thinMaterial, in: Circle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Pause")
        }
    }
}

private struct TimerChip: View {
    let remaining: TimeInterval
    let total: TimeInterval

    var body: some View {
        HStack(spacing: 5) {
            ProgressRing(progress: remaining / total, tint: remaining < 10 ? Color(Palette.coral) : Theme.accent, lineWidth: 3)
                .frame(width: 14, height: 14)
            Text("\(Int(remaining.rounded(.up)))s")
                .font(.rounded(11, .semibold))
                .monospacedDigit()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.thinMaterial, in: Capsule())
    }
}

/// A frosted card in the middle of the game area.
private struct OverlayCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            Color.black.opacity(0.18)
            VStack(spacing: 12) {
                content
            }
            .padding(22)
            .frame(width: 320)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct CountdownCard: View {
    let session: GameSession
    let engine: PetEngine
    let count: Int

    var body: some View {
        OverlayCard {
            PetView(pose: session.mirrorPose)
                .frame(width: 90, height: 90)
            Text("\(count)")
                .font(.rounded(46, .heavy))
                .foregroundStyle(Theme.accent)
                .contentTransition(.numericText(countsDown: true))
                .id(count)
            // Direction glyphs, so the control is seen, not read.
            HStack(spacing: 10) {
                Image(systemName: session.usesHead ? "airpods" : "keyboard")
                    .foregroundStyle(Theme.accent)
                switch session.game {
                case .leafGlide:
                    Image(systemName: "arrow.left").symbolEffect(.pulse)
                    Image(systemName: "arrow.right").symbolEffect(.pulse)
                case .puddleHop:
                    Image(systemName: session.usesHead ? "arrow.down" : "arrow.up.square").symbolEffect(.pulse)
                    Image(systemName: "arrow.up").symbolEffect(.pulse)
                case .starFloat:
                    Image(systemName: "arrow.up").symbolEffect(.pulse)
                }
            }
            .font(.system(size: 16, weight: .bold))
            Label(session.usesHead ? session.game.headControl : session.game.keyControl,
                  systemImage: session.usesHead ? "airpods" : "keyboard")
                .font(.petHeadline)
            if session.usesHead, !engine.store.state.onboarding.safetyNoteShown {
                Label("Move gently. Stop if anything hurts.", systemImage: "heart.text.square")
                    .font(.petCaption)
                    .foregroundStyle(Color(Palette.coral))
                    .onDisappear {
                        engine.store.update { $0.onboarding.safetyNoteShown = true }
                    }
            }
        }
    }
}

private struct RangeCheckCard: View {
    let session: GameSession
    let step: GameSession.RangeStep

    var body: some View {
        OverlayCard {
            Text("Find your comfy range")
                .font(.petTitle)
            Text("Just once, so games never ask for more than is comfortable.")
                .font(.petCaption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            PetView(pose: session.mirrorPose)
                .frame(width: 96, height: 96)
            Text(step.instruction)
                .font(.petHeadline)
                .multilineTextAlignment(.center)
                .id(step)
                .transition(.push(from: .trailing).combined(with: .opacity))
            ProgressView(value: session.stepProgress)
                .tint(Theme.accent)
            HStack {
                Text("Step \(step.rawValue + 1) of 4")
                    .font(.petCaption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Skip") { session.skipRangeCheck() }
                    .buttonStyle(.pill(.plain))
            }
        }
        .animation(Theme.Motion.spring, value: step)
    }
}

private struct PausedCard: View {
    let session: GameSession
    let reason: GameSession.PauseReason
    let close: () -> Void

    var body: some View {
        OverlayCard {
            Image(systemName: reason == .headphonesDisconnected ? "airpods" : "pause.circle.fill")
                .font(.system(size: 34))
                .foregroundStyle(Theme.accent)
            Text(reason.message)
                .font(.petHeadline)
                .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                Button("End round") { session.endRound() }
                    .buttonStyle(.pill(.plain))
                Button {
                    session.resume()
                } label: {
                    Label("Resume", systemImage: "play.fill")
                }
                .buttonStyle(.pill)
                .keyboardShortcut(.defaultAction)
            }
        }
    }
}

private struct ResultsCard: View {
    let session: GameSession
    let engine: PetEngine
    let result: GameResult
    let close: () -> Void

    @State private var celebration = PetReaction(act: .cheer)

    private var pose: PetPose {
        var pose = PetMood.happy.pose(stage: engine.pet.stage, posture: nil)
        pose.eyes = .happy
        pose.mouth = .grin
        pose.accessories = [.sparkles]
        return pose
    }

    private var treatName: String {
        session.game == .starFloat ? "stars" : "dewdrops"
    }

    private var moveName: String {
        switch session.game {
        case .leafGlide: result.stats.moves == 1 ? "tilt" : "tilts"
        case .puddleHop: result.stats.moves == 1 ? "nod" : "nods"
        case .starFloat: result.stats.moves == 1 ? "look-up" : "look-ups"
        }
    }

    var body: some View {
        ZStack {
            ConfettiView()
            OverlayCard {
                PetView(pose: pose, reaction: celebration)
                    .frame(width: 100, height: 100)
                Text("+\(result.score) \(treatName)")
                    .font(.rounded(26, .heavy))
                    .foregroundStyle(session.game == .starFloat ? Color(Palette.sun) : Color(Palette.sky))
                Text(stretchLine)
                    .font(.petBody)
                    .foregroundStyle(.secondary)
                // At most one chip: a new best beats a counted break.
                if session.isNewBest {
                    InfoChip(text: "New best!", symbol: "trophy.fill", tint: Color(Palette.sun))
                } else if result.countsAsBreak {
                    InfoChip(text: "+1 break", symbol: "figure.cooldown", tint: Theme.accent)
                }
                HStack(spacing: 8) {
                    Button("Done", action: close)
                        .buttonStyle(.pill(.plain))
                    Button {
                        session.playAgain()
                    } label: {
                        Label("Play again", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.pill)
                }
            }
        }
    }

    private var stretchLine: String {
        let held = Int(result.stats.heldSeconds.rounded())
        var parts = ["\(result.stats.moves) \(moveName)"]
        if held > 0 {
            parts.append("\(held) s held")
        }
        return parts.joined(separator: " · ")
    }
}

/// A boxed corner guide: a little AirPods-wearing head showing the move
/// live — sway-and-hold, nod, or look-up — with a face that follows the
/// motion. Always the head, whatever the input: this is a neck exercise.
struct BoxedGuide: View {
    let game: ArcadeGame

    var body: some View {
        VStack(spacing: 6) {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                GuideFigure(style: figureStyle, t: timeline.date.timeIntervalSinceReferenceDate)
            }
            arrows
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white.opacity(0.85))
        }
        .padding(14)
        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .padding(18)
    }

    private var figureStyle: GuideFigure.Style {
        switch game {
        case .leafGlide: .sway
        case .puddleHop: .nod
        case .starFloat: .lookUp
        }
    }

    @ViewBuilder private var arrows: some View {
        switch game {
        case .leafGlide:
            HStack(spacing: 4) {
                Image(systemName: "arrow.left").symbolEffect(.pulse)
                Image(systemName: "arrow.right").symbolEffect(.pulse)
            }
        case .puddleHop:
            HStack(spacing: 4) {
                Image(systemName: "arrow.down").symbolEffect(.pulse)
                Image(systemName: "arrow.up").symbolEffect(.pulse)
            }
        case .starFloat:
            Image(systemName: "arrow.up").symbolEffect(.pulse)
        }
    }
}

/// The animated head: shoulders stay still, the head does the move, eyes
/// and mouth play along.
struct GuideFigure: View {
    enum Style {
        case sway, nod, lookUp
    }

    let style: Style
    let t: Double

    /// Neck angle, head offset, and gaze for this moment, per style.
    private var motion: (angle: Double, dx: CGFloat, dy: CGFloat, gaze: CGVector, mouth: Mouth) {
        switch style {
        case .sway:
            let angle = Self.swayAngle(at: t)
            return (angle, 0, 0, CGVector(dx: angle / 20 * 3, dy: 0), .smile)
        case .nod:
            // A gentle nod every ~1.9 s, matching the puddle rhythm.
            let phase = (t / 1.9).truncatingRemainder(dividingBy: 1)
            let bow = phase < 0.45 ? sin(phase / 0.45 * .pi) : 0
            return (Double(bow * 8), 0, CGFloat(bow * 7), CGVector(dx: 0, dy: Double(bow * 2)), .flat)
        case .lookUp:
            // Look up and hold every 4 s, matching the star rhythm.
            let cycle = (t / 4).truncatingRemainder(dividingBy: 1)
            let value: Double
            switch cycle {
            case 0..<0.2: value = cycle / 0.2
            case 0.2..<0.6: value = 1
            case 0.6..<1: value = 1 - (cycle - 0.6) / 0.4
            default: value = 0
            }
            return (-value * 12, 0, -value * 5, CGVector(dx: 0, dy: -value * 3), .oh)
        }
    }

    /// The 6 s sway cycle: tilt right and hold, come back, tilt left and
    /// hold, come back — exactly what a breeze lane asks for.
    private static func swayAngle(at t: Double) -> Double {
        let cycle = (t / 6).truncatingRemainder(dividingBy: 1)
        let maxA = 20.0
        switch cycle {
        case 0..<0.2: return -maxA * (cycle / 0.2)
        case 0.2..<0.35: return -maxA
        case 0.35..<0.5: return -maxA * (1 - (cycle - 0.35) / 0.15)
        case 0.5..<0.7: return maxA * ((cycle - 0.5) / 0.2)
        case 0.7..<0.85: return maxA
        default: return maxA * (1 - (cycle - 0.85) / 0.15)
        }
    }

    enum Mouth {
        case smile, flat, oh
    }

    var body: some View {
        let m = motion
        VStack(spacing: 0) {
            ZStack {
                Circle()
                    .fill(.white)
                    .frame(width: 26, height: 26)
                // Eyes and mouth make it alive; the gaze follows the move.
                HStack(spacing: 8) {
                    eye(gaze: m.gaze)
                    eye(gaze: m.gaze)
                }
                .offset(x: m.gaze.dx / 2, y: -1 + m.gaze.dy / 2)
                Group {
                    switch m.mouth {
                    case .smile:
                        Capsule()
                            .fill(.black.opacity(0.7))
                            .frame(width: 8, height: 2.5)
                    case .flat:
                        Capsule()
                            .fill(.black.opacity(0.7))
                            .frame(width: 5, height: 2)
                    case .oh:
                        Ellipse()
                            .fill(.black.opacity(0.7))
                            .frame(width: 4, height: 5)
                    }
                }
                .offset(x: m.gaze.dx / 2, y: 6 + m.gaze.dy / 2)
                // The AirPods at the ears, one on each side of the head.
                earPod(x: -13.5)
                earPod(x: 13.5)
            }
            .offset(x: m.dx, y: m.dy)
            .rotationEffect(.degrees(m.angle), anchor: .bottom)
            Capsule()
                .fill(.white.opacity(0.85))
                .frame(width: 42, height: 18)
                .offset(y: -4)
        }
    }

    private func eye(gaze: CGVector) -> some View {
        Circle()
            .fill(.black.opacity(0.75))
            .frame(width: 3.5, height: 3.5)
    }

    private func earPod(x: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 1.6)
                .fill(.white.opacity(0.95))
                .frame(width: 4.5, height: 6)
            RoundedRectangle(cornerRadius: 1.2)
                .fill(.white.opacity(0.95))
                .frame(width: 2, height: 4)
                .offset(y: 4.5)
        }
        .offset(x: x, y: 4)
    }
}

/// Little confetti bits raining behind the results card.
private struct ConfettiView: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let colors: [UInt32] = [0xFFD866, 0x8FD3FF, 0xFFB2C8, 0x76C779]
                for index in 0..<36 {
                    let progress = (t * 0.35 + Double(index) * 0.13).truncatingRemainder(dividingBy: 1)
                    var ctx = context
                    ctx.translateBy(x: Double(index * 37) / 36 * size.width, y: progress * size.height - 10)
                    ctx.rotate(by: .radians(progress * 6 + Double(index) * 1.7))
                    ctx.fill(
                        Path(CGRect(x: -3, y: -2, width: 6, height: 4)),
                        with: .color(Color(hex: colors[index % 4]).opacity(1 - progress))
                    )
                }
            }
        }
        .allowsHitTesting(false)
    }
}
