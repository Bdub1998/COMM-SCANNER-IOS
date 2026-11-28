import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject var store: ScannerStore
    @EnvironmentObject var audioManager: AudioPlayerManager
    @EnvironmentObject var webBridge: WebSessionBridge

    @State private var showLoginSheet = false
    @State private var selectedCallForDetail: ScannerCall?

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Color(red: 0.05, green: 0.06, blue: 0.08)
                    .ignoresSafeArea()

                // Hidden 1x1 WebView keeps the saved session active in the background when the Login sheet is closed
                if !showLoginSheet {
                    BridgeWebViewRepresentable(webView: webBridge.webView)
                        .frame(width: 1, height: 1)
                        .opacity(0.01)
                        .allowsHitTesting(false)
                }

                ScrollView {
                    VStack(spacing: 14) {
                        liveHeroCard
                        filterDashboardCard
                        callFeedSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 96)
                }

                LivePlayerBar(onTapCurrent: {
                    if let current = audioManager.currentCall {
                        selectedCallForDetail = current
                    }
                })
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 8) {
                        AppLogoBadge(size: 26)
                        Text("Comm Scanner")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.white)
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showLoginSheet = true
                    } label: {
                        Image(systemName: store.isLoggedIn ? "person.crop.circle.badge.checkmark" : "person.crop.circle")
                            .foregroundStyle(store.isLoggedIn ? .green : .orange)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        webBridge.loadFeed()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .searchable(text: $store.searchText, prompt: "Search agency, road, or transcript")
            .onAppear {
                webBridge.warmSessionAndLoadFeed()
            }
            .sheet(isPresented: $showLoginSheet) {
                LoginWebSheet()
                    .environmentObject(webBridge)
                    .environmentObject(store)
            }
            .sheet(item: $selectedCallForDetail) { call in
                CallDetailSheet(call: call)
                    .environmentObject(audioManager)
            }
        }
    }

    private var liveHeroCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                AppLogoBadge(size: 46)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(audioManager.isLiveMonitoring ? Color.green : Color.gray.opacity(0.6))
                            .frame(width: 8, height: 8)
                        Text(audioManager.isLiveMonitoring ? "LIVE BACKGROUND AUDIO" : "STANDBY")
                            .font(.caption2.weight(.heavy))
                            .tracking(0.8)
                            .foregroundStyle(audioManager.isLiveMonitoring ? .green : .secondary)
                    }
                    Text(audioManager.currentCall?.displayAgency ?? "Covington & Coffee Dispatch")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(audioManager.statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    audioManager.setLiveMonitoring(!audioManager.isLiveMonitoring)
                } label: {
                    Text(audioManager.isLiveMonitoring ? "Stop" : "Go Live")
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(audioManager.isLiveMonitoring ? Color.red.opacity(0.9) : Color.green)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(red: 0.10, green: 0.11, blue: 0.15))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(audioManager.isLiveMonitoring ? Color.green.opacity(0.45) : Color.white.opacity(0.08), lineWidth: 1)
                )
        )
    }

    private var filterDashboardCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("County", selection: $store.selectedCounty) {
                ForEach(CountyFilter.allCases) { county in
                    Text(county.rawValue).tag(county)
                }
            }
            .pickerStyle(.segmented)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AgencyFilter.allCases) { agency in
                        let selected = store.selectedAgency == agency
                        Button {
                            store.selectedAgency = agency
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: agency.symbolName)
                                    .font(.caption2)
                                Text(agency.rawValue)
                                    .font(.caption.weight(.semibold))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(selected ? agency.accentColor : Color.white.opacity(0.07))
                            .foregroundStyle(selected ? .white : .secondary)
                            .clipShape(Capsule())
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(red: 0.09, green: 0.10, blue: 0.13))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.06), lineWidth: 1)
                )
        )
    }

    private var callFeedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Recent Calls")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(store.filteredCalls.count) calls")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)

            if store.filteredCalls.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: store.isLoggedIn ? "antenna.radiowaves.left.and.right" : "person.crop.circle.badge.exclamationmark")
                        .font(.system(size: 34))
                        .foregroundStyle(.secondary)
                    Text(store.calls.isEmpty
                         ? (store.isLoggedIn ? "Loading your live feed..." : "Sign in once to connect your feed")
                         : "No calls match your filters")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text(store.calls.isEmpty
                         ? (store.isLoggedIn
                            ? "Your login is saved. Pull down or tap Reload if calls don't appear in a few seconds."
                            : "Tap below to sign in to your account once—Comm Scanner will remember your session next time.")
                         : "Switch County or Agency back to All to see more calls.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                    if store.calls.isEmpty && !store.isLoggedIn {
                        Button("Sign In") {
                            showLoginSheet = true
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(red: 0.09, green: 0.10, blue: 0.13))
                )
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(store.filteredCalls) { call in
                        CallCardView(
                            call: call,
                            isCurrentlyPlaying: audioManager.currentCall?.id == call.id && audioManager.isPlaying,
                            onPlay: { audioManager.playOnDemand(call) },
                            onOpenTranscript: { selectedCallForDetail = call }
                        )
                    }
                }
            }
        }
    }
}

struct AppLogoBadge: View {
    let size: CGFloat

    var body: some View {
        Group {
            if let img = UIImage(named: "AppLogo") {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                AsyncImage(url: URL(string: "https://andalusiascanner.com/logo.png")) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        ZStack {
                            Color.orange.opacity(0.2)
                            Image(systemName: "dot.radiowaves.left.and.right")
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .stroke(Color.white.opacity(0.15), lineWidth: 0.8)
        )
    }
}

private struct CallCardView: View {
    let call: ScannerCall
    let isCurrentlyPlaying: Bool
    let onPlay: () -> Void
    let onOpenTranscript: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: call.agencyCategory.symbolName)
                        .font(.caption2)
                    Text(call.displayAgency)
                        .font(.caption.weight(.bold))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(call.agencyCategory.accentColor.opacity(0.2))
                .foregroundStyle(call.agencyCategory.accentColor)
                .clipShape(Capsule())

                if !call.county.isEmpty {
                    Text(call.county)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(call.formattedTime)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Text(call.displaySummary)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)

            if !call.transcript.isEmpty {
                Text(call.transcript)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            HStack(spacing: 12) {
                Button(action: onPlay) {
                    Label(isCurrentlyPlaying ? "Playing" : "Replay", systemImage: isCurrentlyPlaying ? "waveform" : "play.fill")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(isCurrentlyPlaying ? Color.green.opacity(0.22) : Color.blue.opacity(0.22))
                        .foregroundStyle(isCurrentlyPlaying ? .green : .blue)
                        .clipShape(Capsule())
                }

                Button(action: onOpenTranscript) {
                    Label("Transcript", systemImage: "text.alignleft")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }
            .padding(.top, 2)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(red: 0.10, green: 0.11, blue: 0.14))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(isCurrentlyPlaying ? Color.green.opacity(0.5) : Color.white.opacity(0.06), lineWidth: 1)
                )
        )
    }
}
