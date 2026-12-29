// The on-screen card. There is one window for all of them, so a new message replaces the last one.
import AppKit
import SwiftUI

func rgb(_ hex: Int) -> NSColor { NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1) }
/// Soft colours, with a dark version of each.
enum Look {
    static func both(_ light: Int, _ dark: Int) -> Color { Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? rgb(dark) : rgb(light) }) }
    static let back = both(0xFFF8F1, 0x2B2228), card = both(0xFFFFFF, 0x382D34), ink = both(0x4B3440, 0xFBEFE6), soft = both(0x8A707B, 0xBFA9B2)
    static let coral = both(0xE58B82, 0xF2A79E), blush = both(0xFBE0D8, 0x54404A), sage = both(0x7FA58A, 0x9CC5A8), line = both(0xF1E2D8, 0x4A3B43)
    static let button = both(0xB9574F, 0xF2A79E), onButton = both(0xFFFFFF, 0x2B2228)
}
func picture(_ name: String, _ type: String) -> NSImage? {
    Bundle.main.url(forResource: name, withExtension: type).flatMap { NSImage(contentsOf: $0) } ?? NSImage(contentsOfFile: "assets/\(name).\(type)")
}
let iconImage = picture("icon", "png") ?? NSImage(systemSymbolName: "hand.raised.fill", accessibilityDescription: nil)!

struct Pill: ButtonStyle {
    var strong = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(strong ? Look.onButton : Look.ink)
            .padding(.horizontal, 13).padding(.vertical, 6).background(Capsule().fill(strong ? Look.button : Look.blush)).opacity(c.isPressed ? 0.7 : 1).contentShape(Capsule())
    }
}
func clock(_ seconds: Double) -> String { let s = Int(max(0, seconds).rounded(.up)); return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60) }

struct CardView: View {
    let notice: Notice; var close: () -> Void, finish: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(nsImage: iconImage).resizable().frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(notice.title).font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(Look.ink)
                    Spacer(minLength: 6)
                    if let u = notice.until { TimelineView(.periodic(from: .now, by: 1)) { _ in Text(clock(u - epoch())).font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(Look.coral) } }
                }
                Text(notice.text).font(.system(size: 13, design: .rounded)).foregroundStyle(Look.soft).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 7) {
                    if notice.canFinish { Button("I'm done", action: finish).buttonStyle(Pill(strong: true)) }
                    Button("Got it", action: close).buttonStyle(Pill())
                }.padding(.top, 7)
            }
        }
        .padding(14).frame(width: 340)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Look.back).overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Look.line)).shadow(color: .black.opacity(0.18), radius: 10, y: 4))
        .padding(16)
    }
}
/// Lets a click work straight away, without first bringing holdup to the front.
final class ClickView: NSHostingView<CardView> { override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true } }

final class Presenter {
    private(set) var showing: Notice?
    private var turn = 0
    private lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.level = .statusBar; p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]; return p
    }()
    /// Shows this instead of whatever is there, for a short while. The countdown carries on in the menu bar.
    func show(_ n: Notice, finish: @escaping () -> Void) {
        turn += 1; let mine = turn, wasOpen = showing != nil; showing = n
        let view = ClickView(rootView: CardView(notice: n, close: { [weak self] in self?.hide() }, finish: { [weak self] in finish(); self?.hide() }))
        let size = view.fittingSize, area = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        panel.contentView = view; panel.setFrame(NSRect(x: area.maxX - size.width, y: area.maxY - size.height, width: size.width, height: size.height), display: true)
        if !wasOpen { panel.alphaValue = 0 }
        panel.orderFrontRegardless(); fade(to: 1)
        DispatchQueue.main.asyncAfter(deadline: .now() + (n.canFinish ? 20 : 12)) { [weak self] in if self?.turn == mine { self?.hide() } }
    }
    func hide() {
        guard showing != nil else { return }
        showing = nil; turn += 1; let mine = turn
        fade(to: 0) { [weak self] in if self?.turn == mine { self?.panel.orderOut(nil) } }
    }
    private func fade(to a: CGFloat, then: @escaping () -> Void = {}) {
        NSAnimationContext.runAnimationGroup({ $0.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.22; panel.animator().alphaValue = a }, completionHandler: then)
    }
}
