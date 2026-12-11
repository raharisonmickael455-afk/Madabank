import 'package:flutter/material.dart';

class InstitutionLogo extends StatelessWidget {
  const InstitutionLogo({super.key, required this.institution, this.size = 44});

  final Map<String, dynamic> institution;
  final double size;

  static const Map<String, String> _pathsByName = {
    'BNI Madagascar': 'assets/images/institutions/banks/bni_madagascar.png',
    'BRED Madagasikara Banque Populaire':
        'assets/images/institutions/banks/bred_madagasikara.png',
    'BRED Madagasikara':
        'assets/images/institutions/banks/bred_madagasikara.png',
    'BOA Madagascar': 'assets/images/institutions/banks/boa_madagascar.png',
    'BMOI': 'assets/images/institutions/banks/bmoi.png',
    'MCB Madagascar': 'assets/images/institutions/banks/mcb_madagascar.png',
    'SBM Madagascar': 'assets/images/institutions/banks/sbm_madagascar.png',
    'BGFIBank Madagascar':
        'assets/images/institutions/banks/bgfibank_madagascar.png',
    'AccesBanque Madagascar':
        'assets/images/institutions/banks/accesbanque_madagascar.png',
    'AccèsBanque Madagascar':
        'assets/images/institutions/banks/accesbanque_madagascar.png',
    'Baobab Banque Madagascar':
        'assets/images/institutions/banks/baobab_banque.png',
    'Baobab Bank Madagascar':
        'assets/images/institutions/banks/baobab_banque.png',
    'SIPEM Banque': 'assets/images/institutions/banks/sipem_banque.png',
    'SIPEM Bank': 'assets/images/institutions/banks/sipem_banque.png',
    'Banky First': 'assets/images/institutions/banks/banky_first.png',
    'AFG Bank Madagascar':
        'assets/images/institutions/banks/afg_bank_madagascar.png',
    'CECAM': 'assets/images/institutions/microfinance/cecam.png',
    'OTIV': 'assets/images/institutions/microfinance/otiv.png',
    'ACEP Madagascar':
        'assets/images/institutions/microfinance/acep_madagascar.png',
    'PAMF': 'assets/images/institutions/microfinance/pamf.png',
    'SMMEC': 'assets/images/institutions/microfinance/smmec.png',
    'Vahatra': 'assets/images/institutions/microfinance/vahatra.png',
    'Vola Mahasoa': 'assets/images/institutions/microfinance/vola_mahasoa.png',
    'MVola - Yas Madagascar':
        'assets/images/institutions/mobile_money/mvola_yas.png',
    'Orange Money - Orange Madagascar':
        'assets/images/institutions/mobile_money/orange_money.png',
    'Airtel Money - Airtel Madagascar':
        'assets/images/institutions/mobile_money/airtel_money.png',
  };

  static String? assetFor(Map<String, dynamic> institution) {
    final configured = institution['logo']?.toString();
    if (configured != null &&
        configured.startsWith('assets/images/institutions/')) {
      return configured;
    }
    return _pathsByName[institution['name']?.toString()];
  }

  @override
  Widget build(BuildContext context) {
    final name = institution['name']?.toString() ?? 'Institution';
    final shortName =
        institution['short_name']?.toString() ??
        name.split(' ').take(2).join(' ');
    final asset = assetFor(institution);
    final theme = Theme.of(context);
    final fallback = SizedBox.square(
      dimension: size,
      child: CircleAvatar(
        backgroundColor: theme.colorScheme.secondaryContainer,
        foregroundColor: theme.colorScheme.onSecondaryContainer,
        child: Text(
          shortName.isEmpty ? '?' : shortName.substring(0, 1).toUpperCase(),
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: size * 0.38),
        ),
      ),
    );
    if (asset == null) return fallback;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(size * 0.22),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        asset,
        fit: BoxFit.contain,
        alignment: Alignment.center,
        semanticLabel: name,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}
