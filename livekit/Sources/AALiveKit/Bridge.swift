import Foundation
import LiveKit

/// ObjC facade over a LiveKit room, standing in for Agora (see LiveKitVoice.x).
/// Events are delivered on the main queue as (name, info).
@objc(AALiveKitBridge)
public final class AALiveKitBridge: NSObject, RoomDelegate, @unchecked Sendable {
    @objc public static let shared = AALiveKitBridge()

    @objc public var onEvent: ((String, [String: Any]) -> Void)?
    @objc public var onLog: ((String) -> Void)?

    private var room: Room?
    private var wantMic = false
    private var allRemoteMuted = false
    private var mutedIdentities = Set<String>()
    private var generation = 0
    private var url = ""
    private var token = ""
    private var tokenRenewed = false  // the app sent a newer token (renewToken:) since connecting
    private var retries = 0

    private func emit(_ name: String, _ info: [String: Any] = [:]) {
        let cb = onEvent
        DispatchQueue.main.async { cb?(name, info) }
    }

    private func log(_ s: String) {
        let cb = onLog
        DispatchQueue.main.async { cb?(s) }
    }

    @objc public var isConnected: Bool { room?.connectionState == .connected }

    @objc public func connect(url: String, token: String) {
        generation += 1
        self.url = url
        self.token = token
        tokenRenewed = false
        retries = 0
        open(url: url, token: token, gen: generation)
    }

    /// The app got a fresh token for the call (Agora renewToken:). LiveKit only needs one to connect,
    /// so keep it for the next reconnect.
    @objc public func updateToken(_ token: String) {
        self.token = token
        tokenRenewed = true
    }

    private func open(url: String, token: String, gen: Int) {
        let old = room
        let r = Room(delegate: self)
        room = r
        Task {
            if let old { await old.disconnect() }
            let started = Date()
            do {
                try await r.connect(url: url, token: token, connectOptions: ConnectOptions(autoSubscribe: true))
                guard gen == self.generation else { await r.disconnect(); return }
                self.retries = 0
                let ms = Int(Date().timeIntervalSince(started) * 1000)
                let identity = r.localParticipant.identity?.stringValue ?? ""
                let canPublish = r.localParticipant.permissions.canPublish
                self.log("LK connected in \(ms) ms as \(identity) room=\(r.name ?? "?") canPublish=\(canPublish) remotes=\(r.remoteParticipants.count)")
                self.emit("joined", ["identity": identity, "ms": ms])
                for p in r.remoteParticipants.values {
                    self.emit("userJoined", ["identity": p.identity?.stringValue ?? ""])
                }
                await self.applyMic()
                await self.applyRemoteMutes()
            } catch {
                guard gen == self.generation else { return }
                self.log("LK connect failed: \(error)")
                if self.retries > 0 {
                    // a reconnect after a dropped call failed: try again or give up
                    self.reconnect(after: r, error: error as? LiveKitError)
                } else {
                    self.emit("error", ["message": "\(error)"])
                }
            }
        }
    }

    /// Agora keeps retrying when a call drops; LiveKit gives up, so reconnect here with the newest
    /// token (the server refreshes it, and it carries the current speaker permission).
    private func reconnect(after dead: Room, error: LiveKitError?) {
        let fatal: [LiveKitErrorType] = [.duplicateIdentity, .participantRemoved, .roomDeleted, .cancelled]
        if let type = error?.type, fatal.contains(type) {
            log("LK call ended by the server (\(type)), not reconnecting")
            emit("disconnected", ["error": "\(type)"])
            return
        }
        guard retries < 4 else {
            log("LK reconnect gave up")
            emit("disconnected", ["error": error.map { "\($0)" } ?? ""])
            return
        }
        retries += 1
        let attempt = retries
        let gen = generation
        let token = tokenRenewed ? self.token : (dead.token ?? self.token)
        Task {
            try? await Task.sleep(nanoseconds: UInt64(attempt) * 1_000_000_000)
            guard gen == self.generation, self.room === dead else { return }
            self.log("LK reconnecting (attempt \(attempt))")
            self.open(url: self.url, token: token, gen: gen)
        }
    }

    @objc public func disconnect() {
        generation += 1
        retries = 0
        let r = room
        room = nil
        Task { await r?.disconnect() }
    }

    @objc public func setMicrophoneEnabled(_ enabled: Bool) {
        wantMic = enabled
        Task { await applyMic() }
    }

    private func applyMic() async {
        guard let r = room, r.connectionState == .connected else { return }
        let can = r.localParticipant.permissions.canPublish
        let on = wantMic && can
        do {
            try await r.localParticipant.setMicrophone(enabled: on)
            log("LK microphone \(on ? "on" : "off") (wanted \(wantMic), canPublish \(can))")
        } catch {
            log("LK microphone \(on) failed: \(error)")
        }
    }

