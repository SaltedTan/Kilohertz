// Run from the project root with swift Tools/RenderIcon.swift (Xcode 26+).
// Keep older asset catalogs and the README in sync with the Icon Composer artwork.
import Foundation

func run(_ tool: String, _ arguments: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/\(tool)")
    process.arguments = arguments
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { exit(process.terminationStatus) }
}

let files = FileManager.default
let temporary = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try files.createDirectory(at: temporary, withIntermediateDirectories: false)
defer { try? files.removeItem(at: temporary) }

try run("xcrun", [
    "actool", "Kilohertz/AppIcon.icon", "--compile", temporary.path,
    "--platform", "macosx", "--target-device", "mac", "--minimum-deployment-target", "15.0",
    "--app-icon", "AppIcon", "--standalone-icon-behavior", "all",
    "--output-partial-info-plist", temporary.appendingPathComponent("Info.plist").path
])
let iconset = temporary.appendingPathComponent("AppIcon.iconset")
try run("iconutil", [
    "-c", "iconset", temporary.appendingPathComponent("AppIcon.icns").path, "-o", iconset.path
])

let catalog = URL(fileURLWithPath: "Kilohertz/Assets.xcassets/AppIcon.appiconset")
for (points, scale) in [(16, 1), (16, 2), (32, 2), (128, 1), (128, 2), (256, 2), (512, 2)] {
    let suffix = scale == 2 ? "@2x" : ""
    let input = iconset.appendingPathComponent("icon_\(points)x\(points)\(suffix).png")
    let output = catalog.appendingPathComponent("icon_512x512@2x-\(points * scale).png")
    try Data(contentsOf: input).write(to: output, options: .atomic)
}
