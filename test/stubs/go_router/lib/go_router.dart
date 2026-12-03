
import 'dart:async';
import 'package:flutter/widgets.dart';
class GoRouterState { String get matchedLocation => '/'; Map<String, String> get pathParameters => {}; }
class GoRoute { GoRoute({required this.path, required this.builder}); final String path; final Widget Function(BuildContext, GoRouterState) builder; }
class GoRouter implements RouterConfig<Object> {
  GoRouter({required List<GoRoute> routes, String? initialLocation, Listenable? refreshListenable, FutureOr<String?> Function(BuildContext, GoRouterState)? redirect});
  static GoRouter of(BuildContext c) => throw UnimplementedError();
  bool canPop() => true;
}
extension GoRouterHelper on BuildContext {
  void go(String location, {Object? extra}) {}
  Future<T?> push<T extends Object?>(String location, {Object? extra}) async => null;
  void pop<T extends Object?>([T? result]) {}
}
