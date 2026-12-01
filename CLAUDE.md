# Nchemty Mobile: context for Claude

Flutter app (iOS + Android) for Nchemty Credit Union members, on Cyclos 4.16.17.
Developer: Abang (Sure Engineering & Technologies). Develops on Windows 11
(PowerShell, VS Code); no Mac, so iOS is built in the cloud (Codemagic → TestFlight).

## Architecture (decided: hybrid)
- **Cyclos REST directly** (`lib/data/cyclos/`): login (`POST /auth/session`,
  `Session-Token` header, `Channel: mobile`), accounts, history, member payments
  (preview → `POST /self/payments` with `confirmationPassword` header), and
  **native Cyclos QR** via the Tickets API (`cyclos_qr_api.dart`).
- **MoMo top-up / cash-out**: Cyclos custom operations run by the app
  (`cyclos_operations_api.dart`, `operation_screen.dart`). The old hub MoMo
  screens were removed.
- **Verify ID**: opens Nchemty's account-opening application (`https://www.nchemty.com/client/apply` default; ID checks are steps inside it, no separate KYC host; override `--dart-define=KYC_URL=...`)
  in the in-app browser (`features/kyc/kyc_launcher.dart`). No hub involved.
- **Receipt verification**: public Cyclos custom web service
  `/run/verify-receipt` (`docs/cyclos/`).
- **Savings & loans**: Nchemty's ACAO platform (repo `abangtarh/Acao`,
  `https://acao.nchemty.com/api`, `--dart-define=ACAO_URL=`). Client in
  `lib/data/acao/acao_api.dart`; screens in `lib/features/acao/`. The app signs
  in with the member's live Cyclos session (`POST /auth/cyclos-session`, Acao
  PR #2) — no second password. Member routes: savings products/accounts/
  applications/early withdrawal, loan applications/loans/schedule. A savings
  account opens a detail view (`SavingsDetailScreen`, `/acao/savings/:id`) with
  a per-account statement PDF (server `/savings/accounts/:id/statement.pdf`,
  app-summary `savings_pdf.dart` fallback), member deposits (now + standing
  orders) and the signable application terms. Deposits/terms/schedules use the
  ACAO PR #1 routes (`/savings/terms`, `/savings/accounts/:id/deposits`,
  `/savings/accounts/:id/schedules`, `/savings/deposits|schedules`), with an
  `Idempotency-Key` on money-moving POSTs; step-up is skipped for the app's
  no-device token. Statements/deposits are gated behind the device lock
  (`AuthController.confirmIdentity`, biometric → phone PIN). Loan rate is
  set by Nchemty (`LOAN_DEFAULT_RATE_PA` on the server), not by the member.
  The old Payment Hub `/v1` client and the Cyclos "Services" list were removed.
