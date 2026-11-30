import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/food_nutrition.dart';

class FoodLogService {
  FoodLogService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> _dayRef(String uid, DateTime day) {
    final id =
        '${day.year.toString().padLeft(4, '0')}-'
        '${day.month.toString().padLeft(2, '0')}-'
        '${day.day.toString().padLeft(2, '0')}';
    return _firestore
        .collection('users')
        .doc(uid)
        .collection('food_logs')
        .doc(id);
  }

  /// A single document-ID range query; no composite index is required.
  Future<Map<DateTime, List<FoodNutrition>>> loadRange(
    String uid,
    DateTime start,
    DateTime end,
  ) async {
    String id(DateTime day) =>
        '${day.year.toString().padLeft(4, '0')}-'
        '${day.month.toString().padLeft(2, '0')}-'
        '${day.day.toString().padLeft(2, '0')}';
    final snapshot = await _firestore
        .collection('users')
        .doc(uid)
        .collection('food_logs')
        .where(FieldPath.documentId, isGreaterThanOrEqualTo: id(start))
        .where(FieldPath.documentId, isLessThan: id(end))
        .get();
    return {
      for (final doc in snapshot.docs)
        DateTime.parse(doc.id): _readFoods(
          doc.data(),
        ).map(FoodNutrition.fromMap).toList(),
    };
  }

  Future<List<FoodNutrition>> loadDay(String uid, DateTime day) async {
    final snapshot = await _dayRef(uid, day).get();
    return _readFoods(snapshot.data()).map(FoodNutrition.fromMap).toList();
  }

  Future<Map<DateTime, double>> loadWeekCalories(
    String uid,
    DateTime now,
  ) async {
    final today = DateTime(now.year, now.month, now.day);
    final monday = DateTime(
      today.year,
      today.month,
      today.day - today.weekday + 1,
    );
    final days = List.generate(
      7,
      (index) => DateTime(monday.year, monday.month, monday.day + index),
    );
    final snapshots = await Future.wait(
      days.map((day) => _dayRef(uid, day).get()),
    );

    return {
      for (var index = 0; index < days.length; index++)
        days[index]: _caloriesFromSnapshot(snapshots[index]),
    };
  }

  double _caloriesFromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final foods = snapshot.data()?['foods'] as List<dynamic>? ?? const [];
    return foods.fold<double>(0, (total, item) {
      final map = Map<String, dynamic>.from(item as Map);
      final calories = map['calories'];
      return total + (calories is num ? calories.toDouble() : 0);
    });
  }

  static List<Map<String, dynamic>> _readFoods(Map<String, dynamic>? data) {
    final foods = data?['foods'] as List<dynamic>? ?? const [];
    return [
      for (final (index, food) in foods.cast<Map>().indexed)
        {
          ...Map<String, dynamic>.from(food),
          'logId': food['logId'] ?? 'legacy:$index',
        },
    ];
  }

  Future<List<FoodNutrition>> applyEdit(
    String uid,
    DateTime day,
    FoodLogEdit edit,
  ) {
    final ref = _dayRef(uid, day);
    return _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);
      final foods = edit.apply(_readFoods(snapshot.data()));
      transaction.set(ref, {
        'foods': foods,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return foods.map(FoodNutrition.fromMap).toList();
    });
  }
}

/// A retry reuses the same entry IDs and applies the same edit to the latest
/// document. Older entries acquire IDs on the first edit to that day.
class FoodLogEdit {
  FoodLogEdit.add(Iterable<FoodNutrition> foods)
    : _added = [
        for (final food in foods) {...food.toMap(), 'logId': _newId()},
      ],
      _removedId = null;

  FoodLogEdit.remove(String id) : _added = const [], _removedId = id;

  final List<Map<String, dynamic>> _added;
  final String? _removedId;

  static final _random = Random.secure();

  static String _newId() => List.generate(
    4,
    (_) => _random.nextInt(1 << 30).toRadixString(16).padLeft(8, '0'),
  ).join();

  List<Map<String, dynamic>> apply(List<Map<String, dynamic>> foods) {
    final existing = foods.map((food) => food['logId']).toSet();
    return [
      ...foods.where(
        (food) => _removedId == null || food['logId'] != _removedId,
      ),
      ..._added.where((food) => !existing.contains(food['logId'])),
    ];
  }
}
