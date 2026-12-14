import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../models/outage_row.dart';

enum OutageFetchKind { blocked, http, network, unknown }

/// Typed fetch failure with Ukrainian UI copy.
class OutageFetchException implements Exception {
  const OutageFetchException({
    required this.kind,
    required this.title,
    required this.message,
    this.statusCode,
  });

  final OutageFetchKind kind;
  final String title;
  final String message;
  final int? statusCode;

  @override
  String toString() => '$title: $message';
}

/// Port of `/Users/macbook/Downloads/debug/lutsk_outages.py`.
///
/// On macOS the live schedule is fetched through a hidden WKWebView so
/// Cloudflare’s JS challenge can complete (same WebKit path as a release .app).
class OutageApi {
  OutageApi({
    HttpClient? client,
    MethodChannel? webChannel,
  })  : _client = client ?? HttpClient(),
        _webChannel = webChannel ??
            const MethodChannel('ua.energy.volyn.lutsk_outages/web_fetch');

  static const city = 'Луцьк';
  static const sourceForm =
      'https://www.energy.volyn.ua/spozhyvacham/perervy-u-elektropostachanni/hrafik-vidkliuchen/';
  static const sourcePost =
      'https://www.energy.volyn.ua/spozhyvacham/perervy-u-elektropostachanni/hrafik-vidkliuchen/pagephp.php';
  static const userAgent =
      'Mozilla/5.0 (compatible; LutskOutages/1.0; +local-app; source=energy.volyn.ua)';

  final HttpClient _client;
  final MethodChannel _webChannel;
  final _cookies = <Cookie>[];

  Future<List<OutageRow>> fetchLutsk({
    required String day,
    String street = '',
  }) async {
    try {
      if (Platform.isMacOS) {
        final html = await _fetchViaWebKit(day: day, street: street);
        return parseRows(html, day: day);
      }
      return await _fetchViaHttpClient(day: day, street: street);
    } on OutageFetchException {
      rethrow;
    } on SocketException catch (e) {
      throw OutageFetchException(
        kind: OutageFetchKind.network,
        title: 'Немає зв’язку',
        message: 'Перевірте інтернет і спробуйте ще раз. (${e.message})',
      );
    } on HttpException catch (e) {
      throw OutageFetchException(
        kind: OutageFetchKind.network,
        title: 'Немає зв’язку',
        message: 'Не вдалося звернутися до Волиньобленерго. (${e.message})',
      );
    } on HandshakeException {
      throw const OutageFetchException(
        kind: OutageFetchKind.network,
        title: 'Немає зв’язку',
        message: 'Помилка захищеного з’єднання з сайтом Волиньобленерго.',
      );
    } catch (e) {
      if (e is OutageFetchException) rethrow;
      throw OutageFetchException(
        kind: OutageFetchKind.unknown,
        title: 'Щось пішло не так',
        message: e.toString(),
      );
    }
  }

  Future<String> _fetchViaWebKit({
    required String day,
    String street = '',
  }) async {
    try {
      final html = await _webChannel.invokeMethod<String>('fetchSchedule', {
        'day': day,
        'city': city,
        'street': street,
      });
      if (html == null || html.trim().isEmpty) {
        throw const OutageFetchException(
          kind: OutageFetchKind.unknown,
          title: 'Порожня відповідь',
          message: 'WebView не повернув HTML графіка.',
        );
      }
      if (_looksLikeCfChallenge(html)) {
        throw const OutageFetchException(
          kind: OutageFetchKind.blocked,
          title: 'Сайт тимчасово недоступний',
          message:
              'Волиньобленерго досі захищає сторінку (Cloudflare). Спробуйте пізніше.',
          statusCode: 403,
        );
      }
      return html;
    } on MissingPluginException {
      // e.g. unit tests / non-mac runner — fall back to HttpClient.
      return _fetchHtmlViaHttpClient(day: day, street: street);
    } on PlatformException catch (e) {
      final code = e.code;
      final msg = e.message ?? e.toString();
      if (code == 'blocked' || msg.toLowerCase().contains('cloudflare')) {
        throw OutageFetchException(
          kind: OutageFetchKind.blocked,
          title: 'Сайт тимчасово недоступний',
          message:
              'Волиньобленерго зараз захищає сторінку (Cloudflare). Спробуйте пізніше.',
          statusCode: 403,
        );
      }
      if (code == 'timeout' || code == 'nav' || code == 'network') {
        throw OutageFetchException(
          kind: OutageFetchKind.network,
          title: 'Немає зв’язку',
          message: msg,
        );
      }
      if (code == 'http') {
        throw OutageFetchException(
          kind: OutageFetchKind.http,
          title: 'Не вдалося завантажити графік',
          message: msg,
        );
      }
      throw OutageFetchException(
        kind: OutageFetchKind.unknown,
        title: 'Не вдалося завантажити графік',
        message: msg,
      );
    }
  }

  Future<List<OutageRow>> _fetchViaHttpClient({
    required String day,
    String street = '',
  }) async {
    final html = await _fetchHtmlViaHttpClient(day: day, street: street);
    return parseRows(html, day: day);
  }

