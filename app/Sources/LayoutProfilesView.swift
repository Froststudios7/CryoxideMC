// Touch Layout Profiles & Shareable HUD Codes for CryoxideMC iOS.
import SwiftUI
import UIKit

struct SavedLayoutProfile: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var placements: [String: ButtonPlacement]
}

struct LayoutProfilesView: View {
    @ObservedObject private var config = ControlsConfig.shared
    @State private var profiles: [SavedLayoutProfile] = []
    @State private var newName = ""
    @State private var importCode = ""
    @State private var statusText: String?

    private static let storageKey = "cryoxide.layoutProfiles.v1"

    var body: some View {
        List {
            Section("Built-In Presets") {
                presetButton("2-Thumb Survival (Default)", "Balanced layout for everyday iPhone play") {
                    applyPlacements(defaultMap())
                }
                presetButton("4-Finger Claw PvP", "Jump & Right Click raised for index fingers") {
                    var m = defaultMap()
                    m[ControlID.jump.rawValue] = ButtonPlacement(nx: 0.88, ny: 0.28, scale: 1.05)
                    m[ControlID.use.rawValue] = ButtonPlacement(nx: 0.14, ny: 0.28, scale: 1.0)
                    m[ControlID.sneak.rawValue] = ButtonPlacement(nx: 0.88, ny: 0.78, scale: 0.95)
                    applyPlacements(m)
                }
                presetButton("iPad Wide Console", "Compact corners sized for large iPad screens") {
                    var m = defaultMap()
                    m[ControlID.stick.rawValue] = ButtonPlacement(nx: 0.10, ny: 0.78, scale: 0.90)
                    m[ControlID.jump.rawValue] = ButtonPlacement(nx: 0.91, ny: 0.78, scale: 0.90)
                    m[ControlID.sneak.rawValue] = ButtonPlacement(nx: 0.83, ny: 0.82, scale: 0.85)
                    m[ControlID.use.rawValue] = ButtonPlacement(nx: 0.83, ny: 0.64, scale: 0.85)
                    m[ControlID.inventory.rawValue] = ButtonPlacement(nx: 0.91, ny: 0.56, scale: 0.85)
                    applyPlacements(m)
                }
            }

            Section("Save Current Layout as Profile") {
                HStack {
                    TextField("Profile name (e.g. My BedWars)", text: $newName)
                    Button("Save") {
                        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else { return }
                        var map: [String: ButtonPlacement] = [:]
                        for (k, v) in config.placements { map[k.rawValue] = v }
                        profiles.append(SavedLayoutProfile(name: name, placements: map))
                        persistProfiles()
                        newName = ""
                        CryoxideHaptics.tap()
                        statusText = "Saved profile '\(name)'."
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            if !profiles.isEmpty {
                Section("Your Saved Profiles") {
                    ForEach(profiles) { profile in
                        HStack {
                            Text(profile.name).font(.subheadline.weight(.medium))
                            Spacer()
                            Button("Load") {
                                applyPlacements(profile.placements)
                                statusText = "Loaded '\(profile.name)'."
                            }
                            .buttonStyle(.bordered)
                            .tint(Brand.orange)
                            .controlSize(.small)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                profiles.removeAll { $0.id == profile.id }
                                persistProfiles()
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }

            Section("Shareable HUD Code") {
                Button {
                    if let code = encodeCurrentLayout() {
                        UIPasteboard.general.string = code
                        CryoxideHaptics.tap()
                        statusText = "Copied Cryoxide HUD code to clipboard!"
                    }
                } label: {
                    Label("Copy My Layout Code", systemImage: "doc.on.doc")
                        .foregroundStyle(.cyan)
                }

                HStack {
                    TextField("Paste CRYO-... layout code", text: $importCode)
                        .font(.caption.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Apply") {
                        applyCode(importCode)
                    }
                    .disabled(importCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            if let statusText {
                Section {
                    Text(statusText).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Touch Layout Profiles")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { loadProfiles() }
    }

    private func presetButton(_ title: String, _ subtitle: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            CryoxideHaptics.tap()
            statusText = "Applied \(title)."
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.primary)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func defaultMap() -> [String: ButtonPlacement] {
        var m: [String: ButtonPlacement] = [:]
        for id in ControlID.allCases { m[id.rawValue] = id.defaultPlacement }
        return m
    }

    private func applyPlacements(_ raw: [String: ButtonPlacement]) {
        var next = config.placements
        for (k, v) in raw {
            if let id = ControlID(rawValue: k) { next[id] = v }
        }
        config.placements = next
    }

    private func encodeCurrentLayout() -> String? {
        var map: [String: ButtonPlacement] = [:]
        for (k, v) in config.placements { map[k.rawValue] = v }
        guard let data = try? JSONEncoder().encode(map) else { return nil }
        return "CRYO1:" + data.base64EncodedString()
    }

    private func applyCode(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let b64 = trimmed.hasPrefix("CRYO1:") ? String(trimmed.dropFirst(6)) : trimmed
        guard let data = Data(base64Encoded: b64),
              let map = try? JSONDecoder().decode([String: ButtonPlacement].self, from: data) else {
            statusText = "Invalid layout code."
            return
        }
        applyPlacements(map)
        importCode = ""
        CryoxideHaptics.tap()
        statusText = "Imported & applied layout code!"
    }

    private func loadProfiles() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([SavedLayoutProfile].self, from: data) {
            profiles = decoded
        }
    }

    private func persistProfiles() {
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
