
// Offline API stub of the Flutter subset flutter_api_gen emits. NOT a real implementation.
import 'dart:async';
typedef VoidCallback = void Function();
typedef ValueChanged<T> = void Function(T value);
typedef IndexedWidgetBuilder = Widget Function(BuildContext context, int index);
typedef WidgetBuilder = Widget Function(BuildContext context);
typedef FormFieldValidator<T> = String? Function(T? value);
class _Immutable { const _Immutable(); }
const immutable = _Immutable();

abstract class Listenable { void addListener(VoidCallback l); void removeListener(VoidCallback l); }
mixin class ChangeNotifier implements Listenable {
  final _l = <VoidCallback>[];
  @override void addListener(VoidCallback l) => _l.add(l);
  @override void removeListener(VoidCallback l) => _l.remove(l);
  void notifyListeners() { for (final l in [..._l]) { l(); } }
  void dispose() {}
}
abstract class RouterConfig<T> {}
abstract class Key { const Key._(); }
class ValueKey<T> extends Key { const ValueKey(this.value) : super._(); final T value; }
class GlobalKey<T extends State<StatefulWidget>> extends Key { GlobalKey() : super._(); T? get currentState => null; }
abstract class BuildContext {}
abstract class Widget { const Widget({this.key}); final Key? key; }
abstract class StatelessWidget extends Widget { const StatelessWidget({super.key}); Widget build(BuildContext context); }
abstract class StatefulWidget extends Widget { const StatefulWidget({super.key}); State createState(); }
abstract class State<T extends StatefulWidget> {
  T get widget => throw UnimplementedError();
  BuildContext get context => throw UnimplementedError();
  bool get mounted => true;
  void initState() {} void dispose() {}
  void setState(VoidCallback fn) {}
  Widget build(BuildContext context);
}
void runApp(Widget app) {}

enum Brightness { light, dark }
enum ThemeMode { system, light, dark }
class Color { const Color(this.value); final int value; }
class Colors { static const white = Color(0xFFFFFFFF); }
class ColorScheme { const ColorScheme._(); factory ColorScheme.fromSeed({required Color seedColor, Brightness brightness = Brightness.light}) => const ColorScheme._(); Color get error => Colors.white; }
class TextStyle { const TextStyle({this.color}); final Color? color; }
class TextTheme { TextStyle? get headlineSmall => null; TextStyle? get titleMedium => null; TextStyle? get titleSmall => null; }
class ThemeData { ThemeData({bool? useMaterial3, ColorScheme? colorScheme}); ColorScheme get colorScheme => const ColorScheme._(); TextTheme get textTheme => TextTheme(); }
class Theme { static ThemeData of(BuildContext c) => ThemeData(); }
class MaterialApp extends StatelessWidget {
  const MaterialApp({super.key, String? title, ThemeData? theme, ThemeData? darkTheme, ThemeMode? themeMode, String? initialRoute}) : routerConfig = null;
  const MaterialApp.router({super.key, String? title, this.routerConfig, ThemeData? theme, ThemeData? darkTheme, ThemeMode? themeMode});
  final RouterConfig<Object>? routerConfig;
  @override Widget build(BuildContext context) => this;
}
class IconData { const IconData(this.c); final int c; }
class Icon extends StatelessWidget { const Icon(this.icon, {super.key, this.color}); final IconData? icon; final Color? color; @override Widget build(BuildContext c) => this; }
class EdgeInsets { const EdgeInsets.all(double v); const EdgeInsets.symmetric({double horizontal = 0, double vertical = 0}); const EdgeInsets.fromLTRB(double l, double t, double r, double b); const EdgeInsets.only({double left = 0, double top = 0, double right = 0, double bottom = 0}); }
typedef EdgeInsetsGeometry = EdgeInsets;
class Alignment { const Alignment(this.x, this.y); final double x, y; static const centerRight = Alignment(1, 0); }
class BoxConstraints { const BoxConstraints({double maxWidth = double.infinity}); }
enum MainAxisSize { min, max }
enum CrossAxisAlignment { start, end, center, stretch }
enum TextAlign { left, center, right }
enum DismissDirection { endToStart, startToEnd }
class TextInputType { const TextInputType._(); static const text = TextInputType._(); static const emailAddress = TextInputType._(); static const url = TextInputType._(); static const number = TextInputType._(); static const multiline = TextInputType._(); }

