// Modrinth 1M+ Shader Pack Browser & .zip Importer for CryoxideMC iOS.
import SwiftUI
import UniformTypeIdentifiers

struct ModrinthShader: Identifiable, Decodable {
    let project_id: String
    let slug: String
    let title: String
    let description: String
    let downloads: Int
    let icon_url: String?

    var id: String { project_id }

    var downloadsLabel: String {
        String(format: "%.1fM", Double(downloads) / 1_000_000.0)
    }

    var mobileTier: (label: String, color: Color) {
        let s = slug.lowercased()
        if ["makeup-ultra-fast-shaders", "mellow", "potato-shaders", "miniature-shader",
            "vanillaa", "i-like-vanilla", "vanilla-plus-shader", "nofog", "clarityshader",
            "fastpbr", "lite-shaders", "shrimple", "super-duper-vanilla", "visual-vibrance"].contains(s) {
            return ("Mobile Ready", .green)
        }
        if ["rethinking-voxels", "kappa-shader", "photon-shader"].contains(s) {
            return ("Heavy (Pro)", .orange)
        }
        return ("Balanced", .cyan)
    }
}

private struct ModrinthSearchResp: Decodable {
    let hits: [ModrinthShader]
}

private struct ModrinthVersionResp: Decodable {
    struct FileItem: Decodable {
        let url: String
        let filename: String
        let primary: Bool
    }
    let files: [FileItem]
}

struct ShaderManagerView: View {
    @State private var installed: [String] = []
    @State private var activePack: String = ""
    @State private var catalog: [ModrinthShader] = []
    @State private var loadingCatalog = false
    @State private var downloadingSlug: String?
    @State private var statusText: String?
    @State private var searchText = ""
    @State private var showZipImporter = false

