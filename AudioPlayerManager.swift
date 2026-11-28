import Foundation
import AVFoundation
import MediaPlayer
import UIKit
import Combine

@MainActor
final class AudioPlayerManager: ObservableObject {
    @Published private(set) var currentCall: ScannerCall?
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var isLiveMonitoring: Bool = false
    @Published private(set) var queueCount: Int = 0
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var statusMessage: String = "Standby · Tap Go Live for background audio"

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var queue: [ScannerCall] = []
    private var keepAlivePlayer: AVAudioPlayer?
    private var cachedArtwork: MPMediaItemArtwork?

    init() {
        configureRemoteCommands()
        observeAudioNotifications()
        loadArtwork()
    }

    deinit {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
    }

    private func loadArtwork() {
        if let bundled = UIImage(named: "AppLogo") {
            cachedArtwork = MPMediaItemArtwork(boundsSize: bundled.size) { _ in bundled }
            return
        }
        guard let url = URL(string: "https://andalusiascanner.com/logo.png") else { return }
        Task {
            if let (data, _) = try? await URLSession.shared.data(from: url),
               let img = UIImage(data: data) {
                self.cachedArtwork = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            }
        }
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(
                .playback,
                mode: .spokenAudio,
                options: [.allowBluetooth, .allowBluetoothA2DP, .allowAirPlay]
            )
            try session.setActive(true)
        } catch {
            statusMessage = "Audio session error: \(error.localizedDescription)"
        }
    }

    private func configureRemoteCommands() {
        let commandCenter = MPRemoteCommandCenter.shared()

        commandCenter.playCommand.isEnabled = true
        commandCenter.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resumeOrStartLive() }
            return .success
        }

        commandCenter.pauseCommand.isEnabled = true
        commandCenter.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pausePlayback() }
            return .success
        }

        commandCenter.togglePlayPauseCommand.isEnabled = true
        commandCenter.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.isPlaying { self.pausePlayback() } else { self.resumeOrStartLive() }
            }
            return .success
        }

        commandCenter.nextTrackCommand.isEnabled = true
        commandCenter.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playNextInQueue() }
            return .success
        }
    }

    private func observeAudioNotifications() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let info = notification.userInfo,
                  let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }

            Task { @MainActor in
                switch type {
                case .began:
                    self.player?.pause()
                    self.isPlaying = false
                case .ended:
                    let optionsValue = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                    let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
                    if options.contains(.shouldResume) || self.isLiveMonitoring {
                        try? AVAudioSession.sharedInstance().setActive(true)
                        if self.isLiveMonitoring { self.startSilentKeepAlive() }
                        if self.currentCall != nil {
                            self.player?.play()
                            self.isPlaying = true
                        }
                    }
                @unknown default:
                    break
                }
            }
        }
    }

    // MARK: - Live Background Monitoring

    func setLiveMonitoring(_ enabled: Bool) {
        isLiveMonitoring = enabled
        if enabled {
            configureAudioSession()
            startSilentKeepAlive()
            statusMessage = currentCall == nil ? "Monitoring live traffic · Lock Screen ready" : "Playing live call"
            updateNowPlayingInfo(
                title: currentCall?.displaySummary ?? "Monitoring Live Radio Traffic",
                artist: currentCall?.displayAgency ?? "Comm Scanner",
                isPlaying: true
            )
            if currentCall == nil, !queue.isEmpty {
                playNextInQueue()
            }
        } else {
            stopSilentKeepAlive()
            player?.pause()
            isPlaying = false
            statusMessage = "Standby · Tap Go Live for background audio"
            updateNowPlayingInfo(
                title: currentCall?.displaySummary ?? "Scanner Paused",
                artist: currentCall?.displayAgency ?? "Comm Scanner",
                isPlaying: false
            )
        }
    }

    private func startSilentKeepAlive() {
        if let existing = keepAlivePlayer, existing.isPlaying { return }
        do {
            let wavData = Self.makeSilentWavData(durationSeconds: 1, sampleRate: 8000)
            let kp = try AVAudioPlayer(data: wavData, fileTypeHint: AVFileType.wav.rawValue)
            kp.numberOfLoops = -1
            kp.volume = 0.0
            kp.prepareToPlay()
            kp.play()
            keepAlivePlayer = kp
        } catch {
            statusMessage = "Keep-alive warning: \(error.localizedDescription)"
        }
    }

    private func stopSilentKeepAlive() {
        keepAlivePlayer?.stop()
        keepAlivePlayer = nil
    }

    private static func makeSilentWavData(durationSeconds: Int, sampleRate: UInt32) -> Data {
        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let byteRate = sampleRate * UInt32(numChannels) * UInt32(bitsPerSample / 8)
        let blockAlign = numChannels * (bitsPerSample / 8)
        let dataSize = byteRate * UInt32(durationSeconds)
        let chunkSize = 36 + dataSize

        var data = Data()
        data.append(contentsOf: "RIFF".utf8)
        data.append(littleEndian: chunkSize)
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8)
        data.append(littleEndian: UInt32(16))
        data.append(littleEndian: UInt16(1))
        data.append(littleEndian: numChannels)
        data.append(littleEndian: sampleRate)
        data.append(littleEndian: byteRate)
        data.append(littleEndian: blockAlign)
        data.append(littleEndian: bitsPerSample)
        data.append(contentsOf: "data".utf8)
        data.append(littleEndian: dataSize)
        data.append(Data(count: Int(dataSize)))
        return data
    }

    // MARK: - Queue & Playback

    func enqueueLiveCall(_ call: ScannerCall) {
        guard isLiveMonitoring else { return }
        if currentCall?.id == call.id || queue.contains(where: { $0.id == call.id }) { return }
        queue.append(call)
        queueCount = queue.count
        if !isPlaying { playNextInQueue() }
    }

    func playOnDemand(_ call: ScannerCall) {
        configureAudioSession()
        startPlayback(of: call)
    }

    func playNextInQueue() {
        guard !queue.isEmpty else {
            isPlaying = false
            currentCall = nil
            currentTime = 0
            duration = 0
            queueCount = 0
            if isLiveMonitoring {
                statusMessage = "Listening for next radio call..."
                updateNowPlayingInfo(
                    title: "Waiting for next call...",
                    artist: "Comm Scanner",
                    isPlaying: true
                )
            }
            return
        }
        let next = queue.removeFirst()
        queueCount = queue.count
        startPlayback(of: next)
    }

    func pausePlayback() {
        player?.pause()
        isPlaying = false
        updateNowPlayingInfo(
            title: currentCall?.displaySummary ?? "Scanner Paused",
            artist: currentCall?.displayAgency ?? "Comm Scanner",
            isPlaying: false
        )
    }

    func resumeOrStartLive() {
        configureAudioSession()
        if currentCall != nil, let player {
            player.play()
            isPlaying = true
            updateNowPlayingInfo(
                title: currentCall?.displaySummary ?? "Live Call",
                artist: currentCall?.displayAgency ?? "Comm Scanner",
                isPlaying: true
            )
        } else {
            setLiveMonitoring(true)
        }
    }

    private func startPlayback(of call: ScannerCall) {
        cleanupCurrentPlayer()

        let cookies = HTTPCookieStorage.shared.cookies(for: call.audioURL) ?? HTTPCookieStorage.shared.cookies ?? []
        let asset = AVURLAsset(url: call.audioURL, options: [AVURLAssetHTTPCookiesKey: cookies])
        let item = AVPlayerItem(asset: asset)
        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.automaticallyWaitsToMinimizeStalling = false

        self.player = newPlayer
        self.currentCall = call
        self.isPlaying = true
        self.currentTime = 0
        self.duration = call.duration ?? 0
        self.statusMessage = "Playing · \(call.displayAgency)"

        updateNowPlayingInfo(
            title: call.displaySummary,
            artist: call.displayAgency,
            isPlaying: true
        )

        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                self.currentTime = time.seconds.isFinite ? time.seconds : 0
                if let dur = self.player?.currentItem?.duration.seconds, dur.isFinite, dur > 0 {
                    self.duration = dur
                }
                self.updateNowPlayingElapsedTime()
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.playNextInQueue() }
        }

        newPlayer.play()
    }

    private func cleanupCurrentPlayer() {
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        player?.pause()
        player = nil
    }

    // MARK: - Lock Screen / Control Center Metadata

    private func updateNowPlayingInfo(title: String, artist: String, isPlaying: Bool) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: artist,
            MPMediaItemPropertyAlbumTitle: "Comm Scanner · Live",
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime
        ]
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        if let cachedArtwork {
            info[MPMediaItemPropertyArtwork] = cachedArtwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func updateNowPlayingElapsedTime() {
        guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

private extension Data {
    mutating func append<T: FixedWidthInteger>(littleEndian value: T) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
