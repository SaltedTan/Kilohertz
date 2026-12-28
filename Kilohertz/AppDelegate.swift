//
//  AppDelegate.swift
//  Kilohertz
//
//  Created by Vincent Neo on 21/4/22.
//

import Cocoa

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    private(set) static weak var current: AppDelegate?
    let output = OutputDevices()
    private(set) var monitor: MusicMonitor?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.current = self
        monitor = MusicMonitor(output: output)
    }
}
