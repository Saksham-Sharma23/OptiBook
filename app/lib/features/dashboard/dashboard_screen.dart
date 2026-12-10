import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/router.dart' show shellScaffoldKey;
import '../../core/telemetry.dart';
import '../../data/auth/auth_controller.dart';
import '../../data/current_day.dart';
import '../../data/models/bill.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart' show SyncChip, friendlyError;
import '../../widgets/contact_actions.dart';
import '../../widgets/tab_header.dart' show NewOrderButton;
import '../account/app_menu.dart' show displayName, signedInUser;
import '../billing/customer_messages.dart' show greetingName;
import '../birthdays/birthdays_screen.dart';
import '../../data/birthdays.dart';

/// Orders waiting to be picked up, shown under "Up next". A short, limited
/// query: Home must not listen to every open order.
const _upNextLimit = 3;

/// Home: today's takings, what needs doing, and the shortcuts used all day.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Clarity.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final stats = ref.watch(dashboardStatsProvider);
    final shop = ref.watch(settingsProvider).value;
    final recent = ref.watch(latestBillsProvider);
    final ready = ref.watch(recentBillsProvider((limit: _upNextLimit, status: OrderStatus.ready))).value ?? const [];
    final demo = ref.watch(authControllerProvider) is DemoMode;
    final birthdays = ref.watch(upcomingBirthdaysProvider).value ?? const <UpcomingBirthday>[];

    // The page runs on under the shell's floating bottom bar, which adds its
    // height to the padding but not to the system's view padding (all a
    // floating button allows for). Lift the button by the bar.
    final mq = MediaQuery.of(context);
    final barInset = (mq.padding.bottom - mq.viewPadding.bottom).clamp(0.0, double.infinity);

    const pad = EdgeInsets.symmetric(horizontal: 20);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: c.ground,
        floatingActionButton: Padding(
          padding: EdgeInsets.only(bottom: barInset, right: 4),
          child: const NewOrderButton(),
        ),
        body: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            color: c.accent,
            backgroundColor: c.surface,
            // Dues and order counts are counted by the server, not live: pull
            // down to count again (e.g. after a change on another phone).
            onRefresh: () => ref.refresh(billTotalsProvider.future),
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(child: _Header(shopName: shop?.name ?? 'OptiBook', demo: demo)),
                SliverPadding(
                  padding: pad.copyWith(top: 18),
                  sliver: SliverToBoxAdapter(
                    child: switch (stats) {
                      AsyncValue(:final value?) => FadeSlideIn(child: _SalesCard(stats: value)),
                      AsyncValue(:final error?, :final stackTrace) => _LoadError(error: error, stack: stackTrace),
                      _ => const _Placeholder(height: 176, radius: CRadius.hero),
                    },
                  ),
                ),
                const SliverPadding(
                  padding: EdgeInsets.fromLTRB(20, 18, 20, 0),
                  sliver: SliverToBoxAdapter(child: FadeSlideIn(index: 1, child: _QuickActions())),
                ),
                if (!stats.hasError || stats.hasValue)
                  SliverPadding(
                    padding: pad,
                    sliver: SliverToBoxAdapter(
                      child: FadeSlideIn(index: 2, child: _NeedsAttention(stats: stats.value)),
                    ),
                  ),
                if (birthdays.isNotEmpty)
                  SliverPadding(
                    padding: pad.copyWith(top: 10),
                    sliver: SliverToBoxAdapter(
                      child: FadeSlideIn(index: 3, child: _BirthdaysCard(birthdays: birthdays)),
                    ),
                  ),
                if (ready.isNotEmpty)
                  SliverPadding(
                    padding: pad,
                    sliver: SliverToBoxAdapter(
                      child: FadeSlideIn(index: 3, child: _UpNext(orders: ready)),
                    ),
                  ),
                if (recent.value case final bills?)
                  SliverPadding(
                    padding: pad,
                    sliver: SliverToBoxAdapter(
                      child: FadeSlideIn(index: 4, child: _RecentOrders(bills: bills)),
                    ),
                  ),
                // Room to scroll the last row clear of the round button and the bottom bar.
                SliverToBoxAdapter(child: SizedBox(height: 104 + mq.padding.bottom)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// ☰, the date and the account at the top; the shop's name below them.
class _Header extends ConsumerWidget {
  const _Header({required this.shopName, required this.demo});
  final String shopName;
  final bool demo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Clarity.of(context);
    final user = signedInUser(ref);
    final day = ref.watch(currentDayProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 48,
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Menu',
                  // Opens the side menu, which the shell draws over the whole app.
                  onPressed: () => shellScaffoldKey.currentState?.openDrawer(),
                  icon: MenuGlyph(color: c.ink),
                ),
                const SizedBox(width: 2),
                Expanded(
                  child: Text(
                    DateFormat('EEEE, d MMMM').format(day),
                    style: inter(15, c.secondary, weight: FontWeight.w500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SyncChip(),
                Tooltip(
                  message: 'Your account',
                  child: Semantics(
                    button: true,
                    label: 'Your account',
                    excludeSemantics: true,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => context.push('/profile'),
                      child: InitialsAvatar(name: user == null ? '' : displayName(user), ink: true),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 10, top: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    shopName,
                    style: inter(32, c.ink, weight: FontWeight.w700, spacing: -1, height: 1.15),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (demo) ...[const SizedBox(height: 10), const _SampleDataPill()],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown in demo mode: nothing is kept, and a way back to sign in.
class _SampleDataPill extends ConsumerWidget {
  const _SampleDataPill();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Clarity.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? c.waiting : const Color(0xFF6E3F00);
    return Semantics(
      button: true,
      label: 'Sample data. Nothing you add is kept. Sign in',
      excludeSemantics: true,
      child: Material(
        color: c.waitingSoft,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => ref.read(authControllerProvider.notifier).signOut(),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(color: c.waiting, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Sample data, not saved',
                    style: inter(13, fg, weight: FontWeight.w500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Sign in',
                  style: inter(13, fg, weight: FontWeight.w600).copyWith(
                    decoration: TextDecoration.underline,
                    decorationColor: fg,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Today's sales, how much of it is paid, and the day's orders.
class _SalesCard extends StatelessWidget {
  const _SalesCard({required this.stats});
  final DashboardStats stats;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final s = stats;
    final paidShare = s.todaySales <= 0 ? 0.0 : ((s.todaySales - s.todayBalance) / s.todaySales).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(CRadius.hero),
        boxShadow: dark
            ? null
            : [
                BoxShadow(color: c.shadow.withValues(alpha: 0.04), blurRadius: 2, offset: const Offset(0, 1)),
                BoxShadow(color: c.shadow.withValues(alpha: 0.05), blurRadius: 30, offset: const Offset(0, 10)),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text("Today's sales", style: inter(14, c.secondary, weight: FontWeight.w500)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: AnimatedNumber(
              value: s.todaySales,
              format: money,
              style: inter(46, c.ink, weight: FontWeight.w600, spacing: -1.8, height: 1.15)
                  .copyWith(fontFeatures: clarityTabular),
            ),
          ),
          const SizedBox(height: 12),
          Semantics(
            label: '${(paidShare * 100).round()}% of today’s sales paid',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: Container(
                height: 6,
                color: c.track,
                alignment: Alignment.centerLeft,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: paidShare),
                  duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
                  curve: Motion.enter,
                  builder: (_, v, _) => FractionallySizedBox(
                    widthFactor: v,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: c.paid, borderRadius: BorderRadius.circular(3)),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _Figure(value: money(s.todayCollection), label: 'Collected')),
              Expanded(child: _Figure(value: money(s.todayBalance), label: 'To collect')),
              Expanded(child: _Figure(value: '${s.todayBills}', label: 'New orders')),
            ],
          ),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: inter(17, c.ink, weight: FontWeight.w600).copyWith(fontFeatures: clarityTabular),
          ),
        ),
        const SizedBox(height: 1),
        Text(label, style: inter(13, c.secondary), maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
    );
  }
}

/// New order, customer, eye power and the calculator: the day's shortcuts.
class _QuickActions extends StatelessWidget {
  const _QuickActions();

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _QuickAction(
          label: 'New order',
          semanticLabel: 'New order',
          primary: true,
          icon: Icon(Icons.add_rounded, size: 26, color: c.onAccent),
          onTap: () => context.push('/bills/new'),
        ),
        _QuickAction(
          label: 'Customer',
          semanticLabel: 'New customer',
          icon: Icon(Icons.person_add_alt_outlined, size: 24, color: c.ink),
          onTap: () => context.push('/customers/new'),
        ),
        _QuickAction(
          label: 'Eye power',
          semanticLabel: 'New prescription',
          icon: LensMark(size: 26, color: c.ink),
          onTap: () => context.push('/prescriptions/new'),
        ),
        _QuickAction(
          label: 'Calculator',
          semanticLabel: 'Power calculator',
          icon: Icon(Icons.calculate_outlined, size: 24, color: c.ink),
          onTap: () => context.push('/calculator'),
        ),
      ],
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.label,
    required this.semanticLabel,
    required this.icon,
    required this.onTap,
    this.primary = false,
  });
  final String label;
  final String semanticLabel;
  final Widget icon;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Expanded(
      child: Pressable(
        onTap: onTap,
        semanticLabel: semanticLabel,
        borderRadius: BorderRadius.circular(CRadius.card),
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                Container(
                  width: 58,
                  height: 58,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: primary ? c.accent : c.surface,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: icon,
                ),
                const SizedBox(height: 7),
                Text(
                  label,
                  style: inter(13, c.ink, weight: FontWeight.w500),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ready to collect, dues and orders in progress: each opens its list.
class _NeedsAttention extends StatelessWidget {
  const _NeedsAttention({required this.stats});

  /// Null while the counts load.
  final DashboardStats? stats;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final s = stats;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ClaritySectionLabel('Needs attention'),
        if (s == null)
          const Row(
            children: [
              Expanded(child: _Placeholder(height: 112)),
              SizedBox(width: 10),
              Expanded(child: _Placeholder(height: 112)),
              SizedBox(width: 10),
              Expanded(child: _Placeholder(height: 112)),
            ],
          )
        else
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _AttentionTile(
                    dot: c.waiting,
                    value: '${s.readyOrders}',
                    label: 'Ready to collect',
                    onTap: () => context.go('/orders?filter=ready'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _AttentionTile(
                    dot: c.due,
                    value: money(s.pendingDues),
                    valueColor: s.pendingDues > 0 ? c.due : null,
                    label: 'Dues · ${s.dueBills} bill${s.dueBills == 1 ? '' : 's'}',
                    onTap: () => context.go('/bills?filter=due'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _AttentionTile(
                    dot: c.accent,
                    value: '${s.inProgressOrders}',
                    label: 'In progress',
                    onTap: () => context.go('/orders?filter=inProgress'),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _AttentionTile extends StatelessWidget {
  const _AttentionTile({
    required this.dot,
    required this.value,
    required this.label,
    required this.onTap,
    this.valueColor,
  });
  final Color dot;
  final String value;
  final Color? valueColor;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Semantics(
      button: true,
      label: '$label: $value',
      excludeSemantics: true,
      child: Material(
        color: c.surface,
        borderRadius: BorderRadius.circular(CRadius.card),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                ),
                const SizedBox(height: 10),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: inter(22, valueColor ?? c.ink, weight: FontWeight.w600, spacing: -0.6)
                        .copyWith(fontFeatures: clarityTabular),
                  ),
                ),
                const SizedBox(height: 1),
                Text(label, style: inter(13, c.secondary, height: 1.3)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The week's birthdays, shown only when there are any: who and when, or that
/// everyone has been wished. Opens the list with a WhatsApp wish for each.
class _BirthdaysCard extends ConsumerWidget {
  const _BirthdaysCard({required this.birthdays});
  final List<UpcomingBirthday> birthdays;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Clarity.of(context);
    ref.watch(birthdayWishesProvider);
    final wishes = ref.read(birthdayWishesProvider.notifier);
    final n = birthdays.length;
    final today = birthdays.where((b) => b.today).length;
    final title = today == 0
        ? '$n birthday${n == 1 ? '' : 's'} this week'
        : (today == n ? '$n birthday${n == 1 ? '' : 's'} today' : '$today today · ${n - today} more this week');
    String when(UpcomingBirthday b) =>
        b.daysAway == 0 ? 'today' : (b.daysAway == 1 ? 'tomorrow' : DateFormat('EEE').format(b.date));
    final allWished = birthdays.every(wishes.wished);
    final names = birthdays.take(3).map((b) => '${greetingName(b.customer.name)} ${when(b)}').join(', ');
    final subtitle = allWished ? 'All wished ✓' : (n > 3 ? '$names +${n - 3}' : names);
    return Semantics(
      button: true,
      label: '$title. $subtitle',
      excludeSemantics: true,
      child: Material(
        color: c.surface,
        borderRadius: BorderRadius.circular(CRadius.card),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/birthdays'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: c.accentSoft, shape: BoxShape.circle),
                  child: Icon(Icons.cake_outlined, size: 21, color: c.accentText),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: inter(16, c.ink, weight: FontWeight.w600)),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: inter(14, allWished ? c.paid : c.secondary),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, size: 22, color: c.secondary.withValues(alpha: 0.6)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Orders ready for pick-up, with a button to call the customer.
class _UpNext extends StatelessWidget {
  const _UpNext({required this.orders});
  final List<Bill> orders;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ClaritySectionLabel('Up next'),
        ClarityGroup(
          indent: 70,
          children: [
            for (final b in orders)
              _PersonRow(
                name: b.customerName,
                subtitle: Text(
                  'Ready for pick-up · ${b.billNo}',
                  style: inter(14, c.waiting, weight: FontWeight.w500),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: b.customerMobile.trim().isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Call ${b.customerName}',
                        onPressed: () => callNumber(context, b.customerMobile),
                        style: IconButton.styleFrom(
                          backgroundColor: c.accentSoft,
                          fixedSize: const Size.square(40),
                          minimumSize: const Size.square(40),
                        ),
                        icon: Icon(Icons.call_outlined, size: 19, color: c.accentText),
                      ),
                onTap: () => context.push('/bills/${b.id}'),
              ),
          ],
        ),
      ],
    );
  }
}

/// The newest orders, and a way to all of them.
class _RecentOrders extends StatelessWidget {
  const _RecentOrders({required this.bills});
  final List<Bill> bills;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClaritySectionLabel(
          'Recent orders',
          trailing: TextButton(
            onPressed: () => context.go('/orders?filter=all'),
            style: TextButton.styleFrom(
              foregroundColor: c.accentText,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: inter(15, c.accentText, weight: FontWeight.w600),
            ),
            child: const Text('See all'),
          ),
        ),
        if (bills.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.card)),
            child: Column(
              children: [
                Text('No orders yet', style: inter(16, c.ink, weight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(
                  'Orders you take will appear here.',
                  style: inter(14, c.secondary),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          )
        else
          ClarityGroup(
            indent: 70,
            children: [for (final b in bills) _OrderRow(bill: b)],
          ),
      ],
    );
  }
}

class _OrderRow extends StatelessWidget {
  const _OrderRow({required this.bill});
  final Bill bill;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final b = bill;
    final (payLabel, payColor) = !b.priced
        ? ('No price yet', c.secondary)
        : !b.hasDue
        ? ('Paid', c.paid)
        : b.isBilled
        ? ('${money(b.balance)} due', c.due)
        : ('${money(b.balance)} on pick-up', c.secondary);
    return _PersonRow(
      name: b.customerName,
      subtitle: Text(
        '${b.status.label} · ${relativeDay(b.date)}',
        style: inter(14, c.secondary),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            b.priced ? money(b.total) : '—',
            style: inter(16, c.ink, weight: FontWeight.w600).copyWith(fontFeatures: clarityTabular),
          ),
          const SizedBox(height: 2),
          Text(
            payLabel,
            style: inter(13, payColor, weight: FontWeight.w500).copyWith(fontFeatures: clarityTabular),
          ),
        ],
      ),
      onTap: () => context.push('/bills/${b.id}'),
    );
  }
}

/// A row led by someone's initials: name, a line below it, and something on the right.
class _PersonRow extends StatelessWidget {
  const _PersonRow({required this.name, required this.subtitle, required this.onTap, this.trailing});
  final String name;
  final Widget subtitle;
  final Widget? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            InitialsAvatar(name: name),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: inter(16, c.ink, weight: FontWeight.w500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 1),
                  subtitle,
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          ],
        ),
      ),
    );
  }
}

/// A quiet block the shape of what is loading, so the page doesn't jump.
class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.height, this.radius = CRadius.card});
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    decoration: BoxDecoration(color: Clarity.of(context).surface, borderRadius: BorderRadius.circular(radius)),
  );
}

/// The figures couldn't be counted (offline on first open, or refused).
class _LoadError extends StatelessWidget {
  const _LoadError({required this.error, this.stack});
  final Object error;
  final StackTrace? stack;

  @override
  Widget build(BuildContext context) {
    Telemetry.error(error, stack ?? StackTrace.current, reason: 'Could not load Home');
    final c = Clarity.of(context);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.hero)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.cloud_off_rounded, color: c.due, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Couldn’t count today’s figures', style: inter(16, c.ink, weight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(friendlyError(error), style: inter(14, c.secondary, height: 1.35)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
