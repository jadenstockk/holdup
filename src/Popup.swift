// Small on-screen cards. The service starts `holdup _popup` as the user, so nothing on screen runs as root.
import AppKit
import SwiftUI

struct Popup: Codable {
    var title: String, text: String
    var until: Double? = nil      // shows a countdown, then shrinks to a small timer
    var canFinish = false         // offers "I'm done", for something you were granted
}

final class PopupModel: ObservableObject {
    let popup: Popup, total: Double
    @Published var left: Double
    @Published var small = false
    @Published var shown = false
    init(_ p: Popup) { let l = max(0, (p.until ?? 0) - Date().timeIntervalSince1970); popup = p; total = max(1, l); left = l }
    var clock: String { String(format: "%d:%02d", Int(left) / 60, Int(left) % 60) }
    var tint: Color { popup.until == nil ? .teal : left < 60 ? .orange : .teal }
}
struct Ring: View {
    @ObservedObject var m: PopupModel; let size: CGFloat
    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.12), lineWidth: size / 11)
            Circle().trim(from: 0, to: m.left / m.total).stroke(m.tint, style: StrokeStyle(lineWidth: size / 11, lineCap: .round)).rotationEffect(.degrees(-90))
            if size > 30 { Text(m.clock).font(.system(size: size / 3.9, weight: .semibold, design: .rounded)).monospacedDigit() }
        }.frame(width: size, height: size)
    }
}
struct PopupView: View {
    @ObservedObject var m: PopupModel
    var close: () -> Void, finish: () -> Void
    var body: some View {
        VStack { HStack { Spacer(minLength: 0); if m.small { pill } else { card } }; Spacer(minLength: 0) }
            .padding(16).foregroundStyle(.white).environment(\.colorScheme, .dark)
            .opacity(m.shown ? 1 : 0).offset(y: m.shown ? 0 : -14)
    }
    var background: some View {
        RoundedRectangle(cornerRadius: m.small ? 20 : 18, style: .continuous).fill(Color(red: 0.09, green: 0.11, blue: 0.13).opacity(0.97))
            .overlay(RoundedRectangle(cornerRadius: m.small ? 20 : 18, style: .continuous).strokeBorder(.white.opacity(0.1)))
            .shadow(color: .black.opacity(0.35), radius: 12, y: 5)
    }
    var pill: some View {
        HStack(spacing: 8) { Ring(m: m, size: 16); Text(m.clock).font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit() }
            .padding(.horizontal, 13).padding(.vertical, 9).background(background).onTapGesture { m.small = false }
            .accessibilityLabel("\(m.clock) left")
    }
    var card: some View {
        HStack(alignment: .top, spacing: 14) {
            if m.popup.until != nil { Ring(m: m, size: 52) } else { Circle().fill(m.tint).frame(width: 9, height: 9).padding(.top, 5) }
            VStack(alignment: .leading, spacing: 4) {
                Text(m.popup.title).font(.system(size: 15, weight: .semibold))
                Text(m.popup.text).font(.system(size: 13)).foregroundStyle(.white.opacity(0.72)).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    if m.popup.canFinish { button("I'm done", m.tint, finish).foregroundStyle(.black.opacity(0.85)) }
                    button(m.popup.until == nil ? "OK" : "Got it", .white.opacity(0.13)) { if m.popup.until == nil { close() } else { m.small = true } }
                }.padding(.top, 7)
            }
            Spacer(minLength: 0)
        }.padding(16).frame(width: 330).background(background)
    }
    func button(_ title: String, _ color: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 12).padding(.vertical, 5).background(Capsule().fill(color)) }.buttonStyle(.plain)
    }
}
/// Lets a click work straight away, without first bringing holdup to the front.
final class ClickView: NSHostingView<PopupView> { override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true } }

func showPopup(_ p: Popup) {
    let app = NSApplication.shared; app.setActivationPolicy(.accessory)
    let m = PopupModel(p), size = NSSize(width: 362, height: 230), area = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
    let panel = NSPanel(contentRect: NSRect(x: area.maxX - size.width, y: area.maxY - size.height, width: size.width, height: size.height), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false; panel.level = .statusBar
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]; panel.hidesOnDeactivate = false
    let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    func close() { withAnimation(calm ? nil : .easeIn(duration: 0.2)) { m.shown = false }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { exit(0) } }
    panel.contentView = ClickView(rootView: PopupView(m: m, close: close, finish: { _ = try? call(Request(cmd: "done")); close() }))
    panel.orderFrontRegardless()
    withAnimation(calm ? nil : .spring(duration: 0.45)) { m.shown = true }
    let began = Date(); var polled = Date()
    Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
        let age = Date().timeIntervalSince(began)
        guard let until = p.until else { if age > 20 { close() }; return }
        m.left = max(0, until - Date().timeIntervalSince1970)
        if m.left == 0 { close() }
        if age > 15, age < 15.6 { m.small = true }
        // Go away if the session was ended some other way.
        if p.canFinish, Date().timeIntervalSince(polled) > 4 { polled = Date(); if let s = try? call(Request(cmd: "status")).status, s.grants.isEmpty { close() } }
    }
    app.run()
}
