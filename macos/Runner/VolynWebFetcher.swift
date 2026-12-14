import AppKit
import FlutterMacOS
import WebKit

/// Hidden WKWebView fetch that can pass Cloudflare’s JS challenge, then POST the schedule form.
final class VolynWebFetcher: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
  static let channelName = "ua.energy.volyn.lutsk_outages/web_fetch"

  private static let formURL =
    "https://www.energy.volyn.ua/spozhyvacham/perervy-u-elektropostachanni/hrafik-vidkliuchen/"
  private static let postURL =
    "https://www.energy.volyn.ua/spozhyvacham/perervy-u-elektropostachanni/hrafik-vidkliuchen/pagephp.php"

  private var channel: FlutterMethodChannel?
  private var webView: WKWebView?
  private var hostWindow: NSWindow?
  private var pendingResult: FlutterResult?
  private var pollTimer: Timer?
  private var overallTimer: Timer?
  private var phase: Phase = .idle
  private var day = ""
  private var city = "Луцьк"
  private var street = ""

  private enum Phase {
    case idle
    case warming
    case posting
  }

  func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterError(code: "gone", message: "fetcher deallocated", details: nil))
        return
      }
      switch call.method {
      case "fetchSchedule":
        let args = call.arguments as? [String: Any] ?? [:]
        let day = (args["day"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let city = (args["city"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let street = (args["street"] as? String) ?? ""
        guard !day.isEmpty else {
          result(
            FlutterError(code: "bad_args", message: "day is required (YYYY-MM-DD)", details: nil)
          )
          return
        }
        self.startFetch(
          day: day,
          city: (city?.isEmpty == false) ? city! : "Луцьк",
          street: street,
          result: result
        )
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func startFetch(
    day: String,
    city: String,
    street: String,
    result: @escaping FlutterResult
  ) {
    if pendingResult != nil {
      result(
        FlutterError(
          code: "busy",
          message: "Інший запит уже виконується",
          details: nil
        )
      )
      return
    }

    self.day = day
    self.city = city
    self.street = street
    pendingResult = result
    phase = .warming
    prepareWebView()

    guard let webView else {
      finishError(code: "webview", message: "Не вдалося створити WebView")
      return
    }

    let request = URLRequest(
      url: URL(string: Self.formURL)!,
      cachePolicy: .reloadIgnoringLocalCacheData,
      timeoutInterval: 60
    )
    webView.load(request)

    overallTimer?.invalidate()
    overallTimer = Timer.scheduledTimer(withTimeInterval: 75, repeats: false) { [weak self] _ in
      self?.finishError(
        code: "timeout",
        message: "Таймаут очікування відповіді Волиньобленерго (Cloudflare)."
      )
    }
  }

  private func prepareWebView() {
    tearDownWebView(keepResult: true)

    let config = WKWebViewConfiguration()
    config.websiteDataStore = .default()
    config.preferences.javaScriptCanOpenWindowsAutomatically = false
    let ucc = config.userContentController
    ucc.removeScriptMessageHandler(forName: "volynBridge")
    ucc.add(self, name: "volynBridge")

    let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 1024, height: 768), configuration: config)
    wv.navigationDelegate = self
    wv.setValue(false, forKey: "drawsBackground")

    // Off-screen but still in a window so WebKit runs JS / CF challenge.
    let win = NSWindow(
      contentRect: NSRect(x: -12000, y: -12000, width: 1024, height: 768),
      styleMask: [.borderless],
      backing: .buffered,
      defer: false
    )
    win.isReleasedWhenClosed = false
    win.alphaValue = 0.01
    win.collectionBehavior = [.transient, .ignoresCycle, .stationary]
    win.contentView = wv
    win.orderFrontRegardless()

    webView = wv
    hostWindow = win
  }

  // MARK: - WKNavigationDelegate

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard phase == .warming else { return }
    beginPollingForClearance()
  }

  func webView(
    _ webView: WKWebView,
    didFail navigation: WKNavigation!,
    withError error: Error
  ) {
    finishError(code: "nav", message: error.localizedDescription)
  }

  func webView(
    _ webView: WKWebView,
    didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: Error
  ) {
    finishError(code: "nav", message: error.localizedDescription)
  }

  // MARK: - Challenge poll → POST

  private func beginPollingForClearance() {
    pollTimer?.invalidate()
    pollTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
      self?.checkClearedAndPost()
    }
    checkClearedAndPost()
  }

  private func checkClearedAndPost() {
    guard phase == .warming, let webView else { return }
    let js = """
    (function() {
      var t = (document.title || '').toLowerCase();
      var html = document.documentElement ? document.documentElement.outerHTML : '';
      var lower = html.toLowerCase();
      var challenged = t.indexOf('just a moment') >= 0
        || lower.indexOf('challenges.cloudflare.com') >= 0
        || lower.indexOf('cf-mitigated') >= 0
        || lower.indexOf('enable javascript and cookies') >= 0;
      var ready = !challenged && (
        lower.indexOf('formgpvdate') >= 0
        || lower.indexOf('hrafik') >= 0
        || lower.indexOf('волинь') >= 0
        || lower.indexOf('відключ') >= 0
      );
      return ready ? 'ready' : (challenged ? 'challenge' : 'wait');
    })();
    """
    webView.evaluateJavaScript(js) { [weak self] value, error in
      guard let self else { return }
      if let error {
        // Keep polling briefly — CF may still be injecting scripts.
        NSLog("VolynWebFetcher poll error: \(error.localizedDescription)")
        return
      }
      let state = value as? String ?? "wait"
      if state == "ready" {
        self.pollTimer?.invalidate()
        self.pollTimer = nil
        self.postSchedule()
      }
    }
  }

  private func postSchedule() {
    guard phase == .warming, let webView else { return }
    phase = .posting

    // Escape for JS string literals.
    let dayJS = Self.jsString(day)
    let cityJS = Self.jsString(city)
    let streetJS = Self.jsString(street)
    let postURLJS = Self.jsString(Self.postURL)

    // callAsyncJavaScript expects an async function *body* (not an IIFE).
    let asyncBody = """
      const params = new URLSearchParams();
      params.set('formGpvDate', \(dayJS));
      params.set('formCity', \(cityJS));
      params.set('formStreet', \(streetJS));
      params.set('searchForm', 'searchFromForm');
      const resp = await fetch(\(postURLJS), {
        method: 'POST',
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          'Accept': 'text/html',
          'Accept-Language': 'uk-UA,uk;q=0.9'
        },
        body: params.toString(),
        credentials: 'same-origin',
        redirect: 'follow'
      });
      const text = await resp.text();
      return JSON.stringify({ status: resp.status, body: text });
    """

    if #available(macOS 11.0, *) {
      webView.callAsyncJavaScript(
        asyncBody,
        arguments: [:],
        in: nil,
        in: .page
      ) { [weak self] result in
        self?.handlePostJSResult(result)
      }
    } else {
      // Fallback: bridge via message handler.
      let bridgeJS = """
      (async function() {
        try {
          const params = new URLSearchParams();
          params.set('formGpvDate', \(dayJS));
          params.set('formCity', \(cityJS));
          params.set('formStreet', \(streetJS));
          params.set('searchForm', 'searchFromForm');
          const resp = await fetch(\(postURLJS), {
            method: 'POST',
            headers: {
              'Content-Type': 'application/x-www-form-urlencoded',
              'Accept': 'text/html',
              'Accept-Language': 'uk-UA,uk;q=0.9'
            },
            body: params.toString(),
            credentials: 'same-origin',
            redirect: 'follow'
          });
          const text = await resp.text();
          webkit.messageHandlers.volynBridge.postMessage(
            JSON.stringify({ status: resp.status, body: text })
          );
        } catch (e) {
          webkit.messageHandlers.volynBridge.postMessage(
            JSON.stringify({ error: String(e) })
          );
        }
      })();
      """
      webView.evaluateJavaScript(bridgeJS, completionHandler: nil)
    }
  }

  private func handlePostJSResult(_ result: Result<Any?, Error>) {
    switch result {
    case .failure(let error):
      finishError(code: "post", message: error.localizedDescription)
    case .success(let value):
      consumePostPayload(value)
    }
  }

  func userContentController(
    _ userContentController: WKUserContentController,
    didReceive message: WKScriptMessage
  ) {
    guard message.name == "volynBridge" else { return }
    consumePostPayload(message.body)
  }

  private func consumePostPayload(_ value: Any?) {
    var jsonText: String?
    if let s = value as? String {
      jsonText = s
    } else if let s = value as? NSString {
      jsonText = s as String
    }
    guard let jsonText, let data = jsonText.data(using: .utf8) else {
      finishError(code: "post", message: "Порожня відповідь від WebView")
      return
    }
    guard
      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else {
      finishError(code: "post", message: "Не вдалося розібрати відповідь WebView")
      return
    }
    if let err = obj["error"] as? String {
      finishError(code: "post", message: err)
      return
    }
    let status = obj["status"] as? Int ?? 0
    let body = obj["body"] as? String ?? ""
    if status == 403 || Self.looksLikeChallenge(body) {
      finishError(
        code: "blocked",
        message: "Cloudflare досі блокує запит (HTTP \(status))."
      )
      return
    }
    if status < 200 || status >= 300 {
      finishError(code: "http", message: "HTTP \(status) від Волиньобленерго")
      return
    }
    if body.isEmpty {
      finishError(code: "empty", message: "Порожній HTML графіка")
      return
    }
    finishSuccess(body)
  }

  // MARK: - Finish / cleanup

  private func finishSuccess(_ html: String) {
    let result = pendingResult
    pendingResult = nil
    tearDownWebView(keepResult: false)
    result?(html)
  }

  private func finishError(code: String, message: String) {
    let result = pendingResult
    pendingResult = nil
    tearDownWebView(keepResult: false)
    result?(FlutterError(code: code, message: message, details: nil))
  }

  private func tearDownWebView(keepResult: Bool) {
    pollTimer?.invalidate()
    pollTimer = nil
    overallTimer?.invalidate()
    overallTimer = nil
    phase = .idle

    if let ucc = webView?.configuration.userContentController {
      ucc.removeScriptMessageHandler(forName: "volynBridge")
    }
    webView?.stopLoading()
    webView?.navigationDelegate = nil
    webView = nil
    hostWindow?.orderOut(nil)
    hostWindow?.contentView = nil
    hostWindow?.close()
    hostWindow = nil
    if !keepResult {
      // pendingResult already cleared by finish*
    }
  }

  private static func jsString(_ value: String) -> String {
    let escaped = value
      .replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "'", with: "\\'")
      .replacingOccurrences(of: "\"", with: "\\\"")
      .replacingOccurrences(of: "\n", with: "\\n")
      .replacingOccurrences(of: "\r", with: "\\r")
    return "\"\(escaped)\""
  }

  private static func looksLikeChallenge(_ body: String) -> Bool {
    let lower = body.lowercased()
    return lower.contains("just a moment")
      || lower.contains("cf-mitigated")
      || lower.contains("challenges.cloudflare.com")
      || lower.contains("enable javascript and cookies")
  }
}
