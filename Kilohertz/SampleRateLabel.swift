//
//  SampleRateLabel.swift
//  Created by Vincent Neo on 23/6/25.
//

import SwiftUI

struct SampleRateLabel: View {
    @ObservedObject var output: OutputDevices

    var body: some View {
        let _ = MusicTiming.mark("view-SampleRateLabel")
        if let format = output.actual {
            let label = output.switchDepth ? format.label : format.rateLabel
            Text(label)
                .monospacedDigit()
                .accessibilityLabel("Kilohertz output, \(label)")
        } else {
            Image(systemName: "waveform.slash").accessibilityLabel("Kilohertz output unavailable")
        }
    }
}
