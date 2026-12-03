
import 'package:flutter/widgets.dart';
class _Get {
  Future<T?>? toNamed<T>(String page) => null;
  Future<T?>? offAllNamed<T>(String page) => null;
  void back<T>({T? result}) {}
  String get currentRoute => '/';
  Map<String, String?> get parameters => {};
}
final Get = _Get();
class GetPage<T> { GetPage({required this.name, required this.page}); final String name; final Widget Function() page; }
class GetMaterialApp extends StatelessWidget {
  const GetMaterialApp({super.key, String? title, String? initialRoute, List<GetPage<dynamic>>? getPages, ThemeData? theme, ThemeData? darkTheme, ThemeMode? themeMode});
  @override Widget build(BuildContext context) => this;
}
class Rx<T> { Rx(this.value); T value; }
extension ObsX<T> on T { Rx<T> get obs => Rx<T>(this); }
abstract class GetxController with ChangeNotifier { void onInit() {} void onClose() {} }
