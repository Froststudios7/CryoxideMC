// World Import & Export manager (PC Java <-> iPhone/iPad) for CryoxideMC iOS.
// Uses iOS native NSFileCoordinator (.forUploading) to zip any world folder for export
// with zero external dependencies, and imports world folders from the Files app.
import SwiftUI
import UniformTypeIdentifiers

struct LocalWorld: Identifiable {
    let name: String
    let url: URL
    let sizeBytes: Int64
    let modified: Date

    var id: String { name }
}

struct WorldManagerView: View {
    @State private var worlds: [LocalWorld] = []
    @State private var showFolderImporter = false
    @State private var exportURL: URL?
    @State private var showShareSheet = false
    @State private var statusText: String?

    private static let savesDir: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("CryoxideMC/saves", isDirectory: true)
    }()

    var body: some View {
        List {
            Section {
                Button {
                    showFolderImporter = true
                } label: {
                    Label("Import Java World Folder from Files", systemImage: "folder.badge.plus")
                        .foregroundStyle(Brand.orange)
                }
                Text("Tip: On PC Java, copy your world folder from .minecraft/saves into iCloud Drive or Files, then import it here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let statusText {
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.cyan)
                }
            }

            Section("Your Worlds (\(worlds.count))") {
                if worlds.isEmpty {
                    Text("No saved worlds found yet. Create a world in-game or import a PC Java world folder above.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(worlds) { world in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(world.name).font(.subheadline.weight(.semibold))
                                Text("\(ByteCountFormatter.string(fromByteCount: world.sizeBytes, countStyle: .file)) · \(world.modified.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                exportWorld(world)
                            } label: {
                                Label("Export .zip", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(.bordered)
                            .tint(.cyan)
                            .controlSize(.small)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                deleteWorld(world)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Worlds (Import / Export)")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $showFolderImporter, allowedContentTypes: [.folder]) { result in
            importWorldFolder(result)
        }
        .sheet(isPresented: $showShareSheet) {
            if let exportURL {
                WorldShareSheet(items: [exportURL])
            }
        }
        .onAppear { refreshWorlds() }
    }

    private func refreshWorlds() {
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.savesDir, withIntermediateDirectories: true)
        guard let urls = try? fm.contentsOfDirectory(at: Self.savesDir, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey]) else {
            worlds = []
            return
        }
        var found: [LocalWorld] = []
        for url in urls {
            guard let vals = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey]),
                  vals.isDirectory == true,
                  !url.lastPathComponent.hasPrefix(".") else { continue }
            found.append(LocalWorld(
                name: url.lastPathComponent,
                url: url,
                sizeBytes: Self.folderSize(url),
                modified: vals.contentModificationDate ?? .distantPast
            ))
        }
        worlds = found.sorted { $0.modified > $1.modified }
    }

    private func importWorldFolder(_ result: Result<URL, Error>) {
        switch result {
        case .success(let src):
            let scoped = src.startAccessingSecurityScopedResource()
            defer { if scoped { src.stopAccessingSecurityScopedResource() } }
            do {
                let fm = FileManager.default
                try fm.createDirectory(at: Self.savesDir, withIntermediateDirectories: true)
                var dst = Self.savesDir.appendingPathComponent(src.lastPathComponent, isDirectory: true)
                if fm.fileExists(atPath: dst.path) {
                    dst = Self.savesDir.appendingPathComponent("\(src.lastPathComponent) (Imported)", isDirectory: true)
                    if fm.fileExists(atPath: dst.path) {
                        try fm.removeItem(at: dst)
                    }
                }
                try fm.copyItem(at: src, to: dst)
                refreshWorlds()
                statusText = "Imported world '\(dst.lastPathComponent)'! Ready in Singleplayer."
            } catch {
                statusText = "Import failed: \(error.localizedDescription)"
            }
        case .failure(let error):
            statusText = "Import cancelled: \(error.localizedDescription)"
        }
    }

    private func exportWorld(_ world: LocalWorld) {
        statusText = "Zipping '\(world.name)'…"
        var coordError: NSError?
        var outZip: URL?
        NSFileCoordinator().coordinate(readingItemAt: world.url, options: .forUploading, error: &coordError) { zippedURL in
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("\(world.name).zip")
            try? FileManager.default.removeItem(at: tmp)
            if (try? FileManager.default.copyItem(at: zippedURL, to: tmp)) != nil {
                outZip = tmp
            }
        }
        if let outZip {
            exportURL = outZip
            showShareSheet = true
            statusText = "Exported \(world.name).zip!"
        } else {
            statusText = "Export failed: \(coordError?.localizedDescription ?? "Couldn't create archive")"
        }
    }

    private func deleteWorld(_ world: LocalWorld) {
        try? FileManager.default.removeItem(at: world.url)
        refreshWorlds()
        statusText = "Deleted '\(world.name)'."
    }

    private static func folderSize(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            if let sz = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(sz)
            }
        }
        return total
    }
}

private struct WorldShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