- **Shares & investments**: same ACAO hub, member routes `/shares/*` and
  `/investments/*` (Acao PR #1, branch `ops-hub/teller-cash`, must be deployed).
  Holdings, wallet, dividends, history + certificate PDFs, buy shares; investment
  products, my investments + payouts, invest, cancel, close early; statement PDF
  built in the app (`features/acao/holdings_pdf.dart`). Loan apply, buy shares
  and invest show an in-app acknowledgement (`features/common/acknowledge.dart`,
  `acknowledgeTerms`): read terms, type name, agree, device lock — NOT yet
  server-recorded (only savings is); a follow-up ACAO change will store it.
  Step-up headers are only
  required for device-bound tokens; the app's Cyclos-session token has none.
- **QR payment type by sender**: when a member's easy-invoice QR is scanned,
  Cyclos's `data-for-perform` already returns only the payment types the
  *sender* may use (agent → cash in, member → user payment). The QR pay sheet
  picks `Env.qrPreferredPaymentType` (match by internal name/id, e.g. an
  agent's cash-in), else Cyclos's default (`paymentTypeData.id`), else the
  first; and shows a type selector when more than one applies. Profile-based
  availability is a Cyclos per-group permission matter. Tickets keep the
  payee's receive type; this applies to easy invoices only.
- **Forgot password**: sign-in screen has a "Forgot password?" link that opens
  Cyclos's own forgotten-password web page in the in-app browser
  (`Env.forgotPasswordUrl`, default Nchemty's classic Cyclos reset page
  `ebank.nchemty.com/nchemty/classic#login|access.login.forgot-password`;
  override with `--dart-define=FORGOT_PASSWORD_URL=...`, `off` to hide).
  Reset is done on Cyclos (identifier, e-mail/SMS code, captcha, security
  question) — no native reset flow, to avoid guessing endpoints/captcha.
- **Push notifications**: Firebase project `nchemty-d07fd` (same as the old
  published apps). Options in `lib/core/push/firebase_options.dart`; the app
  registers its FCM token with Cyclos (`/firebase/fcm-tokens`) after sign-in
  and removes it on sign-out. Cyclos sends the pushes (its Firebase settings
  must use the same project). In-app: bell + Inbox (`/notifications`,
  payment requests via `/self/transactions?kinds=paymentRequest`).
- **Navigation**: bottom bar (`features/home/root_shell.dart`, `RootShell` at
  `/`): Home (dashboard) · Finance (ACAO areas + statements + self-transfer) ·
  Inbox (badge) · More (full menu). Menu actions live in `runHomeMenuAction`
  (home_screen.dart), shared by the Home top-bar menu and the More tab. Sub-pages
  are pushed on top of the shell as before.
- Cyclos is the single source of truth for balances; the app never computes them.
- Stack: Riverpod 2.x, go_router 14, dio 5, flutter_secure_storage, local_auth,
  url_launcher, mobile_scanner, pdf, printing. EN/FR strings in `lib/core/l10n/strings.dart`.

## Confirmed from the instance's openapi.json (Nchemty API 4.16.17)
- Confirmation credential goes in the header **`confirmationPassword`** (not
  `Confirmation-Password`). Send it only when the preview's
  `confirmationPasswordInput` is present; OTP mode → `POST /auth/otp?medium=sms`.
- Payments: `GET /self/payments/data-for-perform?to=` (toUser, paymentTypes) →
  `POST /self/payments/preview` → `POST /self/payments`. `type` = id or
  `fromAccountType.paymentType`.
- Easy invoices (member QR): `/easy-invoices/qr-code/{to}`,
  `/easy-invoices/data-for-perform/{to}`, `POST /easy-invoices/preview`,
  `POST /easy-invoices`. Tickets: `POST /tickets`, `GET /tickets/{n}`
  (`ticketStatus`), `/preview`, `/approve`, `/qr-code`.
- Custom operations are exposed: `GET /{owner}/operations`,
  `POST /{owner}/operations/{op}/run` — a possible no-hub route for
  LoanCoreLib / ACAOCoreLib.
- Device PINs (`/device-pins`) and FCM tokens (`/firebase/fcm-tokens`) exist.
- Top up / Cash out: Cyclos custom operations `hubTopup` / `hubCashout` (defaults).

## Functional reference: official Cyclos frontend
Workflows copy the official open-source frontend **cyclosproject/cyclos4-ui
(v4.16.20)**, which uses the same API. Before building a flow, read its
component (e.g. `src/app/ui/banking/payment/payment-step-form.component.ts`).
Learned so far:
- Payment order: from account → payee (quick search `GET /users?keywords=
  &usersToExclude=self`) → types from `data-for-perform?to=` filtered by
  `type.from.id == account.type.id` → `data-for-perform?to=&type=` for rules
  (fixedAmount, maxInstallments, allowsRecurringPayments,
  descriptionAvailability) → preview → perform with `preview.payment`.
- PRIVACY DECISION (Abang): no search or listing of members by name anywhere
  in the app. The payee is found only by exact phone / e-mail / login name
  (`<principalType>:<value>`, then `*:<value>`); the name is shown only to
  confirm the recipient after an exact match.
- Purely numeric identifiers must be sent as `'<digits>` (escapeNumeric),
  otherwise Cyclos treats them as internal ids.
- Scanned QR values identify the payee as `*:<value>` (any principal type,
  QR tokens included) via `GET /users/{locator}/locate`.
- The old Cyclos Mobile 2.15.2 (Cordova) app is NOT the base; it is only a
  workflow reference. Its build uses Android package `org.nchemty.mobile` —
  confirm which id is live on Play before release.

## Confirmed facts
- QR codes from the instance look like `https://ebank.nchemty.com/pay/{32-char code}`.
  The app resolves the code by trying `GET /tickets/{code}` first, else treats it
  as an easy invoice. Only the Cyclos host is accepted. Payee name always comes
  from Cyclos, never from the QR.
- Store listing: existing app "Nchemty", Apple ID 6757865496, SKU 015012026, live
  version 1.0, published under Sure Engineering. App ID: `com.nchemty.ebank` on
  both stores (verify against App Store Connect / Play Console before release).
- Store identity CONFIRMED (Play Console + App Store Connect): `com.nchemty.ebank`
  on both stores. Live: Play release "1.0"; App Store version 1.0 whose build
  carries CFBundleShortVersionString 2.15.1 (build 1, old Cyclos Mobile).
- pubspec version 2.16.0+300000: 2.16.0 so iOS is above the uploaded 2.15.1;
  build number 300000 so the Android versionCode is above the old Cordova one.
  Raise the +build number on every store upload.
- MoMo cash-out fee rules live in the Cyclos operation scripts (formerly hub): 35 XAF flat under 5 000 XAF; from
  5 000 XAF, ceiling(0.7% + 4), min 39 XAF.

## Local setup status (Windows)
Done: Flutter 3.47.7 / Dart 3.13 installed, Android toolchain OK, repo cloned,
`flutter create` run, analyzer clean apart from items fixed in PR #1.
Still to do, in order:
1. Delete `test/widget_test.dart` (flutter create's demo test).
2. Set app ID: `PRODUCT_BUNDLE_IDENTIFIER` → `com.nchemty.ebank` in
   `ios/Runner.xcodeproj/project.pbxproj` (also the `.RunnerTests` variant);
   `applicationId = "com.nchemty.ebank"` and `minSdk = 26` in
   `android/app/build.gradle.kts` (leave `namespace` as generated).
3. `MainActivity.kt` must extend `FlutterFragmentActivity` (local_auth needs it).
4. AndroidManifest: `CAMERA` and `USE_BIOMETRIC` permissions.
5. iOS `Info.plist`: `NSCameraUsageDescription`, `NSFaceIDUsageDescription`.
6. `flutter analyze` + `flutter test` clean, then `flutter run` on an Android
   phone with `--dart-define=CYCLOS_URL=...`.
7. Commit `android/` and `ios/` on a branch and open a PR.
8. Add `codemagic.yaml` for iOS → TestFlight and Android → Play internal track.

## Working rules
- Never commit to `main`; branch + PR. Never commit keystores, `key.properties`,
  `.p8`/`.p12`, or `.env` (see `.gitignore`).
- Transfers move real money: test with a test member or a Cyclos test network.
- Check Cyclos paths against the instance's `/api/openapi.yaml` when unsure.
