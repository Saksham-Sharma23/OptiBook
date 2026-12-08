import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../data/auth/auth_controller.dart';
import '../features/account/about_screen.dart';
import '../features/account/app_menu.dart';
import '../features/account/profile_screen.dart';
import '../features/auth/login_screen.dart';
import '../features/auth/shop_setup_screen.dart';
import '../features/auth/splash_screen.dart';
import '../features/auth/verify_email_screen.dart';
import '../widgets/nav_surface.dart';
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
import '../features/orders/orders_screen.dart';
import '../features/prescriptions/prescription_detail_screen.dart';
import '../features/prescriptions/prescription_form_screen.dart';
import '../features/prescriptions/prescriptions_screen.dart';
import '../features/pricelist/price_list_screen.dart';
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
  return _authPages.contains(location) ? '/' : null; // signed in: leave the auth pages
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
    redirect: (context, state) => _redirect(ref.read(authControllerProvider), state.matchedLocation),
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
          _branch('/orders', (state) {
            final f = state.uri.queryParameters['filter'];
            return OrdersScreen(
              initialFilter: OrderFilter.values.firstWhere((x) => x.name == f, orElse: () => OrderFilter.active),
            );
          }),
          _branch('/bills', (state) {
            final f = state.uri.queryParameters['filter'];
            return BillsScreen(
              initialFilter: BillFilter.values.firstWhere((x) => x.name == f, orElse: () => BillFilter.all),
            );
          }),
        ],
      ),
      // Customers
      _page('/customers/new', (_) => const CustomerFormScreen()),
      _page('/customers/:id', (s) => CustomerDetailScreen(customerId: s.pathParameters['id']!)),
      _page('/customers/:id/edit', (s) => CustomerFormScreen(customerId: s.pathParameters['id']!)),
      // Prescriptions: the eye power records. Opened from the ☰ menu, a customer's
      // profile or an order; new orders are made on the Orders tab.
      _page('/prescriptions', (_) => const PrescriptionsScreen()),
      _page('/prescriptions/new', (s) => PrescriptionFormScreen(customerId: s.uri.queryParameters['customerId'])),
      _page('/prescriptions/:id', (s) => PrescriptionDetailScreen(prescriptionId: s.pathParameters['id']!)),
      _page('/prescriptions/:id/edit', (s) => PrescriptionFormScreen(prescriptionId: s.pathParameters['id']!)),
      // Orders. Stored as bills (one record goes from order to bill), so they
      // keep the /bills paths.
      _page(
        '/bills/new',
        (s) => BillFormScreen(
          customerId: s.uri.queryParameters['customerId'],
          prescriptionId: s.uri.queryParameters['rxId'],
        ),
      ),
      _page('/bills/:id', (s) => BillDetailScreen(billId: s.pathParameters['id']!)),
      _page('/bills/:id/edit', (s) => BillFormScreen(billId: s.pathParameters['id']!)),
      // Tools
      _page('/calculator', (_) => const CalculatorScreen()),
      _page('/price-list', (_) => const PriceListScreen()),
      _page('/settings', (_) => const SettingsScreen()),
      _page('/profile', (_) => const ProfileScreen()),
      _page('/about', (_) => const AboutScreen()),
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

StatefulShellBranch _branch(String path, Widget Function(GoRouterState) screen) => StatefulShellBranch(
  routes: [GoRoute(path: path, builder: (_, state) => screen(state))],
);

GoRoute _page(String path, Widget Function(GoRouterState) screen) =>
    GoRoute(path: path, parentNavigatorKey: _rootKey, builder: (_, state) => screen(state));

/// The scaffold around the tabs. Each tab's ☰ button opens its side menu, so the menu
/// covers the bottom bar too.
final shellScaffoldKey = GlobalKey<ScaffoldState>();

class _Shell extends StatelessWidget {
  const _Shell({required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      key: shellScaffoldKey,
      drawer: const AppMenu(),
      // Opened only from each tab's ☰ button: an edge swipe would fight with the back gesture.
      drawerEnableOpenDragGesture: false,
      // The app's name, fixed above every tab; each tab's own title sits below it.
      // A solid brand band in the accent colour, running up behind the status bar.
      appBar: AppBar(
        automaticallyImplyLeading: false, // The ☰ is on Home's own row, not here.
        centerTitle: true,
        toolbarHeight: 52,
        backgroundColor: t.accent,
        foregroundColor: t.onAccent,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        // Status-bar icons that read on the band: light on navy, dark on the pale dark-mode accent.
        systemOverlayStyle: dark ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
        title: Semantics(
          header: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.remove_red_eye_rounded, size: 20, color: t.onAccent),
              const SizedBox(width: Space.sm),
              Text(
                'OPTIBOOK',
                style: context.text.titleMedium?.copyWith(
                  color: t.onAccent,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 3,
                ),
              ),
            ],
          ),
        ),
      ),
      body: shell,
      // Pages scroll on under the bar, so a blurred bar has something to
      // show through it. Scaffold adds the bar's height to the pages' bottom
      // padding, which keeps their last rows and buttons clear of it.
      extendBody: true,
      // A floating pill: inset from the edges, above the gesture bar. Solid or
      // blurred, as chosen in Settings.
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.md),
        child: NavBarSurface(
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
                label: 'Home',
              ),
              NavigationDestination(
                icon: Icon(Icons.people_outline_rounded),
                selectedIcon: Icon(Icons.people_rounded),
                label: 'Customers',
              ),
              NavigationDestination(
                icon: Icon(Icons.assignment_outlined),
                selectedIcon: Icon(Icons.assignment_rounded),
                label: 'Orders',
              ),
              NavigationDestination(
                icon: Icon(Icons.receipt_long_outlined),
                selectedIcon: Icon(Icons.receipt_long_rounded),
                label: 'Bills',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
