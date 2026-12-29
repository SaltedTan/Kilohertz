//
//  SampleRateLabel.swift
//  Created by Vincent Neo on 23/6/25.
//

import SwiftUI

struct SampleRateLabel: View {
    @StateObject private var reading: MenuBarReading

    init(output: OutputDevices) {
        _reading = StateObject(wrappedValue: MenuBarReading(output: output))
    }

    var body: some View {
        let _ = MusicTiming.mark("view-SampleRateLabel")
        if let format = reading.format {
            let label = format.label
            Text(label)
                .monospacedDigit()
                .accessibilityLabel("Kilohertz output, \(label)")
        } else {
            Image(systemName: "waveform.slash").accessibilityLabel("Kilohertz output unavailable")
        }
    }
}
