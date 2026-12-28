//
//  ScriptableApplicationCommand.swift
//  Kilohertz
//
//  Created by Vincent Neo on 6/12/23.
//

import Cocoa

class ScriptableApplicationCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        MainActor.assumeIsolated {
            guard let delegate = AppDelegate.current else { return -1000 }
            return delegate.output.actual?.rate ?? -1
        }
    }
}
