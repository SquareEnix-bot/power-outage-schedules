# Луцьк — графік відключень

Flutter MVP для графіка відключень у Луцьку (Волиньобленерго).

## UX

- **macOS:** іконка блискавки в menu bar (зелена / червона) → компактний popover
- **iOS:** повноекранний застосунок з тим самим UX: Луцьк → вулиця → будинок →
  черга + таймлайн 00:00–24:00, countdown у год+хв, темна тема за замовчуванням
- Кеш ~15 хв, дисклеймер 20–30 хв
- Локальні нагадування ~15 хв до відключення (після дозволу)
- Джерело HTML через прихований **WKWebView** (Cloudflare JS challenge) на macOS і iOS

## Запуск (macOS)

Потрібні Flutter SDK і Xcode (без Android Studio).

```bash
cd ~/power_outage_schedules
flutter pub get
flutter run -d macos
```

Після запуску вікно Dock не показується (`LSUIElement`). Шукайте блискавку в рядку меню.

## Запуск (iOS Simulator)

Потрібні Flutter SDK, Xcode, і встановлений iOS Simulator runtime.

```bash
cd ~/power_outage_schedules
flutter pub get
open -a Simulator   # або: xcrun simctl boot "iPhone 17"
flutter devices
flutter run -d <ios-simulator-id>
```

Збірка без запуску:

```bash
flutter build ios --simulator --no-codesign
./tool/sign_ios_sim.sh   # App Group для віджета
xcrun simctl install booted build/ios/iphonesimulator/Runner.app
```

### Фізичний пристрій (signing)

Для iPhone потрібен Apple Developer Team у Xcode:

1. Відкрийте `ios/Runner.xcworkspace` у Xcode
2. Runner → Signing & Capabilities → оберіть Team
3. Bundle ID: `ua.energy.volyn.lutskOutages`
4. `flutter run -d <device-id>`

Без Team збірка на device не підпишеться; Simulator працює з `--no-codesign`.

## Джерело даних

1. GET сторінки графіка (cookies) у WKWebView
2. POST `pagephp.php` з `formCity=Луцьк`
3. Парсинг HTML; лише рядки `city == "Луцьк"`

## Структура

- `macos/Runner/StatusBarController.swift` — status item + MethodChannel
- `macos/Runner/VolynWebFetcher.swift` / `ios/Runner/VolynWebFetcher.swift` — WKWebView fetch
- `lib/screens/home_screen.dart` — UI (popover на macOS, SafeArea на iOS)
- `lib/widgets/day_timeline.dart` — таймлайн з мітками
- `ios/LutskOutagesWidget/` — WidgetKit (Today View / віджети зліва)
- `ios/WidgetFollowUp.md` — як додати віджет

## Віджет (Today View)

Це екран **зліва від першої сторінки Home Screen** (свайп до краю).

1. Відкрийте застосунок Луцьк і оберіть адресу (щоб записався snapshot).
2. На Home Screen свайпніть до **Today View** (лівий екран) → **Edit** → **Add Widget** → **Луцьк — відключення**.
   Або long-press Home Screen → **+** → пошук **Луцьк**.

Віджет показує статус світла (зелений/червоний), чергу, countdown і міні-таймлайн.

## Обмеження

- Android tooling не використовується
- App Group на фізичному iPhone потребує Apple Developer Team
