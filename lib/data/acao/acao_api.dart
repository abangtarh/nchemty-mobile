import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/env.dart';
import '../../core/network/api_exception.dart';
import '../../core/network/dio_factory.dart';

/// The ACAO member record the app is signed in as. `memberNumber` is usually
/// the e-banking login (e.g. `prm001`); `fullName`/`status` come straight from
/// the platform. Shown on the About screen to confirm the right linkage.
class AcaoMember {
  const AcaoMember(
      {required this.id, required this.memberNumber, this.fullName, this.status});
  final String id;
  final String memberNumber;
  final String? fullName;
  final String? status;

  factory AcaoMember.fromJson(Map<String, dynamic> j) => AcaoMember(
        id: '${j['id'] ?? ''}',
        memberNumber: '${j['memberNumber'] ?? ''}',
        fullName: j['fullName']?.toString(),
        status: j['status']?.toString(),
      );
}

/// A support snapshot of the savings & loans connection: whether e-banking is
/// signed in, which member the app mapped to, and how many savings/loans/shares
/// the server returns for that member. A null count with an error means the
/// probe failed; a count of 0 with no error means the server returned none.
class AcaoDiagnostics {
  const AcaoDiagnostics({
    required this.cyclosTokenPresent,
    this.member,
    this.signInError,
    this.savingsCount,
    this.savingsError,
    this.loansCount,
    this.loansError,
    this.sharesCount,
    this.sharesError,
  });
  final bool cyclosTokenPresent;
  final AcaoMember? member;
  final String? signInError;
  final int? savingsCount;
  final String? savingsError;
  final int? loansCount;
  final String? loansError;
  final int? sharesCount;
  final String? sharesError;

  bool get signedIn => signInError == null && member != null;
}

/// A fresh idempotency key for a money-moving POST. Reused by the caller only
/// on an explicit retry of the same logical request. Charset and length match
/// the server's rule (8–100 of [A-Za-z0-9_-:.]).
String acaoIdemKey() {
  final r = Random();
  final t = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final tail = List.generate(8, (_) => r.nextInt(36).toRadixString(36)).join();
  return 'app-$t-$tail';
}

