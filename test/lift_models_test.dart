import 'package:campusflow/models/lift_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('floorLabel', () {
    test('uses named basement and ground labels', () {
      expect(floorLabel(-1), 'Basement');
      expect(floorLabel(0), 'Ground floor');
    });

    test('uses ordinal floor labels', () {
      expect(floorLabel(1), '1st floor');
      expect(floorLabel(2), '2nd floor');
      expect(floorLabel(3), '3rd floor');
      expect(floorLabel(10), '10th floor');
    });
  });

  group('parseFloorText', () {
    test('accepts numeric floors only', () {
      for (var floor = -1; floor <= 10; floor++) {
        expect(parseFloorText(' $floor '), floor);
      }
      for (final marker in ['B', 'G', 'Floor 7', '10th', '4.5', '4 5', '-2']) {
        expect(parseFloorText(marker), isNull);
      }
    });

    test('accepts a simple paper-demo number and rejects out of range', () {
      expect(parseFloorText('4'), 4);
      expect(parseFloorText('11'), isNull);
      expect(parseFloorText('lobby only'), isNull);
    });
  });
}
