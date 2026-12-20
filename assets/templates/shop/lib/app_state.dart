// ignore_for_file: unnecessary_getters_setters

import 'package:flutter/widgets.dart';

/// Global variables of the app (App State).
///
/// Read: `AppState().nome`. Change: `AppState().nome = 'x';` and then
/// `AppState().update(() {});` to redraw the pages that use it.
class AppState extends ChangeNotifier {
  static AppState _instance = AppState._internal();

  factory AppState() => _instance;

  AppState._internal();

  static void reset() => _instance = AppState._internal();

  /// Registers [context] to rebuild when the state changes.
  static AppState watch(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<AppStateScope>();
    return _instance;
  }

  void update(VoidCallback callback) {
    callback();
    notifyListeners();
  }

  String _userName = 'Ana Souza';
  String get userName => _userName;
  set userName(String value) {
    _userName = value;
  }

  String _userEmail = 'ana@email.com';
  String get userEmail => _userEmail;
  set userEmail(String value) {
    _userEmail = value;
  }

  List<String> _cartItems = [];
  List<String> get cartItems => _cartItems;
  set cartItems(List<String> value) {
    _cartItems = value;
  }

  void addToCartItems(String value) {
    cartItems.add(value);
  }

  void removeFromCartItems(String value) {
    cartItems.remove(value);
  }

  List<String> _favorites = [];
  List<String> get favorites => _favorites;
  set favorites(List<String> value) {
    _favorites = value;
  }

  void addToFavorites(String value) {
    favorites.add(value);
  }

  void removeFromFavorites(String value) {
    favorites.remove(value);
  }
}

/// Put above the app (in main.dart) so `AppState.watch` works.
class AppStateScope extends InheritedNotifier<AppState> {
  AppStateScope({super.key, required super.child}) : super(notifier: AppState());
}
