import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/strings.dart';
import '../../core/network/api_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../data/acao/acao_api.dart';
import '../common/acknowledge.dart';
import '../common/widgets.dart';

final _productsProvider = FutureProvider.autoDispose<List<AcaoProduct>>(
    (ref) => ref.watch(acaoApiProvider).savingsProducts());

Future<void> _submitted(BuildContext context, String title, String message) async {
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.check_circle, color: AppColors.credit, size: 40),
      title: Text(title),
      content: Text(message),
      actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(tr('Done', 'Terminé')))],
    ),
  );
  if (context.mounted) context.pop();
}

/// Open an ACAO savings account: product → term → goal → review → submit.
class SavingsApplyScreen extends ConsumerStatefulWidget {
  const SavingsApplyScreen({super.key});

  @override
  ConsumerState<SavingsApplyScreen> createState() => _SavingsApplyScreenState();
}

class _SavingsApplyScreenState extends ConsumerState<SavingsApplyScreen> {
  AcaoProduct? _product;
  AcaoTerm? _term;
  final _goal = TextEditingController();
  bool _busy = false;

  AcaoTerms? _terms;
  bool _termsBusy = false;
  ApiException? _termsErr;
  final _sign = TextEditingController();
  bool _agreed = false;

  @override
  void dispose() {
    _goal.dispose();
    _sign.dispose();
    super.dispose();
  }

  /// Fetch the terms sheet for the chosen product + term. Resets the signature
  /// because the wording (and the hash the member signs) changes with it.
  Future<void> _loadTerms() async {
    final p = _product, t = _term;
    if (p == null || t == null) return;
    setState(() {
      _termsBusy = true;
      _termsErr = null;
      _terms = null;
      _agreed = false;
    });
    try {
      final lang = ref.read(localeProvider).languageCode == 'fr' ? 'fr' : 'en';
      final terms =
          await ref.read(acaoApiProvider).savingsTerms(productId: p.id, termCode: t.code, lang: lang);
      if (mounted) setState(() => _terms = terms);
    } on ApiException catch (e) {
      if (mounted) setState(() => _termsErr = e);
    } finally {
      if (mounted) setState(() => _termsBusy = false);
    }
  }

