import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:madabank_frontend/features/beneficiaries/beneficiaries_page.dart';
import 'package:madabank_frontend/features/merchants/merchant_page.dart';
import 'package:madabank_frontend/features/qr/qr_payment_page.dart';
import 'package:madabank_frontend/features/transactions/transactions_page.dart';
import 'package:madabank_frontend/main.dart';
import 'package:madabank_frontend/services/api_client.dart';

void main() {
  testWidgets('Transaction history searches, paginates, and opens detail', (
    tester,
  ) async {
    final api = _FeatureApiClient();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: const MaterialApp(home: TransactionsPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('TX-DEMO-001'), findsOneWidget);
    await tester.tap(find.byTooltip('Page suivante'));
    await tester.pumpAndSettle();
    expect(api.lastTransactionPage, 2);

    await tester.enterText(find.byType(TextField).first, 'TX-DEMO-002');
    await tester.tap(find.byTooltip('Lancer la recherche'));
    await tester.pumpAndSettle();
    expect(api.lastTransactionSearch, 'TX-DEMO-002');

    await tester.tap(find.byType(ListTile).last);
    await tester.pumpAndSettle();
    expect(find.text('Détail de la transaction'), findsOneWidget);
    expect(find.text('Opération simulée DEMO'), findsOneWidget);
    expect(find.text('Référence'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Beneficiaries can be added and deleted with confirmation', (
    tester,
  ) async {
    final api = _FeatureApiClient();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: const MaterialApp(home: BeneficiariesPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).first, 'Aina Rakoto');
    await tester.enterText(find.byType(TextFormField).last, '12345678');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(find.text('Aina Rakoto'), findsOneWidget);
    expect(api.beneficiaries, hasLength(1));

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer').last);
    await tester.pumpAndSettle();
    expect(find.text('Supprimer ce bénéficiaire ?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Supprimer').last);
    await tester.pumpAndSettle();
    expect(api.beneficiaries, isEmpty);
    expect(find.text('Aina Rakoto'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Merchant profile presents its generated QR and DEMO status', (
    tester,
  ) async {
    final api = _FeatureApiClient();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: const MaterialApp(home: MerchantPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mada Shop'), findsOneWidget);
    expect(find.text('Actif'), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('MB-MERCHANT-001'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Paiements récents'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Paiements récents'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'QR payment requires a resolved merchant and records DEMO receipt',
    (tester) async {
      final api = _FeatureApiClient();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(api)],
          child: const MaterialApp(home: QrPaymentPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Code QR marchand'), findsOneWidget);
      expect(find.text('Vérifier et confirmer le paiement DEMO'), findsNothing);
      await tester.enterText(find.byType(TextField).first, 'MB-MERCHANT-001');
      await tester.tap(find.byTooltip('Vérifier le marchand'));
      await tester.pumpAndSettle();
      expect(find.text('Mada Shop'), findsOneWidget);
      expect(
        find.text('Vérifier et confirmer le paiement DEMO'),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextField).last, '125,50');
      await tester.scrollUntilVisible(
        find.text('Vérifier et confirmer le paiement DEMO'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(
        find.text('Vérifier et confirmer le paiement DEMO'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vérifier et confirmer le paiement DEMO'));
      await tester.pumpAndSettle();
      expect(find.text('Confirmer le paiement QR DEMO'), findsOneWidget);
      await tester.tap(find.text('Confirmer le paiement'));
      await tester.pumpAndSettle();

      expect(api.paymentPayload?['amount'], '125.50');
      expect(api.paymentPayload?['qr_code'], 'MB-MERCHANT-001');
      expect(find.text('Paiement simulé enregistré'), findsOneWidget);
      expect(find.textContaining('n’a été effectué'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

class _FeatureApiClient extends ApiClient {
  final List<Map<String, dynamic>> beneficiaries = [];
  final List<Map<String, dynamic>> institutions = [
    {'id': 1, 'name': 'MadaBank', 'is_active': true, 'category': 'bank'},
  ];
  Map<String, dynamic> merchant = {
    'id': 4,
    'business_name': 'Mada Shop',
    'phone': '+261 34 00 000 00',
    'registration_number': 'REG-1',
    'address': 'Antananarivo',
    'is_active': true,
    'qr_code': 'MB-MERCHANT-001',
  };
  Map<String, dynamic>? paymentPayload;
  int lastTransactionPage = 1;
  String? lastTransactionSearch;

  Map<String, dynamic> _transaction(int id) => {
    'id': id,
    'kind': 'qr_payment',
    'status': 'completed',
    'amount': '125.50',
    'fee': '0.00',
    'currency': 'MGA',
    'reference': 'TX-DEMO-00$id',
    'recipient_name': 'Mada Shop',
    'note': 'Paiement simulé',
    'created_at': '2026-11-30T10:00:00Z',
    'direction': 'sent',
    'source_institution': 'MadaBank',
    'source_account': '******2222',
    'destination_institution': null,
    'destination_account': null,
    'simulation_only': true,
  };

  Response _dioResponse(String path, Object? data, {int statusCode = 200}) =>
      Response(
        requestOptions: RequestOptions(path: path),
        statusCode: statusCode,
        data: data,
      );

  DioException _notFound(String path) => DioException(
    requestOptions: RequestOptions(path: path),
    response: _dioResponse(path, {'detail': 'Introuvable.'}, statusCode: 404),
    type: DioExceptionType.badResponse,
  );

  @override
  Future<Response> get(String path, {Map<String, dynamic>? query}) async {
    if (path == '/api/transactions/') {
      lastTransactionPage = int.tryParse(query?['page']?.toString() ?? '') ?? 1;
      lastTransactionSearch = query?['search']?.toString();
      return _dioResponse(path, {
        'count': 21,
        'next': lastTransactionPage == 1 ? 'next-page' : null,
        'previous': lastTransactionPage > 1 ? 'previous-page' : null,
        'results': [_transaction(lastTransactionPage)],
      });
    }
    if (path.startsWith('/api/transactions/')) {
      return _dioResponse(path, _transaction(2));
    }
    if (path == '/api/beneficiaries/') {
      return _dioResponse(path, beneficiaries);
    }
    if (path == '/api/institutions/') {
      return _dioResponse(path, institutions);
    }
    if (path == '/api/merchants/dashboard/') {
      return _dioResponse(path, {
        'merchant': merchant,
        'payment_count': 1,
        'total_received': '125.50',
        'recent_payments': [
          {
            'id': 1,
            'amount': '125.50',
            'reference': 'QR-DEMO-001',
            'status': 'completed',
            'created_at': '2026-11-30T10:00:00Z',
          },
        ],
      });
    }
    if (path == '/api/merchants/') return _dioResponse(path, merchant);
    if (path == '/api/accounts/') {
      return _dioResponse(path, [
        {
          'id': 2,
          'currency': 'MGA',
          'balance': '1000.00',
          'masked_account_number': '****2222',
          'institution_detail': {'id': 1, 'name': 'MadaBank'},
        },
      ]);
    }
    if (path == '/api/qr/resolve/MB-MERCHANT-001/') {
      return _dioResponse(path, {
        'qr_code': 'MB-MERCHANT-001',
        'merchant_name': 'Mada Shop',
      });
    }
    throw _notFound(path);
  }

  @override
  Future<Response> post(String path, Map<String, dynamic> data) async {
    if (path == '/api/beneficiaries/') {
      final item = {
        ...data,
        'id': 1,
        'institution_name': 'MadaBank',
        'created_at': '2026-11-30T10:00:00Z',
        'updated_at': '2026-11-30T10:00:00Z',
      };
      beneficiaries.add(item);
      return _dioResponse(path, item, statusCode: 201);
    }
    if (path == '/api/merchants/') {
      merchant = {
        ...merchant,
        ...data,
        'qr_code': 'MB-MERCHANT-001',
        'is_active': true,
      };
      return _dioResponse(path, merchant, statusCode: 201);
    }
    if (path == '/api/qr/pay/') {
      paymentPayload = Map<String, dynamic>.from(data);
      return _dioResponse(path, {
        'detail': 'Paiement simulé.',
        'reference': 'QR-DEMO-001',
      }, statusCode: 201);
    }
    throw _notFound(path);
  }

  @override
  Future<Response> patch(String path, Map<String, dynamic> data) async {
    final beneficiaryMatch = RegExp(r'^/api/beneficiaries/(\d+)/$')
        .firstMatch(path);
    if (beneficiaryMatch != null) {
      final index = beneficiaries.indexWhere(
        (item) => item['id'] == int.parse(beneficiaryMatch.group(1)!),
      );
      if (index < 0) throw _notFound(path);
      beneficiaries[index] = {...beneficiaries[index], ...data};
      return _dioResponse(path, beneficiaries[index]);
    }
    if (path == '/api/merchants/') {
      merchant = {...merchant, ...data};
      return _dioResponse(path, merchant);
    }
    throw _notFound(path);
  }

  @override
  Future<Response> delete(String path) async {
    final match = RegExp(r'^/api/beneficiaries/(\d+)/$').firstMatch(path);
    if (match != null) {
      beneficiaries.removeWhere(
        (item) => item['id'] == int.parse(match.group(1)!),
      );
      return _dioResponse(path, {'detail': 'Bénéficiaire supprimé.'});
    }
    throw _notFound(path);
  }
}