num _n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;
num? _nOrNull(Object? v) => v == null ? null : (v is num ? v : num.tryParse('$v'));
DateTime? _d(Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();

// ── Savings (ACAO DailySaver) ──────────────────────────────────────────────

class AcaoTerm {
  const AcaoTerm({
    required this.code,
    required this.days,
    this.ratePa,
    this.bonusPct,
    this.thresholdPct,
    this.streakDays,
    this.streakBonus,
  });
  final String code;
  final int days;
  final num? ratePa;

  /// This year's bonuses for the term (null when the schedule is unpublished).
  /// Consistency: pay in on at least [thresholdPct]% of the term's days to earn
  /// [bonusPct]% of the average balance. Streak: every [streakDays] consecutive
  /// days with a deposit earns [streakBonus] XAF.
  final num? bonusPct;
  final num? thresholdPct;
  final int? streakDays;
  final num? streakBonus;

  bool get hasConsistencyBonus => (bonusPct ?? 0) > 0;
  bool get hasStreakBonus => (streakDays ?? 0) > 0 && (streakBonus ?? 0) > 0;
  bool get hasBonus => hasConsistencyBonus || hasStreakBonus;

  factory AcaoTerm.fromJson(Map<String, dynamic> j) => AcaoTerm(
        code: '${j['term_code']}',
        days: _n(j['days']).toInt(),
        ratePa: _nOrNull(j['interest_rate_pa']),
        bonusPct: _nOrNull(j['consistency_bonus_pct']),
        thresholdPct: _nOrNull(j['consistency_threshold_pct']),
        streakDays: _nOrNull(j['streak_days'])?.toInt(),
        streakBonus: _nOrNull(j['streak_bonus']),
      );
}

class AcaoProduct {
  const AcaoProduct({
    required this.id,
    required this.name,
    required this.terms,
    required this.ratesPublished,
    this.rateYear,
    this.depositCeiling,
    this.applicationFee,
    this.setupFee,
    this.penaltyPct,
  });
  final String id;
  final String name;
  final List<AcaoTerm> terms;
  final bool ratesPublished;
  final int? rateYear;
  final num? depositCeiling;
  final num? applicationFee;
  final num? setupFee;
  final num? penaltyPct;

  factory AcaoProduct.fromJson(Map<String, dynamic> j) => AcaoProduct(
        id: '${j['id']}',
        name: '${j['name'] ?? j['id']}',
        terms: [
          for (final t in (j['terms'] as List?) ?? const [])
            AcaoTerm.fromJson((t as Map).cast<String, dynamic>()),
        ],
        ratesPublished: j['rates_published'] == true,
        rateYear: _nOrNull(j['rate_year'])?.toInt(),
        depositCeiling: _nOrNull(j['deposit_ceiling']),
        applicationFee: _nOrNull(j['application_fee']),
        setupFee: _nOrNull(j['setup_fee']),
        penaltyPct: _nOrNull(j['penalty_pct_of_interest']),
      );
}

class AcaoSavingsAccount {
  const AcaoSavingsAccount({
    required this.id,
    required this.productName,
    required this.termCode,
    required this.status,
    required this.principal,
    required this.accruedInterest,
    this.termStart,
    this.maturity,
    this.currentRatePa,
    this.accruedThrough,
    this.penaltyPct,
    this.payoutPrincipal,
    this.payoutInterest,
    this.penaltyForfeited,
  });
  final String id;
  final String productName;
  final String termCode;

  /// active / matured / closed
  final String status;
  final num principal;
  final num accruedInterest;
  final DateTime? termStart;
  final DateTime? maturity;
  final num? currentRatePa;
  final String? accruedThrough;
  final num? penaltyPct;
  final num? payoutPrincipal;
  final num? payoutInterest;
  final num? penaltyForfeited;

  bool get isActive => status == 'active';

  factory AcaoSavingsAccount.fromJson(Map<String, dynamic> j) => AcaoSavingsAccount(
        id: '${j['id']}',
        productName: '${j['product_name'] ?? 'Savings'}',
        termCode: '${j['term_code'] ?? ''}',
        status: '${j['status'] ?? ''}',
        principal: _n(j['principal']),
        accruedInterest: _n(j['accrued_interest']),
        termStart: _d(j['term_start_date']),
        maturity: _d(j['maturity_date']),
        currentRatePa: _nOrNull(j['current_rate_pa']),
        accruedThrough: j['accrued_through'] as String?,
        penaltyPct: _nOrNull(j['penalty_pct_of_interest']),
        payoutPrincipal: _nOrNull(j['payout_principal']),
        payoutInterest: _nOrNull(j['payout_interest']),
        penaltyForfeited: _nOrNull(j['penalty_forfeited']),
      );
}

class AcaoWithdrawalQuote {
  const AcaoWithdrawalQuote({
    required this.accountId,
    required this.principal,
    required this.accruedInterest,
    required this.penaltyPct,
    required this.penalty,
    required this.totalPayout,
  });
  final String accountId;
  final num principal;
  final num accruedInterest;
  final num penaltyPct;
  final num penalty;
  final num totalPayout;

  factory AcaoWithdrawalQuote.fromJson(Map<String, dynamic> j) => AcaoWithdrawalQuote(
        accountId: '${j['savingsAccountId']}',
        principal: _n(j['principal']),
        accruedInterest: _n(j['accruedInterest']),
        penaltyPct: _n(j['penaltyPct']),
        penalty: _n(j['penalty']),
        totalPayout: _n(j['totalPayout']),
      );
}

// ── Loans ─────────────────────────────────────────────────────────────────

class AcaoAuthorization {
  const AcaoAuthorization({required this.level, this.decision});
  final String level;

  /// approved / rejected / null (pending)
  final String? decision;

  String get levelLabel => switch (level) {
        'branch_manager' => 'Branch manager',
        'operations_manager' => 'Operations manager',
        'credit_committee' => 'Credit committee',
        _ => level.replaceAll('_', ' '),
      };
}

class AcaoLoanApplication {
  const AcaoLoanApplication({
    required this.id,
    required this.reference,
    required this.amount,
    required this.status,
    required this.authorizations,
    this.termMonths,
    this.purpose,
    this.createdAt,
  });
  final String id;
  final String reference;
  final num amount;
  final String status;
  final List<AcaoAuthorization> authorizations;
  final int? termMonths;
  final String? purpose;
  final DateTime? createdAt;

  factory AcaoLoanApplication.fromJson(Map<String, dynamic> j) => AcaoLoanApplication(
        id: '${j['id']}',
        reference: '${j['reference'] ?? ''}',
        amount: _n(j['requested_amount']),
        status: '${j['status'] ?? 'pending'}',
        termMonths: _nOrNull(j['term_months'])?.toInt(),
        purpose: j['purpose'] as String?,
        createdAt: _d(j['created_at']),
        authorizations: [
          for (final a in (j['authorizations'] as List?) ?? const [])
            AcaoAuthorization(
              level: '${(a as Map)['level']}',
              decision: a['decision'] as String?,
            ),
        ],
      );
}

class AcaoInstallment {
  const AcaoInstallment({
    required this.no,
    required this.principalDue,
    required this.interestDue,
    required this.status,
    this.dueDate,
  });
  final int no;
  final num principalDue;
  final num interestDue;
  final String status;
  final DateTime? dueDate;

  num get total => principalDue + interestDue;
}

class AcaoLoan {
  const AcaoLoan({
    required this.id,
    required this.reference,
    required this.principal,
    required this.status,
    this.ratePa,
    this.grantedAt,
    this.schedule = const [],
  });
  final String id;
  final String reference;
  final num principal;
  final String status;
  final num? ratePa;
  final DateTime? grantedAt;
  final List<AcaoInstallment> schedule;

  factory AcaoLoan.fromJson(Map<String, dynamic> j) => AcaoLoan(
        id: '${j['id']}',
        reference: '${j['reference'] ?? ''}',
        principal: _n(j['principal']),
        status: '${j['status'] ?? ''}',
        ratePa: _nOrNull(j['interest_rate_pa']),
        grantedAt: _d(j['granted_at']),
        schedule: [
          for (final s in (j['schedule'] as List?) ?? const [])
            AcaoInstallment(
              no: _n((s as Map)['installment_no']).toInt(),
              principalDue: _n(s['principal_due']),
              interestDue: _n(s['interest_due']),
              status: '${s['status'] ?? ''}',
              dueDate: _d(s['due_date']),
            ),
        ],
      );
}

// ── Client ────────────────────────────────────────────────────────────────

/// Nchemty's savings & loans platform (acao.nchemty.com). Members are signed
/// in with their live Cyclos session (POST /auth/cyclos-session), so no
/// password is asked again; the platform token is kept in memory only and
/// renewed automatically when it expires.
class AcaoApi {
  AcaoApi(this._session)
      : _dio = Dio(BaseOptions(
          baseUrl: Env.acaoBaseUrl,
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 30),
          headers: {'Accept': 'application/json'},
        ));

  final Dio _dio;
  final SessionHolder _session;
  String? _token;
  AcaoMember? _member;

  /// The ACAO member this session last mapped to (from the sign-in response).
  /// Null until the first authenticated call. Useful for the About screen so a
  /// support agent can see which member record the app is actually linked to.
  AcaoMember? get lastMember => _member;

  Future<String> _signIn() async {
    final cyclos = _session.token;
    if (cyclos == null) throw ApiException('Please sign in again.', statusCode: 401);
    try {
      final res = await _dio.post<Map<String, dynamic>>('/auth/cyclos-session',
          data: {'sessionToken': cyclos});
      final m = res.data!['member'];
      if (m is Map) _member = AcaoMember.fromJson(m.cast<String, dynamic>());
      return _token = '${res.data!['token']}';
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == 404 || code == 405) {
        // The server does not have the mobile sign-in endpoint yet.
        throw ApiException(
            'Savings & loans is not connected yet. The ACAO server needs its mobile sign-in update.',
            statusCode: code);
      }
      if (code == 403) {
        throw ApiException(
            'Savings & loans is not set up for e-banking sign-in yet (the ACAO server must use AUTH_MODE=cyclos).',
            statusCode: code);
      }
      throw _error(e);
    }
  }

  /// Runs [call] with a platform token; on 401 signs in again once.
  Future<T> _authed<T>(Future<T> Function(Options o) call) async {
    final token = _token ?? await _signIn();
    try {
      return await call(Options(headers: {'Authorization': 'Bearer $token'}));
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        final fresh = await _signIn();
        try {
          return await call(Options(headers: {'Authorization': 'Bearer $fresh'}));
        } on DioException catch (e2) {
          throw _error(e2);
        }
      }
      throw _error(e);
    }
  }

  ApiException _error(DioException e) {
    final data = e.response?.data;
    final msg = data is Map && data['error'] != null ? '${data['error']}' : null;
    final code = data is Map && data['code'] != null ? '${data['code']}' : null;
    if (msg != null) return ApiException(msg, statusCode: e.response?.statusCode, code: code);
    if (e.response == null) {
      return ApiException('Could not reach Nchemty savings & loans. Check your connection.');
    }
    return ApiException.fromDio(e);
  }

  /// Forget the platform token (sign-out).
  void reset() {
    _token = null;
    _member = null;
  }

  /// Signs in to ACAO and probes the member's savings/loans/shares, returning a
  /// plain report for the About screen. Never throws: every step's outcome is
  /// captured so a member can read it out to support. A sign-in failure leaves
  /// the counts null; an empty list (count 0) vs. a failure (error text) tells
  /// support whether the problem is the link or the data.
  Future<AcaoDiagnostics> diagnose() async {
    final cyclosPresent = _session.token != null;
    if (!cyclosPresent) {
      return const AcaoDiagnostics(
          cyclosTokenPresent: false, signInError: 'Not signed in to e-banking.');
    }
    // Force a fresh sign-in so the report reflects the live mapping.
    _token = null;
    _member = null;
    try {
      await _signIn();
    } catch (e) {
      return AcaoDiagnostics(
          cyclosTokenPresent: true, signInError: _describe(e));
    }
    Future<(int?, String?)> count(Future<int> Function() f) async {
      try {
        return (await f(), null);
      } catch (e) {
        return (null, _describe(e));
      }
    }

    final sav = await count(() async => (await savingsAccounts()).length);
    final loa = await count(() async => (await loans()).length);
    final shr = await count(() async {
      final s = await myShares();
      return s.holdings.length;
    });
    return AcaoDiagnostics(
      cyclosTokenPresent: true,
      member: _member,
      savingsCount: sav.$1,
      savingsError: sav.$2,
      loansCount: loa.$1,
      loansError: loa.$2,
      sharesCount: shr.$1,
      sharesError: shr.$2,
    );
  }

  String _describe(Object e) =>
      e is ApiException ? (e.code != null ? '${e.message} (${e.code})' : e.message) : '$e';

  List<Map<String, dynamic>> _list(Object? d) =>
      [for (final e in (d as List?) ?? const []) (e as Map).cast<String, dynamic>()];

  // Savings
  Future<List<AcaoProduct>> savingsProducts() => _authed((o) async {
        final r = await _dio.get<List<dynamic>>('/savings/products', options: o);
        return _list(r.data).map(AcaoProduct.fromJson).toList();
      });

  Future<List<AcaoSavingsAccount>> savingsAccounts() => _authed((o) async {
        final r = await _dio.get<List<dynamic>>('/savings/accounts', options: o);
        return _list(r.data).map(AcaoSavingsAccount.fromJson).toList();
      });

  /// Returns the application reference.
  /// Submit a savings application. When the product requires signed terms,
  /// pass [termsHash] (from [savingsTerms]) and the member's [signedName];
  /// the server records the signature and rejects a stale hash (409
  /// terms_changed) so the caller re-reads the terms.
  Future<String> applySavings({
    required String productId,
    required String termCode,
    String? goal,
    String? termsHash,
    String termsLang = 'en',
    String? signedName,
    bool authorizeFees = false,
  }) =>
      _authed((o) async {
        o.headers?['Idempotency-Key'] = acaoIdemKey();
        final r = await _dio.post<Map<String, dynamic>>('/savings/applications',
            data: {
              'productId': productId,
              'termCode': termCode,
              if (goal != null && goal.trim().isNotEmpty) 'savingsGoal': goal.trim(),
              if (termsHash != null && signedName != null && signedName.trim().isNotEmpty)
                'agreement': {
                  'hash': termsHash,
                  'lang': termsLang,
                  'signedName': signedName.trim(),
                  'authorizeFees': authorizeFees,
                },
            },
            options: o);
        return '${r.data?['reference'] ?? ''}';
      });

  Future<AcaoWithdrawalQuote> withdrawalQuote(String accountId) => _authed((o) async {
        final r = await _dio.get<Map<String, dynamic>>(
            '/savings/accounts/$accountId/early-withdrawal-quote',
            options: o);
        return AcaoWithdrawalQuote.fromJson(r.data!);
      });

  /// Returns the total being paid out.
  Future<num> withdrawEarly(String accountId) => _authed((o) async {
        final r = await _dio.post<Map<String, dynamic>>(
            '/savings/accounts/$accountId/early-withdrawal',
            options: o);
        return _n(r.data?['totalPaid']);
      });

  // Loans
  Future<List<AcaoLoanApplication>> loanApplications() => _authed((o) async {
        final r = await _dio.get<List<dynamic>>('/loans/applications', options: o);
        return _list(r.data).map(AcaoLoanApplication.fromJson).toList();
      });

  Future<List<AcaoLoan>> loans() => _authed((o) async {
        final r = await _dio.get<List<dynamic>>('/loans', options: o);
        return _list(r.data).map(AcaoLoan.fromJson).toList();
      });

  Future<AcaoLoan> loan(String id) => _authed((o) async {
        final r = await _dio.get<Map<String, dynamic>>('/loans/$id', options: o);
        return AcaoLoan.fromJson(r.data!);
      });

  /// Returns the application reference. The rate is set by Nchemty.
  Future<String> applyLoan({
    required String loanType,
    required num amount,
    required int termMonths,
    required String security,
    required String purpose,
  }) =>
      _authed((o) async {
        final r = await _dio.post<Map<String, dynamic>>('/loans/applications',
            data: {
              'loanType': loanType,
              'requestedAmount': amount,
              'termMonths': termMonths,
              'security': security,
              'purpose': purpose.trim(),
            },
            options: o);
        return '${r.data?['reference'] ?? ''}';
      });

  /// GET /loans/products — the loan types (with their limits) and the list of
  /// security options the member can offer.
  Future<AcaoLoanProducts> loanProducts() => _authed((o) async {
        final r = await _dio.get<Map<String, dynamic>>('/loans/products', options: o);
        return AcaoLoanProducts.fromJson(r.data ?? const {});
      });

  /// POST /loans/quote — an indicative rate and repayment schedule for the
  /// chosen type, amount, term and security (the loan officer confirms later).
  Future<AcaoLoanQuote> loanQuote({
    required String loanType,
    required num amount,
    required int termMonths,
    required String security,
  }) =>
      _authed((o) async {
        final r = await _dio.post<Map<String, dynamic>>('/loans/quote',
            data: {
              'loanType': loanType,
              'amount': amount,
              'termMonths': termMonths,
              'security': security,
            },
            options: o);
        return AcaoLoanQuote.fromJson(r.data ?? const {});
      });
}

