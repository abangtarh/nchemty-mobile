import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/config/env.dart';
import '../../core/theme/app_theme.dart';
import '../../data/acao/acao_api.dart';
import '../auth/auth_controller.dart';

/// App version + environment + a one-tap connection check for savings & loans.
/// Built as a support aid: when a member says "I can't see my savings", this
/// screen shows the exact app version, which member record the app is linked
/// to, and whether the server returns any savings/loans/shares for them.
class AboutScreen extends ConsumerStatefulWidget {
  const AboutScreen({super.key});

  @override
  ConsumerState<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends ConsumerState<AboutScreen> {
  PackageInfo? _info;
  AcaoDiagnostics? _diag;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((i) {
      if (mounted) setState(() => _info = i);
    });
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    final d = await ref.read(acaoApiProvider).diagnose();
    if (mounted) setState(() {
      _diag = d;
      _checking = false;
    });
  }

  String get _versionLine {
    final i = _info;
    if (i == null) return '…';
    return '${i.version} (build ${i.buildNumber})';
  }

  /// The one string a support agent needs: version, member, counts.
  String get _summary {
    final b = StringBuffer()
      ..writeln('Nchemty app $_versionLine')
      ..writeln('Flavor: ${Env.flavor}')
      ..writeln('Cyclos: ${Env.cyclosBaseUrl}')
      ..writeln('ACAO: ${Env.acaoBaseUrl}');
    final u = ref.read(authProvider).user;
    if (u != null) b.writeln('Signed in: ${u.display} (id ${u.id})');
    final d = _diag;
    if (d != null) {
      if (!d.cyclosTokenPresent) {
        b.writeln('E-banking: not signed in');
      } else if (d.signInError != null) {
        b.writeln('Savings & loans sign-in FAILED: ${d.signInError}');
      } else {
        final m = d.member;
        b.writeln('ACAO member: ${m?.memberNumber ?? '?'} '
            '(${m?.fullName ?? '?'}, ${m?.status ?? '?'}, id ${m?.id ?? '?'})');
        b.writeln('Savings: ${d.savingsCount ?? 'error — ${d.savingsError}'}');
        b.writeln('Loans: ${d.loansCount ?? 'error — ${d.loansError}'}');
        b.writeln('Shares: ${d.sharesCount ?? 'error — ${d.sharesError}'}');
      }
    }
    return b.toString().trimRight();
  }

  @override
  Widget build(BuildContext context) {
    final u = ref.watch(authProvider).user;
    return Scaffold(
      appBar: AppBar(title: const Text('About this app')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _section('App'),
            _row('Version', _versionLine),
            _row('Package', _info?.packageName ?? '…'),
            _row('Environment', Env.flavor),
            const SizedBox(height: 8),
            _section('Servers'),
            _row('E-banking', Env.cyclosBaseUrl),
            _row('Savings & loans', Env.acaoBaseUrl),
            if (u != null) ...[
              const SizedBox(height: 8),
              _section('Signed in'),
              _row('Member', u.display),
              _row('User id', u.id),
            ],
            const SizedBox(height: 16),
            _section('Savings & loans connection'),
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'Checks whether savings & loans is reachable and which member '
                'this phone is linked to. Share the result with support if your '
                'savings or loans are not showing.',
                style: TextStyle(color: AppColors.muted),
              ),
            ),
            FilledButton.icon(
              onPressed: _checking ? null : _check,
              icon: _checking
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.wifi_tethering),
              label: Text(_checking ? 'Checking…' : 'Check connection'),
            ),
            if (_diag != null) ...[
              const SizedBox(height: 12),
              _diagCard(_diag!),
            ],
          ],
        ),
      ),
    );
  }

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 6),
        child: Text(t,
            style: const TextStyle(
                fontWeight: FontWeight.w800,
                color: AppColors.green,
                fontSize: 13,
                letterSpacing: 0.3)),
      );

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
                width: 120,
                child: Text(k, style: const TextStyle(color: AppColors.muted))),
            Expanded(child: SelectableText(v)),
          ],
        ),
      );

  Widget _diagCard(AcaoDiagnostics d) {
    final rows = <Widget>[];
    Widget line(String k, String v, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                  width: 110,
                  child: Text(k, style: const TextStyle(color: AppColors.muted))),
              Expanded(
                  child: Text(v,
                      style: TextStyle(
                          color: color, fontWeight: FontWeight.w600))),
            ],
          ),
        );

    if (!d.cyclosTokenPresent) {
      rows.add(line('E-banking', 'Not signed in', color: AppColors.debit));
    } else if (d.signInError != null) {
      rows.add(line('Sign-in', 'Failed', color: AppColors.debit));
      rows.add(line('Reason', d.signInError!, color: AppColors.debit));
    } else {
      final m = d.member;
      rows.add(line('Status', 'Connected', color: AppColors.credit));
      rows.add(line('Member', m?.memberNumber ?? '?'));
      if (m?.fullName != null) rows.add(line('Name', m!.fullName!));
      if (m?.status != null) rows.add(line('Account', m!.status!));
      rows.add(line(
          'Savings',
          d.savingsCount != null ? '${d.savingsCount}' : 'error',
          color: d.savingsError != null
              ? AppColors.debit
              : (d.savingsCount == 0 ? AppColors.debit : null)));
      if (d.savingsError != null) {
        rows.add(line('', d.savingsError!, color: AppColors.debit));
      }
      rows.add(line('Loans',
          d.loansCount != null ? '${d.loansCount}' : 'error',
          color: d.loansError != null ? AppColors.debit : null));
      rows.add(line('Shares',
          d.sharesCount != null ? '${d.sharesCount}' : 'error',
          color: d.sharesError != null ? AppColors.debit : null));
      if (d.savingsCount == 0) {
        rows.add(const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text(
            'Connected, but the server returned no savings for this member. '
            'If you have savings, send this screen to support.',
            style: TextStyle(color: AppColors.debit),
          ),
        ));
      }
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ...rows,
            const Divider(height: 20),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _summary));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Diagnostics copied')),
                  );
                },
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('Copy for support'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
