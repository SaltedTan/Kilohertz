//
//  ContentView.swift
//  Created by Vincent Neo on 18/4/22.
//

import SwiftUI

struct ContentView: View {
    @ObservedObject var output: OutputDevices

    var body: some View {
        Text("Music     \(output.source?.label ?? "—")")
        Text("Output   \(output.actual?.label ?? "—")")
        Text(output.device?.name ?? "Device disconnected")
        if output.conflict {
            Text("Monitoring only · Another switcher is running")
        } else if output.isMonitoring {
            Text("Monitoring only")
        }
        if let status = output.status {
            Text(status)
        } else if let actual = output.actual, let source = output.source {
            Text(actual.rate == source.rate ? "Sample rates match" : "Sample rates differ")
        }
    }
}
