import ReplayKit
import SwiftUI

@main
struct BlockFitApp: App {
    @StateObject private var window = HintWindow()
    @StateObject private var follower = Follower()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            MainView(window: window, follower: follower)
                .preferredColorScheme(.dark)
                .onAppear {
                    follower.onHint = { [weak window] in window?.show($0) }
                    window.prepare()
                    follower.start()
                }
                .onChange(of: phase) { if $0 == .active { follower.start() } }
        }
    }
}

struct MainView: View {
    @ObservedObject var window: HintWindow
    @ObservedObject var follower: Follower
    private let lime = Color(red: 0.75, green: 1, blue: 0)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Block Fit").font(.largeTitle.bold())
                    Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "").foregroundColor(.secondary)
                }
                Preview(screen: window.screen)
                    .aspectRatio(CGFloat(HintDrawing.width) / CGFloat(HintDrawing.height), contentMode: .fit)

                step("1. Start screen reading",
                     follower.isReading ? "On. To stop, tap the red mark at the top of your screen."
                                        : "Tap the round button, then Start Broadcast. Nothing is saved or sent anywhere.") {
                    BroadcastButton().frame(width: 60, height: 60)
                }
                step("2. Open the window",
                     window.isOpen ? "Open. Pinch it to change its size." : "It floats over your game.") {
                    Button(window.isOpen ? "Close" : "Open") { window.toggle() }
                        .font(.headline).foregroundColor(.black)
                        .padding(.horizontal, 20).frame(height: 48)
                        .background(lime).clipShape(Capsule())
                }
                if let problem = window.problem { Text(problem).foregroundColor(.orange) }
                step("3. Play", "Open your game and drag the window to the empty space above the board. Put the piece where the white outline is, and the next one shows up by itself.") { EmptyView() }
            }
            .padding(20)
        }
        .background(Color(white: 0.07).ignoresSafeArea())
    }

    private func step<Side: View>(_ title: String, _ text: String, @ViewBuilder side: () -> Side) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            side()
        }
    }
}

private struct Preview: UIViewRepresentable {
    let screen: HintWindow.Screen
    func makeUIView(context: Context) -> HintWindow.Screen { screen }
    func updateUIView(_ v: HintWindow.Screen, context: Context) {}
}

private struct BroadcastButton: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let v = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 60, height: 60))
        v.showsMicrophoneButton = false
        v.preferredExtension = Self.reader
        return v
    }
    func updateUIView(_ v: RPSystemBroadcastPickerView, context: Context) {}

    // free installers rename the app's parts, so look the name up instead of assuming it
    private static var reader: String? {
        guard let dir = Bundle.main.builtInPlugInsURL,
              let all = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return nil }
        return all.first { $0.pathExtension == "appex" }.flatMap { Bundle(url: $0)?.bundleIdentifier }
    }
}