num _num(dynamic v) => v is num ? v : num.tryParse('${v ?? ''}') ?? 0;

class AcaoLoanType {
  const AcaoLoanType({
    required this.code,
    required this.name,
    required this.method,
    required this.minRatePa,
    required this.maxRatePa,
    required this.minAmount,
    required this.maxAmount,
    required this.minTermMonths,
    required this.maxTermMonths,
    required this.feePct,
  });
  final String code;
  final String name;
  final String method; // declining | flat
  final num minRatePa, maxRatePa, minAmount, maxAmount, feePct;
  final int minTermMonths, maxTermMonths;

  factory AcaoLoanType.fromJson(Map<String, dynamic> j) => AcaoLoanType(
        code: '${j['code']}',
        name: '${j['name']}',
        method: '${j['method'] ?? 'declining'}',
        minRatePa: _num(j['minRatePa']),
        maxRatePa: _num(j['maxRatePa']),
        minAmount: _num(j['minAmount']),
        maxAmount: _num(j['maxAmount']),
        minTermMonths: _num(j['minTermMonths']).toInt(),
        maxTermMonths: _num(j['maxTermMonths']).toInt(),
        feePct: _num(j['feePct']),
      );
}

class AcaoLoanProducts {
  const AcaoLoanProducts({required this.securities, required this.loanTypes});
  final List<String> securities;
  final List<AcaoLoanType> loanTypes;

