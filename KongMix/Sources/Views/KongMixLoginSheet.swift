import SwiftUI
import WebKit

struct KongMixLoginSheet: View {
    @ObservedObject var auth: KongMixAuthService
    @ObservedObject var mixer: KongMixController
    @Environment(\.dismiss) private var dismiss

    @State private var isLoadingPage = true
    @State private var currentHost = "accounts.google.com"
    @State private var checkingLogin = false

    private let bgDark = Color(red: 11/255, green: 12/255, blue: 16/255)
    private let bgCard = Color(red: 22/255, green: 24/255, blue: 30/255)
    private let border = Color(red: 46/255, green: 49/255, blue: 62/255)
    private let cyanA = Color(red: 0/255, green: 212/255, blue: 255/255)
    private let emerald = Color(red: 52/255, green: 211/255, blue: 153/255)
    private let textMuted = Color(red: 154/255, green: 158/255, blue: 172/255)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button("ปิด") { dismiss() }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(textMuted)

                Spacer()

                VStack(spacing: 1) {
                    Text("เชื่อมต่อบัญชี Google / YouTube")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                    Text(currentHost)
                        .font(.system(size: 10.5))
                        .foregroundColor(textMuted)
                }

                Spacer()

                Button {
                    Task {
                        checkingLogin = true
                        await auth.refreshAuthState()
                        checkingLogin = false
                        if auth.isSignedIn {
                            mixer.showToast("เชื่อมต่อบัญชี YouTube สำเร็จ!")
                            dismiss()
                        } else {
                            mixer.showToast("กรุณาล็อกอินให้เสร็จจนเข้าหน้า YouTube")
                        }
                    }
                } label: {
                    if checkingLogin {
                        ProgressView().tint(emerald).scaleEffect(0.8)
                    } else {
                        Text("เสร็จสิ้น")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundColor(emerald)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(bgCard)
            .overlay(alignment: .bottom) { Rectangle().fill(border).frame(height: 0.7) }

            if isLoadingPage {
                ProgressView().progressViewStyle(.linear).tint(cyanA)
            }

            KongMixLoginWebView(
                isLoading: $isLoadingPage,
                currentHost: $currentHost,
                onLoginDetected: {
                    Task {
                        await auth.refreshAuthState()
                        if auth.isSignedIn {
                            mixer.showToast("เชื่อมต่อบัญชี YouTube เรียบร้อย!")
                            dismiss()
                        }
                    }
                }
            )
            .ignoresSafeArea(edges: .bottom)
        }
        .background(bgDark.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}

private struct KongMixLoginWebView: UIViewRepresentable {
    @Binding var isLoading: Bool
    @Binding var currentHost: String
    let onLoginDetected: () -> Void

    private static let loginURL = URL(
        string: "https://accounts.google.com/ServiceLogin?service=youtube&uilel=3&passive=true&continue=https%3A%2F%2Fm.youtube.com%2F&hl=th"
    )!
    private static let safariUA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1"

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        let wv = WKWebView(frame: .zero, configuration: config)
        wv.customUserAgent = Self.safariUA
        wv.navigationDelegate = context.coordinator
        wv.uiDelegate = context.coordinator
        wv.allowsBackForwardNavigationGestures = true
        wv.load(URLRequest(url: Self.loginURL))
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let parent: KongMixLoginWebView
        private var notified = false

        init(parent: KongMixLoginWebView) { self.parent = parent }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.parent.isLoading = true
                if let h = webView.url?.host { self.parent.currentHost = h }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let host = webView.url?.host?.lowercased() ?? ""
            DispatchQueue.main.async {
                self.parent.isLoading = false
                if !host.isEmpty { self.parent.currentHost = host }
            }
            let isRealYouTubeHome = (host == "m.youtube.com" || host == "www.youtube.com")
            if !notified && isRealYouTubeHome {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self, weak webView] in
                    guard let self, let webView, !self.notified else { return }
                    webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                        guard let self, !self.notified else { return }
                        var ytNames = Set<String>()
                        for c in cookies {
                            let dom = c.domain.lowercased()
                            if (dom == ".youtube.com" || dom == "youtube.com" || dom.hasSuffix(".youtube.com")) &&
                                !dom.hasPrefix("accounts.") && !c.value.isEmpty {
                                ytNames.insert(c.name)
                            }
                        }
                        let hasSapisid = ytNames.contains("SAPISID") || ytNames.contains("__Secure-3PAPISID") || ytNames.contains("__Secure-1PAPISID")
                        let hasSession = ytNames.contains("SID") || ytNames.contains("__Secure-3PSID") || ytNames.contains("__Secure-1PSID") || ytNames.contains("LOGIN_INFO")
                        if hasSapisid && hasSession {
                            self.notified = true
                            DispatchQueue.main.async { self.parent.onLoginDetected() }
                        }
                    }
                }
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            DispatchQueue.main.async { self.parent.isLoading = false }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            DispatchQueue.main.async { self.parent.isLoading = false }
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }
    }
}
