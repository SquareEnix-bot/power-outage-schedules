import 'package:shared_preferences/shared_preferences.dart';

class PrefsStore {
  static const _streetKey = 'selected_street';
  static const _houseKey = 'selected_house';
  static const _themeKey = 'theme_mode'; // dark | light
  static const _scheduleFpKey = 'schedule_fingerprint';

  Future<({String? street, String? house})> loadAddress() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      street: prefs.getString(_streetKey),
      house: prefs.getString(_houseKey),
    );
  }

  Future<void> saveAddress({String? street, String? house}) async {
    final prefs = await SharedPreferences.getInstance();
    if (street == null || street.isEmpty) {
      await prefs.remove(_streetKey);
    } else {
      await prefs.setString(_streetKey, street);
    }
    if (house == null || house.isEmpty) {
      await prefs.remove(_houseKey);
    } else {
      await prefs.setString(_houseKey, house);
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