  factory AcaoLoanProducts.fromJson(Map<String, dynamic> j) => AcaoLoanProducts(
        securities: ((j['securities'] as List?) ?? const [])
            .map((e) => '$e')
            .toList(),
        loanTypes: ((j['loanTypes'] as List?) ?? const [])
            .map((e) => AcaoLoanType.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
      );
}

class AcaoLoanSummary {
  const AcaoLoanSummary({
    required this.installments,
    required this.firstPayment,
    required this.largestPayment,
    required this.totalInterest,
    required this.fee,
    required this.totalRepayable,
    required this.effectiveRatePa,
  });
  final int installments;
  final num firstPayment, largestPayment, totalInterest, fee, totalRepayable, effectiveRatePa;

  factory AcaoLoanSummary.fromJson(Map<String, dynamic> j) => AcaoLoanSummary(
        installments: _num(j['installments']).toInt(),
        firstPayment: _num(j['firstPayment']),
        largestPayment: _num(j['largestPayment']),
        totalInterest: _num(j['totalInterest']),
        fee: _num(j['fee']),
        totalRepayable: _num(j['totalRepayable']),
        effectiveRatePa: _num(j['effectiveRatePa']),
      );
}

class AcaoLoanQuote {
  const AcaoLoanQuote({required this.ratePa, required this.summary});
  final num ratePa;
  final AcaoLoanSummary summary;

