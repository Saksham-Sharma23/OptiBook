import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../data/auth/auth_controller.dart';
import '../../data/auth/auth_service.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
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
      await ref.read(authControllerProvider.notifier).deleteShopAndAccount(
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
        setState(() => _error = 'Could not finish deleting. Check your internet connection and try again; '
            'what is left can still be deleted.');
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
    final t = context.tokens;
    final stage = ref.watch(authControllerProvider);
    final user = stage is SignedIn ? stage.user : null;
    final shopName = ref.watch(settingsProvider).value?.name ?? '';
    final counts = ref.watch(recordCountsProvider).value;
    final matches = shopName.isNotEmpty && _norm(_name.text) == _norm(shopName);
    final ready = matches && (user?.usesPassword != true || _password.text.isNotEmpty);
    String n(int? v, String what) => v == null ? 'All $what' : '$v $what';
    // The dark theme's red is light, so it takes dark text.
    final onDanger = Theme.of(context).brightness == Brightness.dark ? const Color(0xFF1F0B09) : Colors.white;

    Widget point(IconData icon, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: t.textSecondary),
              const SizedBox(width: Space.md),
              Expanded(child: Text(text, style: context.text.bodyLarge)),
            ],
          ),
        );

    return PageScaffold(
      title: 'Delete shop',
      large: false,
      bottomBar: BottomActionBar(
        child: FilledButton(
          style: FilledButton.styleFrom(backgroundColor: t.danger, foregroundColor: onDanger),
          onPressed: _busy || !ready ? null : () => _delete(shopName),
          child: _busy
              ? Row(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: onDanger),
                  ),
                  const SizedBox(width: Space.md),
                  Text(_step ?? 'Checking…'),
                ])
              : const Text('Delete shop and account'),
        ),
      ),
      slivers: [
        PagePad(
          top: Space.sm,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('This deletes $shopName for good. It cannot be undone.', style: context.text.titleMedium),
              const SizedBox(height: Space.md),
              Panel(
                child: Column(children: [
                  point(Icons.people_outline_rounded, '${n(counts?.customers, 'customers')}, with their prescriptions and bills'),
                  point(Icons.delete_outline_rounded, 'Everything in the Trash, and staff access to the shop'),
                  point(Icons.account_circle_outlined, 'Your OptiBook account${user?.email == null ? '' : ' (${user!.email})'}'),
                ]),
              ),
              const SizedBox(height: Space.md),
              const Note(
                icon: Icons.add_to_drive_outlined,
                text: 'Prescription photos stay in your Google Drive, in the OptiBook folder. Delete that folder '
                    'yourself if you don’t need them. Files you exported are not affected.',
              ),
              const SizedBox(height: Space.md),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _busy ? null : () => exportData(context, ref),
                icon: const Icon(Icons.file_download_outlined, size: 20),
                label: const Text('Export your data first'),
              ),
              const SizedBox(height: Space.xl),
              TextField(
                controller: _name,
                enabled: !_busy,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: 'Type “$shopName” to confirm'),
              ),
              if (user?.usesPassword == true) ...[
                const SizedBox(height: Space.md),
                TextField(
                  controller: _password,
                  enabled: !_busy,
                  obscureText: true,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'Your password'),
                ),
              ] else ...[
                const SizedBox(height: Space.sm),
                Text('You’ll be asked to choose your Google account once more.', style: context.text.bodySmall),
              ],
              if (_error != null) ...[
                const SizedBox(height: Space.md),
                Note(icon: Icons.error_outline_rounded, tone: 'danger', text: _error!),
              ],
              const SizedBox(height: Space.xl),
            ],
          ),
        ),
      ],
    );
  }
}
