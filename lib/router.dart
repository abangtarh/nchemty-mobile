import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'data/cyclos/cyclos_qr_api.dart';
import 'features/acao/acao_apply_screens.dart';
import 'data/acao/acao_api.dart';
import 'features/acao/savings_loans_screen.dart';
import 'features/acao/shares_investments_screen.dart';
import 'features/agents/find_agent_screen.dart';
import 'features/auth/auth_controller.dart';
import 'features/common/about_screen.dart';
import 'features/inbox/inbox_screen.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/pin_screen.dart';
import 'features/history/history_screen.dart';
import 'features/history/transfer_details_screen.dart';
import 'features/home/root_shell.dart';
import 'features/operations/operation_screen.dart';
import 'features/qr/qr_screens.dart';
import 'features/receipts/verify_receipt_screen.dart';
import 'features/statements/statement_screen.dart';
import 'features/transfer/transfer_screen.dart';

/// Every route outside /auth requires an unlocked session; the redirect
/// sends the member to the right auth screen whenever the state changes.
final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<AuthStatus>(ref.read(authProvider).status);
  ref.listen(authProvider, (_, next) => refresh.value = next.status);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (context, state) {
      final status = ref.read(authProvider).status;
      final loc = state.matchedLocation;
      final target = switch (status) {
        AuthStatus.starting => '/splash',
        AuthStatus.loggedOut => '/auth/login',
        AuthStatus.needsPin => '/auth/create-pin',
        AuthStatus.locked => '/auth/unlock',
        AuthStatus.authenticated => null,
      };
      if (target != null) return loc == target ? null : target;
      // Authenticated: leave auth screens for home.
      if (loc.startsWith('/auth') || loc == '/splash') return '/';
      return null;
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, __) => const _Splash()),
      GoRoute(path: '/auth/login', builder: (_, __) => const LoginScreen()),
      GoRoute(path: '/auth/create-pin', builder: (_, __) => const CreatePinScreen()),
      GoRoute(path: '/auth/unlock', builder: (_, __) => const UnlockScreen()),
      GoRoute(path: '/', builder: (_, __) => const RootShell()),
      GoRoute(
        path: '/history/:type',
        builder: (_, s) => HistoryScreen(accountType: s.pathParameters['type']!),
      ),
      GoRoute(
        path: '/transfer',
        builder: (_, s) => TransferScreen(args: s.extra as TransferArgs?),
      ),
      GoRoute(
        path: '/transfer-details/:key',
        builder: (_, s) => TransferDetailsScreen(transferKey: s.pathParameters['key']!),
      ),
      GoRoute(
        path: '/op',
        builder: (_, s) => OperationScreen(args: s.extra! as OperationArgs),
      ),
      GoRoute(path: '/qr/scan', builder: (_, __) => const ScanToPayScreen()),
      GoRoute(path: '/qr/receive', builder: (_, __) => const ReceiveQrScreen()),
      GoRoute(path: '/agents', builder: (_, __) => const FindAgentScreen()),
      GoRoute(
        path: '/acao',
        builder: (_, s) =>
            SavingsLoansScreen(initialTab: s.uri.queryParameters['tab'] == 'loans' ? 1 : 0),
      ),
      GoRoute(
        path: '/acao/holdings',
        builder: (_, s) =>
            SharesInvestmentsScreen(initialTab: s.uri.queryParameters['tab'] == 'investments' ? 1 : 0),
      ),
      GoRoute(path: '/acao/savings/apply', builder: (_, __) => const SavingsApplyScreen()),
      GoRoute(
        path: '/acao/savings/:id',
        builder: (_, s) => SavingsDetailScreen(
          accountId: s.pathParameters['id']!,
          initial: s.extra is AcaoSavingsAccount ? s.extra as AcaoSavingsAccount : null,
        ),
      ),
      GoRoute(path: '/acao/loans/apply', builder: (_, __) => const LoanApplyScreen()),
      GoRoute(
        path: '/acao/loans/:id',
        builder: (_, s) => AcaoLoanDetailScreen(loanId: s.pathParameters['id']!),
      ),
      GoRoute(path: '/about', builder: (_, __) => const AboutScreen()),
      GoRoute(path: '/inbox', builder: (_, __) => const InboxScreen()),
      GoRoute(
        path: '/payment-request/:key',
        builder: (_, s) => PaymentRequestScreen(requestKey: s.pathParameters['key']!),
      ),
      GoRoute(
        path: '/statement',
        builder: (_, s) => StatementScreen(accountType: s.uri.queryParameters['account']),
      ),
      GoRoute(
        path: '/verify',
        builder: (_, s) => VerifyReceiptScreen(scanned: s.extra as ReceiptQr?),
      ),
    ],
  );
});

class _Splash extends StatelessWidget {
  const _Splash();
  @override
  Widget build(BuildContext context) => const Scaffold(
        backgroundColor: Color(0xFF0F4C3A),
        body: Center(
          child: Text('Nchemty',
              style: TextStyle(
                  color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
        ),
      );
}
