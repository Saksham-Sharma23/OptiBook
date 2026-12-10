import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/motion.dart';
import '../../data/auth/auth_controller.dart';
import '../../data/auth/auth_service.dart';
import '../../widgets/clarity_page.dart';
import '../../widgets/common.dart' show friendlyError, toast;

/// First sign-in: create the shop this account will own.
class ShopSetupScreen extends ConsumerStatefulWidget {
  const ShopSetupScreen({super.key});

  @override
  ConsumerState<ShopSetupScreen> createState() => _ShopSetupScreenState();
}

class _ShopSetupScreenState extends ConsumerState<ShopSetupScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(authControllerProvider.notifier)
          .createShop(name: _name.text, phone: _phone.text, address: _address.text);
      Motion.confirm();
    } on AuthFailure catch (e) {
      if (mounted) toast(context, e.message);
    } catch (e) {
      if (mounted) toast(context, friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final stage = ref.watch(authControllerProvider);
    final user = stage is NeedsShop ? stage.user : null;
    final who = user?.email ?? user?.name ?? '';
    final name = _name.text.trim();

    return ClarityPage(
      actions: [
        TopBarButton(
          label: 'Sign out',
          onPressed: _busy ? null : () => ref.read(authControllerProvider.notifier).signOut(),
        ),
      ],
      title: 'Set up your shop',
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.verified_user_outlined, size: 18, color: c.secondary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    who.isEmpty
                        ? 'Only people you add can see this shop’s data.'
                        : 'You’ll be the owner, signed in as $who. Only people you add can see this shop’s data.',
                    style: inter(14, c.secondary, height: 1.45),
                  ),
                ),
              ],
            ),
          ),
          ClarityButton(label: 'Create shop', busy: _busy, onPressed: _busy ? null : _create),
        ],
      ),
      children: [
        Text(
          'This appears on your bills. You can change it later in Settings.',
          style: inter(16, c.secondary, height: 1.45),
        ),
        const SizedBox(height: 22),
        Form(
          key: _form,
          child: ClarityGroup(
            children: [
              ClarityFormField(
                label: 'Shop name',
                hint: 'e.g. Drishti Opticals',
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                inputFormatters: [LengthLimitingTextInputFormatter(100)],
                onChanged: (_) => setState(() {}),
                validator: (v) => (v == null || v.trim().length < 2) ? 'Enter your shop’s name' : null,
              ),
              ClarityFormField(
                label: 'Shop phone',
                hint: '98765 00000',
                controller: _phone,
                prefixText: '+91  ',
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
                tabular: true,
              ),
              ClarityFormField(
                label: 'Address',
                hint: 'Shop no., market, city',
                controller: _address,
                maxLines: 3,
                inputFormatters: [LengthLimitingTextInputFormatter(500)],
                textCapitalization: TextCapitalization.sentences,
              ),
            ],
          ),
        ),
        const ClaritySectionLabel('On your bills'),
        // A live preview: the name as it will head every bill.
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(16)),
          child: Row(
            children: [
              const AppMarkTile(size: 44, shadow: false),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isEmpty ? 'Your shop’s name' : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: inter(17, name.isEmpty ? c.secondary : c.ink, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text('Bill INV-0001 · Rx RX-0001', style: inter(14, c.secondary)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
