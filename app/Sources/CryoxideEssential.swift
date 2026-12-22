// Cryoxide Essential: Essential-style Play With Friends hub for CryoxideMC iOS.
// - Discovers local Minecraft Java LAN worlds automatically via UDP multicast (224.0.2.60:4445)
// - Integrates with CryoxideMC FriendsModel for live online friends & 1-tap Join
// - Generates shareable one-tap `cryoxide://join/<address>` invite links for iMessage/Discord
// - Helps host your singleplayer world over LAN or public tunnel (e4mc / playit)
import Darwin
import Network
import SwiftUI

struct DiscoveredLANWorld: Identifiable, Equatable {
    let id: String
    let motd: String
    let host: String
    let port: Int
    var address: String { "\(host):\(port)" }
}

/// Listens for standard Minecraft Java Edition LAN broadcasts on UDP 224.0.2.60:4445.
@MainActor
final class LANWorldScanner: ObservableObject {
    @Published var worlds: [DiscoveredLANWorld] = []
    private var sock: Int32 = -1
    private var running = false

    func start() {
        guard !running else { return }
        running = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.listenLoop()
        }
    }

    func stop() {
        running = false
        if sock >= 0 {
            close(sock)
            sock = -1
        }
    }

    private func listenLoop() {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return }
        sock = fd

        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(4445).bigEndian
        addr.sin_addr = in_addr(s_addr: INADDR_ANY)

        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else {
            close(fd)
            return
        }

        var mreq = ip_mreq()
        inet_pton(AF_INET, "224.0.2.60", &mreq.imr_multiaddr)
        mreq.imr_interface = in_addr(s_addr: INADDR_ANY)
        setsockopt(fd, IPPROTO_IP, IP_ADD_MEMBERSHIP, &mreq, socklen_t(MemoryLayout<ip_mreq>.size))

        var tv = timeval(tv_sec: 1, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var buf = [UInt8](repeating: 0, count: 1024)
        while running {
            var src = sockaddr_in()
            var srcLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = withUnsafeMutablePointer(to: &src) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    recvfrom(fd, &buf, buf.count, 0, $0, &srcLen)
                }
            }
            guard n > 0 else { continue }
            let text = String(decoding: buf[0..<n], as: UTF8.self)
            var ipBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            inet_ntop(AF_INET, &src.sin_addr, &ipBuf, socklen_t(INET_ADDRSTRLEN))
            let host = String(cString: ipBuf)
            if let parsed = Self.parseBroadcast(text, host: host) {
                Task { @MainActor in
                    if !self.worlds.contains(where: { $0.id == parsed.id }) {
                        self.worlds.append(parsed)
                    }
                }
            }
        }
        close(fd)
    }

    private static func parseBroadcast(_ text: String, host: String) -> DiscoveredLANWorld? {
        guard let mStart = text.range(of: "[MOTD]"),
              let mEnd = text.range(of: "[/MOTD]"),
              let aStart = text.range(of: "[AD]"),
              let aEnd = text.range(of: "[/AD]") else { return nil }
        let motd = String(text[mStart.upperBound..<mEnd.lowerBound])
        let portStr = String(text[aStart.upperBound..<aEnd.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let port = Int(portStr), port > 0 else { return nil }
        return DiscoveredLANWorld(id: "\(host):\(port)", motd: motd, host: host, port: port)
    }
}

enum LocalNetworkInfo {
    /// Returns this device's Wi-Fi IPv4 address (en0) for LAN hosting invites.
    static func wifiIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var cur: UnsafeMutablePointer<ifaddrs>? = first
        while let ptr = cur {
            let iface = ptr.pointee
            if iface.ifa_addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: iface.ifa_name)
                if name == "en0" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(
                        iface.ifa_addr,
                        socklen_t(iface.ifa_addr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        0,
                        NI_NUMERICHOST
                    )
                    return String(cString: hostname)
                }
            }
            cur = iface.ifa_next
        }
        return nil
    }
}

struct EssentialHubView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var friends = FriendsModel.shared
    @StateObject private var lan = LANWorldScanner()
    @State private var hostAddress = ""
    @State private var statusText: String?

    private var inviteLink: String {
        let addr = hostAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !addr.isEmpty else { return "" }
        return "cryoxide://join/\(addr)"
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Brand.orange.opacity(0.18))
                            .frame(width: 48, height: 48)
                        Image(systemName: "person.2.wave.2.fill")
                            .font(.title2)
                            .foregroundStyle(Brand.orange)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Cryoxide Essential")
                            .font(.headline)
                        Text("Host worlds, auto-join nearby Java LAN games, and send one-tap cryoxide:// invite links to friends.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Nearby Java LAN Worlds (\(lan.worlds.count))") {
                if lan.worlds.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Scanning Wi-Fi for PC / Mac / iOS Java LAN worlds…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(lan.worlds) { world in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(world.motd).font(.subheadline.weight(.semibold))
                                Text(world.address).font(.caption2.monospaced()).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Join") {
                                CryoxideHaptics.tap()
                                dismiss()
                                LauncherOverlay.start(joinServer: world.address)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.green)
                            .controlSize(.small)
                        }
                    }
                }
            }

            Section("Online Friends (\(friends.friends.filter(\.online).count))") {
                let online = friends.friends.filter(\.online)
                if online.isEmpty {
                    Text("No friends online right now. Add friends in the Friends tab to join their worlds in one tap.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(online) { f in
                        HStack {
                            PlayerAvatarView(identifier: f.uuid, size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.name).font(.subheadline.weight(.semibold))
                                Text(f.isJoinable ? "Playing on \(f.server ?? "")" : "Online")
                                    .font(.caption2)
                                    .foregroundStyle(f.isJoinable ? .green : .secondary)
                            }
                            Spacer()
                            if f.isJoinable, let srv = f.server {
                                Button("Join") {
                                    CryoxideHaptics.tap()
                                    dismiss()
                                    LauncherOverlay.start(joinServer: srv)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(Brand.orange)
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }

            Section("Host & Send Invite Link") {
                TextField("Your LAN IP:port or server address", text: $hostAddress)
                    .font(.subheadline.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                if !inviteLink.isEmpty {
                    HStack {
                        Button {
                            UIPasteboard.general.string = inviteLink
                            CryoxideHaptics.tap()
                            statusText = "Copied \(inviteLink)"
                        } label: {
                            Label("Copy Invite Link", systemImage: "link")
                        }
                        .buttonStyle(.bordered)
                        .tint(.cyan)

                        ShareLink(item: inviteLink) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Brand.orange)
                    }
                }

                Text("Open your singleplayer world → Pause → Open to LAN, then enter the port shown above (or paste your e4mc/server address) to share a 1-tap join link.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let statusText {
                    Text(statusText).font(.caption).foregroundStyle(.green)
                }
            }
        }
        .navigationTitle("Cryoxide Essential")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            lan.start()
            if hostAddress.isEmpty, let ip = LocalNetworkInfo.wifiIPv4() {
                hostAddress = "\(ip):25565"
            }
            Task { await friends.refresh(silent: true) }
        }
        .onDisappear {
            lan.stop()
        }
    }
}
