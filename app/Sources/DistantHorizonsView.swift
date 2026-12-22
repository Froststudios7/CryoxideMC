// Distant Horizons (Native Rust LOD) configuration & cache manager for CryoxideMC iOS.
import SwiftUI

struct DistantHorizonsView: View {
    @State private var enabled = true
    @State private var lodDistance: Double = 48
    @State private var reducedDetail = true
    @State private var cacheBytes: Int64 = 0
    @State private var statusText: String?

    private static let graphicsFile: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("CryoxideMC/horizon-graphics.txt")
    }()

    private static let lodCacheDir: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("CryoxideMC/lod", isDirectory: true)
    }()

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.cyan.opacity(0.16))
                            .frame(width: 48, height: 48)
                        Image(systemName: "mountain.2.fill")
                            .font(.title2)
                            .foregroundStyle(.cyan)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Distant Horizons (Native LOD)")
                            .font(.headline)
                        Text("Renders simplified far terrain in Rust + Metal up to 256 chunks with low memory usage.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Quick Mobile Presets") {
                presetRow("Old iPad / Battery Saver", "32 chunks · Reduced detail · Lowest RAM", dist: 32, reduced: true)
                presetRow("iPhone Balanced", "64 chunks · Reduced detail · Smooth 60 FPS", dist: 64, reduced: true)
                presetRow("Pro iPhone / M-Series iPad", "128 chunks · Full detail · High memory", dist: 128, reduced: false)
            }

            Section("Custom LOD Settings") {
                Toggle("Enable Distant Horizons", isOn: $enabled)
                    .onChange(of: enabled) { _ in save() }
                if enabled {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Far View Distance")
                            Spacer()
                            Text("\(Int(lodDistance)) chunks")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $lodDistance, in: 16...256, step: 16) { _ in save() }
                            .tint(.cyan)
                    }
                    Toggle("Reduced Far Detail (Recommended on iPad)", isOn: $reducedDetail)
                        .onChange(of: reducedDetail) { _ in save() }
                }
            }

            Section("On-Device LOD Cache") {
                HStack {
                    Text("Cached Terrain Size")
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: cacheBytes, countStyle: .file))
                        .foregroundStyle(.secondary)
                }
                Button(role: .destructive) {
                    clearCache()
                } label: {
                    Label("Clear LOD Cache", systemImage: "trash")
                }
                if let statusText {
                    Text(statusText).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Distant Horizons")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            load()
            refreshCacheSize()
        }
    }

    private func presetRow(_ title: String, _ subtitle: String, dist: Double, reduced: Bool) -> some View {
        Button {
            enabled = true
            lodDistance = dist
            reducedDetail = reduced
            save()
            statusText = "Applied \(title) preset."
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.primary)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if enabled && Int(lodDistance) == Int(dist) && reducedDetail == reduced {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.cyan)
                }
            }
        }
    }

    private func load() {
        guard let raw = try? String(contentsOf: Self.graphicsFile, encoding: .utf8) else { return }
        for line in raw.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            if parts[0] == "lodDistance", let v = Double(parts[1]) {
                enabled = v > 0
                if v > 0 { lodDistance = min(256, max(16, v)) }
            } else if parts[0] == "farDetail" {
                reducedDetail = parts[1].lowercased() == "reduced"
            }
        }
    }

    private func save() {
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.graphicsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        var lines = ((try? String(contentsOf: Self.graphicsFile, encoding: .utf8)) ?? "")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        upsert(&lines, key: "lodDistance", value: enabled ? "\(Int(lodDistance))" : "0")
        upsert(&lines, key: "farDetail", value: reducedDetail ? "reduced" : "full")
        let out = lines.filter { !$0.isEmpty }.joined(separator: "\n") + "\n"
        try? out.write(to: Self.graphicsFile, atomically: true, encoding: .utf8)
    }

    private func upsert(_ lines: inout [String], key: String, value: String) {
        if let idx = lines.firstIndex(where: { $0.hasPrefix("\(key):") }) {
            lines[idx] = "\(key):\(value)"
        } else {
            lines.append("\(key):\(value)")
        }
    }

    private func refreshCacheSize() {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: Self.lodCacheDir, includingPropertiesForKeys: [.fileSizeKey]) else {
            cacheBytes = 0
            return
        }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            if let sz = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(sz)
            }
        }
        cacheBytes = total
    }

    private func clearCache() {
        try? FileManager.default.removeItem(at: Self.lodCacheDir)
        refreshCacheSize()
        statusText = "LOD cache cleared."
    }
}