  Future<String> _fetchHtmlViaHttpClient({
    required String day,
    String street = '',
  }) async {
    await _warmSession();
    final body = Uri(
      queryParameters: {
        'formGpvDate': day,
        'formCity': city,
        'formStreet': street,
        'searchForm': 'searchFromForm',
      },
    ).query;
    final request = await _client.postUrl(Uri.parse(sourcePost));
    _applyHeaders(request, includeForm: true);
    request.add(utf8.encode(body));
    final response = await request.close();
    _storeCookies(response.cookies);
    final htmlText = await response.transform(utf8.decoder).join();
    _ensureOk(response.statusCode, htmlText);
    return htmlText;
  }

  Future<void> _warmSession() async {
    final request = await _client.getUrl(Uri.parse(sourceForm));
    _applyHeaders(request);
    final response = await request.close();
    _storeCookies(response.cookies);
    final htmlText = await response.transform(utf8.decoder).join();
    _ensureOk(response.statusCode, htmlText);
  }

  static void _ensureOk(int statusCode, String body) {
    if (statusCode >= 200 && statusCode < 300 && !_looksLikeCfChallenge(body)) {
      return;
    }
    if (_looksLikeCfChallenge(body) || statusCode == 403) {
      throw OutageFetchException(
        kind: OutageFetchKind.blocked,
        title: 'Сайт тимчасово недоступний',
        message:
            'Волиньобленерго зараз захищає сторінку (Cloudflare). '
            'Це не ваша мережа — спробуйте пізніше.',
        statusCode: statusCode,
      );
    }
    throw OutageFetchException(
      kind: OutageFetchKind.http,
      title: 'Не вдалося завантажити графік',
      message: 'Сервер відповів кодом $statusCode. Спробуйте ще раз.',
      statusCode: statusCode,
    );
  }

  static bool _looksLikeCfChallenge(String body) {
    final lower = body.toLowerCase();
    return lower.contains('just a moment') ||
        lower.contains('cf-mitigated') ||
        lower.contains('challenges.cloudflare.com') ||
        lower.contains('enable javascript and cookies');
  }

  void _applyHeaders(HttpClientRequest request, {bool includeForm = false}) {
    request.headers.set(HttpHeaders.userAgentHeader, userAgent);
    request.headers.set(HttpHeaders.acceptHeader, 'text/html');
    request.headers.set(HttpHeaders.acceptLanguageHeader, 'uk-UA,uk;q=0.9');
    request.headers.set('Referer', sourceForm);
    if (includeForm) {
      request.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/x-www-form-urlencoded',
      );
      request.headers.set('Origin', 'https://www.energy.volyn.ua');
    }
    if (_cookies.isNotEmpty) {
      request.cookies.addAll(_cookies);
    }
  }

  void _storeCookies(List<Cookie> cookies) {
    for (final c in cookies) {
      _cookies.removeWhere((x) => x.name == c.name);
      _cookies.add(c);
    }
  }

  static List<OutageRow> parseRows(String htmlText, {String? day}) {
    final rows = <OutageRow>[];
    final trRe = RegExp(r'<tr[\s\S]*?</tr>', caseSensitive: false);
    final cellRe =
        RegExp(r'<t[dh][^>]*>([\s\S]*?)</t[dh]>', caseSensitive: false);
    final tagRe = RegExp(r'<[^>]+>');
    final intervalRe = RegExp(r'\d{1,2}:\d{2}\s*-\s*\d{1,2}:\d{2}');

    for (final trMatch in trRe.allMatches(htmlText)) {
      final tr = trMatch.group(0)!;
      final cells = cellRe
          .allMatches(tr)
          .map((m) {
            final raw = m.group(1) ?? '';
            final text = _unescapeHtml(raw.replaceAll(tagRe, ' '));
            return text
                .split(RegExp(r'\s+'))
                .where((s) => s.isNotEmpty)
                .join(' ');
          })
          .toList();
      if (cells.length < 7 || cells[0] == 'Район') continue;

      final district = cells[0];
      final rowCity = cells[1];
      final street = cells[2];
      final housesRaw = cells[3];
      final queue = cells[4];
      final rowDate = cells[5];
      final hours = cells[6];

      // Filter out Прилуцьке and any other city false positives.
      if (rowCity != city) continue;

      final intervals =
          intervalRe.allMatches(hours).map((m) => m.group(0)!).toList();
      final houseList = housesRaw
          .split(',')
          .map((h) => h.trim())
          .where((h) => h.isNotEmpty && h != '--')
          .toList();

      rows.add(
        OutageRow(
          district: district,
          city: rowCity,
          street: street,
          houses: houseList,
          queue: queue,
          date: rowDate.isNotEmpty ? rowDate : (day ?? ''),
          intervals: intervals,
        ),
      );
    }
    return rows;
  }

  static String _unescapeHtml(String input) {
    return input
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
          return String.fromCharCode(int.parse(m.group(1)!));
        })
        .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
          return String.fromCharCode(int.parse(m.group(1)!, radix: 16));
        });
  }

  void dispose() => _client.close();
}
