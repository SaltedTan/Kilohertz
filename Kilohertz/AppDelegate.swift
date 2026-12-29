//
//  AppDelegate.swift
//  Kilohertz
//
//  Created by Vincent Neo on 21/4/22.
//

import Cocoa

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, ObservableObject {
    private(set) static weak var current: AppDelegate?
    let output = OutputDevices()
    private(set) var monitor: MusicMonitor?
    private lazy var welcome = WelcomeSession(defaults: .standard, readOnly: output.locked)
    private var welcomeWindow: WelcomeWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.current = self
        monitor = MusicMonitor(output: output, welcome: welcome)
        if welcome.isFirstLaunch { showWelcome() }
    }

    func showWelcome() {
        guard !output.locked else { return }
        if welcomeWindow == nil {
            let window = WelcomeWindow(output: output, firstLaunch: welcome.isFirstLaunch)
            window.delegate = self
            welcomeWindow = window
        }
        NSApp.activate()
        welcomeWindow?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? WelcomeWindow, window === welcomeWindow else { return }
        welcomeWindow = nil
        monitor?.finishWelcome(continued: window.continued)
    }
}