class _W extends StatelessWidget { const _W({super.key}); @override Widget build(BuildContext c) => this; }
class Text extends _W { const Text(this.data, {super.key, this.style, this.textAlign}); final String data; final TextStyle? style; final TextAlign? textAlign; }
class Center extends _W { const Center({super.key, Widget? child}); }
class Padding extends _W { const Padding({super.key, required EdgeInsetsGeometry padding, Widget? child}); }
class SizedBox extends _W { const SizedBox({super.key, double? width, double? height, Widget? child}); }
class ConstrainedBox extends _W { const ConstrainedBox({super.key, required BoxConstraints constraints, Widget? child}); }
class SingleChildScrollView extends _W { const SingleChildScrollView({super.key, EdgeInsetsGeometry? padding, Widget? child}); }
class Column extends _W { const Column({super.key, MainAxisSize mainAxisSize = MainAxisSize.max, CrossAxisAlignment crossAxisAlignment = CrossAxisAlignment.center, List<Widget> children = const []}); }
class Row extends _W { const Row({super.key, List<Widget> children = const []}); }
class Expanded extends _W { const Expanded({super.key, required Widget child}); }
class Wrap extends _W { const Wrap({super.key, double spacing = 0, double runSpacing = 0, List<Widget> children = const []}); }
class Container extends _W { const Container({super.key, Color? color, Alignment? alignment, EdgeInsetsGeometry? padding, Widget? child}); }
class Scaffold extends _W { const Scaffold({super.key, PreferredSizeWidget? appBar, Widget? body}); }
abstract class PreferredSizeWidget implements Widget {}
class AppBar extends _W implements PreferredSizeWidget { const AppBar({super.key, Widget? title, List<Widget>? actions}); }
class Card extends _W { const Card({super.key, Widget? child}); }
class ListTile extends _W { const ListTile({super.key, Widget? leading, Widget? title, Widget? subtitle, Widget? trailing, VoidCallback? onTap}); }
class SwitchListTile extends _W { const SwitchListTile({super.key, Widget? title, required bool value, required ValueChanged<bool>? onChanged}); }
class CircleAvatar extends _W { const CircleAvatar({super.key, Widget? child}); }
class Chip extends _W { const Chip({super.key, required Widget label}); }
class CircularProgressIndicator extends _W { const CircularProgressIndicator({super.key, double strokeWidth = 4}); }
class IconButton extends _W { const IconButton({super.key, required Widget icon, String? tooltip, required VoidCallback? onPressed}); }
class ElevatedButton extends _W { const ElevatedButton({super.key, required VoidCallback? onPressed, Widget? child}); }
class OutlinedButton extends _W { const OutlinedButton({super.key, required VoidCallback? onPressed, Widget? child}); }
class TextButton extends _W { const TextButton({super.key, required VoidCallback? onPressed, required Widget child}); }
class AlertDialog extends _W { const AlertDialog({super.key, Widget? content, List<Widget>? actions}); }
class Dismissible extends _W { const Dismissible({required Key key, DismissDirection direction = DismissDirection.startToEnd, Widget? background, Future<bool?> Function(DismissDirection)? confirmDismiss, void Function(DismissDirection)? onDismissed, required Widget child}) : super(key: key); }
class RefreshIndicator extends _W { const RefreshIndicator({super.key, required Future<void> Function() onRefresh, required Widget child}); }
class ScrollPosition { double get pixels => 0; double get maxScrollExtent => 0; }
class ScrollController extends ChangeNotifier { ScrollPosition get position => ScrollPosition(); }
class ListView extends _W {
  const ListView({super.key, EdgeInsetsGeometry? padding, List<Widget> children = const []});
  const ListView.builder({super.key, ScrollController? controller, int? itemCount, required IndexedWidgetBuilder itemBuilder});
}
abstract class InputBorder { const InputBorder(); }
class OutlineInputBorder extends InputBorder { const OutlineInputBorder(); }
class InputDecoration { const InputDecoration({String? labelText, String? hintText, InputBorder? border, Widget? prefixIcon}); }
class TextEditingController extends ChangeNotifier { String text = ''; }
class TextField extends _W { const TextField({super.key, TextEditingController? controller, InputDecoration? decoration, ValueChanged<String>? onSubmitted}); }
class TextFormField extends _W { const TextFormField({super.key, TextEditingController? controller, InputDecoration? decoration, TextInputType? keyboardType, bool obscureText = false, int? maxLines = 1, FormFieldValidator<String>? validator}); }
class FormState extends State<Form> { bool validate() => true; @override Widget build(BuildContext c) => throw UnimplementedError(); }
class Form extends StatefulWidget { const Form({required GlobalKey<FormState> key, Widget? child}) : super(key: key); @override State createState() => FormState(); }
class SnackBar extends _W { const SnackBar({super.key, required Widget content}); }
class ScaffoldMessengerState { void showSnackBar(SnackBar s) {} }
class ScaffoldMessenger { static ScaffoldMessengerState of(BuildContext c) => ScaffoldMessengerState(); }
class NavigatorState { bool canPop() => true; void pop<T>([T? r]) {} }
class Navigator { static NavigatorState of(BuildContext c) => NavigatorState(); }
Future<T?> showDialog<T>({required BuildContext context, required WidgetBuilder builder}) async => null;

class Icons {
  static const IconData add = IconData(0);
  static const IconData add_circle = IconData(0);
  static const IconData arrow_back = IconData(0);
  static const IconData article = IconData(0);
  static const IconData bar_chart = IconData(0);
  static const IconData camera_alt = IconData(0);
  static const IconData check = IconData(0);
  static const IconData chevron_right = IconData(0);
  static const IconData close = IconData(0);
  static const IconData dashboard = IconData(0);
  static const IconData delete = IconData(0);
  static const IconData download = IconData(0);
  static const IconData edit = IconData(0);
  static const IconData email = IconData(0);
  static const IconData favorite = IconData(0);
  static const IconData filter_list = IconData(0);
  static const IconData help = IconData(0);
  static const IconData home = IconData(0);
  static const IconData info = IconData(0);
  static const IconData language = IconData(0);
  static const IconData link = IconData(0);
  static const IconData list = IconData(0);
  static const IconData lock = IconData(0);
  static const IconData logout = IconData(0);
  static const IconData menu = IconData(0);
  static const IconData more_vert = IconData(0);
  static const IconData notifications = IconData(0);
  static const IconData palette = IconData(0);
  static const IconData person = IconData(0);
  static const IconData refresh = IconData(0);
  static const IconData search = IconData(0);
  static const IconData security = IconData(0);
  static const IconData settings = IconData(0);
  static const IconData share = IconData(0);
  static const IconData star = IconData(0);
  static const IconData upload = IconData(0);
  static const IconData web = IconData(0);
}