    @objc public func setRemote(identity: String, muted: Bool) {
        if muted { mutedIdentities.insert(identity) } else { mutedIdentities.remove(identity) }
        Task { await applyRemoteMutes() }
    }

    @objc public func setAllRemoteMuted(_ muted: Bool) {
        allRemoteMuted = muted
        Task { await applyRemoteMutes() }
    }

    private func applyRemoteMutes() async {
        guard let r = room else { return }
        for p in r.remoteParticipants.values {
            let id = p.identity?.stringValue ?? ""
            let mute = allRemoteMuted || mutedIdentities.contains(id)
            for pub in p.audioTracks {
                guard let rp = pub as? RemoteTrackPublication else { continue }
                if rp.isEnabled == !mute { continue }
                try? await rp.set(enabled: !mute)
            }
        }
    }

    /// identity -> audio level (0...1) for everyone currently speaking, the local user under "".
    @objc public func speakerLevels() -> [String: NSNumber] {
        guard let r = room else { return [:] }
        var out: [String: NSNumber] = [:]
        for p in r.activeSpeakers {
            let key = p is LocalParticipant ? "" : (p.identity?.stringValue ?? "")
            out[key] = NSNumber(value: p.audioLevel)
        }
        return out
    }

    @objc public func stats() -> String {
        guard let r = room else { return "no room" }
        var parts: [String] = []
        for p in r.remoteParticipants.values {
            let tracks = p.audioTracks.map { pub -> String in
                let sub = (pub as? RemoteTrackPublication)?.isSubscribed ?? false
                return "\(pub.isMuted ? "muted" : "live")\(sub ? "+sub" : "")"
            }
            parts.append("\(p.identity?.stringValue ?? "?")[\(tracks.joined(separator: ","))]")
        }
        return "state=\(r.connectionState) remotes=\(r.remoteParticipants.count) \(parts.joined(separator: " ")) mic=\(r.localParticipant.isMicrophoneEnabled())"
    }

    // MARK: RoomDelegate

    public func room(_ room: Room, participantDidConnect participant: RemoteParticipant) {
        guard room === self.room else { return }
        emit("userJoined", ["identity": participant.identity?.stringValue ?? ""])
        Task { await applyRemoteMutes() }
    }

    public func room(_ room: Room, participantDidDisconnect participant: RemoteParticipant) {
        guard room === self.room else { return }
        emit("userLeft", ["identity": participant.identity?.stringValue ?? ""])
    }

    public func room(_ room: Room, participant: RemoteParticipant, didSubscribeTrack publication: RemoteTrackPublication) {
        guard room === self.room else { return }
        log("LK subscribed \(publication.kind) of \(participant.identity?.stringValue ?? "?")")
        emit("remoteAudio", ["identity": participant.identity?.stringValue ?? "", "muted": publication.isMuted])
        Task { await applyRemoteMutes() }
    }

    public func room(_ room: Room, participant: Participant, trackPublication: TrackPublication, didUpdateIsMuted isMuted: Bool) {
        guard room === self.room, trackPublication.kind == .audio, !(participant is LocalParticipant) else { return }
        emit("remoteAudio", ["identity": participant.identity?.stringValue ?? "", "muted": isMuted])
    }

    public func room(_ room: Room, didUpdateConnectionState connectionState: ConnectionState, from oldConnectionState: ConnectionState) {
        guard room === self.room else { return }
        log("LK connection \(oldConnectionState) -> \(connectionState)")
        emit("connection", ["state": "\(connectionState)"])
    }

    public func room(_ room: Room, didStartReconnectWithMode reconnectMode: ReconnectMode) {
        guard room === self.room else { return }
        log("LK reconnecting (\(reconnectMode))")
        emit("interrupted")
    }

    public func room(_ room: Room, didCompleteReconnectWithMode reconnectMode: ReconnectMode) {
        guard room === self.room else { return }
        log("LK reconnected (\(reconnectMode))")
        emit("rejoined")
        Task { await applyMic() }
    }

    public func room(_ room: Room, didDisconnectWithError error: LiveKitError?) {
        guard room === self.room else { return }
        log("LK disconnected \(error.map { "\($0)" } ?? "")")
        emit("interrupted")
        reconnect(after: room, error: error)
    }

    public func room(_ room: Room, participant: LocalParticipant, didUpdatePermissions permissions: ParticipantPermissions) {
        guard room === self.room else { return }
        log("LK permissions canPublish=\(permissions.canPublish)")
        Task { await applyMic() }
    }
}