  factory AcaoLoanQuote.fromJson(Map<String, dynamic> j) => AcaoLoanQuote(
        ratePa: _num(j['ratePa']),
        summary: AcaoLoanSummary.fromJson(
            ((j['summary'] as Map?) ?? const {}).cast<String, dynamic>()),
      );
}

final acaoApiProvider = Provider<AcaoApi>((ref) => AcaoApi(ref.watch(sessionHolderProvider)));

// ── Shares ────────────────────────────────────────────────────────────────

class AcaoShareClass {
  const AcaoShareClass({
    required this.code,
    required this.name,
    required this.kind,
    required this.price,
    required this.priceMode,
    required this.minUnits,
    required this.active,
    this.maxUnits,
    this.available,
    this.redeemable = true,
    this.transferable = false,
  });
  final String code;
  final String name;

  /// membership / investment
  final String kind;
  final num price;
  final String priceMode;
  final int minUnits;
  final int? maxUnits;

  /// Shares still available to issue (null = unlimited).
  final int? available;
  final bool active;
  final bool redeemable;
  final bool transferable;

  factory AcaoShareClass.fromJson(Map<String, dynamic> j) => AcaoShareClass(
        code: '${j['code']}',
        name: '${j['name'] ?? j['code']}',
        kind: '${j['kind'] ?? ''}',
        price: _n(j['price'] ?? j['nominalValue']),
        priceMode: '${j['priceMode'] ?? 'fixed'}',
        minUnits: _n(j['minUnits']).toInt(),
        maxUnits: _nOrNull(j['maxUnits'])?.toInt(),
        available: _nOrNull(j['available'])?.toInt(),
        active: j['active'] != false,
        redeemable: j['redeemable'] != false,
        transferable: j['transferable'] == true,
      );
}

class AcaoHolding {
  const AcaoHolding({required this.cls, required this.units, required this.value, required this.paidIn, this.pendingOut = 0});
  final AcaoShareClass cls;
  final int units;
  final num value;
  final num paidIn;
  final int pendingOut;
}

class AcaoShareMovement {
  const AcaoShareMovement({
    required this.classCode,
    required this.kind,
    required this.units,
    required this.amount,
    this.unitPrice,
    this.certificateNo,
    this.date,
  });
  final String classCode;

  /// subscribe / redeem / transfer_in / transfer_out / adjustment
  final String kind;
  final int units;
  final num amount;
  final num? unitPrice;
  final String? certificateNo;
  final String? date;

  String get label => switch (kind) {
        'subscribe' => 'Bought',
        'redeem' => 'Sold back',
        'transfer_in' => 'Bought from a member',
        'transfer_out' => 'Sold to a member',
        'adjustment' => 'Adjustment',
        _ => kind,
      };
}

class AcaoShareRequest {
  const AcaoShareRequest({
    required this.reference,
    required this.kind,
    required this.status,
    required this.classCode,
    this.units,
    this.amount,
    this.note,
  });
  final String reference;
  final String kind;
  final String status;
  final String classCode;
  final int? units;
  final num? amount;
  final String? note;

  String get kindLabel => switch (kind) {
        'subscribe' => 'Buy',
        'redeem' => 'Sell back',
        'transfer' => 'Sell to a member',
        'topup' => 'Put towards shares',
        'wallet_refund' => 'Take back from wallet',
        _ => kind,
      };

  String get statusLabel => switch (status) {
        'requested' => 'Waiting for approval',
        'awaiting_buyer' => 'Waiting for the buyer',
        'executed' => 'Done',
        'rejected' => 'Refused',
        'cancelled' => 'Cancelled',
        _ => status,
      };
}

class AcaoDividend {
  const AcaoDividend({
    required this.reference,
    required this.classCode,
    required this.gross,
    required this.tax,
    required this.net,
    this.periodStart,
    this.periodEnd,
    this.status,
  });
  final String reference;
  final String classCode;
  final num gross;
  final num tax;
  final num net;
  final String? periodStart;
  final String? periodEnd;
  final String? status;
}

class AcaoShareStatement {
  const AcaoShareStatement({
    required this.holdings,
    required this.wallet,
    required this.movements,
    required this.requests,
    required this.dividends,
  });
  final List<AcaoHolding> holdings;

  /// classCode → money waiting to become whole shares.
  final Map<String, num> wallet;
  final List<AcaoShareMovement> movements;
  final List<AcaoShareRequest> requests;
  final List<AcaoDividend> dividends;

  num get totalValue => holdings.fold<num>(0, (t, h) => t + h.value);

