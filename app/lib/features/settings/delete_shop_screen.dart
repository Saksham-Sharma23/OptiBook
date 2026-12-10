import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../data/auth/auth_controller.dart';
import '../../data/auth/auth_service.dart';
import '../../data/providers.dart';
import '../../widgets/clarity_page.dart';
import 'export_data.dart';

/// "Delete my shop": removes the shop's data and the owner's account for good.
/// Google Play requires apps with accounts to offer this inside the app.
class DeleteShopScreen extends ConsumerStatefulWidget {
  const DeleteShopScreen({super.key});

  @override
  ConsumerState<DeleteShopScreen> createState() => _DeleteShopScreenState();
}

class _DeleteShopScreenState extends ConsumerState<DeleteShopScreen> {
  final _name = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _step;
  String? _error;

  static const _steps = {
    'bills': 'Deleting bills…',
    'prescriptions': 'Deleting prescriptions…',
    'customers': 'Deleting customers…',
    'trash': 'Emptying the Trash…',
    'invites': 'Removing invites…',
    'members': 'Removing staff access…',
    'shop': 'Deleting the shop…',
    'account': 'Deleting your account…',
  };

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  static String _norm(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  Future<void> _delete(String shopName) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(authControllerProvider.notifier)
          .deleteShopAndAccount(
            password: _password.text,
            onProgress: (s) {
              if (mounted) setState(() => _step = _steps[s]);
            },
          );
      // Signed out now: the router takes the phone back to the sign-in screen.
    } on AuthCancelled {
      // Closed the Google picker: nothing was deleted.
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error =
              'Could not finish deleting. Check your internet connection and try again; '
              'what is left can still be deleted.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _step = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final stage = ref.watch(authControllerProvider);
    final user = stage is SignedIn ? stage.user : null;
    final shopName = ref.watch(settingsProvider).value?.name ?? '';
    final counts = ref.watch(recordCountsProvider).value;
    final matches = shopName.isNotEmpty && _norm(_name.text) == _norm(shopName);
    final ready = matches && (user?.usesPassword != true || _password.text.isNotEmpty);
    String n(int? v, String what) => v == null ? 'All $what' : '$v $what';
    // The dark theme's red is light, so it takes dark text.
    final onDanger = Theme.of(context).brightness == Brightness.dark ? const Color(0xFF1F0B09) : Colors.white;

    Widget point(String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 6,
            height: 6,
            margin: const EdgeInsets.only(top: 8),
            decoration: BoxDecoration(color: c.due, shape: BoxShape.circle),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: inter(15, c.ink, height: 1.4))),
        ],
      ),
    );

    final delete = FilledButton(
      onPressed: _busy || !ready ? null : () => _delete(shopName),
      style: FilledButton.styleFrom(
        backgroundColor: c.due,
        foregroundColor: onDanger,
        disabledBackgroundColor: c.dueSoft,
        disabledForegroundColor: c.due.withValues(alpha: _busy ? 1 : 0.6),
        minimumSize: const Size.fromHeight(56),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(CRadius.button)),
        textStyle: inter(17, onDanger, weight: FontWeight.w600),
      ),
      child: _busy
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: c.due)),
                const SizedBox(width: 12),
                Text(_step ?? 'Checking…'),
              ],
            )
          : const Text('Delete shop and account'),
    );

    return ClarityPage(
      bottom: delete,
      children: [
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: IconTile(
            icon: Icon(Icons.delete_forever_outlined, color: c.due, size: 28),
            color: c.dueSoft,
            size: 56,
          ),
        ),
        const SizedBox(height: 16),
        Semantics(
          header: true,
          child: Text(
            shopName.isEmpty ? 'Delete your shop?' : 'Delete $shopName?',
            style: inter(28, c.ink, weight: FontWeight.w700, spacing: -0.8, height: 1.2),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'This can’t be undone. Everything below is deleted for good, from every phone.',
          style: inter(16, c.secondary, height: 1.45),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.card)),
          child: Column(
            children: [
              point('${n(counts?.customers, 'customers')}, with their prescriptions and bills'),
              point('Everything in the Trash, and staff access to the shop'),
              point('Your OptiBook account${user?.email == null ? '' : ', ${user!.email}'}'),
            ],
          ),
        ),
        const ClarityFootnote(
          'Prescription photos stay in your Google Drive, in the OptiBook folder. Delete that folder yourself if you '
          'don’t need them. Files you exported are not affected.',
        ),
        const SizedBox(height: 18),
        ClarityButton(
          label: 'Export your data first',
          kind: ClarityButtonKind.plain,
          onPressed: _busy ? null : () => exportData(context, ref),
        ),
        const SizedBox(height: 28),
        ClarityGroup(
          children: [
            ClarityFormField(
              label: 'Type “$shopName” to confirm',
              hint: shopName,
              controller: _name,
              enabled: !_busy,
              textCapitalization: TextCapitalization.words,
            ),
            if (user?.usesPassword == true)
              ClarityFormField(
                label: 'Your password',
                controller: _password,
                enabled: !_busy,
                obscureText: true,
                onChanged: (_) => setState(() {}),
              ),
          ],
        ),
        if (user?.usesPassword != true)
          const ClarityFootnote('You’ll be asked to choose your Google account once more.'),
        if (_error != null) ...[const SizedBox(height: 14), ClarityNotice(danger: true, text: _error!)],
      ],
    );
  }
}
