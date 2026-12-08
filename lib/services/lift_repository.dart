import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/lift_models.dart';

class LiftRepository {
  LiftRepository(this._client);
  final SupabaseClient _client;

  Stream<List<LiftStatus>> watchLifts() => _client
      .from('lift_status')
      .stream(primaryKey: ['lift_id'])
      .order('lift_id')
      .map((rows) => rows.map(LiftStatus.fromMap).toList());

  Stream<List<FloorQueue>> watchQueues() => _client
      .from('lift_floor_queues')
      .stream(primaryKey: ['floor_number'])
      .order('floor_number')
      .map((rows) => rows.map(FloorQueue.fromMap).toList());

  /// The seeded demo row is writable by the publishable mobile client under
  /// RLS. Production sensor writes should go through a trusted Edge Function.
  Future<void> updateCameraLift({
    int? floor,
    LiftDirection? direction,
    required int people,
  }) async {
    final values = <String, dynamic>{
      'inside_count': people,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    if (floor != null) values['current_floor'] = floor;
    if (direction != null) values['direction'] = direction.databaseValue;

    final rows = await _client
        .from('lift_status')
        .update(values)
        .eq('lift_id', 'lift_1')
        .eq('active', true)
        .eq('source', 'demo')
        .select('lift_id');
    if (rows.isEmpty) {
      throw const PostgrestException(
        message: 'No demo-enabled Lift 1 row was updated. Check the lift_status row and RLS policy.',
      );
    }
  }

  Future<void> setDemoLift({
    required String id,
    int? floor,
    LiftDirection? direction,
  }) async {
    final values = <String, dynamic>{
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    if (floor != null) values['current_floor'] = floor;
    if (direction != null) values['direction'] = direction.databaseValue;
    await _client
        .from('lift_status')
        .update(values)
        .eq('lift_id', id)
        .eq('active', true)
        .eq('source', 'demo');
  }

  Future<void> changeQueue({
    required int floor,
    required String direction,
    required int difference,
  }) async {
    if (direction != 'up' && direction != 'down') {
      throw ArgumentError.value(direction, 'direction', 'Use up or down.');
    }
    final row = await _client
        .from('lift_floor_queues')
        .select('up_count,down_count,source')
        .eq('floor_number', floor)
        .single();
    if (row['source'] != 'demo') {
      throw const PostgrestException(
        message: 'This queue is not demo-editable.',
      );
    }
    final column = direction == 'up' ? 'up_count' : 'down_count';
    final updated = ((row[column] as num).toInt() + difference).clamp(0, 999);
    await _client
        .from('lift_floor_queues')
        .update({
          column: updated,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('floor_number', floor)
        .eq('source', 'demo');
  }
}
