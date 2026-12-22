// Modrinth Data Pack Browser & Per-World Installer for CryoxideMC iOS.
// Installs .zip data packs directly into Documents/CryoxideMC/saves/<world>/datapacks/.
import SwiftUI
import UniformTypeIdentifiers

struct ModrinthDataPack: Identifiable, Decodable {
    let project_id: String
    let slug: String
    let title: String
    let description: String
    let downloads: Int
    let icon_url: String?

    var id: String { project_id }

    var downloadsLabel: String {
        if downloads >= 1_000_000 {
            return String(format: "%.1fM", Double(downloads) / 1_000_000.0)
        }
        return "\(downloads / 1_000)K"
    }
}

private struct ModrinthDPSearchResp: Decodable {
    let hits: [ModrinthDataPack]
}

private struct ModrinthDPVersionResp: Decodable {
    struct FileItem: Decodable {
        let url: String
        let filename: String
        let primary: Bool
    }
    let files: [FileItem]
}

struct DataPackManagerView: View {
    @State private var worlds: [String] = []
    @State private var selectedWorld: String = ""
    @State private var installed: [String] = []
    @State private var catalog: [ModrinthDataPack] = []
    @State private var loadingCatalog = false
    @State private var downloadingSlug: String?
    @State private var statusText: String?
    @State private var searchText = ""
    @State private var showZipImporter = false

