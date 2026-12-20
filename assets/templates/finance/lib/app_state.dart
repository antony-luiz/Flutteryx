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

  bool _hideBalance = false;
  bool get hideBalance => _hideBalance;
  set hideBalance(bool value) {
    _hideBalance = value;
  }

  List<String> _addedTitles = [];
  List<String> get addedTitles => _addedTitles;
  set addedTitles(List<String> value) {
    _addedTitles = value;
  }

  void addToAddedTitles(String value) {
    addedTitles.add(value);
  }

  void removeFromAddedTitles(String value) {
    addedTitles.remove(value);
  }

  List<double> _addedAmounts = [];
  List<double> get addedAmounts => _addedAmounts;
  set addedAmounts(List<double> value) {
    _addedAmounts = value;
  }

  void addToAddedAmounts(double value) {
    addedAmounts.add(value);
  }

  void removeFromAddedAmounts(double value) {
    addedAmounts.remove(value);
  }
}

/// Put above the app (in main.dart) so `AppState.watch` works.
class AppStateScope extends InheritedNotifier<AppState> {
  AppStateScope({super.key, required super.child}) : super(notifier: AppState());
}
