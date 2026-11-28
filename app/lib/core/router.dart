import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../data/auth/auth_controller.dart';
import '../features/auth/login_screen.dart';
import '../features/auth/shop_setup_screen.dart';
import '../features/auth/splash_screen.dart';
import '../features/auth/verify_email_screen.dart';
import 'motion.dart';
import 'theme.dart';

import '../features/billing/bill_detail_screen.dart';
import '../features/billing/bill_form_screen.dart';
import '../features/billing/bills_screen.dart';
import '../features/calculator/calculator_screen.dart';
import '../features/customers/customer_detail_screen.dart';
import '../features/customers/customer_form_screen.dart';
import '../features/customers/customers_screen.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/prescriptions/prescription_detail_screen.dart';
import '../features/prescriptions/prescription_form_screen.dart';
import '../features/prescriptions/prescriptions_screen.dart';
import '../features/settings/delete_shop_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/settings/shop_profile_screen.dart';
import '../features/settings/trash_screen.dart';

final _rootKey = GlobalKey<NavigatorState>();

const _authPages = {'/splash', '/login', '/verify', '/setup'};

/// Sends people to the right place for their sign-in stage.
String? _redirect(AuthStage stage, String location) {
  final target = switch (stage) {
    AuthLoading() => '/splash',
    SignedOut() => '/login',
    NeedsVerification() => '/verify',
    NeedsShop() => '/setup',
    SignedIn() || DemoMode() => null,
  };
  if (target != null) return location == target ? null : target;
  return _authPages.contains(location)
      ? '/'
      : null; // signed in: leave the auth pages
}

/// Re-runs redirects whenever the sign-in stage changes.
class _AuthRefresh extends ChangeNotifier {
  _AuthRefresh(Ref ref) {
    ref.listen(authControllerProvider, (_, _) => notifyListeners());
  }
}

/// Tabs live in the shell; detail and form screens open full-screen above it.
final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _AuthRefresh(ref);
  final router = GoRouter(
    navigatorKey: _rootKey,
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (context, state) =>
        _redirect(ref.read(authControllerProvider), state.matchedLocation),
    routes: [
      _page('/splash', (_) => const SplashScreen()),
      _page('/login', (_) => const LoginScreen()),
      _page('/verify', (_) => const VerifyEmailScreen()),
      _page('/setup', (_) => const ShopSetupScreen()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => _Shell(shell: shell),
        branches: [
          _branch('/', (_) => const DashboardScreen()),
          _branch('/customers', (_) => const CustomersScreen()),
          _branch('/prescriptions', (_) => const PrescriptionsScreen()),
          _branch('/bills', (state) {
            final f = state.uri.queryParameters['filter'];
            return BillsScreen(
              initialFilter: BillFilter.values.firstWhere(
                (x) => x.name == f,
                orElse: () => BillFilter.all,
              ),
            );
          }),
        ],
      ),
      // Customers
      _page('/customers/new', (_) => const CustomerFormScreen()),
      _page(
        '/customers/:id',
        (s) => CustomerDetailScreen(customerId: s.pathParameters['id']!),
      ),
      _page(
        '/customers/:id/edit',
        (s) => CustomerFormScreen(customerId: s.pathParameters['id']!),
      ),
      // Prescriptions
      _page(
        '/prescriptions/new',
        (s) => PrescriptionFormScreen(
          customerId: s.uri.queryParameters['customerId'],
        ),
      ),
      _page(
        '/prescriptions/:id',
        (s) =>
            PrescriptionDetailScreen(prescriptionId: s.pathParameters['id']!),
      ),
      _page(
        '/prescriptions/:id/edit',
        (s) => PrescriptionFormScreen(prescriptionId: s.pathParameters['id']!),
      ),
      // Bills
      _page(
        '/bills/new',
        (s) => BillFormScreen(
          customerId: s.uri.queryParameters['customerId'],
          prescriptionId: s.uri.queryParameters['rxId'],
        ),
      ),
      _page(
        '/bills/:id',
        (s) => BillDetailScreen(billId: s.pathParameters['id']!),
      ),
      _page(
        '/bills/:id/edit',
        (s) => BillFormScreen(billId: s.pathParameters['id']!),
      ),
      // Tools
      _page('/calculator', (_) => const CalculatorScreen()),
      _page('/settings', (_) => const SettingsScreen()),
      _page('/settings/shop', (_) => const ShopProfileScreen()),
      _page('/settings/trash', (_) => const TrashScreen()),
      _page('/settings/delete-shop', (_) => const DeleteShopScreen()),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

StatefulShellBranch _branch(
  String path,
  Widget Function(GoRouterState) screen,
) => StatefulShellBranch(
  routes: [GoRoute(path: path, builder: (_, state) => screen(state))],
);

GoRoute _page(String path, Widget Function(GoRouterState) screen) => GoRoute(
  path: path,
  parentNavigatorKey: _rootKey,
  builder: (_, state) => screen(state),
);

class _Shell extends StatelessWidget {
  const _Shell({required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      body: shell,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: t.border)),
        ),
        child: NavigationBar(
          selectedIndex: shell.currentIndex,
          onDestinationSelected: (i) {
            if (i != shell.currentIndex) Motion.tick();
            shell.goBranch(i, initialLocation: i == shell.currentIndex);
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.space_dashboard_outlined),
              selectedIcon: Icon(Icons.space_dashboard_rounded),
              label: 'Today',
            ),
            NavigationDestination(
              icon: Icon(Icons.people_outline_rounded),
              selectedIcon: Icon(Icons.people_rounded),
              label: 'Customers',
            ),
            NavigationDestination(
              icon: Icon(Icons.remove_red_eye_outlined),
              selectedIcon: Icon(Icons.remove_red_eye_rounded),
              label: 'Rx',
            ),
            NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(Icons.receipt_long_rounded),
              label: 'Bills',
            ),
          ],
        ),
      ),
    );
  }
}