  factory AcaoShareStatement.fromJson(Map<String, dynamic> j) {
    List<Map<String, dynamic>> l(String k) =>
        [for (final e in (j[k] as List?) ?? const []) (e as Map).cast<String, dynamic>()];
    return AcaoShareStatement(
      holdings: [
        for (final h in l('holdings'))
          AcaoHolding(
            cls: AcaoShareClass.fromJson(h),
            units: _n(h['units']).toInt(),
            value: _n(h['value']),
            paidIn: _n(h['paidIn']),
            pendingOut: _n(h['pendingOut']).toInt(),
          ),
      ],
      wallet: {for (final w in l('wallet')) '${w['classCode']}': _n(w['balance'])},
      movements: [
        for (final m in l('movements'))
          AcaoShareMovement(
            classCode: '${m['classCode']}',
            kind: '${m['kind']}',
            units: _n(m['units']).toInt(),
            amount: _n(m['amount']),
            unitPrice: _nOrNull(m['unitPrice']),
            certificateNo: m['certificateNo'] as String?,
            date: m['date'] as String?,
          ),
      ],
      requests: [
        for (final r in l('requests'))
          if (r['mine'] != false)
            AcaoShareRequest(
              reference: '${r['reference'] ?? ''}',
              kind: '${r['kind']}',
              status: '${r['status']}',
              classCode: '${r['classCode']}',
              units: _nOrNull(r['units'])?.toInt(),
              amount: _nOrNull(r['amount']),
              note: (r['decisionNote'] ?? r['reason']) as String?,
            ),
      ],
      dividends: [
        for (final d in l('dividends'))
          AcaoDividend(
            reference: '${d['reference'] ?? ''}',
            classCode: '${d['classCode']}',
            gross: _n(d['gross']),
            tax: _n(d['tax']),
            net: _n(d['net']),
            periodStart: d['periodStart'] as String?,
            periodEnd: d['periodEnd'] as String?,
            status: d['status'] as String?,
          ),
      ],
    );
  }
}

// ── Investments ───────────────────────────────────────────────────────────

class AcaoInvestmentProduct {
  const AcaoInvestmentProduct({
    required this.code,
    required this.name,
    required this.termMonths,
    required this.ratePa,
    required this.minAmount,
    this.maxAmount,
    this.description,
    this.payout,
    this.earlyExit = false,
    this.penaltyPct = 0,
    this.closesOn,
  });
  final String code;
  final String name;
  final int termMonths;
  final num ratePa;
  final num minAmount;
  final num? maxAmount;
  final String? description;

  /// e.g. monthly / quarterly / at_maturity
  final String? payout;
  final bool earlyExit;
  final num penaltyPct;
  final String? closesOn;

  String get payoutLabel => switch (payout) {
        'monthly' => 'Interest paid monthly',
        'quarterly' => 'Interest paid quarterly',
        'annually' || 'yearly' => 'Interest paid yearly',
        'maturity' || 'at_maturity' => 'Interest paid at maturity',
        null => '',
        _ => 'Interest paid ${payout!.replaceAll('_', ' ')}',
      };

  factory AcaoInvestmentProduct.fromJson(Map<String, dynamic> j) => AcaoInvestmentProduct(
        code: '${j['code']}',
        name: '${j['name'] ?? j['code']}',
        termMonths: _n(j['termMonths']).toInt(),
        ratePa: _n(j['ratePa']),
        minAmount: _n(j['minAmount']),
        maxAmount: _nOrNull(j['maxAmount']),
        description: j['description'] as String?,
        payout: j['payout'] as String?,
        earlyExit: j['earlyExit'] == true,
        penaltyPct: _n(j['penaltyPct']),
        closesOn: j['closesOn'] as String?,
      );
}

class AcaoInvestmentPayment {
  const AcaoInvestmentPayment({required this.kind, required this.amount, required this.status, this.dueOn});
  final String kind;
  final num amount;
  final String status;
  final String? dueOn;
}

class AcaoInvestment {
  const AcaoInvestment({
    required this.id,
    required this.reference,
    required this.productName,
    required this.amount,
    required this.status,
    this.ratePa,
    this.termMonths,
    this.startDate,
    this.maturityDate,
    this.exitRequested = false,
    this.earlyExit = false,
    this.note,
    this.payments = const [],
  });
  final String id;
  final String reference;
  final String productName;
  final num amount;

  /// requested / active / matured / closed / rejected / cancelled
  final String status;
  final num? ratePa;
  final int? termMonths;
  final String? startDate;
  final String? maturityDate;
  final bool exitRequested;
  final bool earlyExit;
  final String? note;
  final List<AcaoInvestmentPayment> payments;

  num get interestPaid =>
      payments.where((p) => p.kind == 'interest' && p.status == 'paid').fold<num>(0, (t, p) => t + p.amount);

  factory AcaoInvestment.fromJson(Map<String, dynamic> j) => AcaoInvestment(
        id: '${j['id']}',
        reference: '${j['reference'] ?? ''}',
        productName: '${j['productName'] ?? j['productCode'] ?? 'Investment'}',
        amount: _n(j['amount']),
        status: '${j['status'] ?? ''}',
        ratePa: _nOrNull(j['ratePa']),
        termMonths: _nOrNull(j['termMonths'])?.toInt(),
        startDate: j['startDate'] as String?,
        maturityDate: j['maturityDate'] as String?,
        exitRequested: j['exitRequested'] == true,
        earlyExit: j['earlyExit'] == true,
        note: j['decisionNote'] as String?,
        payments: [
          for (final p in (j['payments'] as List?) ?? const [])
            AcaoInvestmentPayment(
              kind: '${(p as Map)['kind']}',
              amount: _n(p['amount']),
              status: '${p['status'] ?? ''}',
              dueOn: p['dueOn'] as String?,
            ),
        ],
      );
}

extension AcaoSharesInvestments on AcaoApi {
  Future<List<AcaoShareClass>> shareClasses() => _authed((o) async {
        final r = await _dio.get<List<dynamic>>('/shares/classes', options: o);
        return _list(r.data).map(AcaoShareClass.fromJson).toList();
      });

  Future<AcaoShareStatement> myShares() => _authed((o) async {
        final r = await _dio.get<Map<String, dynamic>>('/shares/me', options: o);
        return AcaoShareStatement.fromJson(r.data!);
      });

