import 'package:sqflite/sqflite.dart';

const _currentHousehold = 'current_household_id';
const _movingToHousehold = 'moving_to_household';

String _lastLoggedPetKey(String householdId) => 'last_logged_pet_id:$householdId';

/// The phone's settings for households (data-model.md, *On the phone*), in
/// the app database's `settings` table.
class LocalSettings {
  LocalSettings(this._db);

  final Database _db;

  /// The household the app shows while signed in.
  Future<String?> currentHouseholdId() => _read(_currentHousehold);

  Future<void> setCurrentHouseholdId(String householdId) => _write(_currentHousehold, householdId);

  /// The pet most recently logged for in [householdId].
  Future<String?> lastLoggedPetId(String householdId) => _read(_lastLoggedPetKey(householdId));

  Future<void> setLastLoggedPetId(String householdId, String petId) =>
      _write(_lastLoggedPetKey(householdId), petId);

  /// The household the phone's records are being moved into, until the move
  /// has finished.
  Future<String?> movingToHousehold() => _read(_movingToHousehold);

  Future<void> setMovingToHousehold(String householdId) => _write(_movingToHousehold, householdId);

  Future<void> clearMovingToHousehold() =>
      _db.delete('settings', where: 'key = ?', whereArgs: [_movingToHousehold]);

  Future<String?> _read(String key) async {
    final rows = await _db.query('settings', where: 'key = ?', whereArgs: [key]);
    return rows.firstOrNull?['value'] as String?;
  }

  Future<void> _write(String key, String value) => _db.insert('settings', {
    'key': key,
    'value': value,
  }, conflictAlgorithm: ConflictAlgorithm.replace);
}
