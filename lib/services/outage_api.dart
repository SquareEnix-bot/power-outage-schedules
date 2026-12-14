import 'dart:convert';
import 'dart:io';

import '../models/outage_row.dart';

/// Port of `/Users/macbook/Downloads/debug/lutsk_outages.py`.
class OutageApi {
  OutageApi({HttpClient? client}) : _client = client ?? HttpClient();

  static const city = 'Луцьк';
  static const sourceForm =
      'https://www.energy.volyn.ua/spozhyvacham/perervy-u-elektropostachanni/hrafik-vidkliuchen/';
  static const sourcePost =
      'https://www.energy.volyn.ua/spozhyvacham/perervy-u-elektropostachanni/hrafik-vidkliuchen/pagephp.php';
  static const userAgent =
      'Mozilla/5.0 (compatible; LutskOutages/1.0; +local-app; source=energy.volyn.ua)';

  final HttpClient _client;
  final _cookies = <Cookie>[];

  Future<List<OutageRow>> fetchLutsk({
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
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode} від Волиньобленерго');
    }
    return parseRows(htmlText, day: day);
  }

  Future<void> _warmSession() async {
    final request = await _client.getUrl(Uri.parse(sourceForm));
    _applyHeaders(request);
    final response = await request.close();
    _storeCookies(response.cookies);
    await response.drain<void>();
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
