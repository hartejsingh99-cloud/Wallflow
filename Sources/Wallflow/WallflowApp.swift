import SwiftUI
import WallflowCore

@main
struct WallflowApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra("Wallflow", systemImage: "photo.on.rectangle.angled") {
            MenuContent(model: model)
        }
    }
}

struct MenuContent: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Text(model.statusLine)
        Button("Next Wallpaper") { model.rotateNow() }
            .keyboardShortcut("n")
            .disabled(model.isRotating)

        Divider()
        Section("Live") {
            Toggle("Live Wallpaper on This Desktop", isOn: Binding(get: { model.isCurrentDesktopLive },
                                                                   set: { _ in model.toggleCurrentDesktopLive() }))
                .disabled(!model.canGoLive || model.isRotating)
            Toggle("Pause on Battery", isOn: $model.pauseOnBattery)
            Button(model.hasPexelsKey ? "Change Pexels API Key…" : "Add Pexels API Key…") { model.setPexelsKey() }
            Button("Open Videos Folder") { model.openVideosFolder() }
            if model.hasPexelsKey {
                // Pexels API terms require a visible link back to Pexels.
                Button("Videos provided by Pexels ↗") { NSWorkspace.shared.open(URL(string: "https://www.pexels.com")!) }
            }
        }

        Divider()
        Section("Categories") {
            ForEach(WallflowCore.Category.allCases, id: \.self) { category in
                Toggle(category.title, isOn: Binding(get: { model.isOn(category) },
                                                     set: { _ in model.toggle(category) }))
            }
        }

        Divider()
        Toggle("Change Automatically", isOn: $model.enabled)
        Picker("Every", selection: $model.intervalHours) {
            ForEach(AppModel.intervals, id: \.self) { Text($0 == 1 ? "1 hour" : "\($0) hours").tag($0) }
        }
        Toggle("Launch at Login", isOn: Binding(get: { model.launchAtLogin },
                                                set: { model.setLaunchAtLogin($0) }))

        Divider()
        Button("Open Wallpaper Folder") { model.openFolder() }
        Button("Quit Wallflow") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }
}
