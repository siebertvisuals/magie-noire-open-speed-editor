import SwiftUI
import ToolboxCore

/// State shown by the menu bar menu; the app updates it in `refreshMenu()`.
final class MenuBarModel: ObservableObject {
    enum Link { case active, asleep, resolve, searching }
    @Published var link: Link = .searching
    @Published var transportName = ""
    @Published var battery: (charging: Bool, level: Int)?
    @Published var lastBattery: Int?
    @Published var lightroomUp = false
    @Published var module = ""
    @Published var profile = ""
    @Published var wheel = ""
    @Published var loginOn = false
    @Published var showLogin = false
    @Published var accessibilityOK = true
    @Published var problems = 0
    var actions: [String: () -> Void] = [:]
    func run(_ k: String) { actions[k]?() }
}

struct MenuBarView: View {
    @ObservedObject var m: MenuBarModel
    @State private var more = false
    var close: () -> Void = {}

    private var tint: Color {
        switch m.link {
        case .active: .green
        case .searching: .orange
        case .asleep, .resolve: .gray
        }
    }
    private var title: String {
        switch m.link {
        case .active: "Connected" + (m.transportName.isEmpty ? "" : " · \(m.transportName)")
        case .searching: "Looking for the device…"
        case .asleep: "Asleep"
        case .resolve: "Left to DaVinci Resolve"
        }
    }
    private var badge: String {
        switch m.link {
        case .active: "Active"
        case .searching: "Absent"
        case .asleep: "Asleep"
        case .resolve: "Resolve"
        }
    }
    private var icon: String {
        switch m.link {
        case .asleep: "moon"
        case .resolve: "film"
        default: "dial.medium"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if m.link == .active, let b = m.battery { batteryBar(b.level, charging: b.charging) }
            if m.link == .asleep {
                Text(tr("No app with a profile is open. The device is released and reconnects as soon as Lightroom or an app with a profile opens."))
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let l = m.lastBattery { Text(tr("Last known battery: \(l) %")).font(.system(size: 11)).foregroundStyle(.tertiary) }
            } else if m.link == .resolve {
                Text(tr("DaVinci Resolve is open: it has the device to itself. Speed Toolbox takes it back when Resolve closes."))
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Divider()
                VStack(spacing: 6) {
                    row("Lightroom", m.lightroomUp ? "Plugin connected" : "Waiting for the plugin", dim: !m.lightroomUp)
                    if m.lightroomUp { row("Module", m.module) }
                    row("Profile", m.profile)
                    row("Wheel", m.wheel)
                }
            }
            if !m.accessibilityOK {
                button("Allow shortcuts (Accessibility)…", "access", system: "exclamationmark.triangle", warn: true)
            }
            if m.problems > 0 {
                Text(tr("Configuration: \(m.problems) problem(s)")).font(.system(size: 11)).foregroundStyle(.orange)
            }
            Divider()
            VStack(alignment: .leading, spacing: 1) {
                if m.showLogin {
                    Button { m.run("login") } label: {
                        HStack { Text(tr("Launch at login")); Spacer(); if m.loginOn { Image(systemName: "checkmark").foregroundStyle(.tint) } }
                            .contentShape(Rectangle())
                    }.buttonStyle(RowStyle())
                }
                button("Settings…", "settings")
                if m.link != .asleep && m.link != .resolve { button("Check Lightroom settings", "check") }
                Button { withAnimation(.easeOut(duration: 0.15)) { more.toggle() } } label: {
                    HStack { Text(tr("More…")).foregroundStyle(.secondary); Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 10)).rotationEffect(.degrees(more ? 90 : 0)).foregroundStyle(.secondary) }
                        .contentShape(Rectangle())
                }.buttonStyle(RowStyle())
                if more {
                    button("Add new defaults", "defaults")
                    button("Open the configuration file", "openConfig")
                    button("Reload the configuration", "reload")
                }
                button("Quit Speed Toolbox", "quit", dim: true)
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 18)).foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.opacity(0.15)))
            VStack(alignment: .leading, spacing: 1) {
                Text(tr("Speed Editor")).font(.system(size: 14, weight: .semibold))
                Text(tr(title)).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            Text(tr(badge)).font(.system(size: 11))
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Capsule().fill(tint.opacity(0.15)))
                .foregroundStyle(m.link == .active ? Color.green : .secondary)
        }
    }

    private func batteryBar(_ level: Int, charging: Bool) -> some View {
        VStack(spacing: 5) {
            HStack {
                Text(tr("Battery")).foregroundStyle(.secondary)
                Spacer()
                if charging { Image(systemName: "bolt.fill").font(.system(size: 10)).foregroundStyle(.green) }
                Text("\(level) %").fontWeight(.medium)
            }.font(.system(size: 12))
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    Capsule().fill(level <= 15 ? Color.red : level <= 30 ? Color.orange : Color.green)
                        .frame(width: max(8, g.size.width * CGFloat(level) / 100))
                }
            }.frame(height: 8)
        }
    }

    private func row(_ k: String, _ v: String, dim: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(tr(k)).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(tr(v)).foregroundStyle(dim ? Color.secondary : .primary).lineLimit(1).truncationMode(.tail)
        }.font(.system(size: 13))
    }

    private func button(_ t: String, _ key: String, system: String? = nil, warn: Bool = false, dim: Bool = false) -> some View {
        Button { m.run(key) } label: {
            HStack(spacing: 6) {
                if let system { Image(systemName: system) }
                Text(tr(t)); Spacer()
            }
            .foregroundStyle(warn ? Color.orange : dim ? Color.secondary : Color.primary)
            .contentShape(Rectangle())
        }.buttonStyle(RowStyle())
    }
}

private struct RowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13))
            .padding(.horizontal, 6).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(configuration.isPressed ? 0.12 : 0)))
    }
}
