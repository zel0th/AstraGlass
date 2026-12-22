import AppKit
import SwiftUI

/// A window-scoped key monitor rather than a bare menu shortcut: text entry
/// in fields, sheets, other windows and modified shortcuts must remain native.
struct TimeNavigationKeyMonitor: NSViewRepresentable {
    let model: WorkspaceModel
    func makeNSView(context: Context) -> MonitorView { MonitorView(model: model) }
    func updateNSView(_ nsView: MonitorView, context: Context) { nsView.model = model }
    static func dismantleNSView(_ nsView: MonitorView, coordinator: ()) { nsView.stop() }

    @MainActor final class MonitorView: NSView {
        weak var model: WorkspaceModel?
        private var monitor: Any?
        init(model: WorkspaceModel) { self.model = model; super.init(frame: .zero) }
        required init?(coder: NSCoder) { return nil }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            stop()
            super.viewWillMove(toWindow: newWindow)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let handled = MainActor.assumeIsolated { () -> Bool in
                    guard let self, let model = self.model, model.canNavigateTime,
                          let window = self.window, event.window === window,
                          window.isKeyWindow, window.attachedSheet == nil,
                          !(window.firstResponder is NSTextView),
                          (window.firstResponder as? NSTextField)?.isEditable != true,
                          event.modifierFlags.intersection([.command, .option, .control]).isEmpty
                    else { return false }
                    let key = event.characters
                    if key == "+" || event.keyCode == 69 {
                        model.changeTime(direction: 1); return true
                    }
                    if key == "-" || key == "−" || event.keyCode == 78 {
                        model.changeTime(direction: -1); return true
                    }
                    return false
                }
                return handled ? nil : event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
