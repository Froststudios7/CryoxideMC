// Modrinth Resource Pack Browser & .zip Importer for CryoxideMC iOS.
import SwiftUI
import UniformTypeIdentifiers

struct ModrinthResourcePack: Identifiable, Decodable {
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

private struct ModrinthRPSearchResp: Decodable {
    let hits: [ModrinthResourcePack]
}

private struct ModrinthRPVersionResp: Decodable {
    struct FileItem: Decodable {
        let url: String
        let filename: String
        let primary: Bool
    }
    let files: [FileItem]
}

struct ResourcePackManagerView: View {
    @State private var installed: [String] = []
    @State private var catalog: [ModrinthResourcePack] = []
    @State private var loadingCatalog = false
    @State private var downloadingSlug: String?
    @State private var statusText: String?
    @State private var searchText = ""
    @State private var showZipImporter = false

    private static let resourcepacksDir: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("CryoxideMC/resourcepacks", isDirectory: true)
    }()

    private var filteredCatalog: [ModrinthResourcePack] {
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
                    Label("Import Resource Pack (.zip) from Files", systemImage: "folder.badge.plus")
                        .foregroundStyle(Brand.orange)
                }
                if let statusText {
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Installed Resource Packs (\(installed.count))") {
                if installed.isEmpty {
                    Text("No resource packs installed yet. Download one below or import a .zip, then enable it in Options → Resource Packs.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(installed, id: \.self) { file in
                        HStack {
                            Image(systemName: "shippingbox.fill")
                                .foregroundStyle(.orange)
                            Text(file).font(.subheadline.weight(.medium))
                            Spacer()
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

            Section("Popular on Modrinth (\(filteredCatalog.count))") {
                if loadingCatalog && catalog.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading Modrinth resource packs…")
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
                                    Color.orange.opacity(0.15)
                                        .overlay(Image(systemName: "paintbrush.fill").foregroundStyle(.orange))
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
                                Button("Get") {
                                    Task { await installFromModrinth(pack) }
                                }
                                .buttonStyle(.bordered)
                                .tint(Brand.orange)
                                .controlSize(.small)
                                .disabled(downloadingSlug != nil)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .navigationTitle("Resource Packs")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "Search Modrinth resource packs")
        .fileImporter(isPresented: $showZipImporter, allowedContentTypes: [.zip]) { result in
            importZip(result)
        }
        .onAppear {
            refreshInstalled()
            if catalog.isEmpty {
                Task { await fetchModrinthCatalog() }
            }
        }
    }

    private func refreshInstalled() {
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.resourcepacksDir, withIntermediateDirectories: true)
        let items = (try? fm.contentsOfDirectory(atPath: Self.resourcepacksDir.path)) ?? []
        installed = items.filter { !$0.hasPrefix(".") }.sorted()
    }

    private func deletePack(_ filename: String) {
        try? FileManager.default.removeItem(at: Self.resourcepacksDir.appendingPathComponent(filename))
        refreshInstalled()
        statusText = "Deleted \(filename)."
    }

    private func importZip(_ result: Result<URL, Error>) {
        switch result {
        case .success(let src):
            let scoped = src.startAccessingSecurityScopedResource()
            defer { if scoped { src.stopAccessingSecurityScopedResource() } }
            do {
                try FileManager.default.createDirectory(at: Self.resourcepacksDir, withIntermediateDirectories: true)
                let dst = Self.resourcepacksDir.appendingPathComponent(src.lastPathComponent)
                if FileManager.default.fileExists(atPath: dst.path) {
                    try FileManager.default.removeItem(at: dst)
                }
                try FileManager.default.copyItem(at: src, to: dst)
                refreshInstalled()
                statusText = "Imported \(src.lastPathComponent). Enable it in Options → Resource Packs."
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
        guard let url = URL(string: "https://api.modrinth.com/v2/search?facets=%5B%5B%22project_type:resourcepack%22%5D%5D&index=downloads&limit=50") else { return }
        do {
            var req = URLRequest(url: url)
            req.setValue("CryoxideMC-iOS (froststudios.org)", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: req)
            let decoded = try JSONDecoder().decode(ModrinthRPSearchResp.self, from: data)
            catalog = decoded.hits
        } catch {
            statusText = "Couldn't load Modrinth resource packs: \(error.localizedDescription)"
        }
    }

    @MainActor
    private func installFromModrinth(_ pack: ModrinthResourcePack) async {
        downloadingSlug = pack.slug
        statusText = "Fetching \(pack.title)…"
        defer { downloadingSlug = nil }
        guard let url = URL(string: "https://api.modrinth.com/v2/project/\(pack.project_id)/version") else { return }
        do {
            var req = URLRequest(url: url)
            req.setValue("CryoxideMC-iOS (froststudios.org)", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: req)
            let versions = try JSONDecoder().decode([ModrinthRPVersionResp].self, from: data)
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
            try FileManager.default.createDirectory(at: Self.resourcepacksDir, withIntermediateDirectories: true)
            let dst = Self.resourcepacksDir.appendingPathComponent(file.filename)
            try zipData.write(to: dst, options: .atomic)
            refreshInstalled()
            statusText = "Installed \(pack.title)! Enable it in Options → Resource Packs."
        } catch {
            statusText = "Download failed: \(error.localizedDescription)"
        }
    }
}
