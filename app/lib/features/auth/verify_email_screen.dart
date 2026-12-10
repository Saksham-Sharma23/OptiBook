import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/motion.dart';
import '../../data/auth/auth_controller.dart';
import '../../data/auth/auth_service.dart';
import '../../widgets/clarity_page.dart';
import '../../widgets/common.dart' show toast;

/// Email/password sign-up: confirm the address before a shop can be created.
class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({super.key});

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  bool _checking = false;
  bool _sending = false;

  Future<void> _check() async {
    setState(() => _checking = true);
    try {
      final ok = await ref.read(authControllerProvider.notifier).checkVerification();
      if (ok) {
        Motion.confirm();
      } else if (mounted) {
        toast(context, 'Not confirmed yet. Open the link in the email, then tap here again.');
      }
    } on AuthFailure catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _resend() async {
    setState(() => _sending = true);
    try {
      await ref.read(authControllerProvider.notifier).resendVerification();
      if (mounted) toast(context, 'Sent. Check your inbox and spam folder.');
    } on AuthFailure catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final stage = ref.watch(authControllerProvider);
    final email = stage is NeedsVerification ? stage.user.email : null;
    final busy = _checking || _sending;
    final signOut = busy ? null : () => ref.read(authControllerProvider.notifier).signOut();

    return ClarityPage(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClarityButton(label: 'I’ve confirmed it', busy: _checking, onPressed: busy ? null : _check),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TopBarButton(label: 'Send the link again', busy: _sending, onPressed: busy ? null : _resend),
              TopBarButton(label: 'Use another account', color: c.secondary, onPressed: signOut),
            ],
          ),
        ],
      ),
      children: [
        const SizedBox(height: 40),
        Center(
          child: Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(color: c.accentSoft, shape: BoxShape.circle),
            child: Icon(Icons.mark_email_unread_outlined, color: c.accentText, size: 40),
          ),
        ),
        const SizedBox(height: 28),
        Semantics(
          header: true,
          child: Text(
            'Confirm your email',
            textAlign: TextAlign.center,
            style: inter(30, c.ink, weight: FontWeight.w700, spacing: -0.9),
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: 'We sent a link to '),
                  TextSpan(
                    text: email ?? 'your email',
                    style: inter(17, c.ink, weight: FontWeight.w600),
                  ),
                  const TextSpan(text: '. Open it on this phone or any device, then come back here.'),
                ],
              ),
              textAlign: TextAlign.center,
              style: inter(17, c.secondary, height: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 28),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(16)),
          child: Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: c.waiting, shape: BoxShape.circle),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text('Waiting for you to confirm', style: inter(15, c.ink))),
            ],
          ),
        ),
        const ClarityFootnote(
          'This keeps other people from setting up a shop in your name. No email? Check the spam folder.',
          center: true,
        ),
      ],
    );
  }
}
