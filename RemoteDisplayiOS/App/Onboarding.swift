import SwiftUI

/// First launch on the phone, with no Mac paired yet: what Remote Display does, getting the Mac ready, scanning the code.
struct PhoneOnboarding: View {
    let scan: () -> Void
    /// Opens the demo Mac, for trying the app without a Mac.
    let demo: () -> Void
    let error: String?
    var busy = false
    @State private var page = 0
    @Environment(\.horizontalSizeClass) private var sizeClass

    private static let website = URL(string: "https://remote-display.ardasnturk.com")!

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                intro.tag(0)
                macSetup.tag(1)
                pairing.tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            Group {
                if page < 2 {
                    Button {
                        withAnimation(.smooth) { page += 1 }
                    } label: {
                        Text("Continue").frame(maxWidth: .infinity)
                    }
                } else {
                    Button(action: scan) {
                        Label("Scan Pairing Code", systemImage: "qrcode.viewfinder").frame(maxWidth: .infinity)
                    }
                    .disabled(busy)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .frame(maxWidth: 480)
            .padding(.horizontal, 24)
            Button(action: demo) {
                Text("Try It Without a Mac").font(.subheadline.weight(.medium))
            }
            .disabled(busy)
            .padding(.top, 10)
            .padding(.bottom, 12)
        }
        .background(PhoneOnboardingBackground())
    }

    private var intro: some View {
        Page {
            Image("Glyph")
                .resizable()
                .frame(width: 104, height: 104)
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .shadow(color: .blue.opacity(0.35), radius: 20, y: 8)
            Heading(title: "Your Mac, in your hand",
                    detail: "Use your Mac's windows, or its whole screen, from your iPhone or iPad as if you were sitting at the Mac.")
            VStack(alignment: .leading, spacing: 16) {
                Feature(systemImage: "macwindow.on.rectangle", title: "One window, or the whole screen",
                        detail: "A window fills your screen and is resized to fit it. Turn your iPhone on its side for full screen.")
                Feature(systemImage: "hand.tap", title: "Touch, trackpad and keyboard",
                        detail: "Tap to click, scroll, drag and type. With a keyboard it works like the Mac's own.")
                Feature(systemImage: "lock.shield", title: "Private by design",
                        detail: "Straight to your Mac, end-to-end encrypted. No account and no server.")
            }
        }
    }

    private var macSetup: some View {
        Page {
            Image(systemName: "laptopcomputer.and.arrow.down")
                .font(.system(size: 64, weight: .light))
                .foregroundStyle(.linearGradient(colors: [.blue, .indigo], startPoint: .top, endPoint: .bottom))
            Heading(title: "Get your Mac ready", detail: "Remote Display has a small free app for the Mac. It sits in the menu bar.")
            VStack(alignment: .leading, spacing: 16) {
                Step(number: 1, title: "Install Remote Display on your Mac",
                     detail: "Download it from remote-display.ardasnturk.com. With Remote Code, add it from Settings → Extensions instead.")
                Step(number: 2, title: "Follow its setup guide",
                     detail: "It asks for Screen Recording and Accessibility, so you can see and use the Mac from here.")
                Step(number: 3, title: "Keep the pairing code on screen",
                     detail: "The guide ends with a QR code. You'll scan it on the next page.")
            }
            ShareLink(item: Self.website) {
                Label("Send the Link to Your Mac", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.bordered)
        }
    }

    private var pairing: some View {
        Page {
            Image(systemName: "qrcode.viewfinder")
                .font(.system(size: 72, weight: .light))
                .foregroundStyle(.linearGradient(colors: [.blue, .indigo], startPoint: .top, endPoint: .bottom))
                .symbolEffect(.pulse, options: .repeating, isActive: !busy)
            Heading(title: "Scan the code",
                    detail: "Point your camera at the code on your Mac. You pair once; after that this device finds your Mac by itself.")
            if busy {
                ProgressView(String(localized: "Connecting to your Mac…"))
            } else if let error {
                Text(error).font(.callout).foregroundStyle(.red).multilineTextAlignment(.center)
            }
            Label {
                Text("Your iPhone or iPad and your Mac need to be on the same network, or on the same Tailscale network.")
            } icon: {
                Image(systemName: "wifi")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }
}

// MARK: Pieces

private struct Page<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                content
            }
            .padding(.horizontal, 28)
            .padding(.top, 48)
            .padding(.bottom, 56)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

private struct Heading: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        VStack(spacing: 10) {
            Text(title).font(.largeTitle.bold()).multilineTextAlignment(.center)
            Text(detail).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }
}

private struct Feature: View {
    let systemImage: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(.linearGradient(colors: [.blue, .indigo], startPoint: .top, endPoint: .bottom))
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Step: View {
    let number: Int
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text(verbatim: "\(number)")
                .font(.callout.bold())
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(.linearGradient(colors: [.blue, .indigo], startPoint: .top, endPoint: .bottom), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PhoneOnboardingBackground: View {
    var body: some View {
        ZStack {
            Color(.systemBackground)
            RadialGradient(colors: [Color.blue.opacity(0.22), .clear], center: .top, startRadius: 0, endRadius: 520)
            RadialGradient(colors: [Color.indigo.opacity(0.14), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 420)
        }
        .ignoresSafeArea()
    }
}
