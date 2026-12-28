//
//  SampleRateLabel.swift
//  Created by Vincent Neo on 23/6/25.
//

import SwiftUI

struct SampleRateLabel: View {
    @ObservedObject var output: OutputDevices

    var body: some View {
        if let format = output.actual {
            Text(output.switchDepth ? format.label : format.rateLabel)
                .monospacedDigit()
                .accessibilityLabel("Kilohertz output, \(format.label)")
        } else {
            Image(systemName: "waveform.slash").accessibilityLabel("Kilohertz output unavailable")
        }
    }
}
