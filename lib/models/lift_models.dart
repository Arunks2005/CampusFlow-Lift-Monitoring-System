enum LiftDirection { up, down, idle }

extension LiftDirectionLabel on LiftDirection {
  String get label => switch (this) {
    LiftDirection.up => 'Moving up',
    LiftDirection.down => 'Moving down',
    LiftDirection.idle => 'Idle',
  };

  String get databaseValue => name;
}

String floorLabel(int floor) => switch (floor) {
  -1 => 'Basement',
  0 => 'Ground floor',
  1 => '1st floor',
  2 => '2nd floor',
  3 => '3rd floor',
  4 => '4th floor',
  5 => '5th floor',
  6 => '6th floor',
  7 => '7th floor',
  8 => '8th floor',
  9 => '9th floor',
  10 => '10th floor',
  _ => 'Floor $floor',
};

class LiftStatus {
  const LiftStatus({
    required this.id,
    required this.name,
    required this.currentFloor,
    required this.direction,
    required this.insideCount,
    required this.updatedAt,
    required this.source,
  });

  final String id;
  final String name;
  final int currentFloor;
  final LiftDirection direction;
  final int insideCount;
  final DateTime updatedAt;
  final String source;

  factory LiftStatus.fromMap(Map<String, dynamic> map) => LiftStatus(
    id: map['lift_id'] as String,
    name: map['name'] as String,
    currentFloor: (map['current_floor'] as num).toInt(),
    direction: LiftDirection.values.firstWhere(
      (value) => value.name == map['direction'],
      orElse: () => LiftDirection.idle,
    ),
    insideCount: (map['inside_count'] as num).toInt(),
    updatedAt: DateTime.parse(map['updated_at'] as String).toLocal(),
    source: map['source'] as String? ?? 'demo',
  );

  bool get isStale => DateTime.now().difference(updatedAt).inSeconds > 90;
}

class FloorQueue {
  const FloorQueue({
    required this.floor,
    required this.upCount,
    required this.downCount,
    required this.updatedAt,
  });

  final int floor;
  final int upCount;
  final int downCount;
  final DateTime updatedAt;
  int get total => upCount + downCount;

  factory FloorQueue.fromMap(Map<String, dynamic> map) => FloorQueue(
    floor: (map['floor_number'] as num).toInt(),
    upCount: (map['up_count'] as num).toInt(),
    downCount: (map['down_count'] as num).toInt(),
    updatedAt: DateTime.parse(map['updated_at'] as String).toLocal(),
  );
}

/// Converts OCR text into a floor number. Only floors -1 through 10 exist.
int? parseFloorText(String text) {
  final normalized = text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9- ]'), ' ');
  if (normalized.trim() == 'b') return -1;
  if (normalized.trim() == 'g') return 0;
  if (RegExp(r'\b(basement|lower ground|b1)\b').hasMatch(normalized)) return -1;
  if (RegExp(r'\b(ground|ground floor|gf)\b').hasMatch(normalized)) return 0;

  final floorMatch = RegExp(r'\b(?:floor|fl|level)\s*(-?\d{1,2})\b')
      .firstMatch(normalized);
  final ordinalMatch = RegExp(r'\b(-?\d{1,2})(?:st|nd|rd|th)\b')
      .firstMatch(normalized);
  final candidate = floorMatch?.group(1) ?? ordinalMatch?.group(1);
  if (candidate == null) {
    // A handwritten/printed single digit is useful for the paper demo, but
    // ignore other numbers from text in the camera view.
    final standalone = RegExp(r'^\s*(-?\d{1,2})\s*$').firstMatch(normalized);
    if (standalone == null) return null;
    final value = int.tryParse(standalone.group(1)!);
    return value != null && value >= -1 && value <= 10 ? value : null;
  }
  final value = int.tryParse(candidate);
  return value != null && value >= -1 && value <= 10 ? value : null;
}