  /// Asks to buy [units] shares; approved by staff, then paid from the account.
  Future<String> buyShares(String classCode, int units) => _authed((o) async {
        final r = await _dio.post<Map<String, dynamic>>('/shares/subscribe',
            data: {'classCode': classCode, 'units': units}, options: o);
        return '${r.data?['reference'] ?? ''}';
      });

  /// Puts an amount towards shares (share wallet): becomes shares when it can.
  Future<String> topUpShares(String classCode, num amount) => _authed((o) async {
        final r = await _dio.post<Map<String, dynamic>>('/shares/topup',
            data: {'classCode': classCode, 'amount': amount}, options: o);
        return '${r.data?['reference'] ?? ''}';
      });

  /// Share certificate PDF (issued for each purchase).
  Future<Uint8List> shareCertificate(String certificateNo) => _authed((o) async {
        final r = await _dio.get<List<int>>(
          '/shares/certificates/${Uri.encodeComponent(certificateNo)}',
          options: o.copyWith(responseType: ResponseType.bytes, headers: {
            ...?o.headers,
            'Accept': 'application/pdf',
          }),
        );
        return Uint8List.fromList(r.data ?? const []);
      });

  Future<List<AcaoInvestmentProduct>> investmentProducts() => _authed((o) async {
        final r = await _dio.get<List<dynamic>>('/investments/products', options: o);
        return _list(r.data).map(AcaoInvestmentProduct.fromJson).toList();
      });

  Future<List<AcaoInvestment>> myInvestments() => _authed((o) async {
        final r = await _dio.get<List<dynamic>>('/investments/me', options: o);
        return _list(r.data).map(AcaoInvestment.fromJson).toList();
      });

  Future<String> invest(String productCode, num amount) => _authed((o) async {
        final r = await _dio.post<Map<String, dynamic>>('/investments/subscribe',
            data: {'productCode': productCode, 'amount': amount}, options: o);
        return '${r.data?['reference'] ?? ''}';
      });

  Future<void> cancelInvestment(String id) => _authed((o) async {
        await _dio.post<void>('/investments/${Uri.encodeComponent(id)}/cancel', options: o);
      });

  /// Asks to close early. Returns what leaving pays: capital, unpaid
  /// interest, what is forfeited, total.
  Future<({num capital, num interest, num forfeited, num total})> exitInvestment(String id) =>
      _authed((o) async {
        final r = await _dio.post<Map<String, dynamic>>(
            '/investments/${Uri.encodeComponent(id)}/exit',
            options: o);
        final d = r.data ?? const {};
        return (
          capital: _n(d['capital']),
          interest: _n(d['interestUnpaid']),
          forfeited: _n(d['forfeited']),
          total: _n(d['total']),
        );
      });
}

// ── Savings terms, deposits & standing orders (ACAO PR #1) ─────────────────

/// The terms sheet the member reads and signs before applying. The [hash] is
/// echoed back on apply so the server can reject a sheet that changed.
class AcaoTerms {
  AcaoTerms({
    required this.version,
    required this.lang,
    required this.title,
    required this.hash,
    required this.ratePa,
    required this.rateYear,
    required this.applicationFee,
    required this.setupFee,
    required this.depositCeiling,
    required this.penaltyPct,
    required this.feeLines,
    required this.sections,
  });

  final String version;
  final String lang;
  final String title;
  final String hash;
  final num? ratePa;
  final int? rateYear;
  final num applicationFee;
  final num setupFee;
  final num? depositCeiling;
  final num? penaltyPct;
  final List<({String label, num amount})> feeLines;
  final List<({String heading, List<String> paragraphs})> sections;

  static AcaoTerms fromJson(Map<String, dynamic> j) => AcaoTerms(
        version: '${j['version'] ?? ''}',
        lang: '${j['lang'] ?? 'en'}',
        title: '${j['title'] ?? 'Savings terms'}',
        hash: '${j['hash'] ?? ''}',
        ratePa: _nOrNull(j['ratePa']),
        rateYear: _nOrNull(j['rateYear'])?.toInt(),
        applicationFee: _n(j['applicationFee']),
        setupFee: _n(j['setupFee']),
        depositCeiling: _nOrNull(j['depositCeiling']),
        penaltyPct: _nOrNull(j['penaltyPct']),
        feeLines: ((j['feeLines'] as List?) ?? const []).map((e) {
          final m = (e as Map).cast<String, dynamic>();
          return (label: '${m['label'] ?? ''}', amount: _n(m['amount']));
        }).toList(),
        sections: ((j['sections'] as List?) ?? const []).map((e) {
          final m = (e as Map).cast<String, dynamic>();
          return (
            heading: '${m['h'] ?? ''}',
            paragraphs: ((m['p'] as List?) ?? const []).map((x) => '$x').toList(),
          );
        }).toList(),
      );
}

/// One deposit into a savings account. [status] is processing (settling now),
/// failed (nothing taken — see [failureReason]) or a settled state otherwise.
class AcaoDeposit {
  AcaoDeposit({
    required this.id,
    required this.amount,
    required this.status,
    this.dueOn,
    this.source,
    this.failureReason,
    this.paidAt,
    this.createdAt,
    this.scheduleId,
  });

  final String id;
  final num amount;
  final String status;
  final DateTime? dueOn;
  final String? source;
  final String? failureReason;
  final DateTime? paidAt;
  final DateTime? createdAt;
  final String? scheduleId;

  bool get isFailed => status == 'failed';
  bool get isProcessing => status == 'processing';

