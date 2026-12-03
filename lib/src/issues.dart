class Issues {
  final List<String> errors = [];
  final List<String> warnings = [];
  void err(String m) => errors.add(m);
  void warn(String m) => warnings.add(m);
  bool get ok => errors.isEmpty;
}
