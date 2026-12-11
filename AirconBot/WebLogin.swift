import SwiftUI
import WebKit
import AppKit

/// The HKUST aircon website. Signing in there gives a login token, which the
/// site keeps in the page's local storage under "ggt_student".
enum AirconSite {
    static let home = URL(string: "https://w5.ab.ust.hk/njggt/app/home")!
    static let host = "w5.ab.ust.hk"
    static let readTokenJS =
        "(function(){try{var s=localStorage.getItem('ggt_student');return s?(JSON.parse(s).token||''):''}catch(e){return ''}})()"
    static let clearTokenJS =
        "(function(){try{localStorage.removeItem('ggt_student')}catch(e){};return 'ok'})()"

    /// A web view that keeps its cookies between launches, so HKUST single
    /// sign on can log you back in without asking again.
    @MainActor
    static func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        return WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 700), configuration: config)
    }

    /// Reads the token the page holds, or nil.
    @MainActor
    static func token(in webView: WKWebView) async -> String? {
        guard webView.url?.host == host else { return nil }
        let value = try? await webView.evaluateJavaScript(readTokenJS)
        guard let t = value as? String, !t.isEmpty else { return nil }
        return t
    }
}

/// Logs in again without showing anything. It opens the aircon website in a
/// hidden web view and lets HKUST single sign on sign you in with the cookies
/// saved when you last signed in through the app.
@MainActor
final class SilentLogin {
    static let shared = SilentLogin()

    private var webView: WKWebView?
    private var window: NSWindow?
    private var running = false

    func refresh() async -> String? {
        guard !running else { return nil }
        running = true
        defer {
            running = false
            cleanup()
        }

        let wv = AirconSite.makeWebView()
        // A web view needs a window to run its page normally. This one is never shown.
        let win = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 900, height: 700),
                           styleMask: [.borderless], backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        win.contentView = wv
        webView = wv
        window = win

        // First try: the page may already hold a working token.
        wv.load(URLRequest(url: AirconSite.home))
        if let t = await waitForWorkingToken(in: wv, seconds: 15) { return t }

        // Second try: forget the old token so the site signs in again.
        if wv.url?.host == AirconSite.host {
            _ = try? await wv.evaluateJavaScript(AirconSite.clearTokenJS)
        }
        wv.load(URLRequest(url: AirconSite.home))
        return await waitForWorkingToken(in: wv, seconds: 35)
    }

    private func waitForWorkingToken(in wv: WKWebView, seconds: Double) async -> String? {
        // Only a token the server says is invalid is skipped. A server hiccup
        // (a 500 error or a broken reply) doesn't mean the token is bad.
        var rejected = Set<String>()
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if wv.isLoading { continue }
            guard let t = await AirconSite.token(in: wv), !rejected.contains(t) else { continue }
            do {
                _ = try await AirconAPI(token: t).read()
                return t
            } catch APIError.invalidToken(_) {
                rejected.insert(t)
            } catch {
                continue
            }
        }
        return nil
    }

    private func cleanup() {
        webView?.stopLoading()
        window?.contentView = nil
        webView = nil
        window = nil
    }
}

// MARK: Sign-in window

/// Shows the real HKUST sign-in pages. You type your password into HKUST's
/// own pages. AirconBot never sees or stores it, only the token the aircon
/// site gives afterwards.
@MainActor
final class SignInModel: ObservableObject {
    let webView = AirconSite.makeWebView()
    @Published var host = ""
    @Published var message = "Sign in with your HKUST account."
    @Published var done = false
    private var poll: Task<Void, Never>?

    func start(engine: AutomationEngine) {
        done = false
        message = "Sign in with your HKUST account."
        webView.load(URLRequest(url: AirconSite.home))
        poll?.cancel()
        poll = Task { [weak self] in
            var tried = Set<String>()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self = self else { return }
                self.host = self.webView.url?.host ?? ""
                if self.webView.isLoading { continue }
                guard let t = await AirconSite.token(in: self.webView), !tried.contains(t) else { continue }
                tried.insert(t)
                if (try? await AirconAPI(token: t).read()) != nil {
                    engine.signedIn(with: t)
                    self.done = true
                    self.message = "Signed in. You can close this window."
                    return
                }
            }
        }
    }

    /// For when the page shows an old login that no longer works.
    func signInAgain(engine: AutomationEngine) {
        Task {
            if webView.url?.host == AirconSite.host {
                _ = try? await webView.evaluateJavaScript(AirconSite.clearTokenJS)
            }
            start(engine: engine)
        }
    }

    func stop() {
        poll?.cancel()
    }
}

struct WebViewHost: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

struct SignInView: View {
    @EnvironmentObject var engine: AutomationEngine
    @StateObject private var model = SignInModel()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: model.done ? "checkmark.seal.fill" : "lock.fill")
                    .foregroundStyle(model.done ? .green : .secondary)
                Text(model.host.isEmpty ? "Loading…" : model.host)
                    .font(.callout.monospaced())
                    .foregroundStyle(.secondary)
                Spacer()
                Text(model.message).font(.callout)
                Button("Start Again") { model.signInAgain(engine: engine) }
            }
            .padding(10)
            Divider()
            WebViewHost(webView: model.webView)
        }
        .frame(minWidth: 560, minHeight: 680)
        .onAppear { model.start(engine: engine) }
        .onDisappear { model.stop() }
    }
}