  static AcaoDeposit fromJson(Map<String, dynamic> j) => AcaoDeposit(
        id: '${j['id']}',
        amount: _n(j['amount']),
        status: '${j['status'] ?? ''}',
        dueOn: _d(j['dueOn']),
        source: j['source'] == null ? null : '${j['source']}',
        failureReason: j['failureReason'] == null ? null : '${j['failureReason']}',
        paidAt: _d(j['paidAt']),
        createdAt: _d(j['createdAt']),
        scheduleId: j['scheduleId'] == null ? null : '${j['scheduleId']}',
      );
}

/// A standing order: a recurring deposit the server runs on its own.
class AcaoSchedule {
  AcaoSchedule({
    required this.id,
    required this.amount,
    required this.frequency,
    required this.status,
    this.startOn,
    this.endOn,
    this.nextOn,
    this.pauseReason,
  });

  final String id;
  final num amount;
  final String frequency; // once | daily | weekly | monthly
  final String status; // active | paused | cancelled | ended
  final DateTime? startOn;
  final DateTime? endOn;
  final DateTime? nextOn;
  final String? pauseReason;

  bool get isActive => status == 'active';
  bool get isPaused => status == 'paused';
  bool get isLive => status == 'active' || status == 'paused';

  static AcaoSchedule fromJson(Map<String, dynamic> j) => AcaoSchedule(
        id: '${j['id']}',
        amount: _n(j['amount']),
        frequency: '${j['frequency'] ?? ''}',
        status: '${j['status'] ?? ''}',
        startOn: _d(j['startOn']),
        endOn: _d(j['endOn']),
        nextOn: _d(j['nextOn']),
        pauseReason: j['pauseReason'] == null ? null : '${j['pauseReason']}',
      );
}

extension AcaoDepositsTerms on AcaoApi {
  /// The terms sheet for a product + term (current year's published rate/fees).
  Future<AcaoTerms> savingsTerms({
    required String productId,
    required String termCode,
    String lang = 'en',
  }) =>
      _authed((o) async {
        final r = await _dio.get<Map<String, dynamic>>(
          '/savings/terms',
          queryParameters: {'productId': productId, 'termCode': termCode, 'lang': lang},
          options: o,
        );
        return AcaoTerms.fromJson(r.data!);
      });

  /// Deposit now, from the member's main account into [accountId].
  Future<AcaoDeposit> depositNow({required String accountId, required int amount}) =>
      _authed((o) async {
        o.headers?['Idempotency-Key'] = acaoIdemKey();
        final r = await _dio.post<Map<String, dynamic>>(
          '/savings/accounts/$accountId/deposits',
          data: {'amount': amount},
          options: o,
        );
        return AcaoDeposit.fromJson(r.data!);
      });

  /// Recent deposits, optionally for one account.
  Future<List<AcaoDeposit>> deposits({String? accountId}) => _authed((o) async {
        final r = await _dio.get<List<dynamic>>(
          '/savings/deposits',
          queryParameters: {if (accountId != null) 'accountId': accountId},
          options: o,
        );
        return (r.data ?? []).map((e) => AcaoDeposit.fromJson((e as Map).cast<String, dynamic>())).toList();
      });

  /// Try a failed deposit again.
  Future<AcaoDeposit> retryDeposit(String depositId) => _authed((o) async {
        o.headers?['Idempotency-Key'] = acaoIdemKey();
        final r = await _dio.post<Map<String, dynamic>>(
          '/savings/deposits/$depositId/retry',
          options: o,
        );
        return AcaoDeposit.fromJson(r.data!);
      });

  /// A standing order on [accountId]. [frequency] is once|daily|weekly|monthly;
  /// dates are YYYY-MM-DD.
  Future<AcaoSchedule> createSchedule({
    required String accountId,
    required int amount,
    required String frequency,
    required String startOn,
    String? endOn,
  }) =>
      _authed((o) async {
        final r = await _dio.post<Map<String, dynamic>>(
          '/savings/accounts/$accountId/schedules',
          data: {
            'amount': amount,
            'frequency': frequency,
            'startOn': startOn,
            if (endOn != null) 'endOn': endOn,
          },
          options: o,
        );
        return AcaoSchedule.fromJson(r.data!);
      });

  Future<List<AcaoSchedule>> schedules({String? accountId}) => _authed((o) async {
        final r = await _dio.get<List<dynamic>>(
          '/savings/schedules',
          queryParameters: {if (accountId != null) 'accountId': accountId},
          options: o,
        );
        return (r.data ?? []).map((e) => AcaoSchedule.fromJson((e as Map).cast<String, dynamic>())).toList();
      });

  Future<AcaoSchedule> cancelSchedule(String id) => _authed((o) async {
        final r = await _dio.post<Map<String, dynamic>>('/savings/schedules/$id/cancel', options: o);
        return AcaoSchedule.fromJson(r.data!);
      });

  Future<AcaoSchedule> resumeSchedule(String id) => _authed((o) async {
        final r = await _dio.post<Map<String, dynamic>>('/savings/schedules/$id/resume', options: o);
        return AcaoSchedule.fromJson(r.data!);
      });

  /// The server-rendered deposit statement PDF for one savings account.
  Future<Uint8List> savingsStatementPdf(String accountId, {String lang = 'en'}) =>
      _authed((o) async {
        o.responseType = ResponseType.bytes;
        final r = await _dio.get<List<int>>(
          '/savings/accounts/$accountId/statement.pdf',
          queryParameters: {'lang': lang},
          options: o,
        );
        return Uint8List.fromList(r.data ?? const []);
      });
}
