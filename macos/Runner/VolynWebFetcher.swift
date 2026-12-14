import AppKit
import FlutterMacOS
import WebKit

/// Hidden WKWebView fetch that can pass Cloudflare’s JS challenge, then POST the schedule form.
/// Implementation mirrors the verified standalone smoke harness.
final class VolynWebFetcher: NSObject, WKNavigationDelegate {
  static let channelName = "ua.energy.volyn.lutsk_outages/web_fetch"

  private static let formURL =
    "https://www.energy.volyn.ua/spozhyvacham/perervy-u-elektropostachanni/hrafik-vidkliuchen/"
  private static let postURL =
    "https://www.energy.volyn.ua/spozhyvacham/perervy-u-elektropostachanni/hrafik-vidkliuchen/pagephp.php"

  private var channel: FlutterMethodChannel?
  private var webView: WKWebView?
  private var hostWindow: NSWindow?
  private var pendingResult: FlutterResult?
  private var day = ""
  private var city = "Луцьк"
  private var street = ""
  private var finished = false
  private var polling = false

  func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterError(code: "gone", message: "fetcher deallocated", details: nil))
        return
      }
      switch call.method {
      case "ping":
        result("pong")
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
      result(FlutterError(code: "busy", message: "Інший запит уже виконується", details: nil))
      return
    }

    self.day = day
    self.city = city
    self.street = street
    pendingResult = result
    finished = false
    polling = false
    NSLog("VolynWebFetcher startFetch day=%@ city=%@", day, city)

    tearDownWebView()

    let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 1024, height: 768))
    wv.navigationDelegate = self
    webView = wv

    let win = NSWindow(
      contentRect: NSRect(x: -12000, y: -12000, width: 1024, height: 768),
      styleMask: [.borderless],
      backing: .buffered,
      defer: false
    )
    win.isReleasedWhenClosed = false
    win.alphaValue = 0.01
    win.contentView = wv
    win.orderFrontRegardless()
    hostWindow = win

    wv.load(
      URLRequest(
        url: URL(string: Self.formURL)!,
        cachePolicy: .reloadIgnoringLocalCacheData,
        timeoutInterval: 60
      )
    )

    // Backup if didFinish is delayed/missing under Flutter's run loop.
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
      self?.startPolling()
    }

    DispatchQueue.main.asyncAfter(deadline: .now() + 90) { [weak self] in
      guard let self, !self.finished else { return }
      self.finishError(code: "timeout", message: "Сайт відповідає занадто довго.")
    }
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    NSLog("VolynWebFetcher didFinish")
    startPolling()
  }

  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    finishError(code: "nav", message: error.localizedDescription)
  }

  func webView(
    _ webView: WKWebView,
    didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: Error
  ) {
    finishError(code: "nav", message: error.localizedDescription)
  }

  private func startPolling() {
    guard !polling, !finished else { return }
    polling = true
    poll()
  }

  private func poll() {
    guard !finished, let webView else { return }
    let js = """
    (function() {
      var t = (document.title || '').toLowerCase();
      var html = document.documentElement ? document.documentElement.outerHTML : '';
      var lower = html.toLowerCase();
      var challenged = t.indexOf('just a moment') >= 0
        || lower.indexOf('challenges.cloudflare.com') >= 0;
      var ready = !challenged && (
        lower.indexOf('formgpvdate') >= 0 || lower.indexOf('волинь') >= 0
      );
      return ready ? 'ready' : (challenged ? 'challenge' : 'wait');
    })();
    """
    webView.evaluateJavaScript(js) { [weak self] value, error in
      guard let self, !self.finished else { return }
      if let error {
        NSLog("VolynWebFetcher poll js error: %@", error.localizedDescription)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.poll() }
        return
      }
      let state = value as? String ?? "wait"
      NSLog("VolynWebFetcher poll state=%@", state)
      if state == "ready" {
        self.post()
      } else {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.poll() }
      }
    }
  }

  private func post() {
    guard !finished, let webView else { return }
    let dayJS = Self.jsString(day)
    let cityJS = Self.jsString(city)
    let streetJS = Self.jsString(street)
    let postURLJS = Self.jsString(Self.postURL)
    let body = """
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
    NSLog("VolynWebFetcher posting")
    webView.callAsyncJavaScript(body, arguments: [:], in: nil, in: .page) { [weak self] result in
      guard let self else { return }
      switch result {
      case .failure(let error):
        self.finishError(code: "post", message: error.localizedDescription)
      case .success(let value):
        self.consumePostPayload(value)
      }
    }
  }

  private func consumePostPayload(_ value: Any?) {
    let jsonText: String?
    if let s = value as? String {
      jsonText = s
    } else if let s = value as? NSString {
      jsonText = s as String
    } else {
      jsonText = nil
    }
    guard let jsonText, let data = jsonText.data(using: .utf8),
      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else {
      finishError(code: "post", message: "Не вдалося розібрати відповідь")
      return
    }
    if let err = obj["error"] as? String {
      finishError(code: "post", message: err)
      return
    }
    let status = obj["status"] as? Int ?? 0
    let body = obj["body"] as? String ?? ""
    if status == 403 || Self.looksLikeChallenge(body) {
      finishError(code: "blocked", message: "Сайт тимчасово недоступний")
      return
    }
    if status < 200 || status >= 300 {
      finishError(code: "http", message: "Не вдалося завантажити графік")
      return
    }
    if body.isEmpty {
      finishError(code: "empty", message: "Порожня відповідь")
      return
    }
    finishSuccess(body)
  }

  private func finishSuccess(_ html: String) {
    guard !finished else { return }
    finished = true
    NSLog("VolynWebFetcher success htmlLen=%ld", html.count)
    let result = pendingResult
    pendingResult = nil
    tearDownWebView()
    DispatchQueue.main.async { result?(html) }
  }

  private func finishError(code: String, message: String) {
    guard !finished else { return }
    finished = true
    NSLog("VolynWebFetcher error code=%@ message=%@", code, message)
    let result = pendingResult
    pendingResult = nil
    tearDownWebView()
    DispatchQueue.main.async {
      result?(FlutterError(code: code, message: message, details: nil))
    }
  }

  private func tearDownWebView() {
    webView?.stopLoading()
    webView?.navigationDelegate = nil
    webView = nil
    hostWindow?.orderOut(nil)
    hostWindow?.contentView = nil
    hostWindow?.close()
    hostWindow = nil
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
