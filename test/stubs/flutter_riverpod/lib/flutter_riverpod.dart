
class Ref { T watch<T>(Provider<T> p) => throw UnimplementedError(); T read<T>(Provider<T> p) => throw UnimplementedError(); void onDispose(void Function() cb) {} }
class Provider<T> { Provider(T Function(Ref ref) create); }
abstract class Notifier<S> { Ref get ref => throw UnimplementedError(); S build(); late S state; }
class NotifierProvider<N extends Notifier<S>, S> { NotifierProvider(N Function() create); }