    private static let savesDir: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("CryoxideMC/saves", isDirectory: true)
    }()

    private var datapacksDir: URL? {
        guard !selectedWorld.isEmpty else { return nil }
        return Self.savesDir
            .appendingPathComponent(selectedWorld, isDirectory: true)
            .appendingPathComponent("datapacks", isDirectory: true)
    }

    private var filteredCatalog: [ModrinthDataPack] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return catalog }
        return catalog.filter {
            $0.title.lowercased().contains(q) || $0.description.lowercased().contains(q)
        }
    }

    var body: some View {
        List {
            Section("Target World") {
                if worlds.isEmpty {
                    Text("Create a singleplayer world first, then come back here to install data packs into it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Picker("World", selection: $selectedWorld) {
                        ForEach(worlds, id: \.self) { w in
                            Text(w).tag(w)
                        }
                    }
                    .onChange(of: selectedWorld) { _ in refreshInstalled() }

                    Button {
                        showZipImporter = true
                    } label: {
                        Label("Import Data Pack (.zip) from Files", systemImage: "folder.badge.plus")
                            .foregroundStyle(Brand.orange)
                    }
                }
                if let statusText {
                    Text(statusText).font(.caption).foregroundStyle(.secondary)
                }
            }

            if !selectedWorld.isEmpty {
                Section("Installed in '\(selectedWorld)' (\(installed.count))") {
                    if installed.isEmpty {
                        Text("No data packs installed in this world yet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(installed, id: \.self) { file in
                            HStack {
                                Image(systemName: "cube.box.fill").foregroundStyle(.purple)
                                Text(file).font(.subheadline.weight(.medium))
                                Spacer()
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { deletePack(file) } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }

            Section("Popular Modrinth Data Packs (\(filteredCatalog.count))") {
                if loadingCatalog && catalog.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading Modrinth data packs…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(filteredCatalog) { pack in
                        HStack(spacing: 12) {
                            AsyncImage(url: pack.icon_url.flatMap(URL.init(string:))) { phase in
                                if case .success(let img) = phase {
                                    img.resizable().scaledToFill()
                                } else {
                                    Color.purple.opacity(0.15)
                                        .overlay(Image(systemName: "cube.box.fill").foregroundStyle(.purple))
                                }
                            }
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                            VStack(alignment: .leading, spacing: 3) {
                                Text(pack.title).font(.subheadline.weight(.semibold))
                                Text("\(pack.downloadsLabel) downloads")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if downloadingSlug == pack.slug {
                                ProgressView()
                            } else {
                                Button("Add") {
                                    Task { await installFromModrinth(pack) }
                                }
                                .buttonStyle(.bordered)
                                .tint(.purple)
                                .controlSize(.small)
                                .disabled(selectedWorld.isEmpty || downloadingSlug != nil)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .navigationTitle("Data Packs")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "Search Modrinth data packs")
        .fileImporter(isPresented: $showZipImporter, allowedContentTypes: [.zip]) { result in
            importZip(result)
        }
        .onAppear {
            refreshWorlds()
            if catalog.isEmpty { Task { await fetchModrinthCatalog() } }
        }
    }

    private func refreshWorlds() {
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.savesDir, withIntermediateDirectories: true)
        let urls = (try? fm.contentsOfDirectory(at: Self.savesDir, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        worlds = urls.compactMap { u in
            let isDir = (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            return (isDir && !u.lastPathComponent.hasPrefix(".")) ? u.lastPathComponent : nil
        }.sorted()
        if selectedWorld.isEmpty || !worlds.contains(selectedWorld) {
            selectedWorld = worlds.first ?? ""
        }
        refreshInstalled()
    }

    private func refreshInstalled() {
        guard let dir = datapacksDir else { installed = []; return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let items = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        installed = items.filter { !$0.hasPrefix(".") }.sorted()
    }

    private func deletePack(_ file: String) {
        guard let dir = datapacksDir else { return }
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(file))
        refreshInstalled()
        statusText = "Removed \(file) from '\(selectedWorld)'."
    }

    private func importZip(_ result: Result<URL, Error>) {
        guard let dir = datapacksDir else { return }
        if case .success(let src) = result {
            let scoped = src.startAccessingSecurityScopedResource()
            defer { if scoped { src.stopAccessingSecurityScopedResource() } }
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let dst = dir.appendingPathComponent(src.lastPathComponent)
                if FileManager.default.fileExists(atPath: dst.path) { try FileManager.default.removeItem(at: dst) }
                try FileManager.default.copyItem(at: src, to: dst)
                refreshInstalled()
                statusText = "Added \(src.lastPathComponent) to '\(selectedWorld)'!"
            } catch {
                statusText = "Import failed: \(error.localizedDescription)"
            }
        }
    }

    @MainActor
    private func fetchModrinthCatalog() async {
        loadingCatalog = true
        defer { loadingCatalog = false }
        guard let url = URL(string: "https://api.modrinth.com/v2/search?facets=%5B%5B%22project_type:datapack%22%5D%5D&index=downloads&limit=50") else { return }
        do {
            var req = URLRequest(url: url)
            req.setValue("CryoxideMC-iOS (froststudios.org)", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: req)
            let decoded = try JSONDecoder().decode(ModrinthDPSearchResp.self, from: data)
            catalog = decoded.hits
        } catch {
            statusText = "Couldn't load Modrinth data packs: \(error.localizedDescription)"
        }
    }

    @MainActor
    private func installFromModrinth(_ pack: ModrinthDataPack) async {
        guard let dir = datapacksDir else { return }
        downloadingSlug = pack.slug
        statusText = "Fetching \(pack.title)…"
        defer { downloadingSlug = nil }
        guard let url = URL(string: "https://api.modrinth.com/v2/project/\(pack.project_id)/version") else { return }
        do {
            var req = URLRequest(url: url)
            req.setValue("CryoxideMC-iOS (froststudios.org)", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: req)
            let versions = try JSONDecoder().decode([ModrinthDPVersionResp].self, from: data)
            let file = versions.flatMap(\.files).first(where: { $0.primary && $0.filename.hasSuffix(".zip") })
                ?? versions.flatMap(\.files).first(where: { $0.filename.hasSuffix(".zip") })
            guard let file, let dlURL = URL(string: file.url) else {
                statusText = "No .zip data pack found for \(pack.title)."
                return
            }
            statusText = "Downloading \(file.filename)…"
            var dlReq = URLRequest(url: dlURL)
            dlReq.setValue("CryoxideMC-iOS (froststudios.org)", forHTTPHeaderField: "User-Agent")
            let (zipData, _) = try await URLSession.shared.data(for: dlReq)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try zipData.write(to: dir.appendingPathComponent(file.filename), options: .atomic)
            refreshInstalled()
            statusText = "Installed \(pack.title) into '\(selectedWorld)'!"
        } catch {
            statusText = "Download failed: \(error.localizedDescription)"
        }
    }
}
