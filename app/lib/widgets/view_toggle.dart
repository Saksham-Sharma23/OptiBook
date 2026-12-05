import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/motion.dart';
import '../data/prefs.dart';

/// How a page shows its records: cards in a grid, or one compact row each.
enum ViewLayout { grid, list }

/// The layout chosen for one page, keyed by a name such as 'prescriptions'.
/// Saved on the phone, so it survives restarts and sign-out, like the theme.
final viewLayoutProvider = NotifierProvider.family<ViewLayoutNotifier, ViewLayout, String>(ViewLayoutNotifier.new);

class ViewLayoutNotifier extends Notifier<ViewLayout> {
  ViewLayoutNotifier(this.page);
  final String page;

  String get _key => 'viewLayout.$page';

  @override
  ViewLayout build() {
    final saved = ref.watch(prefsProvider)?.getString(_key);
    return ViewLayout.values.firstWhere((l) => l.name == saved, orElse: () => ViewLayout.grid);
  }

  Future<void> toggle() async {
    state = state == ViewLayout.grid ? ViewLayout.list : ViewLayout.grid;
    await ref.read(prefsProvider)?.setString(_key, state.name);
  }
}

/// App-bar button that switches a page between grid and list, as in Drive or
/// Files: it shows the layout you would switch *to*.
class ViewToggleButton extends ConsumerWidget {
  const ViewToggleButton({super.key, required this.page});
  final String page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final grid = ref.watch(viewLayoutProvider(page)) == ViewLayout.grid;
    return IconButton(
      tooltip: grid ? 'List view' : 'Grid view',
      onPressed: () {
        Motion.tick();
        ref.read(viewLayoutProvider(page).notifier).toggle();
      },
      icon: AnimatedSwitcher(
        duration: Motion.reduced(context) ? Duration.zero : Motion.fast,
        transitionBuilder: (child, a) => FadeTransition(
          opacity: a,
          child: ScaleTransition(scale: a, child: child),
        ),
        child: Icon(grid ? Icons.view_agenda_outlined : Icons.grid_view_rounded, key: ValueKey(grid)),
      ),
    );
  }
}
