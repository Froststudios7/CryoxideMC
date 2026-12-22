// Quick-Join Pinned Java Servers with Live MOTD, Player Count & One-Tap Launch.
import SwiftUI

struct PinnedServer: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var address: String
}

private struct ServerStatusResp: Decodable {
    struct Players: Decodable {
        let online: Int?
        let max: Int?
    }
    struct Motd: Decodable {
        let clean: [String]?
    }
    let online: Bool
    let players: Players?
    let motd: Motd?
    let version: String?
}

struct ServerLiveStatus {
    let online: Bool
    let playersText: String
    let motd: String
    let pingMs: Int
}

struct ServerListView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var servers: [PinnedServer] = []
    @State private var statuses: [UUID: ServerLiveStatus] = [:]
    @State private var newName = ""
    @State private var newAddress = ""
    @State private var showAddSheet = false

    private static let storageKey = "cryoxide.pinnedServers.v1"

    var body: some View {
        List {
            Section {
                Button {
                    showAddSheet = true
                } label: {
                    Label("Add Java Server", systemImage: "plus.circle.fill")
                        .foregroundStyle(Brand.orange)
                }
            }

            Section("Pinned Servers (\(servers.count))") {
                if servers.isEmpty {
                    Text("Pin your favorite Java servers to see live player counts and join in one tap.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(servers) { server in
                        let st = statuses[server.id]
                        HStack(spacing: 12) {
                            Circle()
                                .fill(st == nil ? Color.gray : (st!.online ? Color.green : Color.red))
                                .frame(width: 10, height: 10)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(server.name).font(.subheadline.weight(.semibold))
                                Text(server.address).font(.caption2.monospaced()).foregroundStyle(.secondary)
                                if let st {
                                    Text(st.online ? "\(st.playersText) · \(st.pingMs)ms" : "Offline")
                                        .font(.caption2)
                                        .foregroundStyle(st.online ? .green : .secondary)
                                    if !st.motd.isEmpty {
                                        Text(st.motd)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            Spacer()
                            Button("Join") {
                                quickJoin(server)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Brand.orange)
                            .controlSize(.small)
                        }
                        .padding(.vertical, 2)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                servers.removeAll { $0.id == server.id }
                                saveServers()
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Quick-Join Servers")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await pingAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
        .sheet(isPresented: $showAddSheet) {
            NavigationStack {
                Form {
                    TextField("Server Name (e.g. My SMP)", text: $newName)
                    TextField("Server Address (e.g. play.example.net)", text: $newAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .navigationTitle("Add Server")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showAddSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            let addr = newAddress.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !addr.isEmpty else { return }
                            let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                            let item = PinnedServer(name: name.isEmpty ? addr : name, address: addr)
                            servers.append(item)
                            saveServers()
                            newName = ""
                            newAddress = ""
                            showAddSheet = false
                            Task { await pingOne(item) }
                        }
                        .disabled(newAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .onAppear {
            loadServers()
            Task { await pingAll() }
        }
    }

    private func quickJoin(_ server: PinnedServer) {
        CryoxideHaptics.tap()
        dismiss()
        LauncherOverlay.start(joinServer: server.address)
    }

    private func loadServers() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([PinnedServer].self, from: data) {
            servers = decoded
        } else {
            servers = [
                PinnedServer(name: "Hypixel", address: "mc.hypixel.net"),
                PinnedServer(name: "2b2t", address: "2b2t.org"),
            ]
        }
    }

    private func saveServers() {
        if let data = try? JSONEncoder().encode(servers) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    private func pingAll() async {
        for s in servers {
            await pingOne(s)
        }
    }

    @MainActor
    private func pingOne(_ server: PinnedServer) async {
        guard let encoded = server.address.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://api.mcsrvstat.us/3/\(encoded)") else { return }
        let t0 = Date()
        do {
            var req = URLRequest(url: url)
            req.setValue("CryoxideMC-iOS (froststudios.org)", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: req)
            let ms = max(1, Int(Date().timeIntervalSince(t0) * 1000))
            let resp = try JSONDecoder().decode(ServerStatusResp.self, from: data)
            let pText = resp.online
                ? "\(resp.players?.online ?? 0)/\(resp.players?.max ?? 0) online"
                : "Offline"
            let motd = resp.motd?.clean?.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            statuses[server.id] = ServerLiveStatus(online: resp.online, playersText: pText, motd: motd, pingMs: ms)
        } catch {
            statuses[server.id] = ServerLiveStatus(online: false, playersText: "Unreachable", motd: "", pingMs: 0)
        }
    }
}
