import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/food_nutrition.dart';

/// Saved recipes and manufacturer-label entries for one account.
class CustomFoodStore {
  CustomFoodStore() : _uid = null, _firestore = null;

  CustomFoodStore.forUser(String uid, {this._firestore}) : _uid = uid;

  final String? _uid;
  final FirebaseFirestore? _firestore;

  CollectionReference<Map<String, dynamic>> get _foods =>
      (_firestore ?? FirebaseFirestore.instance)
          .collection('users')
          .doc(_uid!)
          .collection('custom_foods');

  static const _key = 'myfit.customFoods.v1';
  static Future<void> _writes = Future<void>.value();

  Future<List<FoodNutrition>> load() async {
    if (_uid != null) {
      final snapshot = await _foods
          .orderBy('updatedAt', descending: true)
          .get();
      return snapshot.docs
          .map((doc) => FoodNutrition.fromMap(doc.data()))
          .toList();
    }

    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(_key);
    if (raw == null) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) throw const FormatException('Invalid saved foods');
    return decoded
        .whereType<Map>()
        .map((item) => FoodNutrition.fromMap(Map<String, dynamic>.from(item)))
        .toList(growable: false);
  }

  Future<void> save(FoodNutrition food) {
    if (_uid != null) {
      return _foods.doc(food.fdcId.toString()).set({
        ...food.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    final operation = _writes.catchError((Object _) {}).then((_) async {
      final foods = await load();
      final preferences = await SharedPreferences.getInstance();
      final updated = [
        food,
        ...foods.where((item) => item.fdcId != food.fdcId),
      ];
      if (!await preferences.setString(
        _key,
        jsonEncode(updated.map((item) => item.toMap()).toList()),
      )) {
        throw StateError('Could not save food');
      }
    });
    _writes = operation;
    return operation;
  }
}
