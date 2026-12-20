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

  bool _reminders = true;
  bool get reminders => _reminders;
  set reminders(bool value) {
    _reminders = value;
  }

  List<String> _bookedServices = [];
  List<String> get bookedServices => _bookedServices;
  set bookedServices(List<String> value) {
    _bookedServices = value;
  }

  void addToBookedServices(String value) {
    bookedServices.add(value);
  }

  void removeFromBookedServices(String value) {
    bookedServices.remove(value);
  }

  List<String> _bookedTimes = [];
  List<String> get bookedTimes => _bookedTimes;
  set bookedTimes(List<String> value) {
    _bookedTimes = value;
  }

  void addToBookedTimes(String value) {
    bookedTimes.add(value);
  }

  void removeFromBookedTimes(String value) {
    bookedTimes.remove(value);
  }
}

/// Put above the app (in main.dart) so `AppState.watch` works.
class AppStateScope extends InheritedNotifier<AppState> {
  AppStateScope({super.key, required super.child}) : super(notifier: AppState());
}
