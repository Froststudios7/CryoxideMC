// Auto World Backups, Safe-Mode Crash Doctor, and iOS Home Screen Quick Actions.
import SwiftUI
import UIKit

enum SafeModeManager {
    private static let docs: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    static var panicLogURL: URL { docs.appendingPathComponent("CryoxideMC/cryoxide-panic.txt") }
    static var graphicsFileURL: URL { docs.appendingPathComponent("CryoxideMC/horizon-graphics.txt") }
    static var savesDir: URL { docs.appendingPathComponent("CryoxideMC/saves", isDirectory: true) }
    static var backupsDir: URL { docs.appendingPathComponent("CryoxideMC/world-backups", isDirectory: true) }

    static var hasCrashLog: Bool {
        FileManager.default.fileExists(atPath: panicLogURL.path)
    }

    static func readCrashSummary() -> String? {
        guard let raw = try? String(contentsOf: panicLogURL, encoding: .utf8), !raw.isEmpty else { return nil }
        return raw.split(separator: "\n").prefix(6).joined(separator: "\n")
    }

    static func clearCrashLog() {
        try? FileManager.default.removeItem(at: panicLogURL)
    }

    /// Disables active shader pack and resets Distant Horizons LOD distance to a safe 32 chunks.
    static func applySafeMode() {
        let fm = FileManager.default
        try? fm.createDirectory(at: graphicsFileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var lines = ((try? String(contentsOf: graphicsFileURL, encoding: .utf8)) ?? "")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        upsert(&lines, key: "pickedShaderPack", value: "")
        upsert(&lines, key: "lodDistance", value: "32")
        upsert(&lines, key: "farDetail", value: "reduced")
        let out = lines.filter { !$0.isEmpty }.joined(separator: "\n") + "\n"
        try? out.write(to: graphicsFileURL, atomically: true, encoding: .utf8)
        clearCrashLog()
    }

    private static func upsert(_ lines: inout [String], key: String, value: String) {
        if let idx = lines.firstIndex(where: { $0.hasPrefix("\(key):") }) {
            lines[idx] = "\(key):\(value)"
        } else {
            lines.append("\(key):\(value)")
        }
    }

    /// Creates a rolling backup (keeps up to 3 most recent backups per world).
    static func backupAllWorlds() -> Int {
        let fm = FileManager.default
        try? fm.createDirectory(at: backupsDir, withIntermediateDirectories: true)
        guard let worlds = try? fm.contentsOfDirectory(at: savesDir, includingPropertiesForKeys: [.isDirectoryKey]) else { return 0 }
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        var count = 0
        for world in worlds {
            let isDir = (try? world.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard isDir, !world.lastPathComponent.hasPrefix(".") else { continue }
            let worldBackupRoot = backupsDir.appendingPathComponent(world.lastPathComponent, isDirectory: true)
            try? fm.createDirectory(at: worldBackupRoot, withIntermediateDirectories: true)
            let dst = worldBackupRoot.appendingPathComponent(stamp, isDirectory: true)
            if (try? fm.copyItem(at: world, to: dst)) != nil {
                count += 1
                // Keep only the 3 newest backups per world
                if let existing = try? fm.contentsOfDirectory(at: worldBackupRoot, includingPropertiesForKeys: [.creationDateKey]) {
                    let sorted = existing.sorted { $0.lastPathComponent > $1.lastPathComponent }
                    for old in sorted.dropFirst(3) {
                        try? fm.removeItem(at: old)
                    }
                }
            }
        }
        return count
    }
}

enum QuickActions {
    static let launchType = "com.cryoxidemc.quick.launch"
    static let safeModeType = "com.cryoxidemc.quick.safemode"

    static func register() {
        UIApplication.shared.shortcutItems = [
            UIApplicationShortcutItem(
                type: launchType,
                localizedTitle: "Launch CryoxideMC",
                localizedSubtitle: "Jump straight into Java Edition",
                icon: UIApplicationShortcutIcon(systemImageName: "play.fill")
            ),
            UIApplicationShortcutItem(
                type: safeModeType,
                localizedTitle: "Safe Mode (Shaders Off)",
                localizedSubtitle: "Disable shaders & reset LOD to 32",
                icon: UIApplicationShortcutIcon(systemImageName: "shield.lefthalf.filled")
            ),
        ]
    }
}

struct CrashDoctorView: View {
    @State private var crashText: String? = SafeModeManager.readCrashSummary()
    @State private var statusText: String?

    var body: some View {
        List {
            Section("Crash Doctor & Safe Mode") {
                if let crashText {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Last Crash Detected", systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline.bold())
                            .foregroundStyle(.orange)
                        Text(crashText)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                } else {
                    Label("No recent crashes detected.", systemImage: "checkmark.shield.fill")
                        .foregroundStyle(.green)
                }

                Button {
                    SafeModeManager.applySafeMode()
                    crashText = nil
                    CryoxideHaptics.tap()
                    statusText = "Safe Mode applied: Shaders disabled & Distant Horizons set to 32 chunks (Reduced)."
                } label: {
                    Label("Apply Safe Mode (Disable Shaders & Reset LOD)", systemImage: "wand.and.stars.inverse")
                        .foregroundStyle(Brand.orange)
                }
            }

            Section("World Auto-Backups") {
                Button {
                    let n = SafeModeManager.backupAllWorlds()
                    CryoxideHaptics.tap()
                    statusText = n > 0 ? "Backed up \(n) world(s) (keeps last 3 rolling copies)." : "No saved worlds found to back up."
                } label: {
                    Label("Back Up All Worlds Now", systemImage: "clock.arrow.circlepath")
                        .foregroundStyle(.cyan)
                }
                Text("Rolling backups are stored in On My iPhone › CryoxideMC › world-backups.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let statusText {
                Section {
                    Text(statusText).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Crash Doctor & Backups")
        .navigationBarTitleDisplayMode(.inline)
    }
}
