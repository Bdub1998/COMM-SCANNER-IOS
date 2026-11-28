import SwiftUI

struct LivePlayerBar: View {
    @EnvironmentObject var audioManager: AudioPlayerManager
    let onTapCurrent: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            AppLogoBadge(size: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text(audioManager.currentCall?.displayAgency ?? "Comm Scanner")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                Text(audioManager.currentCall?.displaySummary ?? "Ready for live traffic")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onTapCurrent)

            Spacer()

            Button {
                if audioManager.isPlaying {
                    audioManager.pausePlayback()
                } else {
                    audioManager.resumeOrStartLive()
                }
            } label: {
                Image(systemName: audioManager.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(.white)
            }

            Button {
                audioManager.playNextInQueue()
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(audioManager.queueCount > 0 ? .white : .secondary)
            }
            .disabled(audioManager.queueCount == 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )
        )
        .shadow(color: .black.opacity(0.45), radius: 12, y: 4)
    }
}
