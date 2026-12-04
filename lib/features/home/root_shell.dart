import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/strings.dart';
import '../../core/theme/app_theme.dart';
import '../../data/cyclos/cyclos_inbox_api.dart';
import '../inbox/inbox_screen.dart';
import '../transfer/transfer_screen.dart';
import 'home_screen.dart';

/// App shell with the bottom navigation bar. Four destinations:
/// Home (dashboard), Finance (the ACAO areas + statements), Inbox
/// (notifications + payment requests, with the unread badge), and More
/// (the full menu). Sub-pages are still pushed on top with context.push,
/// so they cover the bar as before.
class RootShell extends ConsumerStatefulWidget {
  const RootShell({super.key});

  @override
  ConsumerState<RootShell> createState() => _RootShellState();
}

class _RootShellState extends ConsumerState<RootShell> {
  int _index = 0;

  static const _pages = [HomeScreen(), FinanceScreen(), InboxScreen(), MoreScreen()];

  @override
  Widget build(BuildContext context) {
    final s = S.of(ref);
    final b = ref.watch(inboxBadgeProvider).valueOrNull;
    final n = (b?.unread ?? 0) + (b?.requests ?? 0);

    return Scaffold(
      body: IndexedStack(index: _index, children: _pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home),
            label: s.t('home'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.account_balance_outlined),
            selectedIcon: const Icon(Icons.account_balance),
            label: s.t('finance'),
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: n > 0,
              label: Text(n > 99 ? '99+' : '$n'),
              child: const Icon(Icons.notifications_outlined),
            ),
            selectedIcon: const Icon(Icons.notifications),
            label: s.t('inbox'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.menu),
            label: s.t('more'),
          ),
        ],
      ),
    );
  }
}

/// Finance tab: the money areas that used to be buried in the home scroll.
class FinanceScreen extends ConsumerWidget {
  const FinanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(ref);
    Widget card(IconData icon, String title, String subtitle, String route) => Card(
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: AppColors.goldLight,
              foregroundColor: AppColors.greenDark,
              child: Icon(icon),
            ),
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(subtitle),
            trailing: const Icon(Icons.chevron_right, color: AppColors.muted),
            onTap: () => context.push(route),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: Text(s.t('finance'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            card(Icons.savings_outlined, s.t('loansSavings'), s.t('loansSavingsHint'), '/acao'),
            const SizedBox(height: 8),
            card(Icons.pie_chart_outline, s.t('sharesInvestments'), s.t('sharesInvestmentsHint'),
                '/acao/holdings'),
            const SizedBox(height: 8),
            card(Icons.receipt_long_outlined, s.t('statements'), s.t('statementsHint'), '/statement'),
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: AppColors.goldLight,
                  foregroundColor: AppColors.greenDark,
                  child: Icon(Icons.swap_horiz),
                ),
                title: Text(s.t('betweenAccounts'),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(s.t('betweenAccountsHint')),
                trailing: const Icon(Icons.chevron_right, color: AppColors.muted),
                onTap: () =>
                    context.push('/transfer', extra: const TransferArgs(toSelf: true)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// More tab: the full menu, as thumb-friendly rows instead of a popup.
class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(ref);
    ListTile item(IconData icon, String label, String action, {Color? color}) => ListTile(
          leading: Icon(icon, color: color),
          title: Text(label, style: color == null ? null : TextStyle(color: color)),
          trailing: const Icon(Icons.chevron_right, color: AppColors.muted),
          onTap: () => runHomeMenuAction(context, ref, s, action),
        );
    return Scaffold(
      appBar: AppBar(title: Text(s.t('more'))),
      body: SafeArea(
        child: ListView(
          children: [
            item(Icons.location_on_outlined, s.t('findAgent'), 'agents'),
            item(Icons.swap_horiz, s.t('betweenAccounts'), 'self'),
            item(Icons.verified_user_outlined, s.t('verifyId'), 'kyc'),
            item(Icons.fact_check_outlined, 'Verify a receipt', 'verify'),
            const Divider(),
            item(Icons.translate, 'English / Français', 'lang'),
            item(Icons.description_outlined, s.t('termsLink'), 'terms'),
            item(Icons.privacy_tip_outlined, s.t('confidentialityLink'), 'confidentiality'),
            item(Icons.shield_outlined, s.t('privacyLink'), 'privacy'),
            item(Icons.person_off_outlined, s.t('closeAccountLink'), 'close'),
            const Divider(),
            item(Icons.info_outline, 'About this app', 'about'),
            item(Icons.logout, s.t('logout'), 'logout', color: AppColors.debit),
          ],
        ),
      ),
    );
  }
}
