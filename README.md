# Луцьк — графік відключень

Flutter **menu bar** MVP для графіка відключень у Луцьку (Волиньобленерго).

## UX

- Іконка блискавки в **macOS menu bar**
  - **зелена** — зараз є світло для обраної адреси
  - **червона** — зараз планове відключення
- Клік по іконці → компактний **popover** (не велике вікно)
- Вулиця → будинок → черга + таймлайн 00:00–24:00 з мітками початку/кінця
- Темна тема за замовчуванням, перемикач на світлу
- Кеш ~45 хв, дисклеймер 20–30 хв
- macOS сповіщення: «Графік оновився» коли змінюються черга/інтервали збереженої адреси; нагадування ~15 хв до відключення
- Фонове опитування ~30 хв (force refresh), оновлення кольору блискавки та popover
- Іконка застосунку: зелена блискавка на темному тлі

## Запуск (macOS)

Потрібні Flutter SDK і Xcode (без Android Studio).

```bash
cd ~/power_outage_schedules
flutter pub get
flutter run -d macos
```

Після запуску вікно Dock не показується (`LSUIElement`). Шукайте блискавку в рядку меню (зверху справа).

Вийти: кнопка живлення в popover або `q` у терміналі `flutter run`.

## Джерело даних

1. GET сторінки графіка (cookies)
2. POST `pagephp.php` з `formCity=Луцьк`
3. Парсинг HTML; залишаються лише рядки `city == "Луцьк"` (відсікає «Прилуцьке»)

Порт логіки з `lutsk_outages.py` → `lib/services/outage_api.dart`.

## Структура

- `macos/Runner/StatusBarController.swift` — status item + MethodChannel
- `macos/Runner/PopoverContentController.swift` — NSPopover host
- `lib/screens/home_screen.dart` — компактний UI
- `lib/widgets/day_timeline.dart` — таймлайн з мітками

## Обмеження

- Таргет: **macOS menu bar**
- iOS/web не перевірялись
- Android tooling не використовується
