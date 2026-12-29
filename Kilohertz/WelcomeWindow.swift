import SwiftUI

@MainActor
final class WelcomeWindow: NSWindow {
    private(set) var continued = false

    init(output: OutputDevices, firstLaunch: Bool) {
        super.init(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView],
                   backing: .buffered, defer: false)
        title = "Welcome to Kilohertz"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        isRestorable = false

        let view = WelcomeView(output: output, firstLaunch: firstLaunch) { [weak self] in
            self?.continued = true
            self?.close()
        }
        let host = NSHostingController(rootView: view)
        host.safeAreaRegions = []
        contentViewController = host
        setContentSize(host.view.fittingSize)
        center()
    }

    override func cancelOperation(_ sender: Any?) {
        performClose(sender)
    }
}

private struct WelcomeView: View {
    @ObservedObject var output: OutputDevices
    let firstLaunch: Bool
    let finish: () -> Void
    @AppStorage(Preference.icon) private var icon = false

    var body: some View {
        VStack(spacing: 0) {
            MenuBarIllustration(output: output, icon: icon)
                .frame(height: 138)
                .accessibilityHidden(true)

            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 88, height: 88)
                .padding(.top, -44)
                .accessibilityHidden(true)

            Text("Welcome to Kilohertz")
                .font(.system(size: 24, weight: .bold))
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 6)

            Text(summary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 42)
                .padding(.top, 8)

            VStack(alignment: .leading, spacing: 20) {
                tip("Kilohertz stays in the menu bar", symbol: "menubar.rectangle", detail: menuTip)
                tip("Music access", symbol: "music.note", detail: accessTip)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 34)
            .padding(.vertical, 26)

            Button(action: finish) {
                Text(firstLaunch ? "Continue" : "Done").frame(maxWidth: .infinity)
            }
            .keyboardShortcut(.defaultAction)
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .padding(.horizontal, 34)
            .padding(.bottom, 28)
        }
        .font(.body)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var summary: String {
        if output.conflict {
            return "Kilohertz shows the song and output rates. Quit the other switcher to let Kilohertz adjust your output."
        }
        if output.device == nil {
            let status = output.menuStatus
            return "\(status.title). \(status.detail)"
        }
        if output.isMonitoring {
            return "Monitor Only is on. Kilohertz shows the song and output rates without changing your audio settings."
        }
        return "Play a song in Music. Kilohertz automatically adjusts your output to match the song’s sample rate."
    }

    private var menuTip: String {
        let item = icon ? "the wave icon" : (output.actual == nil ? "the crossed-out waveform" : "the output rate")
        let action: String
        if output.conflict {
            action = "Click \(item) to compare the song and output rates."
        } else if output.device == nil {
            action = "Click \(item) to choose which output Kilohertz adjusts."
        } else {
            action = "Click \(item) to compare rates and turn automatic switching on or off."
        }
        if #available(macOS 27, *) {
            return action + " If you don’t see it, click the double chevron first."
        }
        return action
    }

    private var accessTip: String {
        if !output.readMusicDirectly {
            return "Direct reading is off. To check a song as it plays, turn on Read Current Track from Music in Settings."
        }
        if output.musicAccess == .denied {
            return "To read the current track, enable Music under Kilohertz in System Settings → Privacy & Security → Automation."
        }
        if output.musicAccess == .allowed {
            return "You’ve allowed Kilohertz to read the song’s sample rate and timing. You control playback in Music."
        }
        return "macOS may ask to control Music. Kilohertz reads the song’s sample rate and timing. It never plays, pauses, or skips songs."
    }

    private func tip(_ title: String, symbol: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: 28, height: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                // Leave room for an access result or a change in the menu bar label.
                Text(detail).lineLimit(3...).foregroundStyle(Color.menuDetail)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// Illustrate the item with the same live format and preferences as the menu bar.
// The surrounding symbols are decorative, never a snapshot of the user's desktop.
private struct MenuBarIllustration: View {
    @ObservedObject var output: OutputDevices
    let icon: Bool

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [.orange, .pink, .purple, .blue, .cyan],
                           startPoint: .bottomLeading, endPoint: .topTrailing)
                .overlay(RadialGradient(colors: [.white.opacity(0.72), .clear], center: .topLeading,
                                        startRadius: 0, endRadius: 145))
            GeometryReader { geometry in
                let width = geometry.size.width
                Path { path in
                    path.move(to: CGPoint(x: 0, y: 68))
                    path.addCurve(to: CGPoint(x: width, y: 82),
                                  control1: CGPoint(x: width * 0.44, y: 22),
                                  control2: CGPoint(x: width * 0.58, y: 190))
                    path.addLine(to: CGPoint(x: width, y: geometry.size.height))
                    path.addLine(to: CGPoint(x: 0, y: geometry.size.height))
                    path.closeSubpath()
                }
                .fill(LinearGradient(colors: [.white.opacity(0.35), .indigo.opacity(0.64)],
                                     startPoint: .leading, endPoint: .trailing))
            }

            HStack(spacing: 15) {
                if #available(macOS 27, *) { Image(systemName: "chevron.left.2") }
                Group {
                    if icon { Image("MenuMark") }
                    else { SampleRateLabel(output: output) }
                }
                .fontWeight(.semibold)
                .padding(.horizontal, 9)
                .frame(height: 26)
                .background(.primary.opacity(0.13), in: RoundedRectangle(cornerRadius: 6))
                .overlay(alignment: .bottom) {
                    Image(nsImage: NSCursor.arrow.image)
                        .offset(x: 14, y: 36)
                }
                Image(systemName: "battery.75percent")
                Image(systemName: "wifi")
                Image(systemName: "magnifyingglass")
                Image(systemName: "switch.2")
            }
            .font(.system(size: 14, weight: .medium))
            .padding(.horizontal, 18)
            .frame(height: 38)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .shadow(color: .black.opacity(0.14), radius: 8, y: 4)
            .padding(.top, 34)
        }
    }
}
