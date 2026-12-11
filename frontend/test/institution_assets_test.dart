import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:madabank_frontend/shared/institution_logo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const expectedCategories = <String, String>{
    'bni_madagascar': 'banks',
    'bred_madagasikara': 'banks',
    'boa_madagascar': 'banks',
    'bmoi': 'banks',
    'mcb_madagascar': 'banks',
    'sbm_madagascar': 'banks',
    'bgfibank_madagascar': 'banks',
    'accesbanque_madagascar': 'banks',
    'baobab_banque': 'banks',
    'sipem_banque': 'banks',
    'banky_first': 'banks',
    'afg_bank_madagascar': 'banks',
    'cecam': 'microfinance',
    'otiv': 'microfinance',
    'acep_madagascar': 'microfinance',
    'pamf': 'microfinance',
    'smmec': 'microfinance',
    'vahatra': 'microfinance',
    'vola_mahasoa': 'microfinance',
    'mvola_yas': 'mobile_money',
    'orange_money': 'mobile_money',
    'airtel_money': 'mobile_money',
  };

  test(
    'manifest contains the 22 expected institutions and categories',
    () async {
      final raw = await rootBundle.loadString(
        'assets/images/institutions/manifest.json',
      );
      final manifest = jsonDecode(raw) as Map<String, dynamic>;
      expect(manifest.keys.toSet(), expectedCategories.keys.toSet());
      for (final entry in expectedCategories.entries) {
        final metadata = manifest[entry.key] as Map<String, dynamic>;
        expect(metadata['category'], entry.value);
        expect(metadata['verification_status'], 'FALLBACK');
      }
      expect(raw, isNot(contains('BFV')));
    },
  );

  test(
    'all 22 institution resources are decodable images in the bundle',
    () async {
      final raw = await rootBundle.loadString(
        'assets/images/institutions/manifest.json',
      );
      final manifest = jsonDecode(raw) as Map<String, dynamic>;
      for (final entry in manifest.entries) {
        final metadata = entry.value as Map<String, dynamic>;
        expect(metadata['id'], entry.key);
        expect(metadata['verification_status'], 'FALLBACK');
        final path = metadata['logo'] as String;
        expect(path, endsWith('.png'));
        final data = await rootBundle.load(path);
        expect(data.lengthInBytes, greaterThan(100));
        final codec = await ui.instantiateImageCodec(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
        final frame = await codec.getNextFrame();
        expect(frame.image.width, greaterThan(0));
        expect(frame.image.height, greaterThan(0));
        if (entry.key == 'mvola_yas') {
          expect(
            frame.image.width / frame.image.height,
            closeTo(2998 / 1398, 0.01),
          );
        }
        frame.image.dispose();
        codec.dispose();
      }
    },
  );

  test('BRED is mapped and the obsolete BFV identity has no image mapping', () {
    expect(
      InstitutionLogo.assetFor({'name': 'BRED Madagasikara Banque Populaire'}),
      'assets/images/institutions/banks/bred_madagasikara.png',
    );
    expect(InstitutionLogo.assetFor({'name': 'BFV Madagascar'}), isNull);
  });

  testWidgets('logos stay inside their bounds across screen sizes and themes', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    for (final width in [320.0, 390.0, 768.0, 1366.0, 1920.0]) {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      for (final themeMode in [ThemeMode.light, ThemeMode.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.light(),
            darkTheme: ThemeData.dark(),
            themeMode: themeMode,
            home: const Scaffold(
              body: Center(
                child: InstitutionLogo(
                  institution: {'name': 'MVola - Yas Madagascar'},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byType(Image)), const Size(44, 44));
      }
    }

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        darkTheme: ThemeData.dark(),
        themeMode: ThemeMode.system,
        home: const Scaffold(
          body: Center(
            child: InstitutionLogo(
              institution: {'name': 'MVola - Yas Madagascar'},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