    private static let shaderpacksDir: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("CryoxideMC/shaderpacks", isDirectory: true)
    }()

    private static let graphicsFile: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("CryoxideMC/horizon-graphics.txt")
    }()

    private var filteredCatalog: [ModrinthShader] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return catalog }
        return catalog.filter {
            $0.title.lowercased().contains(q) || $0.description.lowercased().contains(q)
        }
    }

    var body: some View {
        List {
            Section {
                Button {
                    showZipImporter = true
                } label: {
                    Label("Import Shader Pack (.zip) from Files", systemImage: "folder.badge.plus")
                        .foregroundStyle(Brand.orange)
                }
                if !activePack.isEmpty {
                    Button(role: .destructive) {
                        setActivePack("")
                    } label: {
                        Label("Turn Off Shaders (Currently: \(activePack))", systemImage: "xmark.circle")
                    }
                }
                if let statusText {
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Installed Shader Packs (\(installed.count))") {
                if installed.isEmpty {
                    Text("No shader packs installed yet. Download one below or import a .zip.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(installed, id: \.self) { file in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(file).font(.subheadline.weight(.medium))
                                if file == activePack {
                                    Text("Active").font(.caption2.bold()).foregroundStyle(.green)
                                }
                            }
                            Spacer()
                            Button(file == activePack ? "Active" : "Use") {
                                setActivePack(file)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(file == activePack ? .green : Brand.orange)
                            .controlSize(.small)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                deletePack(file)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }

            Section("Modrinth 1M+ Shader Packs (\(filteredCatalog.count))") {
                if loadingCatalog && catalog.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading Modrinth 1M+ shader packs…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(filteredCatalog) { pack in
                        let tier = pack.mobileTier
                        HStack(spacing: 12) {
                            AsyncImage(url: pack.icon_url.flatMap(URL.init(string:))) { phase in
                                if case .success(let img) = phase {
                                    img.resizable().scaledToFill()
                                } else {
                                    Color.cyan.opacity(0.15)
                                        .overlay(Image(systemName: "wand.and.stars").foregroundStyle(.cyan))
                                }
                            }
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                            VStack(alignment: .leading, spacing: 3) {
                                Text(pack.title).font(.subheadline.weight(.semibold))
                                HStack(spacing: 6) {
                                    Text("\(pack.downloadsLabel) downloads")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text(tier.label)
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(tier.color.opacity(0.16), in: Capsule())
                                        .foregroundStyle(tier.color)
                                }
                            }
                            Spacer()
                            if downloadingSlug == pack.slug {
                                ProgressView()
                            } else {
                                Button("Get") {
                                    Task { await installFromModrinth(pack) }
                                }
                                .buttonStyle(.bordered)
                                .tint(.cyan)
                                .controlSize(.small)
                                .disabled(downloadingSlug != nil)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .navigationTitle("Shader Packs")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "Search 1M+ Modrinth shaders")
        .fileImporter(isPresented: $showZipImporter, allowedContentTypes: [.zip]) { result in
            importZip(result)
        }
        .onAppear {
            refreshInstalled()
            loadActivePack()
            if catalog.isEmpty {
                Task { await fetchModrinthCatalog() }
            }
        }
    }

    private func refreshInstalled() {
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.shaderpacksDir, withIntermediateDirectories: true)
        let items = (try? fm.contentsOfDirectory(atPath: Self.shaderpacksDir.path)) ?? []
        installed = items.filter { !$0.hasPrefix(".") && ($0.hasSuffix(".zip") || isDirectory($0)) }.sorted()
    }

    private func isDirectory(_ name: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: Self.shaderpacksDir.appendingPathComponent(name).path, isDirectory: &isDir) && isDir.boolValue
    }

    private func loadActivePack() {
        guard let raw = try? String(contentsOf: Self.graphicsFile, encoding: .utf8) else { return }
        for line in raw.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2 && parts[0] == "pickedShaderPack" {
                activePack = parts[1]
            }
        }
    }

    private func setActivePack(_ filename: String) {
        activePack = filename
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.graphicsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        var lines = ((try? String(contentsOf: Self.graphicsFile, encoding: .utf8)) ?? "")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        if let idx = lines.firstIndex(where: { $0.hasPrefix("pickedShaderPack:") }) {
            lines[idx] = "pickedShaderPack:\(filename)"
        } else {
            lines.append("pickedShaderPack:\(filename)")
        }
        let out = lines.filter { !$0.isEmpty }.joined(separator: "\n") + "\n"
        try? out.write(to: Self.graphicsFile, atomically: true, encoding: .utf8)
        statusText = filename.isEmpty ? "Shaders disabled." : "Selected \(filename) — active on next launch / reload."
    }

    private func deletePack(_ filename: String) {
        let url = Self.shaderpacksDir.appendingPathComponent(filename)
        try? FileManager.default.removeItem(at: url)
        if activePack == filename {
            setActivePack("")
        }
        refreshInstalled()
    }

    private func importZip(_ result: Result<URL, Error>) {
        switch result {
        case .success(let src):
            let scoped = src.startAccessingSecurityScopedResource()
            defer { if scoped { src.stopAccessingSecurityScopedResource() } }
            do {
                try FileManager.default.createDirectory(at: Self.shaderpacksDir, withIntermediateDirectories: true)
                let dst = Self.shaderpacksDir.appendingPathComponent(src.lastPathComponent)
                if FileManager.default.fileExists(atPath: dst.path) {
                    try FileManager.default.removeItem(at: dst)
                }
                try FileManager.default.copyItem(at: src, to: dst)
                refreshInstalled()
                setActivePack(src.lastPathComponent)
                statusText = "Imported & selected \(src.lastPathComponent)."
            } catch {
                statusText = "Import failed: \(error.localizedDescription)"
            }
        case .failure(let error):
            statusText = "Import cancelled: \(error.localizedDescription)"
        }
    }

    @MainActor
    private func fetchModrinthCatalog() async {
        loadingCatalog = true
        defer { loadingCatalog = false }
        guard let url = URL(string: "https://api.modrinth.com/v2/search?facets=%5B%5B%22project_type:shader%22%5D%5D&index=downloads&limit=60") else { return }
        do {
            var req = URLRequest(url: url)
            req.setValue("CryoxideMC-iOS (froststudios.org)", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: req)
            let decoded = try JSONDecoder().decode(ModrinthSearchResp.self, from: data)
            catalog = decoded.hits.filter { $0.downloads >= 1_000_000 }
        } catch {
            statusText = "Couldn't load Modrinth catalog: \(error.localizedDescription)"
        }
    }

    @MainActor
    private func installFromModrinth(_ pack: ModrinthShader) async {
        downloadingSlug = pack.slug
        statusText = "Fetching \(pack.title)…"
        defer { downloadingSlug = nil }
        guard let url = URL(string: "https://api.modrinth.com/v2/project/\(pack.project_id)/version") else { return }
        do {
            var req = URLRequest(url: url)
            req.setValue("CryoxideMC-iOS (froststudios.org)", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: req)
            let versions = try JSONDecoder().decode([ModrinthVersionResp].self, from: data)
            let file = versions.flatMap(\.files).first(where: { $0.primary && $0.filename.hasSuffix(".zip") })
                ?? versions.flatMap(\.files).first(where: { $0.filename.hasSuffix(".zip") })
            guard let file, let dlURL = URL(string: file.url) else {
                statusText = "No .zip download found for \(pack.title)."
                return
            }
            statusText = "Downloading \(file.filename)…"
            var dlReq = URLRequest(url: dlURL)
            dlReq.setValue("CryoxideMC-iOS (froststudios.org)", forHTTPHeaderField: "User-Agent")
            let (zipData, _) = try await URLSession.shared.data(for: dlReq)
            try FileManager.default.createDirectory(at: Self.shaderpacksDir, withIntermediateDirectories: true)
            let dst = Self.shaderpacksDir.appendingPathComponent(file.filename)
            try zipData.write(to: dst, options: .atomic)
            refreshInstalled()
            setActivePack(file.filename)
            statusText = "Installed & activated \(pack.title)!"
        } catch {
            statusText = "Download failed: \(error.localizedDescription)"
        }
    }
}
