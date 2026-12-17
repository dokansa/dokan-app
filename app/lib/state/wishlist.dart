import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'providers.dart';

/// Favourite products: on the phone for guests, on the customer's account once signed in
/// (a guest's list is merged into the account at sign-in), so they follow to a new phone.
class FavoritesNotifier extends Notifier<List<int>> {
  static const _key = 'favorites_v1';

  @override
  List<int> build() {
    final user = ref.watch(sessionProvider);
    _load(signedIn: user != null);
    return const [];
  }

  Future<void> _load({required bool signedIn}) async {
    final prefs = await SharedPreferences.getInstance();
    final local = [for (final s in prefs.getStringList(_key) ?? const <String>[]) int.tryParse(s) ?? 0]
        .where((i) => i > 0)
        .toList();
    state = local;
    if (!signedIn) return;
    try {
      final api = ref.read(appApiProvider);
      final merged = local.isEmpty ? await api.favorites() : await api.setFavorites(merge: local);
      state = merged;
      await _save(merged);
    } catch (_) {}
  }

  Future<void> _save(List<int> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, [for (final i in ids) '$i']);
  }

  bool has(int id) => state.contains(id);

  /// Returns true when it is now a favourite.
  Future<bool> toggle(int id) async {
    final on = !state.contains(id);
    state = on ? [id, ...state] : state.where((x) => x != id).toList();
    await _save(state);
    if (ref.read(sessionProvider) != null) {
      try {
        await ref.read(appApiProvider).setFavorites(add: on ? [id] : const [], remove: on ? const [] : [id]);
      } catch (_) {}
    }
    return on;
  }
}

final favoritesProvider = NotifierProvider<FavoritesNotifier, List<int>>(FavoritesNotifier.new);

/// «نبّهني» alerts of the signed-in customer: product id → (back in stock, price drop).
class AlertsNotifier extends Notifier<Map<int, (bool, bool)>> {
  @override
  Map<int, (bool, bool)> build() {
    final user = ref.watch(sessionProvider);
    if (user != null) _load();
    return const {};
  }

  Future<void> _load() async {
    try {
      state = await ref.read(appApiProvider).alerts();
    } catch (_) {}
  }

  (bool, bool) of(int id) => state[id] ?? (false, false);

  Future<bool> toggle(int id, {required bool price}) async {
    final cur = of(id);
    final on = !(price ? cur.$2 : cur.$1);
    final r = await ref.read(appApiProvider).setAlert(id, price: price, on: on);
    state = {...state, id: r};
    return on;
  }
}

final alertsProvider = NotifierProvider<AlertsNotifier, Map<int, (bool, bool)>>(AlertsNotifier.new);
