import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../data/acao/acao_api.dart';
import '../auth/auth_controller.dart';
import '../common/widgets.dart';
import 'savings_pdf.dart';

final acaoAccountsProvider = FutureProvider.autoDispose<List<AcaoSavingsAccount>>(
    (ref) => ref.watch(acaoApiProvider).savingsAccounts());
final acaoApplicationsProvider = FutureProvider.autoDispose<List<AcaoLoanApplication>>(
    (ref) => ref.watch(acaoApiProvider).loanApplications());
final acaoLoansProvider =
    FutureProvider.autoDispose<List<AcaoLoan>>((ref) => ref.watch(acaoApiProvider).loans());
final acaoDepositsProvider = FutureProvider.autoDispose.family<List<AcaoDeposit>, String>(
    (ref, accountId) => ref.watch(acaoApiProvider).deposits(accountId: accountId));
final acaoSchedulesProvider = FutureProvider.autoDispose.family<List<AcaoSchedule>, String>(
    (ref, accountId) => ref.watch(acaoApiProvider).schedules(accountId: accountId));

final _df = DateFormat('d MMM y');

String _statusLabel(String s) => switch (s) {
      'active' => 'Active',
      'matured' => 'Matured',
      'closed' => 'Closed',
      'pending' => 'Under review',
      'approved' => 'Approved',
      'granted' => 'Granted',
      'rejected' => 'Not approved',
      'withdrawn' => 'Withdrawn',
      'repaid' => 'Repaid',
      'delinquent' => 'Overdue',
      _ => s.isEmpty ? '' : '${s[0].toUpperCase()}${s.substring(1).replaceAll('_', ' ')}',
    };

Color _statusColor(String s) => switch (s) {
      'active' || 'granted' || 'approved' || 'repaid' => AppColors.credit,
      'rejected' || 'delinquent' => AppColors.debit,
      _ => AppColors.muted,
    };

Widget _chip(String status) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: _statusColor(status).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(_statusLabel(status),
          style: TextStyle(color: _statusColor(status), fontSize: 12, fontWeight: FontWeight.w700)),
    );

/// Savings (ACAO) and loans from Nchemty's platform (acao.nchemty.com).
class SavingsLoansScreen extends StatelessWidget {
  const SavingsLoansScreen({super.key, this.initialTab = 0});
  final int initialTab;

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        initialIndex: initialTab,
        child: Scaffold(
          appBar: AppBar(
            title: Text(tr('Savings & loans', 'Épargne et prêts')),
            bottom: const TabBar(tabs: [Tab(text: 'Savings'), Tab(text: 'Loans')]),
          ),
          body: const TabBarView(children: [_SavingsTab(), _LoansTab()]),
        ),
      );
}

// ── Savings ───────────────────────────────────────────────────────────────

Future<void> _withdrawEarly(BuildContext context, WidgetRef ref, AcaoSavingsAccount a) async {
    final api = ref.read(acaoApiProvider);
    AcaoWithdrawalQuote q;
    try {
      q = await api.withdrawalQuote(a.id);
    } on ApiException catch (e) {
      if (context.mounted) showApiError(context, e);
      return;
    }
    if (!context.mounted) return;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (c) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Early withdrawal',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            SummaryRow('Principal', Money.xaf(q.principal)),
            SummaryRow('Interest accrued', Money.xaf(q.accruedInterest)),
            SummaryRow('Penalty (${q.penaltyPct}% of interest)', '− ${Money.xaf(q.penalty)}'),
            SummaryRow('You receive', Money.xaf(q.totalPayout), strong: true),
            const SizedBox(height: 8),
            const Text('The account closes immediately and cannot be reopened.',
                style: TextStyle(color: AppColors.muted)),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.debit),
              onPressed: () => Navigator.pop(c, true),
              child: Text(tr('Confirm withdrawal', 'Confirmer le retrait')),
            ),
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel', 'Annuler'))),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      final paid = await api.withdrawEarly(a.id);
      ref.invalidate(acaoAccountsProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Withdrawal requested: ${Money.xaf(paid)} is being paid to your account.')));
      }
    } on ApiException catch (e) {
      if (context.mounted) showApiError(context, e);
    }
}

