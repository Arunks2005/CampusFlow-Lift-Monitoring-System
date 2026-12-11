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

/// Accept one complete numeric marker in the building's floor range.
int? parseFloorText(String text) {
  final marker = text.trim();
  if (!RegExp(r'^(-1|[0-9]|10)$').hasMatch(marker)) return null;
  return int.parse(marker);
}
