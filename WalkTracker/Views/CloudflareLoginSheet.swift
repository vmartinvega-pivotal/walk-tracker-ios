import SwiftUI
import WebKit

struct CloudflareLoginSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onAuthenticated: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "envelope.badge.shield.half.filled")
                        .foregroundStyle(.orange)
                    Text("Introduce tu Gmail y el código de 6 dígitos que envía Cloudflare Access.")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemBackground))

                CloudflareWebView(
                    urlString: APIClient.shared.baseURLString,
                    onCookieCaptured: { cookieValue in
                        APIClient.shared.saveCloudflareCookie(cookieValue)
                        onAuthenticated()
                        dismiss()
                    }
                )
            }
            .navigationTitle("Acceso Cloudflare")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
    }
}

private struct CloudflareWebView: UIViewRepresentable {
    let urlString: String
    let onCookieCaptured: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCookieCaptured: onCookieCaptured)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        if let url = URL(string: urlString) {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onCookieCaptured: (String) -> Void
        private var captured = false

        init(onCookieCaptured: @escaping (String) -> Void) {
            self.onCookieCaptured = onCookieCaptured
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !captured else { return }
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                if let cfCookie = cookies.first(where: { $0.name == "CF_Authorization" && !$0.value.isEmpty }) {
                    self.captured = true
                    DispatchQueue.main.async {
                        self.onCookieCaptured(cfCookie.value)
                    }
                }
            }
        }
    }
}
