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
          _branch('/prescriptions', (_) => const PrescriptionsScreen()),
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
      // Prescriptions
      _page('/prescriptions/new', (s) => PrescriptionFormScreen(customerId: s.uri.queryParameters['customerId'])),
      _page('/prescriptions/:id', (s) => PrescriptionDetailScreen(prescriptionId: s.pathParameters['id']!)),
      _page('/prescriptions/:id/edit', (s) => PrescriptionFormScreen(prescriptionId: s.pathParameters['id']!)),
      // Bills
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

/// The scaffold around the tabs. Home's ☰ button opens its side menu, so the menu
/// covers the bottom bar too.
final shellScaffoldKey = GlobalKey<ScaffoldState>();

/// The prescriptions tab's icon: the letters "Rx", sized and coloured like the
/// other tab icons (it takes their colour from the bar's icon theme).
class _RxMark extends StatelessWidget {
  const _RxMark({this.selected = false});
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final icon = IconTheme.of(context);
    final size = icon.size ?? 24;
    return SizedBox.square(
      dimension: size,
      child: Center(
        child: Text(
          'Rx',
          textScaler: TextScaler.noScaling, // An icon, so it keeps its size like the others.
          style: TextStyle(
            color: icon.color,
            fontSize: size * 0.8,
            height: 1,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            letterSpacing: -0.5,
          ),
        ),
      ),
    );
  }
}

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
      // Opened only from Home's ☰ button: an edge swipe would fight with the back gesture.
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
      // A floating pill: inset from the edges, above the gesture bar, on the page colour.
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.md),
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: t.surface,
            shape: StadiumBorder(side: BorderSide(color: t.border)),
            shadows: [
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.4 : 0.08),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipPath(
            clipper: const ShapeBorderClipper(shape: StadiumBorder()),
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
                  icon: _RxMark(),
                  selectedIcon: _RxMark(selected: true),
                  label: 'Prescriptions',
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
      ),
    );
  }
}
