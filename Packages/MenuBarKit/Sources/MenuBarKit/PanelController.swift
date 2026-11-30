import AppKit
import SwiftUI

/// Shows one SwiftUI surface in a `FloatingPanel` and closes it when the
/// user clicks elsewhere or presses Esc.
@MainActor
public final class PanelController {
    public let panel: FloatingPanel
    public var onClose: (() -> Void)?
    private var outsideClickMonitor: Any?
    private var closeObserver: NSObjectProtocol?
    /// Closes when the user clicks outside or presses Esc.
    private let dismissesOnOutsideClick: Bool

    public init<Content: View>(size: NSSize, canBecomeKey: Bool = true, level: NSWindow.Level = .statusBar,
                               dismissesOnOutsideClick: Bool = true, content: Content) {
        panel = FloatingPanel(size: size, canBecomeKey: canBecomeKey, level: level)
        self.dismissesOnOutsideClick = dismissesOnOutsideClick
        panel.setContent(content)
        panel.onCancel = { [weak self] in self?.close() }
        // If anything closes the window directly (not through `close`),
        // still remove the monitor and report the close.
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.removeMonitor()
                self.onClose?()
            }
        }
    }

    public var isVisible: Bool { panel.isVisible }

    public func show(at origin: NSPoint, animated: Bool = true, takesFocus: Bool = true) {
        let wasVisible = panel.isVisible
        panel.present(at: origin, animated: animated && !wasVisible, takesFocus: takesFocus)
        // Reopening during a fade-out leaves the panel visible but without
        // a monitor, so check the monitor rather than visibility.
        guard outsideClickMonitor == nil, dismissesOnOutsideClick else { return }
        // Clicks in other apps close the panel. Clicks in our own windows
        // (the status item included) don't reach a global monitor, so the
        // status item can toggle it without a close-then-reopen flicker.
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    public func close(animated: Bool = true) {
        removeMonitor()
        guard panel.isVisible else { return }
        panel.dismiss(animated: animated) { [weak self] in
            self?.onClose?()
        }
    }

    private func removeMonitor() {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
    }

    /// The panel's size once SwiftUI has laid out its content.
    public var fittingSize: NSSize {
        panel.contentView?.fittingSize ?? panel.frame.size
    }

    /// Resizes the panel to its content's preferred size, keeping the top
    /// edge where it is: menu bar panels hang from the menu bar, so they
    /// grow and shrink downward.
    public func resizeToFit(animated: Bool = true) {
        guard let contentView = panel.contentView else { return }
        let size = contentView.fittingSize
        guard size.width > 0, size.height > 0, size != panel.frame.size else { return }
        let frame = NSRect(
            origin: NSPoint(x: panel.frame.origin.x, y: panel.frame.maxY - size.height),
            size: size
        )
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.26
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            panel.setFrame(frame, display: true)
        }
    }
}