class _SavingsTab extends ConsumerWidget {
  const _SavingsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(acaoAccountsProvider);
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(acaoAccountsProvider);
        await ref.read(acaoAccountsProvider.future);
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton.icon(
            onPressed: () async {
              await context.push('/acao/savings/apply');
              ref.invalidate(acaoAccountsProvider);
            },
            icon: const Icon(Icons.savings_outlined),
            label: Text(tr('Open a savings account', 'Ouvrir un compte d'épargne')),
          ),
          const SizedBox(height: 16),
          ...accounts.when<List<Widget>>(
            loading: () => [const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))],
            error: (e, _) => [ErrorRetry(error: e, onRetry: () => ref.invalidate(acaoAccountsProvider))],
            data: (list) => list.isEmpty
                ? [
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('You have no savings accounts yet.',
                          textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
                    ),
                  ]
                : [
                    for (final a in list)
                      Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () async {
                            await context.push('/acao/savings/${Uri.encodeComponent(a.id)}', extra: a);
                            ref.invalidate(acaoAccountsProvider);
                          },
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(children: [
                                  Expanded(
                                    child: Text('${a.productName} · ${a.termCode}',
                                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                                  ),
                                  _chip(a.status),
                                ]),
                                const SizedBox(height: 6),
                                SummaryRow('Contributed', Money.xaf(a.principal), strong: true),
                                SummaryRow(
                                    'Interest accrued',
                                    a.accruedThrough == null
                                        ? '${Money.xaf(a.accruedInterest)} (starts after day 1)'
                                        : '${Money.xaf(a.accruedInterest)} (to ${a.accruedThrough})'),
                                const SizedBox(height: 6),
                                Row(children: [
                                  Text('View & statement',
                                      style: TextStyle(
                                          color: AppColors.greenDark.withValues(alpha: 0.9),
                                          fontWeight: FontWeight.w600)),
                                  const Icon(Icons.chevron_right, color: AppColors.muted),
                                ]),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
          ),
        ],
      ),
    );
  }
}

// ── Loans ─────────────────────────────────────────────────────────────────

class _LoansTab extends ConsumerWidget {
  const _LoansTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final apps = ref.watch(acaoApplicationsProvider);
    final loans = ref.watch(acaoLoansProvider);
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(acaoApplicationsProvider);
        ref.invalidate(acaoLoansProvider);
        await ref.read(acaoLoansProvider.future);
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton.icon(
            onPressed: () async {
              await context.push('/acao/loans/apply');
              ref.invalidate(acaoApplicationsProvider);
            },
            icon: const Icon(Icons.request_page_outlined),
            label: Text(tr('Apply for a loan', 'Demander un prêt')),
          ),
          const SizedBox(height: 20),
          const Text('My loans', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          ...loans.when<List<Widget>>(
            loading: () => [const LinearProgressIndicator()],
            error: (e, _) => [ErrorRetry(error: e, onRetry: () => ref.invalidate(acaoLoansProvider))],
            data: (list) => list.isEmpty
                ? [const Text('No loans yet.', style: TextStyle(color: AppColors.muted))]
                : [
                    for (final l in list)
                      Card(
                        child: ListTile(
                          title: Text(Money.xaf(l.principal),
                              style: const TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: Text([
                            l.reference,
                            if (l.ratePa != null) '${l.ratePa}% p.a.',
                            if (l.grantedAt != null) 'granted ${_df.format(l.grantedAt!)}',
                          ].join(' · ')),
                          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                            _chip(l.status),
                            const Icon(Icons.chevron_right, color: AppColors.muted),
                          ]),
                          onTap: () => context.push('/acao/loans/${Uri.encodeComponent(l.id)}'),
                        ),
                      ),
                  ],
          ),
          const SizedBox(height: 20),
          const Text('Applications', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          ...apps.when<List<Widget>>(
            loading: () => [const LinearProgressIndicator()],
            error: (e, _) => [ErrorRetry(error: e, onRetry: () => ref.invalidate(acaoApplicationsProvider))],
            data: (list) {
              final open = list.where((a) => a.status != 'granted').toList();
              return open.isEmpty
                  ? [const Text('No applications in progress.', style: TextStyle(color: AppColors.muted))]
                  : [for (final a in open) _ApplicationCard(app: a)];
            },
          ),
        ],
      ),
    );
  }
}

