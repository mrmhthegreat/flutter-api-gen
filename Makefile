.PHONY: get fmt analyze test test-fast check example docs docs-test
get:
	dart pub get
	cd test/consumer && dart pub get
fmt: get
	dart format lib bin test/*.dart test/consumer/tool
analyze: get
	dart analyze --fatal-infos
test-fast:
	dart test test/casing_test.dart test/schema_test.dart test/sources_test.dart test/validator_test.dart test/render_test.dart
test:
	dart test
check: get analyze
	dart format --output=none --set-exit-if-changed lib bin test/*.dart test/consumer/tool
	dart test
example:
	dart run bin/apigen.dart generate -c example/app.yaml -o /tmp/apigen_example
docs:
	python3 tool/build_docs.py
docs-test: docs
	cd tool/docs && npm install --no-audit --no-fund && npm test
