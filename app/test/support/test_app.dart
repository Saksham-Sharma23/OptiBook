import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/core/router.dart';
import 'package:optibook/data/auth/auth_controller.dart';
import 'package:optibook/main.dart';

/// Auth fixed at a given stage, so widget tests run without Firebase.
class FixedAuthController extends AuthController {
  FixedAuthController(this.initial);
  final AuthStage initial;
  @override
  AuthStage build() => initial;
}

/// Pumps the app on a phone-sized screen in demo mode (or [stage]).
Future<GoRouter> pumpOptiBook(
  WidgetTester tester, {
  AuthStage stage = const DemoMode(),
  List overrides = const [],
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authControllerProvider.overrideWith(() => FixedAuthController(stage)),
      ...overrides.cast(),
    ],
    child: const OptiBookApp(),
  ));
  await tester.pump();
  final container = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
  return container.read(routerProvider);
}