class _ApplicationCard extends StatelessWidget {
  const _ApplicationCard({required this.app});
  final AcaoLoanApplication app;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                  child: Text(Money.xaf(app.amount),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                ),
                _chip(app.status),
              ]),
              const SizedBox(height: 4),
              Text([
                app.reference,
                if (app.termMonths != null) '${app.termMonths} months',
                if (app.purpose?.isNotEmpty == true) app.purpose!,
              ].join(' · '), style: const TextStyle(color: AppColors.muted)),
              if (app.authorizations.isNotEmpty) ...[
                const SizedBox(height: 10),
                for (final a in app.authorizations)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(children: [
                      Icon(
                        a.decision == 'approved'
                            ? Icons.check_circle
                            : a.decision == 'rejected'
                                ? Icons.cancel
                                : Icons.radio_button_unchecked,
                        size: 18,
                        color: a.decision == 'approved'
                            ? AppColors.credit
                            : a.decision == 'rejected'
                                ? AppColors.debit
                                : AppColors.muted,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(a.levelLabel)),
                      Text(a.decision == null ? 'Pending' : _statusLabel(a.decision!),
                          style: const TextStyle(color: AppColors.muted)),
                    ]),
                  ),
              ],
            ],
          ),
        ),
      );
}

/// Repayment schedule of one loan.
class AcaoLoanDetailScreen extends ConsumerWidget {
  const AcaoLoanDetailScreen({super.key, required this.loanId});
  final String loanId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loan = ref.watch(_loanProvider(loanId));
    return Scaffold(
      appBar: AppBar(title: Text(tr('Loan', 'Prêt'))),
      body: loan.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) =>
            Center(child: ErrorRetry(error: e, onRetry: () => ref.invalidate(_loanProvider(loanId)))),
        data: (l) {
          final remaining = l.schedule.where((s) => s.status != 'paid').fold<num>(0, (t, s) => t + s.total);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Column(children: [
                    SummaryRow('Reference', l.reference),
                    SummaryRow('Amount', Money.xaf(l.principal), strong: true),
                    if (l.ratePa != null) SummaryRow('Rate', '${l.ratePa}% p.a.'),
                    if (l.grantedAt != null) SummaryRow('Granted', _df.format(l.grantedAt!)),
                    SummaryRow('Status', _statusLabel(l.status)),
                    if (l.schedule.isNotEmpty) SummaryRow('Still to pay', Money.xaf(remaining), strong: true),
                  ]),
                ),
              ),
              const SizedBox(height: 16),
              const Text('Repayment schedule', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              for (final s in l.schedule)
                Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: AppColors.goldLight,
                      foregroundColor: AppColors.greenDark,
                      child: Text('${s.no}'),
                    ),
                    title: Text(Money.xaf(s.total), style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(
                        '${s.dueDate == null ? '' : 'Due ${_df.format(s.dueDate!)} · '}${Money.xaf(s.principalDue)} + ${Money.xaf(s.interestDue)} interest'),
                    trailing: _chip(s.status),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

final _loanProvider =
    FutureProvider.autoDispose.family<AcaoLoan, String>((ref, id) => ref.watch(acaoApiProvider).loan(id));

/// Gate a sensitive action behind the device lock (fingerprint / Face ID,
/// phone PIN fallback). Returns true when the person confirms.
Future<bool> _unlock(BuildContext context, WidgetRef ref, String reason) async {
  final ok = await ref.read(authProvider.notifier).confirmIdentity(reason);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr('Locked — not confirmed.', 'Verrouillé — non confirmé.'))));
  }
  return ok;
}

/// One savings account: full summary, a device-lock–protected statement (PDF),
/// and early withdrawal. Reads the live account from the list so it stays in
/// step after a withdrawal; falls back to the tapped account while loading.
String _freqLabel(String f) => switch (f) {
      'once' => tr('One-off', 'Unique'),
      'daily' => tr('Daily', 'Quotidien'),
      'weekly' => tr('Weekly', 'Hebdomadaire'),
      'monthly' => tr('Monthly', 'Mensuel'),
      _ => f,
    };

Color _depositColor(String s) =>
    s == 'failed' ? AppColors.debit : (s == 'processing' ? Colors.orange.shade800 : AppColors.credit);

class SavingsDetailScreen extends ConsumerWidget {
  const SavingsDetailScreen({super.key, required this.accountId, this.initial});
  final String accountId;
  final AcaoSavingsAccount? initial;

