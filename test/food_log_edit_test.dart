import 'package:flutter_test/flutter_test.dart';
import 'package:myfit/models/food_nutrition.dart';
import 'package:myfit/services/food_log_service.dart';

void main() {
  test('diary edits preserve concurrent entries and can be retried', () {
    final original = <String, dynamic>{'logId': 'legacy:0', 'name': 'Apple'};
    final second = <String, dynamic>{'logId': 'legacy:1', 'name': 'Apple'};
    const sameFood = FoodNutrition(
      fdcId: 10,
      name: 'Apple',
      calories: 52,
      protein: 0,
      carbohydrates: 15,
      fat: 0,
      water: 85,
    );

    final add = FoodLogEdit.add([sameFood, sameFood]);
    final appendElsewhere = FoodLogEdit.add([sameFood]);
    final latest = appendElsewhere.apply(add.apply([original, second]));
    final retry = add.apply(latest);
    expect(retry, latest);
    expect(retry.map((food) => food['logId']).toSet(), hasLength(5));

    final remove = FoodLogEdit.remove('legacy:0');
    final remaining = remove.apply(retry);
    expect(remaining, [second, ...latest.skip(2)]);
    expect(remove.apply(remaining), remaining);
  });
}
