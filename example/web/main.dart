// The web entry point for the console example next door.
//
// It imports `verdict_example.dart` rather than restating it, so the page on
// GitHub Pages runs exactly the code pub.dev shows under Example. `print` is
// captured in a zone and written into the page; the DOM lives in index.html
// behind three small globals, which keeps this file free of interop beyond
// the three externals below.

import 'dart:async';
import 'dart:js_interop';

import 'package:verdict/verdict.dart';

import '../verdict_example.dart' as example;

@JS('verdictLine')
external void _line(String text, String kind);

@JS('verdictClear')
external void _clear();

@JS('verdictOnRun')
external set _onRun(JSFunction handler);

void main() {
  _onRun = _run.toJS;
  _runExample();
}

/// Routes one of the page's buttons to the matching demo.
void _run(String what) {
  _clear();
  if (what == 'example') {
    _runExample();
    return;
  }
  unawaited(_runId(what));
}

/// Replays the console example with `print` redirected into the page.
void _runExample() {
  unawaited(
    runZonedGuarded(
      example.main,
      (error, _) => _line('$error', 'err'),
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => _line(line, 'out'),
      ),
    ),
  );
}

/// Fetches one user and spells out the verdict, field by field.
Future<void> _runId(String id) async {
  _line("getUser('$id')", 'out');
  switch (await example.UserRepository().getUser(id)) {
    case Ok(:final value):
      _line('  Ok(User(${value.name}))', 'ok');
    case Err(:final failure):
      _line('  Err(${_variant(failure)})', 'err');
      _line('  message ${failure.message}', 'dim');
      _line('  shown   ${example.describe(failure)}', 'dim');
  }
}

/// Names the variant by matching on it. `runtimeType` would do on the VM, but
/// dart2js minifies class names, so the exhaustive switch is what survives.
/// `Failure.title` is left out for the same reason: it carries a stack-derived
/// origin, which minified JavaScript frames cannot give.
String _variant(Failure failure) => switch (failure) {
      ApiFailure() => 'ApiFailure',
      NetworkFailure() => 'NetworkFailure',
      AuthFailure() => 'AuthFailure',
      CancelledFailure() => 'CancelledFailure',
      UnknownFailure() => 'UnknownFailure',
    };