  Future<void> _statement(BuildContext context, WidgetRef ref, AcaoSavingsAccount a) async {
    if (!await _unlock(context, ref, 'Unlock to open your savings statement')) return;
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      // The server's deposit statement is the real ledger (every deposit with
      // its bank reference). Fall back to the in-app summary if the server
      // doesn't serve it.
      final bytes = await ref.read(acaoApiProvider).savingsStatementPdf(a.id);
      await Printing.sharePdf(bytes: bytes, filename: 'nchemty-savings-${a.id}.pdf');
    } on ApiException {
      try {
        final name = ref.read(authProvider).user?.display ?? 'Nchemty member';
        final bytes = await buildSavingsStatementPdf(memberName: name, account: a);
        await Printing.sharePdf(bytes: bytes, filename: 'nchemty-savings-${a.id}.pdf');
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text('Could not build the statement: $e')));
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not build the statement: $e')));
    }
  }

  Future<void> _deposit(BuildContext context, WidgetRef ref, AcaoSavingsAccount a) async {
    final amount = await _amountSheet(context,
        title: tr('Deposit into savings', 'Dépôt sur l\'épargne'), hint: tr('Amount', 'Montant'), ceiling: a.depositCeiling);
    if (amount == null || !context.mounted) return;
    if (!await _unlock(context, ref, 'Confirm the deposit')) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final d = await ref.read(acaoApiProvider).depositNow(accountId: a.id, amount: amount);
      ref.invalidate(acaoDepositsProvider(a.id));
      ref.invalidate(acaoAccountsProvider);
      messenger.showSnackBar(SnackBar(
          content: Text(d.isProcessing
              ? 'Deposit of ${Money.xaf(amount)} is being processed.'
              : 'Deposit of ${Money.xaf(amount)} recorded.')));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _retry(BuildContext context, WidgetRef ref, String id) async {
    if (!await _unlock(context, ref, 'Confirm the deposit')) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(acaoApiProvider).retryDeposit(id);
      ref.invalidate(acaoDepositsProvider(accountId));
      ref.invalidate(acaoAccountsProvider);
      messenger.showSnackBar(SnackBar(content: Text(tr('Deposit sent again.', 'Dépôt renvoyé.'))));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _schedule(BuildContext context, WidgetRef ref, AcaoSavingsAccount a) async {
    final res = await showModalBottomSheet<_ScheduleInput>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ScheduleSheet(ceiling: a.depositCeiling),
    );
    if (res == null || !context.mounted) return;
    if (!await _unlock(context, ref, 'Confirm the standing order')) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(acaoApiProvider).createSchedule(
            accountId: a.id,
            amount: res.amount,
            frequency: res.frequency,
            startOn: res.startOn,
            endOn: res.endOn,
          );
      ref.invalidate(acaoSchedulesProvider(a.id));
      messenger.showSnackBar(SnackBar(content: Text(tr('Standing order set up.', 'Ordre permanent créé.'))));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _toggleSchedule(BuildContext context, WidgetRef ref, AcaoSchedule s) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final api = ref.read(acaoApiProvider);
      if (s.isPaused) {
        await api.resumeSchedule(s.id);
      } else {
        await api.cancelSchedule(s.id);
      }
      ref.invalidate(acaoSchedulesProvider(accountId));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(acaoAccountsProvider);
    AcaoSavingsAccount? a = initial;
    final list = accounts.valueOrNull;
    if (list != null) {
      for (final x in list) {
        if (x.id == accountId) {
          a = x;
          break;
        }
      }
    }
    return Scaffold(
      appBar: AppBar(title: Text(tr('Savings account', 'Compte d'épargne'))),
      body: a == null
          ? (accounts.isLoading
              ? const Center(child: CircularProgressIndicator())
              : const Center(
                  child: Text('Account not found.', style: TextStyle(color: AppColors.muted))))
          : _content(context, ref, a),
    );
  }

  Widget _content(BuildContext context, WidgetRef ref, AcaoSavingsAccount a) {
    final deposits = ref.watch(acaoDepositsProvider(a.id));
    final schedules = ref.watch(acaoSchedulesProvider(a.id));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(children: [
          Expanded(
            child: Text('${a.productName} · ${a.termCode}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ),
          _chip(a.status),
        ]),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SummaryRow('Contributed', Money.xaf(a.principal), strong: true),
                SummaryRow(
                    'Interest accrued',
                    a.accruedThrough == null
                        ? '${Money.xaf(a.accruedInterest)} (starts after day 1)'
                        : '${Money.xaf(a.accruedInterest)} (to ${a.accruedThrough})'),
                SummaryRow('Rate this year',
                    a.currentRatePa == null ? 'Not yet published' : '${a.currentRatePa}% p.a.'),
                if (a.termStart != null) SummaryRow('Started', _df.format(a.termStart!)),
                if (a.maturity != null) SummaryRow('Matures', _df.format(a.maturity!)),
                if (a.depositCeiling != null) SummaryRow('Deposit ceiling', '${Money.xaf(a.depositCeiling!)} a day'),
                if (a.status == 'matured' && a.payoutPrincipal != null)
                  SummaryRow('Paid out',
                      '${Money.xaf(a.payoutPrincipal!)} + ${Money.xaf(a.payoutInterest ?? 0)} interest'),
                if (a.status == 'closed' && a.payoutPrincipal != null) ...[
                  SummaryRow('Withdrawn early',
                      Money.xaf((a.payoutPrincipal ?? 0) + (a.payoutInterest ?? 0))),
                  SummaryRow('Penalty forfeited', Money.xaf(a.penaltyForfeited ?? 0)),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (a.isActive)
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _deposit(context, ref, a),
                icon: const Icon(Icons.add),
                label: Text(tr('Deposit', 'Dépôt')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _statement(context, ref, a),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: Text(tr('Statement', 'Relevé')),
              ),
            ),
          ])
        else
          OutlinedButton.icon(
            onPressed: () => _statement(context, ref, a),
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: Text(tr('Statement (PDF)', 'Relevé (PDF)')),
          ),

        // Standing orders
        if (a.isActive) ...[
          const SizedBox(height: 20),
          Row(children: [
            Expanded(
              child: Text(tr('Scheduled deposits', 'Dépôts programmés'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            TextButton.icon(
              onPressed: () => _schedule(context, ref, a),
              icon: const Icon(Icons.add, size: 18),
              label: Text(tr('New', 'Nouveau')),
            ),
          ]),
          schedules.when(
            loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 8), child: LinearProgressIndicator()),
            error: (e, _) => Text('Could not load standing orders: $e',
                style: const TextStyle(color: AppColors.muted, fontSize: 12)),
            data: (list) {
              final live = list.where((s) => s.isLive).toList();
              if (live.isEmpty) {
                return Text(tr('No standing order yet. Set one up to save automatically.', 'Aucun ordre permanent. Créez-en un pour épargner automatiquement.'),
                    style: const TextStyle(color: AppColors.muted, fontSize: 13));
              }
              return Column(
                children: [
                  for (final s in live)
                    Card(
                      child: ListTile(
                        title: Text('${Money.xaf(s.amount)} · ${_freqLabel(s.frequency)}',
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text([
                          if (s.nextOn != null) 'Next ${_df.format(s.nextOn!)}',
                          if (s.isPaused) s.pauseReason ?? 'Paused',
                        ].join(' · ')),
                        trailing: TextButton(
                          onPressed: () => _toggleSchedule(context, ref, s),
                          child: Text(s.isPaused ? tr('Resume', 'Reprendre') : tr('Cancel', 'Annuler')),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],

        // Deposit history
        const SizedBox(height: 20),
        Text(tr('Deposits', 'Dépôts'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        deposits.when(
          loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 8), child: LinearProgressIndicator()),
          error: (e, _) => Text('Could not load deposits: $e',
              style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          data: (list) {
            if (list.isEmpty) {
              return Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(tr('No deposits yet.', 'Aucun dépôt pour le moment.'), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
              );
            }
            return Column(
              children: [
                for (final d in list)
                  Card(
                    child: ListTile(
                      title: Text(Money.xaf(d.amount), style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text([
                        if (d.dueOn != null) _df.format(d.dueOn!),
                        if (d.scheduleId != null) tr('standing order', 'ordre permanent'),
                        if (d.isFailed && d.failureReason != null) d.failureReason!,
                      ].join(' · ')),
                      trailing: d.isFailed
                          ? TextButton(
                              onPressed: () => _retry(context, ref, d.id),
                              child: Text(tr('Retry', 'Réessayer')),
                            )
                          : Text(d.status, style: TextStyle(color: _depositColor(d.status), fontWeight: FontWeight.w600)),
                    ),
                  ),
              ],
            );
          },
        ),

        if (a.isActive) ...[
          const SizedBox(height: 12),
          TextButton(
            onPressed: () async {
              await _withdrawEarly(context, ref, a);
              ref.invalidate(acaoAccountsProvider);
            },
            child: Text(tr('Withdraw early…', 'Retirer par anticipation…')),
          ),
        ],
        const SizedBox(height: 16),
        const Text(
            'Deposits come from your main account and are confirmed by the credit union. '
            'The statement and your records are protected by your phone lock.',
            style: TextStyle(color: AppColors.muted, fontSize: 12)),
      ],
    );
  }
}

/// What the schedule sheet returns.
class _ScheduleInput {
  _ScheduleInput({required this.amount, required this.frequency, required this.startOn, this.endOn});
  final int amount;
  final String frequency;
  final String startOn;
  final String? endOn;
}

String _iso(DateTime d) => d.toIso8601String().substring(0, 10);

/// Amount entry sheet. Returns a whole XAF amount, or null if cancelled.
Future<int?> _amountSheet(BuildContext context,
    {required String title, required String hint, num? ceiling}) {
  final ctrl = TextEditingController();
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(
          left: 16, right: 16, top: 16, bottom: MediaQuery.of(ctx).viewInsets.bottom + 16),
      child: StatefulBuilder(builder: (ctx, setSheet) {
        final v = Money.fromInput(ctrl.text);
        final over = ceiling != null && v != null && v > ceiling;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              onChanged: (_) => setSheet(() {}),
              decoration: InputDecoration(labelText: hint, prefixText: 'XAF ', errorText: over ? 'Above the daily ceiling' : null),
            ),
            if (ceiling != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Up to ${Money.xaf(ceiling)} a day',
                    style: const TextStyle(color: AppColors.muted, fontSize: 12)),
              ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: (v == null || v <= 0 || over) ? null : () => Navigator.pop(ctx, v),
              child: Text(tr('Continue', 'Continuer')),
            ),
          ],
        );
      }),
    ),
  );
}

/// Standing-order setup: amount, frequency, start and optional end date.
class _ScheduleSheet extends StatefulWidget {
  const _ScheduleSheet({this.ceiling});
  final num? ceiling;

  @override
  State<_ScheduleSheet> createState() => _ScheduleSheetState();
}

class _ScheduleSheetState extends State<_ScheduleSheet> {
  final _amount = TextEditingController();
  String _freq = 'monthly';
  DateTime _start = DateTime.now();
  DateTime? _end;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = Money.fromInput(_amount.text);
    final over = widget.ceiling != null && v != null && v > widget.ceiling!;
    final valid = v != null && v > 0 && !over;
    return Padding(
      padding: EdgeInsets.only(
          left: 16, right: 16, top: 16, bottom: MediaQuery.of(context).viewInsets.bottom + 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Schedule a deposit', 'Programmer un dépôt'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          TextField(
            controller: _amount,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
                labelText: 'Amount', prefixText: 'XAF ', errorText: over ? 'Above the daily ceiling' : null),
          ),
          const SizedBox(height: 12),
          Align(alignment: Alignment.centerLeft, child: Text(tr('How often', 'Fréquence'))),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            for (final f in const ['once', 'daily', 'weekly', 'monthly'])
              ChoiceChip(
                label: Text(_freqLabel(f)),
                selected: _freq == f,
                onSelected: (_) => setState(() => _freq = f),
              ),
          ]),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Starts', 'Début')),
            trailing: Text(_df.format(_start)),
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: _start,
                firstDate: DateTime.now(),
                lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
              );
              if (d != null) setState(() => _start = d);
            },
          ),
          if (_freq != 'once')
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Ends (optional)', 'Fin (facultatif)')),
              trailing: Text(_end == null ? 'No end' : _df.format(_end!)),
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _end ?? _start,
                  firstDate: _start,
                  lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
                );
                if (d != null) setState(() => _end = d);
              },
            ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: !valid
                ? null
                : () => Navigator.pop(
                      context,
                      _ScheduleInput(
                        amount: v!,
                        frequency: _freq,
                        startOn: _iso(_start),
                        endOn: _freq == 'once' ? null : (_end == null ? null : _iso(_end!)),
                      ),
                    ),
            child: Text(tr('Set up', 'Créer')),
          ),
        ],
      ),
    );
  }
}
