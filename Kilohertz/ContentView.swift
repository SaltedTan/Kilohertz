//
//  ContentView.swift
//  Created by Vincent Neo on 18/4/22.
//

import SwiftUI

extension Color {
    static var menuDetail: Color { .primary.opacity(0.84) }
}

struct ContentView: View {
    let status: MenuStatus
    let source: AudioFormat?
    let actual: AudioFormat?
    let showDepth: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Image(systemName: status.kind.symbol)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(status.kind.tint)
                        .frame(width: 21, height: 21)
                        .accessibilityHidden(true)
                    Text(status.title)
                        .font(.system(size: 15, weight: .semibold))
                }
                Text(status.detail)
                    .foregroundStyle(Color.menuDetail)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            HStack(spacing: 0) {
                reading("Music", format: source)
                Divider()
                reading("Output", format: actual)
                    .padding(.leading, 18)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func reading(_ title: String, format: AudioFormat?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title + (showDepth ? format?.bits.map { " · \($0)-bit" } ?? "" : ""))
                .font(.system(size: 12))
                .foregroundStyle(Color.menuDetail)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(format?.kilohertz ?? "—")
                    .font(.system(size: 24, weight: .medium))
                    .monospacedDigit()
                if format != nil {
                    Text("kHz").foregroundStyle(Color.menuDetail)
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityRepresentation {
            let value = (showDepth ? format?.label : format?.rateLabel) ?? "Unavailable"
            Text("\(title), \(value)")
        }
    }
}

private extension MenuStatus.Kind {
    var symbol: String {
        switch self {
        case .matched: "checkmark.circle.fill"
        case .monitoring: "eye"
        case .switching: "arrow.left.arrow.right"
        case .fallback: "info.circle"
        case .waiting: "waveform"
        case .disconnected: "speaker.slash"
        case .accessDenied: "lock"
        case .warning: "exclamationmark.triangle"
        }
    }

    var tint: Color {
        switch self {
        case .matched: .green
        case .monitoring, .switching: .accentColor
        case .waiting, .fallback: .menuDetail
        case .disconnected, .accessDenied, .warning: .orange
        }
    }
}
