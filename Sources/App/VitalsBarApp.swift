import AppKit
import SwiftUI

@main
struct VitalsBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var settings = AppSettings()
    @StateObject private var viewModel = TelemetryViewModel()

    var body: some Scene {
        MenuBarExtra {
            StatusMenuView(settings: settings, viewModel: viewModel)
                .onAppear {
                    viewModel.start(refreshInterval: settings.refreshInterval)
                }
                .onChange(of: settings.refreshInterval) { newValue in
                    viewModel.start(refreshInterval: newValue)
                }
        } label: {
            Image(nsImage: MenuBarLabelRenderer.image(for: viewModel.reading))
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}
