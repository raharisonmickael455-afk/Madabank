import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../main.dart';
import 'dashboard_page.dart';
import '../institutions/institutions_page.dart';
import '../accounts/accounts_page.dart';
import '../transfers/transfers_page.dart';
import '../profile/profile_page.dart';
import '../notifications/notifications_page.dart';
import '../../shared/profile_avatar.dart';
import '../../shared/madagascar_image_carousel.dart';
import '../ai_assistant/ai_assistant_page.dart';
import '../beneficiaries/beneficiaries_page.dart';
import '../merchants/merchant_page.dart';
import '../qr/qr_payment_page.dart';
import '../transactions/transactions_page.dart';

class DashboardShell extends ConsumerStatefulWidget {
  const DashboardShell({super.key, required this.onLogout});
  final VoidCallback onLogout;

  @override
  ConsumerState<DashboardShell> createState() => _DashboardShellState();
}

class _DashboardShellState extends ConsumerState<DashboardShell> {
  int _index = 0;
  bool _railExpanded = true;
  final Map<int, Widget> _visitedPages = {};

  void _openPage(Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_loadProfile);
  }

  Future<void> _loadProfile() async {
    try {
      final response = await ref.read(apiClientProvider).get('/api/auth/me/');
      if (!mounted) return;
      ref
          .read(currentProfileProvider.notifier)
          .setProfile(Map<String, dynamic>.from(response.data));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentProfileProvider);
    final page = _visitedPages.putIfAbsent(
      _index,
      () => switch (_index) {
        0 => DashboardPage(
          onNavigate: (index) => setState(() => _index = index),
          onOpenTransactions: () => _openPage(const TransactionsPage()),
          onOpenBeneficiaries: () => _openPage(const BeneficiariesPage()),
          onOpenMerchant: () => _openPage(const MerchantPage()),
          onOpenQrPayment: () => _openPage(const QrPaymentPage()),
        ),
        1 => const InstitutionsPage(),
        2 => const AccountsPage(),
        3 => const TransfersPage(),
        4 => const ProfilePage(),
        _ => const DashboardPage(),
      },
    );
    return MadagascarImageBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          title: Row(
            children: [
              if (MediaQuery.sizeOf(context).width < 768) ...[
                const Icon(Icons.account_balance_rounded, size: 22),
                const SizedBox(width: 10),
              ],
              Flexible(
                child: Text(
                  'MadaBank',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'MadaBank AI',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const AIAssistantPage(),
                ),
              ),
              icon: const Icon(Icons.auto_awesome_outlined),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: () => setState(() => _index = 4),
                child: ProfileAvatar(
                  radius: 18,
                  avatarUrl: profile?['avatar']?.toString(),
                  name:
                      '${profile?['first_name'] ?? ''} ${profile?['last_name'] ?? ''}',
                ),
              ),
            ),
            IconButton(
              tooltip: 'Notifications',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const NotificationsPage(),
                ),
              ),
              icon: const Icon(Icons.notifications_none_outlined),
            ),
            PopupMenuButton<ThemeMode>(
              tooltip: 'Choisir le thème',
              initialValue: ref.watch(themeModeProvider),
              onSelected: ref.read(themeModeProvider.notifier).setMode,
              icon: const Icon(Icons.brightness_6_outlined),
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: ThemeMode.system,
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.settings_suggest_outlined),
                    title: Text('Selon le système'),
                  ),
                ),
                PopupMenuItem(
                  value: ThemeMode.light,
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.light_mode_outlined),
                    title: Text('Mode clair'),
                  ),
                ),
                PopupMenuItem(
                  value: ThemeMode.dark,
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.dark_mode_outlined),
                    title: Text('Mode sombre'),
                  ),
                ),
              ],
            ),
            IconButton(
              tooltip: 'Déconnexion',
              onPressed: () async {
                try {
                  await ref.read(apiClientProvider).logout();
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Session locale fermée ; le serveur n’a pas confirmé la révocation.',
                        ),
                      ),
                    );
                  }
                }
                if (context.mounted) widget.onLogout();
              },
              icon: const Icon(Icons.logout),
            ),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 768;
            final desktop = constraints.maxWidth >= 1280;
            Widget pageContent(double availableWidth) {
              final contentWidth = availableWidth > 1280
                  ? 1280.0
                  : availableWidth;
              return SafeArea(
                child: SizedBox(
                  width: availableWidth,
                  child: Center(
                    child: SizedBox(
                      width: contentWidth,
                      child: AnimatedSwitcher(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 350),
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position:
                                Tween<Offset>(
                                  begin: const Offset(0.025, 0),
                                  end: Offset.zero,
                                ).animate(
                                  CurvedAnimation(
                                    parent: animation,
                                    curve: Curves.easeOutCubic,
                                  ),
                                ),
                            child: child,
                          ),
                        ),
                        child: KeyedSubtree(
                          key: ValueKey('dashboard-$_index'),
                          child: page,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }

            if (!wide) return pageContent(constraints.maxWidth);
            return Row(
              children: [
                NavigationRail(
                  backgroundColor: Colors.transparent,
                  extended: desktop && _railExpanded,
                  minWidth: 80,
                  minExtendedWidth: 224,
                  labelType: desktop && _railExpanded
                      ? NavigationRailLabelType.none
                      : NavigationRailLabelType.selected,
                  selectedIndex: _index,
                  onDestinationSelected: (value) =>
                      setState(() => _index = value),
                  leading: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.account_balance_rounded,
                          color: Theme.of(context).colorScheme.primary,
                          size: 28,
                        ),
                        if (desktop) ...[
                          const SizedBox(height: 12),
                          IconButton(
                            tooltip: _railExpanded
                                ? 'Réduire le menu'
                                : 'Développer le menu',
                            onPressed: () =>
                                setState(() => _railExpanded = !_railExpanded),
                            icon: Icon(
                              _railExpanded
                                  ? Icons.keyboard_double_arrow_left
                                  : Icons.keyboard_double_arrow_right,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.dashboard_outlined),
                      selectedIcon: Icon(Icons.dashboard),
                      label: Text('Accueil'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.account_balance_outlined),
                      selectedIcon: Icon(Icons.account_balance),
                      label: Text('Institutions'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.wallet_outlined),
                      selectedIcon: Icon(Icons.wallet),
                      label: Text('Comptes'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.swap_horiz),
                      selectedIcon: Icon(Icons.swap_horiz),
                      label: Text('Virements'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.person_outline),
                      selectedIcon: Icon(Icons.person),
                      label: Text('Profil'),
                    ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, contentConstraints) =>
                        pageContent(contentConstraints.maxWidth),
                  ),
                ),
              ],
            );
          },
        ),
        bottomNavigationBar: MediaQuery.sizeOf(context).width >= 768
            ? null
            : NavigationBar(
                backgroundColor: Colors.transparent,
                labelBehavior: MediaQuery.sizeOf(context).width < 480
                    ? NavigationDestinationLabelBehavior.onlyShowSelected
                    : NavigationDestinationLabelBehavior.alwaysShow,
                selectedIndex: _index,
                onDestinationSelected: (value) =>
                    setState(() => _index = value),
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.dashboard_outlined),
                    label: 'Accueil',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.account_balance_outlined),
                    label: 'Institutions',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.wallet_outlined),
                    label: 'Comptes',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.swap_horiz),
                    label: 'Virements',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.person_outline),
                    label: 'Profil',
                  ),
                ],
              ),
      ),
    );
  }
}
