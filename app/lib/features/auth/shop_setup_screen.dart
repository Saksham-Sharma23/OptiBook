import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/auth/auth_controller.dart';
import '../../data/auth/auth_service.dart';
import '../../widgets/common.dart';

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
      await ref.read(authControllerProvider.notifier).createShop(
            name: _name.text,
            phone: _phone.text,
            address: _address.text,
          );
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
    final stage = ref.watch(authControllerProvider);
    final user = stage is NeedsShop ? stage.user : null;
    final who = user?.email ?? user?.name ?? '';

    return PageScaffold(
      title: 'Set up your shop',
      large: false,
      subtitle: 'This appears on your bills. You can change it later in Settings.',
      actions: [
        TextButton(
          onPressed: _busy ? null : () => ref.read(authControllerProvider.notifier).signOut(),
          child: const Text('Sign out'),
        ),
      ],
      bottomBar: BottomActionBar(
        child: FilledButton(
          onPressed: _busy ? null : _create,
          child: _busy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Create shop'),
        ),
      ),
      slivers: [
        PagePad(
          top: Space.sm,
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _name,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  inputFormatters: [LengthLimitingTextInputFormatter(100)],
                  decoration: const InputDecoration(labelText: 'Shop name *', hintText: 'e.g. Drishti Opticals'),
                  validator: (v) => (v == null || v.trim().length < 2) ? 'Enter your shop’s name' : null,
                ),
                const SizedBox(height: Space.md),
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
                  style: const TextStyle(fontFeatures: tabular),
                  decoration: const InputDecoration(labelText: 'Shop phone', prefixText: '+91  '),
                ),
                const SizedBox(height: Space.md),
                TextFormField(
                  controller: _address,
                  maxLines: 2,
                  inputFormatters: [LengthLimitingTextInputFormatter(500)],
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Address'),
                ),
                const SizedBox(height: Space.xl),
                Note(
                  icon: Icons.verified_user_outlined,
                  text: who.isEmpty
                      ? 'Only people you add can see this shop’s data.'
                      : 'You’ll be the owner, signed in as $who. Only people you add can see this shop’s data.',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
