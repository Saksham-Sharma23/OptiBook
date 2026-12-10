import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/motion.dart';
import '../../data/birthdays.dart';
import '../../data/current_day.dart';
import '../../data/prefs.dart';
import '../../data/providers.dart';
import '../../widgets/clarity_page.dart';
import '../../widgets/common.dart' show toast;
import '../../widgets/contact_actions.dart';
import '../billing/customer_messages.dart';

/// Customers whose birthday is in the next [kBirthdayDays] days, soonest first. One
/// query for those days' birthdays: only the matching customers are read.
final upcomingBirthdaysProvider = StreamProvider<List<UpcomingBirthday>>((ref) {
  final day = ref.watch(currentDayProvider);
  final keys = birthdayKeysFrom(day).keys.toList();
  return ref.watch(customerRepositoryProvider).watchBirthdays(keys).map((l) => upcomingBirthdays(l, day));
});

/// Who has been wished this time round, kept on this phone (cleared on sign-out).
final birthdayWishesProvider = NotifierProvider<BirthdayWishes, Map<String, int>>(BirthdayWishes.new);

class BirthdayWishes extends Notifier<Map<String, int>> {
  @override
  Map<String, int> build() {
    final raw = ref.watch(prefsProvider)?.getString(kBirthdaysWishedPref);
    if (raw == null) return const {};
    try {
      return (jsonDecode(raw) as Map).map((k, v) => MapEntry('$k', (v as num).toInt()));
    } catch (_) {
      return const {};
    }
  }

  bool wished(UpcomingBirthday b) => state[b.customer.id] == b.date.year;

  Future<void> mark(UpcomingBirthday b) async {
    // Only this year's and last year's are worth keeping (a late-December birthday
    // seen in January); older ticks are dropped so the list stays small.
    final keep = {
      for (final e in state.entries)
        if (e.value >= b.date.year - 1) e.key: e.value,
      b.customer.id: b.date.year,
    };
    state = keep;
    await ref.read(prefsProvider)?.setString(kBirthdaysWishedPref, jsonEncode(keep));
  }
}

/// Opens WhatsApp with the birthday wish in the chosen style, and ticks the customer off
/// once WhatsApp has opened.
Future<void> sendBirthdayWish(BuildContext context, WidgetRef ref, UpcomingBirthday b) async {
  final shop = ref.read(settingsProvider).value ?? await ref.read(settingsRepositoryProvider).get();
  if (!context.mounted) return;
  final text = birthdayWish(b.customer, shop, ref.read(birthdayStyleProvider), ref.read(birthdayCustomProvider));
  if (await openWhatsApp(context, b.customer.mobile, text)) {
    Motion.confirm();
    await ref.read(birthdayWishesProvider.notifier).mark(b);
  }
}

/// "Today", "Tomorrow", or the weekday and date.
String birthdayWhen(UpcomingBirthday b) => switch (b.daysAway) {
  0 => 'Today',
  1 => 'Tomorrow',
  _ => DateFormat('EEEE d MMM').format(b.date),
};

/// Home → Birthdays: the next week's birthdays, grouped by day, each with a WhatsApp wish.
class BirthdaysScreen extends ConsumerWidget {
  const BirthdaysScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final birthdays = ref.watch(upcomingBirthdaysProvider);
    final wishes = ref.watch(birthdayWishesProvider.notifier);
    ref.watch(birthdayWishesProvider);
    final days = <int, List<UpcomingBirthday>>{};
    for (final b in birthdays.value ?? const <UpcomingBirthday>[]) {
      (days[b.daysAway] ??= []).add(b);
    }
    return ClarityPage(
      title: 'Birthdays',
      children: [
        if (birthdays.isLoading && !birthdays.hasValue)
          const Padding(
            padding: EdgeInsets.only(top: 40),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (birthdays.hasError && !birthdays.hasValue)
          const Padding(
            padding: EdgeInsets.only(top: 18),
            child: ClarityFootnote('Couldn’t load birthdays. Check the internet connection and try again.'),
          )
        else if (days.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 18),
            child: ClarityFootnote(
              'No birthdays in the next 7 days. Birthdays come from the date of birth on each customer’s '
              'details, so add it when customers share it.',
            ),
          )
        else ...[
          for (final e in days.entries) ...[
            ClaritySectionLabel(birthdayWhen(e.value.first), top: e.key == days.keys.first ? 18 : 22),
            ClarityGroup(
              indent: 70,
              children: [
                for (final b in e.value)
                  BirthdayRow(birthday: b, wished: wishes.wished(b), onWish: () => sendBirthdayWish(context, ref, b)),
              ],
            ),
          ],
          const SizedBox(height: 14),
          const ClarityFootnote(
            'WhatsApp opens with the wish filled in; you press Send. Choose how it sounds in '
            'Settings → Customer messages.',
          ),
        ],
      ],
    );
  }
}

/// One birthday: the customer, the age they turn, and Wish (or "Wished ✓").
class BirthdayRow extends StatelessWidget {
  const BirthdayRow({super.key, required this.birthday, required this.wished, required this.onWish});
  final UpcomingBirthday birthday;
  final bool wished;
  final VoidCallback onWish;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final b = birthday;
    final turning = b.turning;
    final detail = [
      if (turning != null && turning > 0) 'Turns $turning',
      if (b.customer.mobile.isEmpty) 'No mobile number',
    ].join(' · ');
    return InkWell(
      onTap: () => context.push('/customers/${b.customer.id}'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            InitialsAvatar(name: b.customer.name),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    b.customer.name,
                    style: inter(16, c.ink, weight: FontWeight.w500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (detail.isNotEmpty) ...[
                    const SizedBox(height: 1),
                    Text(detail, style: inter(14, c.secondary), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (wished)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.check_rounded, size: 18, color: c.paid),
                    const SizedBox(width: 4),
                    Text('Wished', style: inter(14, c.paid, weight: FontWeight.w600)),
                  ],
                ),
              )
            else
              TextButton.icon(
                onPressed: b.customer.mobile.isEmpty
                    ? () => toast(context, 'Add ${b.customer.name}’s mobile number to wish them on WhatsApp.')
                    : onWish,
                style: TextButton.styleFrom(
                  foregroundColor: c.accentText,
                  backgroundColor: c.accentSoft,
                  textStyle: inter(14, c.accentText, weight: FontWeight.w600),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(0, 36),
                ),
                icon: const Icon(Icons.cake_outlined, size: 17),
                label: const Text('Wish'),
              ),
          ],
        ),
      ),
    );
  }
}
