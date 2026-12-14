import 'package:shared_preferences/shared_preferences.dart';

class PrefsStore {
  static const _streetKey = 'selected_street';
  static const _houseKey = 'selected_house';
  static const _themeKey = 'theme_mode'; // dark | light
  static const _scheduleFpKey = 'schedule_fingerprint';
  static const _addressFpKey = 'saved_address_fingerprint';

  Future<({String? street, String? house})> loadAddress() async {
    final prefs = await SharedPreferences.getInstance();
    final street = prefs.getString(_streetKey)?.trim();
    final house = prefs.getString(_houseKey)?.trim();
    return (
      street: (street == null || street.isEmpty) ? null : street,
      house: (house == null || house.isEmpty) ? null : house,
    );
  }

  Future<void> saveAddress({String? street, String? house}) async {
    final prefs = await SharedPreferences.getInstance();
    final s = street?.trim();
    final h = house?.trim();
    if (s == null || s.isEmpty) {
      await prefs.remove(_streetKey);
    } else {
      await prefs.setString(_streetKey, s);
    }
    if (h == null || h.isEmpty) {
      await prefs.remove(_houseKey);
    } else {
      await prefs.setString(_houseKey, h);
    }
  }

  Future<String?> loadAddressFingerprint() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_addressFpKey);
  }

  Future<void> saveAddressFingerprint(String? value) async {
    final prefs = await SharedPreferences.getInstance();
    if (value == null || value.isEmpty) {
      await prefs.remove(_addressFpKey);
    } else {
      await prefs.setString(_addressFpKey, value);
    }
  }

  /// Default is dark.
  Future<bool> loadDarkTheme() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_themeKey) != 'light';
  }

  Future<void> saveDarkTheme(bool isDark) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeKey, isDark ? 'dark' : 'light');
  }

  Future<String?> loadScheduleFingerprint() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_scheduleFpKey);
  }

  Future<void> saveScheduleFingerprint(String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_scheduleFpKey, value);
  }
}
