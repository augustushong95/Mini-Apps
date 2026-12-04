import AppKit
import SwiftUI
import MenuBarKit

/// A nudge Mochi says out loud: one short line, picked from a few so it
/// doesn't say the same thing every time.
struct Nudge: Identifiable, Equatable {
    let kind: NudgeKind
    let title: String
    let id = UUID()

    init(kind: NudgeKind, title: String? = nil) {
        self.kind = kind
        self.title = title ?? PetLines.bubbleTitles(for: kind)[0]
    }

    /// How long it stays before going away by itself.
    var lifetime: TimeInterval {
        kind == .breakInvite ? 20 : 12
    }

    static func == (lhs: Nudge, rhs: Nudge) -> Bool { lhs.id == rhs.id }
}

enum BubbleAction {
    /// `timedOut` is the bubble going away by itself; the rest are clicks.
    case play, snooze, tookBreak, dismiss, timedOut
}

/// Shows speech bubbles below the menu bar icon. Never takes focus; goes
/// away by itself, but waits while the pointer is over it.
final class BubbleController {
    var onAction: ((Nudge, BubbleAction) -> Void)?
    private let panel: FloatingPanel
    private let model = BubbleModel()
    private var dismissWork: DispatchWorkItem?
    private(set) var current: Nudge?

    static let size = NSSize(width: 300, height: 150)

    init() {
        panel = FloatingPanel(size: Self.size, canBecomeKey: false, level: .statusBar)
        panel.setContent(BubbleHost(model: model) { [weak self] action in
            self?.handle(action)
        })
    }

    var isVisible: Bool { panel.isVisible }

    /// - Parameter anchor: Mochi's frame in screen coordinates; the bubble
    ///   drops just below it.
    func show(_ nudge: Nudge, pose: PetPose, anchor: NSRect) {
        current = nudge
        model.isHovering = false
        model.nudge = nudge
        model.pose = pose
        panel.contentView?.layoutSubtreeIfNeeded()
        // A never-shown hosting view reports a zero fitting size; placing
        // the window at that size and letting the content grow afterwards
        // is how bubbles ended up half off screen.
        let measured = panel.contentView?.fittingSize ?? .zero
        let size = measured.width > 1 && measured.height > 1 ? measured : Self.size
        panel.setContentSize(size)

        let origin = PanelPlacement.below(anchor, size: size, gap: 2)
        #if DEBUG
        DebugLog.log("[Bubble] anchor=\(anchor) origin=\(origin) size=\(size)")
        #endif
        panel.present(at: origin, animated: true)
        panel.invalidateShadow()
        scheduleDismiss(after: nudge.lifetime)
    }

    func hide() {
        dismissWork?.cancel()
        current = nil
        // Ordered out under the pointer, the bubble may never get its
        // mouse-exited event; don't let that keep the next one up.
        model.isHovering = false
        panel.dismiss(animated: true)
    }

    private func handle(_ action: BubbleAction) {
        guard let nudge = current else { return }
        hide()
        onAction?(nudge, action)
    }

    private func scheduleDismiss(after seconds: TimeInterval) {
        dismissWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                // The user is reading or reaching for a button: wait.
                if self.model.isHovering {
                    self.scheduleDismiss(after: 4)
                } else {
                    self.handle(.timedOut)
                }
            }
        }
        dismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
}

@Observable
final class BubbleModel {
    var nudge: Nudge?
    var pose = PetPose()
    var isHovering = false
}

private struct BubbleHost: View {
    let model: BubbleModel
    let action: (BubbleAction) -> Void

    var body: some View {
        if let nudge = model.nudge {
            BubbleView(nudge: nudge, pose: model.pose, action: action)
                .onHover { model.isHovering = $0 }
                .padding(12)
                .id(nudge.id)
        }
    }
}

struct BubbleView: View {
    let nudge: Nudge
    let pose: PetPose
    let action: (BubbleAction) -> Void
    /// False renders the line whole (snapshots); true types it in live.
    var streams = true

    @State private var appeared = false
    @State private var typedCount = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The part of the line Mochi has said so far; Reduce Motion shows the
    /// whole line at once.
    private var shownTitle: String {
        reduceMotion || !streams ? nudge.title : String(nudge.title.prefix(typedCount))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                PetView(pose: pose, animatesIdle: false)
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)
                ZStack(alignment: .leading) {
                    // The full line, invisible, so the bubble is sized as if
                    // the text were all there: streaming in never grows the
                    // window mid-animation.
                    Text(nudge.title).opacity(0)
                    Text(shownTitle)
                }
                .font(.rounded(14, .bold))
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button {
                    action(.dismiss)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .background(.quaternary, in: Circle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Dismiss")
            }
            buttons
        }
        .padding(12)
        .frame(width: 262)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.background)
                .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        }
        .scaleEffect(appeared ? 1 : 0.85)
        .opacity(appeared ? 1 : 0)
        .onAppear {
            withAnimation(Theme.Motion.bouncy) { appeared = true }
        }
        .task {
            // Mochi speaks its line: one character at a time. `.task` cancels
            // automatically when the bubble goes away.
            while streams, !reduceMotion, typedCount < nudge.title.count {
                try? await Task.sleep(for: .milliseconds(38))
                if Task.isCancelled { return }
                typedCount += 1
            }
        }
        .fontDesign(.rounded)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(nudge.title)
    }

    @ViewBuilder
    private var buttons: some View {
        HStack(spacing: 6) {
            switch nudge.kind {
            case .breakInvite:
                Button { action(.play) } label: { Label("Play", systemImage: "play.fill") }
                    .buttonStyle(.pill(.prominent, tint: Color(Palette.coral)))
                Button("Later") { action(.snooze) }
                    .buttonStyle(.pill(.plain))
                    .help("Ask again in 10 minutes")
                Menu {
                    Button("I took a break") { action(.tookBreak) }
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 22, height: 22)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("More")
            case .posture:
                Button("OK") { action(.dismiss) }
                    .buttonStyle(.pill(.soft, tint: Color(Palette.sky)))
            case .mood:
                Button("Aww") { action(.dismiss) }
                    .buttonStyle(.pill(.soft))
            case .windDown:
                Button("Good night") { action(.dismiss) }
                    .buttonStyle(.pill(.soft, tint: Color(Palette.lavender)))
            }
        }
        .controlSize(.small)
    }
}

