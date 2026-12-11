import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:madabank_frontend/features/transfers/transfers_page.dart';
import 'package:madabank_frontend/main.dart';
import 'package:madabank_frontend/shared/institution_logo.dart';
import 'package:madabank_frontend/services/api_client.dart';

void main() {
  testWidgets(
    'full transfer selections stay visible and coherent at responsive widths',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final width in [320.0, 390.0, 768.0, 1366.0, 1920.0]) {
        final api = _TransfersApiClient();
        tester.view.physicalSize = Size(width, 1200);
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(_app(api));
        await tester.pumpAndSettle();

        await _selectSourceAccount(
          tester,
          'BRED Madagasikara Banque Populaire',
        );
        _expectSourceAccount(
          tester,
          name: 'BRED Madagasikara Banque Populaire',
          number: '****1001',
          balance: 'Solde disponible : 1000.00 MGA',
          logo: 'assets/images/institutions/banks/bred_madagasikara.png',
        );

        await _selectSourceAccount(tester, 'BNI Madagascar');
        _expectSourceAccount(
          tester,
          name: 'BNI Madagascar',
          number: '****2002',
          balance: 'Solde disponible : 2500.00 MGA',
          logo: 'assets/images/institutions/banks/bni_madagascar.png',
        );

        await _selectDropdownItem(
          tester,
          0,
          'BRED Madagasikara Banque Populaire',
        );
        expect(
          tester
              .widget<DropdownButtonFormField<int>>(
                find.byType(DropdownButtonFormField<int>),
              )
              .initialValue,
          1,
        );
        expect(
          find.descendant(
            of: find.byType(DropdownButtonFormField<int>),
            matching: find.text('BRED Madagasikara Banque Populaire'),
          ),
          findsOneWidget,
        );
        await tester.enterText(find.byType(TextField).at(0), 'Aina Rakoto');
        await tester.enterText(find.byType(TextField).at(1), 'DEST-9001');
        expect(find.textContaining('non vérifié'), findsOneWidget);

        await tester.ensureVisible(find.text('Vérifier le destinataire'));
        await tester.tap(find.text('Vérifier le destinataire'));
        await tester.pumpAndSettle();

        expect(find.text('Destinataire vérifié.'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(ListTile).last,
            matching: find.text('Aina Rakoto'),
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('BRED Madagasikara Banque Populaire • checking'),
          findsOneWidget,
        );
        expect(
          tester
              .widget<TextField>(find.byType(TextField).at(0))
              .controller!
              .text,
          'Aina Rakoto',
        );
        expect(
          tester
              .widget<TextField>(find.byType(TextField).at(1))
              .controller!
              .text,
          'DEST-9001',
        );
        expect(api.destinationQueries.single, {
          'institution': 1,
          'account_number': 'DEST-9001',
          'recipient_name': 'Aina Rakoto',
        });

        final refresh = find.byKey(const ValueKey('refresh-transfer-data'));
        await tester.ensureVisible(refresh);
        await tester.tap(refresh);
        await tester.pumpAndSettle();
        expect(api.accountRequests, 2);
        expect(api.institutionRequests, 2);
        expect(find.text('Destinataire vérifié.'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(DropdownButtonFormField<int>),
            matching: find.text('BRED Madagasikara Banque Populaire'),
          ),
          findsOneWidget,
        );
        _expectSourceAccount(
          tester,
          name: 'BNI Madagascar',
          number: '****2002',
          balance: 'Solde disponible : 2400.00 MGA',
          logo: 'assets/images/institutions/banks/bni_madagascar.png',
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets('source selection shows the chosen account and its balance', (
    tester,
  ) async {
    final api = _TransfersApiClient();
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();

    expect(api.accountRequests, 1);
    expect(api.institutionRequests, 1);
    await _selectSourceAccount(tester, 'BRED Madagasikara Banque Populaire');
    expect(find.text('****1001'), findsOneWidget);
    expect(find.text('Solde disponible : 1000.00 MGA'), findsOneWidget);

    await _selectSourceAccount(tester, 'BNI Madagascar');
    expect(find.text('****2002'), findsOneWidget);
    expect(find.text('Solde disponible : 2500.00 MGA'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('source selection fits phone, tablet, laptop, and large widths', (
    tester,
  ) async {
    final api = _TransfersApiClient();
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final width in [320.0, 390.0, 768.0, 1366.0, 1920.0]) {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(_app(api));
      await tester.pumpAndSettle();
      await _selectSourceAccount(tester, 'BRED Madagasikara Banque Populaire');

      expect(find.text('****1001'), findsOneWidget);
      expect(find.text('Solde disponible : 1000.00 MGA'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('simulated transfer refreshes the selected source balance', (
    tester,
  ) async {
    final api = _TransfersApiClient();
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    await _selectSourceAccount(tester, 'BRED Madagasikara Banque Populaire');

    await tester.enterText(find.byType(TextField).at(0), 'Aina Rakoto');
    await tester.enterText(find.byType(TextField).at(1), 'DEST-9001');
    await tester.enterText(find.byType(TextField).at(2), '100');
    await _selectDropdownItem(tester, 0, 'BNI Madagascar');
    await tester.ensureVisible(find.text('Vérifier le destinataire'));
    await tester.tap(find.text('Vérifier le destinataire'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Confirmer le virement simulé'));
    await tester.tap(find.text('Confirmer le virement simulé'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmer'));
    await tester.pumpAndSettle();
    expect(find.text('Reçu du virement simulé'), findsOneWidget);
    await tester.tap(find.text('Fermer'));
    await tester.pumpAndSettle();

    expect(api.transferPayload?['source_account'], 10);
    expect(api.transferPayload?['idempotency_key'], isNotEmpty);
    expect(api.accountRequests, 2);
    expect(find.text('****1001'), findsOneWidget);
    expect(find.text('Solde disponible : 900.00 MGA'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty accounts are clearly shown without a dropdown error', (
    tester,
  ) async {
    final api = _TransfersApiClient()..accounts.clear();

    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();

    expect(find.text('Aucun compte disponible'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('editing a verified destination invalidates confirmation only', (
    tester,
  ) async {
    final api = _TransfersApiClient();
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    await _selectDropdownItem(tester, 0, 'BRED Madagasikara Banque Populaire');
    await tester.enterText(find.byType(TextField).at(0), 'Aina Rakoto');
    await tester.enterText(find.byType(TextField).at(1), 'DEST-9001');
    await tester.ensureVisible(find.text('Vérifier le destinataire'));
    await tester.tap(find.text('Vérifier le destinataire'));
    await tester.pumpAndSettle();
    expect(find.text('Destinataire vérifié.'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(1), 'DEST-9002');
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('destination-verification-status')),
          )
          .data,
      contains('non vérifié'),
    );
    expect(find.text('****9001'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField).at(0)).controller!.text,
      'Aina Rakoto',
    );
    expect(
      tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
      'DEST-9002',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'refresh retains fields but invalidates a recipient if institution details changed',
    (tester) async {
      final api = _TransfersApiClient();
      tester.view.physicalSize = const Size(390, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_app(api));
      await tester.pumpAndSettle();
      await _selectSourceAccount(tester, 'BNI Madagascar');
      await _selectDropdownItem(
        tester,
        0,
        'BRED Madagasikara Banque Populaire',
      );
      await tester.enterText(find.byType(TextField).at(0), 'Aina Rakoto');
      await tester.enterText(find.byType(TextField).at(1), 'DEST-9001');
      await tester.ensureVisible(find.text('Vérifier le destinataire'));
      await tester.tap(find.text('Vérifier le destinataire'));
      await tester.pumpAndSettle();
      expect(find.text('Destinataire vérifié.'), findsOneWidget);

      api.institutions[0]['name'] = 'BRED Madagasikara (actualisé)';
      final refresh = find.byKey(const ValueKey('refresh-transfer-data'));
      await tester.ensureVisible(refresh);
      await tester.tap(refresh);
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Institution actualisée. Vérifiez à nouveau le destinataire.',
        ),
        findsOneWidget,
      );
      expect(find.text('****9001'), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField).at(0)).controller!.text,
        'Aina Rakoto',
      );
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        'DEST-9001',
      );
      expect(
        tester
            .widget<DropdownButtonFormField<int>>(
              find.byType(DropdownButtonFormField<int>),
            )
            .initialValue,
        1,
      );
      _expectSourceAccount(
        tester,
        name: 'BNI Madagascar',
        number: '****2002',
        balance: 'Solde disponible : 2400.00 MGA',
        logo: 'assets/images/institutions/banks/bni_madagascar.png',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('failed destination verification retains entered values', (
    tester,
  ) async {
    final api = _TransfersApiClient()..destinationLookupFails = true;
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    await _selectDropdownItem(tester, 0, 'BRED Madagasikara Banque Populaire');
    await tester.enterText(find.byType(TextField).at(0), 'Aina Rakoto');
    await tester.enterText(find.byType(TextField).at(1), 'UNKNOWN-9001');
    await tester.ensureVisible(find.text('Vérifier le destinataire'));
    await tester.tap(find.text('Vérifier le destinataire'));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('destination-verification-status')),
          )
          .data,
      contains('Vérification impossible'),
    );
    expect(
      tester.widget<TextField>(find.byType(TextField).at(0)).controller!.text,
      'Aina Rakoto',
    );
    expect(
      tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
      'UNKNOWN-9001',
    );
    expect(find.text('****9001'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

Widget _app(_TransfersApiClient api) => ProviderScope(
  overrides: [apiClientProvider.overrideWithValue(api)],
  child: const MaterialApp(home: Scaffold(body: TransfersPage())),
);

Future<void> _selectDropdownItem(
  WidgetTester tester,
  int fieldIndex,
  String itemText,
) async {
  await tester.ensureVisible(
    find.byType(DropdownButtonFormField<int>).at(fieldIndex),
  );
  await tester.tap(find.byType(DropdownButtonFormField<int>).at(fieldIndex));
  await tester.pumpAndSettle();
  await tester.tap(find.text(itemText).last);
  await tester.pumpAndSettle();
}

Future<void> _selectSourceAccount(
  WidgetTester tester,
  String accountName,
) async {
  await tester.tap(find.byKey(const ValueKey('source-account-selector')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(accountName).last);
  await tester.pumpAndSettle();
}

void _expectSourceAccount(
  WidgetTester tester, {
  required String name,
  required String number,
  required String balance,
  required String logo,
}) {
  final summary = find.byKey(const ValueKey('source-account-summary'));
  expect(summary, findsOneWidget);
  expect(
    find.descendant(of: summary, matching: find.text(name)),
    findsOneWidget,
  );
  expect(
    find.descendant(of: summary, matching: find.text(number)),
    findsOneWidget,
  );
  expect(
    find.descendant(of: summary, matching: find.text(balance)),
    findsOneWidget,
  );
  final institutionLogo = tester.widget<InstitutionLogo>(
    find.descendant(of: summary, matching: find.byType(InstitutionLogo)),
  );
  expect(InstitutionLogo.assetFor(institutionLogo.institution), logo);
}

class _TransfersApiClient extends ApiClient {
  final List<Map<String, dynamic>> accounts = [
    {
      'id': '10',
      'currency': 'MGA',
      'balance': '1000.00',
      'masked_account_number': '****1001',
      'institution_detail': {
        'id': 1,
        'name': 'BRED Madagasikara Banque Populaire',
        'short_name': 'BRED',
      },
    },
    {
      'id': 11,
      'currency': 'MGA',
      'balance': '2500.00',
      'masked_account_number': '****2002',
      'institution_detail': {
        'id': 2,
        'name': 'BNI Madagascar',
        'short_name': 'BNI',
      },
    },
  ];
  final List<Map<String, dynamic>> institutions = [
    {
      'id': '1',
      'name': 'BRED Madagasikara Banque Populaire',
      'short_name': 'BRED',
      'category': 'bank',
    },
    {
      'id': 2,
      'name': 'BNI Madagascar',
      'short_name': 'BNI',
      'category': 'bank',
    },
  ];
  int accountRequests = 0;
  int institutionRequests = 0;
  bool destinationLookupFails = false;
  final List<Map<String, dynamic>> destinationQueries = [];
  Map<String, dynamic>? transferPayload;

  Response _response(String path, Object? data, {int statusCode = 200}) =>
      Response(
        requestOptions: RequestOptions(path: path),
        statusCode: statusCode,
        data: data,
      );

  @override
  Future<Response> get(String path, {Map<String, dynamic>? query}) async {
    if (path == '/api/accounts/') {
      accountRequests += 1;
      if (accountRequests > 1) accounts[1]['balance'] = '2400.00';
      return _response(path, accounts);
    }
    if (path == '/api/institutions/') {
      institutionRequests += 1;
      return _response(path, institutions);
    }
    if (path == '/api/accounts/destinations/') {
      destinationQueries.add(Map<String, dynamic>.from(query ?? {}));
      if (destinationLookupFails) {
        throw DioException(
          requestOptions: RequestOptions(path: path),
          response: _response(path, {
            'detail': 'Compte destinataire introuvable.',
          }, statusCode: 404),
          type: DioExceptionType.badResponse,
        );
      }
      final destinationInstitutionId = int.parse(
        query?['institution']?.toString() ?? '',
      );
      final institution = institutions.firstWhere(
        (item) =>
            int.tryParse(item['id']?.toString() ?? '') ==
            destinationInstitutionId,
      );
      return _response(path, {
        'id': 99,
        'confirmed_name': 'Aina Rakoto',
        'institution': {
          'id': institution['id'],
          'name': institution['name'],
          'short_name': institution['short_name'],
        },
        'masked_account_number': '****9001',
        'account_type': 'checking',
      });
    }
    throw DioException(
      requestOptions: RequestOptions(path: path),
      response: _response(path, {'detail': 'Introuvable.'}, statusCode: 404),
      type: DioExceptionType.badResponse,
    );
  }

  @override
  Future<Response> post(String path, Map<String, dynamic> data) async {
    if (path == '/api/accounts/transfer/internal/') {
      transferPayload = Map<String, dynamic>.from(data);
      final selectedId = int.parse(data['source_account'].toString());
      final account = accounts.firstWhere(
        (item) => int.parse(item['id'].toString()) == selectedId,
      );
      final remaining =
          double.parse(account['balance'].toString()) -
          double.parse(data['amount'].toString());
      account['balance'] = remaining.toStringAsFixed(2);
      return _response(path, {
        'reference': 'TR-DEMO-001',
        'amount': data['amount'],
      }, statusCode: 201);
    }
    throw DioException(
      requestOptions: RequestOptions(path: path),
      response: _response(path, {'detail': 'Introuvable.'}, statusCode: 404),
      type: DioExceptionType.badResponse,
    );
  }
}