  Future<void> _submit() async {
    final p = _product, t = _term;
    if (p == null || t == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Submit application?', 'Soumettre la demande ?')),
        content: Text(p.applicationFee == null
            ? tr('An application fee is charged now from your account.',
                'Des frais de dossier sont prélevés maintenant sur votre compte.')
            : tr('The application fee of ${Money.xaf(p.applicationFee!)} is charged now from your account.',
                'Les frais de dossier de ${Money.xaf(p.applicationFee!)} sont prélevés maintenant sur votre compte.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel', 'Annuler'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Submit', 'Soumettre'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final ref_ = await ref.read(acaoApiProvider).applySavings(
            productId: p.id,
            termCode: t.code,
            goal: _goal.text,
            termsHash: _terms?.hash,
            termsLang: _terms?.lang ?? 'en',
            signedName: _sign.text,
            authorizeFees: _agreed,
          );
      if (!mounted) return;
      await _submitted(
        context,
        tr('Application submitted', 'Demande soumise'),
        '${tr('Reference $ref_. An account officer will review it. On approval your term starts', 'Référence $ref_. Un agent l\'examinera. À l\'approbation, votre terme démarre')}${p.setupFee == null ? '' : tr(' and the setup fee of ${Money.xaf(p.setupFee!)} is charged', ' et les frais d\'ouverture de ${Money.xaf(p.setupFee!)} sont prélevés')}.',
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      // The wording/fees changed while the member was reading: reload so they
      // sign the current sheet, then show why the submit didn't go through.
      if (e.code == 'terms_changed' || e.statusCode == 409) await _loadTerms();
      if (mounted) showApiError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(_productsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Open a savings account', 'Ouvrir un compte d\'épargne'))),
      body: products.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: ErrorRetry(error: e, onRetry: () => ref.invalidate(_productsProvider))),
        data: (list) {
          final published = list.isNotEmpty && list.first.ratesPublished;
          final p = _product, t = _term;
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (list.isNotEmpty && !published)
                Card(
                  color: AppColors.goldLight,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(tr(
                        '${list.first.rateYear ?? 'This year\'s'} rates are not published yet, so new applications are closed for now.',
                        'Les taux ${list.first.rateYear ?? 'de cette année'} ne sont pas encore publiés ; les nouvelles demandes sont closes pour l\'instant.')),
                  ),
                ),
              Text(tr('1. Choose a product', '1. Choisissez un produit'), style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              for (final prod in list)
                Card(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                        color: p?.id == prod.id ? AppColors.green : Colors.transparent, width: 2),
                  ),
                  child: ListTile(
                    title: Text(prod.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text([
                      if (prod.terms.isNotEmpty)
                        '${prod.terms.first.code}–${prod.terms.last.code}',
                      if (prod.ratesPublished && prod.terms.isNotEmpty)
                        '${prod.terms.first.ratePa ?? '?'}–${prod.terms.last.ratePa ?? '?'}% p.a.',
                      if (prod.depositCeiling != null) 'up to ${Money.xaf(prod.depositCeiling!)}',
                    ].join(' · ')),
                    trailing: Icon(p?.id == prod.id ? Icons.radio_button_checked : Icons.radio_button_off,
                        color: AppColors.green),
                    onTap: () {
                      setState(() {
                        _product = prod;
                        _term = prod.terms.isEmpty ? null : prod.terms.first;
                      });
                      _loadTerms();
                    },
                  ),
                ),
              if (p != null) ...[
                const SizedBox(height: 16),
                Text(tr('2. Choose a term', '2. Choisissez une durée'), style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final term in p.terms)
                    ChoiceChip(
                      label: Text(
                          '${term.code} · ${term.days} ${tr('days', 'jours')}${term.ratePa == null ? '' : ' · ${term.ratePa}%'}'),
                      selected: t?.code == term.code,
                      onSelected: (_) {
                        setState(() => _term = term);
                        _loadTerms();
                      },
                    ),
                ]),
                const SizedBox(height: 16),
                TextField(
                  controller: _goal,
                  decoration: InputDecoration(
                      labelText: tr('Savings goal (optional)', 'Objectif d\'épargne (facultatif)'),
                      hintText: tr('e.g. School fees, land', 'ex. Frais de scolarité, terrain')),
                ),
              ],
              if (p != null && t != null) ...[
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: Column(children: [
                      SummaryRow(tr('Product', 'Produit'), p.name),
                      SummaryRow(tr('Term', 'Durée'), '${t.code} — ${t.days} ${tr('days', 'jours')}'),
                      SummaryRow(tr('Interest rate', 'Taux d\'intérêt'), t.ratePa == null ? tr('Pending', 'En attente') : '${t.ratePa}% p.a.'),
                      if (t.hasConsistencyBonus)
                        SummaryRow(tr('Consistency bonus', 'Bonus de régularité'),
                            '${t.bonusPct}% ${tr('if you save', 'si vous épargnez')} ≥${t.thresholdPct}% ${tr('of days', 'des jours')}'),
                      if (t.hasStreakBonus)
                        SummaryRow(tr('Streak bonus', 'Bonus de série'),
                            '${Money.xaf(t.streakBonus!)} / ${t.streakDays} ${tr('day streak', 'jours de suite')}'),
                      if (p.depositCeiling != null) SummaryRow(tr('Deposit ceiling', 'Plafond de dépôt'), Money.xaf(p.depositCeiling!)),
                      SummaryRow(tr('Application fee', 'Frais de dossier'),
                          p.applicationFee == null ? '—' : '${Money.xaf(p.applicationFee!)} (now)'),
                      SummaryRow(tr('Setup fee', 'Frais d\'ouverture'),
                          p.setupFee == null ? '—' : '${Money.xaf(p.setupFee!)} (if approved)'),
                      if (p.penaltyPct != null)
                        SummaryRow(tr('Early withdrawal', 'Retrait anticipé'), '${p.penaltyPct}% ${tr('of accrued interest', 'des intérêts courus')}'),
                      SummaryRow(tr('Start date', 'Date de début'), tr('On approval', 'À l\'approbation')),
                    ]),
                  ),
                ),
                const SizedBox(height: 16),
                Text(tr('3. Read and sign the terms', '3. Lisez et signez les conditions'), style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                if (_termsBusy)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_termsErr != null && _termsErr!.statusCode == 404)
                  // Older server without the signed-terms endpoint: fall back to
                  // the plain application so applying still works.
                  FilledButton(
                    onPressed: _busy || !published ? null : _submit,
                    child: _busy
                        ? const SizedBox(
                            width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(tr('Submit application', 'Soumettre la demande')),
                  )
                else if (_termsErr != null)
                  Card(
                    color: AppColors.goldLight,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(_termsErr!.message),
                        const SizedBox(height: 8),
                        TextButton(onPressed: _loadTerms, child: Text(tr('Try again', 'Réessayer'))),
                      ]),
                    ),
                  )
                else if (_terms != null) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_terms!.title,
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                          const SizedBox(height: 4),
                          Text('Version ${_terms!.version}',
                              style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                          const SizedBox(height: 8),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 280),
                            child: Scrollbar(
                              child: SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (final sec in _terms!.sections) ...[
                                      const SizedBox(height: 8),
                                      Text(sec.heading,
                                          style: const TextStyle(fontWeight: FontWeight.w700)),
                                      const SizedBox(height: 2),
                                      for (final p in sec.paragraphs)
                                        Padding(
                                          padding: const EdgeInsets.only(bottom: 4),
                                          child: Text(p, style: const TextStyle(fontSize: 13)),
                                        ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _sign,
                    textCapitalization: TextCapitalization.words,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: tr('Type your full name to sign', 'Saisissez votre nom complet pour signer'),
                      hintText: tr('As on your account', 'Tel qu\'il figure sur votre compte'),
                    ),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _agreed,
                    onChanged: (v) => setState(() => _agreed = v ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(tr(
                        'I have read and agree to these terms, and authorise the fees above.',
                        'J\'ai lu et j\'accepte ces conditions, et j\'autorise les frais ci-dessus.')),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: _busy ||
                            !published ||
                            _terms == null ||
                            !_agreed ||
                            _sign.text.trim().isEmpty
                        ? null
                        : _submit,
                    child: _busy
                        ? const SizedBox(
                            width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(tr('Sign & submit application', 'Signer et soumettre')),
                  ),
                ],
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Apply for a loan: amount, term, purpose. Nchemty sets the rate; the
/// application then goes through three approvals.
class LoanApplyScreen extends ConsumerStatefulWidget {
  const LoanApplyScreen({super.key});

  @override
  ConsumerState<LoanApplyScreen> createState() => _LoanApplyScreenState();
}

class _LoanApplyScreenState extends ConsumerState<LoanApplyScreen> {
  final _amount = TextEditingController();
  final _term = TextEditingController(text: '12');
  final _purpose = TextEditingController();
  bool _busy = false;

  AcaoLoanProducts? _products;
  Object? _loadError;
  bool _loading = true;
  String? _loanType;
  String _security = 'guarantor';

  AcaoLoanQuote? _quote;
  String? _quoteError;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    _term.dispose();
    _purpose.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final p = await ref.read(acaoApiProvider).loanProducts();
      if (!mounted) return;
      setState(() {
        _products = p;
        _loading = false;
        _loanType = p.loanTypes.isNotEmpty ? p.loanTypes.first.code : null;
        _security = p.securities.contains('guarantor')
            ? 'guarantor'
            : (p.securities.isNotEmpty ? p.securities.first : 'guarantor');
      });
      _refreshQuote();
    } catch (e) {
      if (mounted) setState(() {
        _loadError = e;
        _loading = false;
      });
    }
  }

  AcaoLoanType? get _type {
    for (final t in _products?.loanTypes ?? const <AcaoLoanType>[]) {
      if (t.code == _loanType) return t;
    }
    return null;
  }

  num? get _amountValue => num.tryParse(_amount.text.replaceAll(RegExp(r'[\s,]'), ''));
  int get _months => int.tryParse(_term.text.trim()) ?? 0;

  void _onInputChanged() {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), _refreshQuote);
  }

  Future<void> _refreshQuote() async {
    final amt = _amountValue;
    final type = _loanType;
    final months = _months;
    if (type == null || amt == null || amt <= 0 || months < 1) {
      if (mounted) setState(() {
        _quote = null;
        _quoteError = null;
      });
      return;
    }
    try {
      final q = await ref.read(acaoApiProvider).loanQuote(
          loanType: type, amount: amt, termMonths: months, security: _security);
      if (mounted) setState(() {
        _quote = q;
        _quoteError = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() {
        _quote = null;
        _quoteError = e.message;
      });
    }
  }

  String _pct(num n) => '${n % 1 == 0 ? n.toInt() : n}%';

  String _methodLabel(String m) =>
      m == 'flat' ? tr('flat', 'fixe') : tr('declining balance', 'solde dégressif');

  String _secLabel(String s) => switch (s) {
        'none' => tr('No security', 'Aucune garantie'),
        'guarantor' => tr('Guarantor', 'Garant'),
        'savings_pledge' => tr('Savings pledge', 'Nantissement d\'épargne'),
        'collateral' => tr('Collateral', 'Garantie (bien)'),
        _ => s,
      };

  String _rangeLine(AcaoLoanType t) {
    final fee = t.feePct > 0 ? ' · ${tr('fee', 'frais')} ${_pct(t.feePct)}' : '';
    return '${Money.xaf(t.minAmount)} ${tr('to', 'à')} ${Money.xaf(t.maxAmount)}'
        ' · ${t.minTermMonths} ${tr('to', 'à')} ${t.maxTermMonths} ${tr('months', 'mois')}'
        ' · ${_pct(t.minRatePa)}–${_pct(t.maxRatePa)} ${tr('a year', 'par an')} (${_methodLabel(t.method)})$fee';
  }

  Future<void> _submit() async {
    final amount = _amountValue;
    final type = _loanType;
    if (type == null || amount == null || amount <= 0 || _months < 1 || _purpose.text.trim().isEmpty) {
      return;
    }
    final agreed = await acknowledgeTerms(
      context,
      ref,
      title: tr('Loan terms', 'Conditions du prêt'),
      confirmLabel: tr('Agree & submit', 'Accepter et soumettre'),
      points: [
        tr('The rate shown is indicative; Nchemty confirms the rate and any fees when the loan is approved.', 'Le taux affiché est indicatif ; Nchemty confirme le taux et les frais éventuels à l\'approbation du prêt.'),
        tr('You commit to repay ${Money.xaf(amount)} with interest over $_months month(s), on the schedule you will receive.', 'Vous vous engagez à rembourser ${Money.xaf(amount)} avec intérêts sur $_months mois, selon l\'échéancier qui vous sera remis.'),
        tr('Missed or late repayments may incur penalties and affect future borrowing.', 'Les retards ou défauts de remboursement peuvent entraîner des pénalités et affecter vos futurs emprunts.'),
        tr('A guarantor or other security may be required before disbursement.', 'Un garant ou une autre sûreté peut être exigé avant le déblocage.'),
        tr('The application is reviewed by the branch manager, operations manager and credit committee.', 'La demande est examinée par le chef d\'agence, le responsable des opérations et le comité de crédit.'),
      ],
    );
    if (!agreed || !mounted) return;
    setState(() => _busy = true);
    try {
      final r = await ref.read(acaoApiProvider).applyLoan(
            loanType: type,
            amount: amount,
            termMonths: _months,
            security: _security,
            purpose: _purpose.text,
          );
      if (!mounted) return;
      await _submitted(
        context,
        tr('Loan application submitted', 'Demande de prêt soumise'),
        tr('Reference $r. It is reviewed by the branch manager, the operations manager and the credit committee, in that order. You can follow each step under Loans.', 'Référence $r. Elle est examinée par le chef d\'agence, le responsable des opérations puis le comité de crédit, dans cet ordre. Vous pouvez suivre chaque étape sous Prêts.'),
      );
    } on ApiException catch (e) {
      if (mounted) showApiError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final products = _products;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Apply for a loan', 'Demander un prêt'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : products == null
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(tr('Could not load loan types', 'Impossible de charger les types de prêt')),
                    const SizedBox(height: 8),
                    TextButton(onPressed: _load, child: Text(tr('Retry', 'Réessayer'))),
                  ]),
                )
              : ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: _loanType,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: tr('Type of loan', 'Type de prêt')),
                      items: [
                        for (final t in products.loanTypes)
                          DropdownMenuItem(value: t.code, child: Text(t.name)),
                      ],
                      onChanged: (v) {
                        setState(() => _loanType = v);
                        _refreshQuote();
                      },
                    ),
                    if (_type != null) ...[
                      const SizedBox(height: 6),
                      Text(_rangeLine(_type!),
                          style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                    ],
                    const SizedBox(height: 16),
                    TextField(
                      controller: _amount,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                          labelText: tr('Amount (XAF)', 'Montant (XAF)'),
                          hintText: tr('e.g. 450000', 'ex. 450000')),
                      onChanged: (_) => _onInputChanged(),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _term,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(labelText: tr('Term (months)', 'Durée (mois)')),
                      onChanged: (_) => _onInputChanged(),
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: _security,
                      isExpanded: true,
                      decoration:
                          InputDecoration(labelText: tr('Security you can offer', 'Garantie proposée')),
                      items: [
                        for (final s in products.securities)
                          DropdownMenuItem(value: s, child: Text(_secLabel(s))),
                      ],
                      onChanged: (v) {
                        setState(() => _security = v ?? _security);
                        _refreshQuote();
                      },
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _purpose,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                          labelText: tr('Purpose', 'Objet'),
                          hintText: tr('e.g. Shop stock', 'ex. Stock de boutique')),
                      onChanged: (_) => setState(() {}),
                    ),
                    if (_quoteError != null) ...[
                      const SizedBox(height: 14),
                      Text(_quoteError!, style: const TextStyle(color: AppColors.debit)),
                    ],
                    if (_quote != null) ...[
                      const SizedBox(height: 16),
                      _quoteCard(_quote!),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _busy ||
                              _type == null ||
                              (_amountValue ?? 0) <= 0 ||
                              _months < 1 ||
                              _purpose.text.trim().isEmpty ||
                              _quoteError != null
                          ? null
                          : _submit,
                      child: _busy
                          ? const SizedBox(
                              width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(tr('Submit application', 'Soumettre la demande')),
                    ),
                  ],
                ),
    );
  }

  Widget _quoteCard(AcaoLoanQuote q) {
    final s = q.summary;
    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(label, style: const TextStyle(color: AppColors.muted)),
            Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      RichText(
        text: TextSpan(style: DefaultTextStyle.of(context).style, children: [
          TextSpan(
              text: tr('Indicative rate: ', 'Taux indicatif : '),
              style: const TextStyle(color: AppColors.muted)),
          TextSpan(
              text: '${_pct(q.ratePa)} ${tr('a year', 'par an')}',
              style: const TextStyle(fontWeight: FontWeight.w800)),
          TextSpan(
              text: tr('  — the loan officer confirms the rate after reviewing your application.',
                  '  — l\'agent de crédit confirme le taux après examen de votre demande.'),
              style: const TextStyle(color: AppColors.muted, fontSize: 12)),
        ]),
      ),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.muted.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(children: [
          row(tr('Installments', 'Échéances'), '${s.installments}'),
          row(tr('First payment', 'Première échéance'), Money.xaf(s.firstPayment)),
          row(tr('Largest payment', 'Échéance la plus élevée'), Money.xaf(s.largestPayment)),
          row(tr('Total interest', 'Intérêts totaux'), Money.xaf(s.totalInterest)),
          row(tr('Fee', 'Frais'), Money.xaf(s.fee)),
          row(tr('Total to repay', 'Total à rembourser'), Money.xaf(s.totalRepayable)),
          row(tr('Effective rate (APR)', 'Taux effectif (TEG)'), _pct(s.effectiveRatePa)),
        ]),
      ),
    ]);
  }
}
