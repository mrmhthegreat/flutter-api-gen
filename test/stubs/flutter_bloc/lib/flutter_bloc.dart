
abstract class Cubit<S> { Cubit(S initial) : state = initial; S state; void emit(S s) { state = s; } Future<void> close() async {} }
