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
}
