class OutageRow {
  const OutageRow({
    required this.district,
    required this.city,
    required this.street,
    required this.houses,
    required this.queue,
    required this.date,
    required this.intervals,
  });

  final String district;
  final String city;
  final String street;
  final List<String> houses;
  final String queue;
  final String date;
  final List<String> intervals;

  factory OutageRow.fromJson(Map<String, dynamic> json) {
    return OutageRow(
      district: json['district'] as String? ?? '',
      city: json['city'] as String? ?? '',
      street: json['street'] as String? ?? '',
      houses: (json['houses'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      queue: json['queue'] as String? ?? '',
      date: json['date'] as String? ?? '',
      intervals: (json['intervals'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'district': district,
        'city': city,
        'street': street,
        'houses': houses,
        'queue': queue,
        'date': date,
        'intervals': intervals,
      };
}

class TimeInterval {
  const TimeInterval({required this.startMinutes, required this.endMinutes});

  final int startMinutes;
  final int endMinutes;

  static TimeInterval? tryParse(String raw) {
    final match = RegExp(
      r'(\d{1,2}):(\d{2})\s*-\s*(\d{1,2}):(\d{2})',
    ).firstMatch(raw.trim());
    if (match == null) return null;
    final start = int.parse(match.group(1)!) * 60 + int.parse(match.group(2)!);
    var end = int.parse(match.group(3)!) * 60 + int.parse(match.group(4)!);
    if (end <= start) {
      end = 24 * 60;
    }
    return TimeInterval(startMinutes: start, endMinutes: end);
  }
}
