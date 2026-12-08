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
    test('understands floor names and lift display words', () {
      expect(parseFloorText('Basement'), -1);
      expect(parseFloorText('B'), -1);
      expect(parseFloorText('Ground Floor'), 0);
      expect(parseFloorText('G'), 0);
      expect(parseFloorText('Floor 7'), 7);
      expect(parseFloorText('10th Floor'), 10);
    });

    test('accepts a simple paper-demo number and rejects out of range', () {
      expect(parseFloorText('4'), 4);
      expect(parseFloorText('11'), isNull);
      expect(parseFloorText('lobby only'), isNull);
    });
  });
}
