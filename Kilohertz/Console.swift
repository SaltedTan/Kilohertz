//
//  Console.swift
//  Kilohertz
//
//  Created by Vincent Neo on 19/4/22.
//

import Foundation
import OSLog

enum Console {
    // Only read Music's actual playback reports. Decoder setup also fires for
    // future tracks, and the ampplay format entry sometimes lacks sdFormatID.
    static func reports(pid: pid_t, since: Date) throws -> [PlaybackReport] {
        let store = try OSLogStore.local()
        guard !Task.isCancelled else { return [] }
        let predicate = NSPredicate(
            format: "processIdentifier == %d AND subsystem == %@ AND category == %@ AND eventMessage CONTAINS %@",
            pid, "com.apple.coremedia", "player", PlaybackReport.marker
        )
        let entries = try store.getEntries(at: store.position(date: since), matching: predicate)
        return entries.compactMap { entry in
            guard entry.date >= since else { return nil }
            return PlaybackReport(date: entry.date, message: entry.composedMessage)
        }
    }
}
