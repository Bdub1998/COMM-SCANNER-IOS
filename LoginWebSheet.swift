import SwiftUI
import UIKit
import WebKit

struct LoginWebSheet: View {
    @EnvironmentObject var webBridge: WebSessionBridge
    @EnvironmentObject var store: ScannerStore
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    Text("Sign in once—Comm Scanner saves your session automatically.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color(white: 0.12))

                BridgeWebViewRepresentable(webView: webBridge.webView)
            }
            .navigationTitle("Comm Scanner Login")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Calls Feed") {
                        webBridge.loadFeed()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        webBridge.syncCookies()
                        dismiss()
                    }
                    .bold()
                }
            }
        }
    }
}

struct BridgeWebViewRepresentable: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> UIView {
        let container = UIView(frame: .zero)
        container.backgroundColor = .black
        attach(webView, to: container)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if webView.superview !== uiView {
            attach(webView, to: uiView)
        }
    }

    private func attach(_ webView: WKWebView, to container: UIView) {
        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }
}
