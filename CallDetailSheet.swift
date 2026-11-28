import SwiftUI

struct CallDetailSheet: View {
    @EnvironmentObject var audioManager: AudioPlayerManager
    @Environment(\.dismiss) var dismiss
    let call: ScannerCall

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        HStack(spacing: 6) {
                            Image(systemName: call.agencyCategory.symbolName)
                                .font(.caption)
                            Text(call.displayAgency)
                                .font(.subheadline.bold())
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(call.agencyCategory.accentColor.opacity(0.2))
                        .foregroundStyle(call.agencyCategory.accentColor)
                        .clipShape(Capsule())

                        Spacer()

                        Text(call.formattedTime)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Text(call.displaySummary)
                        .font(.title3.bold())

                    Button {
                        audioManager.playOnDemand(call)
                    } label: {
                        Label("Play Call Audio", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Full Transcript")
                            .font(.headline)
                        Text(call.transcript.isEmpty ? "No transcript available for this call." : call.transcript)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(red: 0.11, green: 0.12, blue: 0.15))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .padding()
            }
            .navigationTitle("Call Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
