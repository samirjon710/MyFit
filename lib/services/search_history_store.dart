import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Recent selections shared by the two food search screens.
class SearchHistoryStore extends ChangeNotifier {
  SearchHistoryStore() : _uid = null, _firestore = null;

  SearchHistoryStore.forUser(String uid, {this._firestore}) : _uid = uid;

  final String? _uid;
  final FirebaseFirestore? _firestore;

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<List<String>> _readOrUpdateAccount(
    List<String> Function(List<String>)? change,
  ) async {
    final firestore = _firestore ?? FirebaseFirestore.instance;
    final ref = firestore
        .collection('users')
        .doc(_uid!)
        .collection('preferences')
        .doc('food_search_history');
    List<String> items(DocumentSnapshot<Map<String, dynamic>> snapshot) =>
        (snapshot.data()?['items'] as List?)?.whereType<String>().toList() ??
        [];
    if (change == null) return items(await ref.get());
    return firestore.runTransaction((transaction) async {
      final next = change(items(await transaction.get(ref)));
      transaction.set(ref, {'items': next});
      return next;
    });
  }

  static final shared = SearchHistoryStore();
  // Older history included every intermediate and unsuccessful query.
  static const storageKey = 'myfit.food_search_history.v2';
  static const limit = 30;
  List<String> _items = const [];
  List<String> get items => List.unmodifiable(_items);
  bool failed = false;
  Future<void> _pending = Future.value();

  Future<void> _run(List<String> Function(List<String>)? change) {
    // Serialize reads and writes so rapid search/delete actions cannot resurrect
    // deleted entries or overwrite a newer query.
    _pending = _pending.then((_) async {
      if (_disposed) return;
      try {
        if (_uid != null) {
          _items = await _readOrUpdateAccount(change);
        } else {
          final prefs = await SharedPreferences.getInstance();
          final stored = prefs.getStringList(storageKey) ?? <String>[];
          final next = change == null ? stored : change(List.of(stored));
          if (change != null && !await prefs.setStringList(storageKey, next)) {
            throw StateError('History write failed');
          }
          _items = next;
        }
        failed = false;
      } catch (_) {
        failed = true;
      }
      if (!_disposed) notifyListeners();
    });
    return _pending;
  }

  Future<void> load() => _run(null);

  /// Save only queries whose complete words occur in a returned food name.
  /// Substring results (for example `gur` matching `guruch`) are not history.
  Future<void> addSuccessful(String text, Iterable<String> foodNames) {
    List<String> words(String value) => value
        .toLowerCase()
        .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
        .where((word) => word.isNotEmpty)
        .toList();

    final queryWords = words(text);
    if (queryWords.isEmpty) return Future.value();
    final matches = foodNames.any((name) {
      final nameWords = words(name).toSet();
      return queryWords.every(nameWords.contains);
    });
    return matches ? add(text) : Future.value();
  }

  Future<void> add(String text) {
    final query = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (query.length < 2) return Future.value();
    return _run(
      (items) => [
        query,
        ...items.where((item) => item.toLowerCase() != query.toLowerCase()),
      ].take(limit).toList(),
    );
  }

  Future<void> remove(String query) =>
      _run((items) => items.where((item) => item != query).toList());
  Future<void> clear() => _run((_) => []);
}
