import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../main.dart';
import '../../shared/demo_notice.dart';
import '../../shared/profile_avatar.dart';

class DashboardPage extends ConsumerStatefulWidget {
  const DashboardPage({
    super.key,
    this.onNavigate,
    this.onOpenTransactions,
    this.onOpenBeneficiaries,
    this.onOpenMerchant,
    this.onOpenQrPayment,
  });

  final ValueChanged<int>? onNavigate;
  final VoidCallback? onOpenTransactions;
  final VoidCallback? onOpenBeneficiaries;
  final VoidCallback? onOpenMerchant;
  final VoidCallback? onOpenQrPayment;

  @override
  ConsumerState<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends ConsumerState<DashboardPage> {
  Map<String, dynamic>? data;
  String? error;
  String _period = '7d';
  bool _hideBalances = false;

  static const _periods = {
    '7d': '7 jours',
    '30d': '30 jours',
    '3m': '3 mois',
    'year': 'Année',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => error = null);
    try {
      final response = await ref
          .read(apiClientProvider)
          .get('/api/accounts/dashboard/', query: {'period': _period});
      if (!mounted) return;
      setState(() => data = _asMap(response.data));
    } catch (_) {
      if (!mounted) return;
      setState(() => error = 'Impossible de charger le tableau de bord.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentProfileProvider);
    if (data == null && error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_off_outlined,
                size: 36,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: 12),
              Text(error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh),
                label: const Text('Réessayer'),
              ),
            ],
          ),
        ),
      );
    }
    if (data == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wallet = _asMap(data!['demo_wallet']);
    final stats = _asMap(data!['statistics']);
    final balances = _asList(data!['balances_by_currency']);
    final recent = _asList(data!['recent_transactions']);
    final activity = _asList(data!['activity']);
    final firstName = (data!['first_name'] as String? ?? '').trim();
    final date = DateTime.now();

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      firstName.isEmpty ? 'Bonjour' : 'Bonjour, $firstName',
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_weekday(date.weekday)} ${date.day} ${_month(date.month)} ${date.year}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Tooltip(
                message: _hideBalances
                    ? 'Afficher les soldes'
                    : 'Masquer les soldes',
                child: IconButton.filledTonal(
                  onPressed: () =>
                      setState(() => _hideBalances = !_hideBalances),
                  icon: Icon(
                    _hideBalances ? Icons.visibility_off : Icons.visibility,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ProfileAvatar(
                radius: 24,
                avatarUrl: profile?['avatar']?.toString(),
                name:
                    '${profile?['first_name'] ?? firstName} ${profile?['last_name'] ?? ''}',
              ),
            ],
          ),
          const SizedBox(height: 18),
          const DemoNotice(),
          const SizedBox(height: 18),
          _BalanceCard(
            balance: data!['demo_total_mga'],
            walletBalance: wallet['balance'],
            accountCount: data!['account_count'] ?? 0,
            updatedAt: data!['last_updated'],
            hidden: _hideBalances,
          ),
          const SizedBox(height: 22),
          _sectionTitle(context, 'Raccourcis'),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _QuickAction(
                icon: Icons.swap_horiz_rounded,
                label: 'Faire un virement',
                onTap: () => widget.onNavigate?.call(3),
              ),
              _QuickAction(
                icon: Icons.account_balance_outlined,
                label: 'Associer une institution',
                onTap: () => widget.onNavigate?.call(1),
              ),
              _QuickAction(
                icon: Icons.wallet_outlined,
                label: 'Voir mes comptes',
                onTap: () => widget.onNavigate?.call(2),
              ),
              _QuickAction(
                icon: Icons.receipt_long_outlined,
                label: 'Historique',
                onTap: () => widget.onOpenTransactions?.call(),
              ),
              _QuickAction(
                icon: Icons.people_outline,
                label: 'Bénéficiaires',
                onTap: () => widget.onOpenBeneficiaries?.call(),
              ),
              _QuickAction(
                icon: Icons.storefront_outlined,
                label: 'Espace marchand',
                onTap: () => widget.onOpenMerchant?.call(),
              ),
              _QuickAction(
                icon: Icons.qr_code_2,
                label: 'Paiement QR DEMO',
                onTap: () => widget.onOpenQrPayment?.call(),
              ),
            ],
          ),
          const SizedBox(height: 24),
          _sectionTitle(context, 'Activité financière'),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 1000
                  ? 4
                  : constraints.maxWidth >= 600
                  ? 4
                  : 2;
              final ratio = constraints.maxWidth < 360 ? 1.28 : 1.55;
              return GridView.count(
                crossAxisCount: columns,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: ratio,
                children: [
                  _StatCard(
                    label: 'Entrées',
                    value: _hideBalances
                        ? '••••••'
                        : '${_formatAmount(stats['incoming_total'])} Ar',
                    icon: Icons.south_west_rounded,
                    accent: const Color(0xFF2D9B78),
                  ),
                  _StatCard(
                    label: 'Sorties',
                    value: _hideBalances
                        ? '••••••'
                        : '${_formatAmount(stats['outgoing_total'])} Ar',
                    icon: Icons.north_east_rounded,
                    accent: const Color(0xFFC17A3A),
                  ),
                  _StatCard(
                    label: 'Opérations',
                    value: '${stats['transaction_count'] ?? 0}',
                    icon: Icons.receipt_long_outlined,
                    accent: scheme.primary,
                  ),
                  _StatCard(
                    label: 'Institutions',
                    value: '${stats['institution_count'] ?? 0}',
                    icon: Icons.account_balance_outlined,
                    accent: const Color(0xFF8269B4),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 22),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Entrées et sorties',
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: _period,
                          borderRadius: BorderRadius.circular(12),
                          items: _periods.entries
                              .map(
                                (entry) => DropdownMenuItem(
                                  value: entry.key,
                                  child: Text(entry.value),
                                ),
                              )
                              .toList(),
                          onChanged: (value) {
                            if (value == null || value == _period) return;
                            setState(() => _period = value);
                            _load();
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Opérations enregistrées • ${_periods[_period]}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (activity.isEmpty)
                    const SizedBox(
                      height: 150,
                      child: Center(
                        child: Text('Aucune activité sur la période'),
                      ),
                    )
                  else
                    _ActivityChart(points: activity, hidden: _hideBalances),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 18,
                    runSpacing: 8,
                    children: [
                      _ChartLegend(color: scheme.primary, label: 'Entrées'),
                      const _ChartLegend(
                        color: Color(0xFFE0A45D),
                        label: 'Sorties',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(child: _sectionTitle(context, 'Soldes par devise')),
              TextButton(
                onPressed: () => widget.onNavigate?.call(2),
                child: const Text('Tous les comptes'),
              ),
            ],
          ),
          if (balances.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(18),
                child: Text('Aucun compte associé pour le moment.'),
              ),
            )
          else
            ...balances.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _CurrencyBalance(
                  currency: item['currency']?.toString() ?? 'MGA',
                  amount: item['total'],
                  hidden: _hideBalances,
                ),
              ),
            ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: _sectionTitle(context, 'Activité récente')),
              TextButton(
                onPressed: widget.onOpenTransactions,
                child: const Text('Tout voir'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (recent.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(18),
                child: Text('Aucune transaction enregistrée.'),
              ),
            )
          else
            Card(
              child: Column(
                children: [
                  for (var index = 0; index < recent.length; index++) ...[
                    _TransactionTile(
                      item: recent[index],
                      hidden: _hideBalances,
                    ),
                    if (index != recent.length - 1)
                      const Divider(height: 1, indent: 64),
                  ],
                ],
              ),
            ),
          if (error != null) ...[
            const SizedBox(height: 12),
            Material(
              color: scheme.errorContainer,
              borderRadius: BorderRadius.circular(10),
              child: ListTile(
                leading: Icon(
                  Icons.error_outline,
                  color: scheme.onErrorContainer,
                ),
                title: Text(
                  error!,
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
                trailing: IconButton(
                  tooltip: 'Réessayer',
                  onPressed: _load,
                  icon: Icon(Icons.refresh, color: scheme.onErrorContainer),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

Widget _sectionTitle(BuildContext context, String title) =>
    Text(title, style: Theme.of(context).textTheme.titleLarge);

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({
    required this.balance,
    required this.walletBalance,
    required this.accountCount,
    required this.updatedAt,
    required this.hidden,
  });

  final Object? balance;
  final Object? walletBalance;
  final Object? accountCount;
  final Object? updatedAt;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final date = DateTime.tryParse(updatedAt?.toString() ?? '');
    final content = Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Icon(Icons.account_balance_wallet_outlined, size: 19),
              const Text('Solde total fictif'),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text(
                  'DEMO',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            hidden ? '•••••••• Ar' : '${_formatAmount(balance)} Ar',
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Portefeuille : ${hidden ? '••••••' : _formatAmount(walletBalance)} Ar  •  $accountCount comptes associés',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.8)),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Icon(
                Icons.update_rounded,
                size: 15,
                color: Colors.white.withValues(alpha: 0.76),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  date == null
                      ? 'Actualisé à l’instant'
                      : 'Actualisé à ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.76),
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.primary, const Color(0xFF12364D)],
        ),
      ),
      child: DefaultTextStyle(
        style: const TextStyle(color: Colors.white),
        child: IconTheme(
          data: const IconThemeData(color: Colors.white),
          child: content,
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ActionChip(
    avatar: Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
    label: Text(label),
    onPressed: onTap,
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 7),
    side: BorderSide(color: Theme.of(context).dividerColor),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
  );
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: accent),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChartLegend extends StatelessWidget {
  const _ChartLegend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 7),
      Text(label, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

class _ActivityChart extends StatelessWidget {
  const _ActivityChart({required this.points, required this.hidden});

  final List<Map<String, dynamic>> points;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final first = DateTime.tryParse(points.first['date']?.toString() ?? '');
    final last = DateTime.tryParse(points.last['date']?.toString() ?? '');
    return Column(
      children: [
        SizedBox(
          height: 168,
          width: double.infinity,
          child: CustomPaint(
            painter: _ActivityPainter(
              points: points,
              incomingColor: Theme.of(context).colorScheme.primary,
              outgoingColor: const Color(0xFFE0A45D),
              gridColor: Theme.of(context).dividerColor,
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              _shortDate(first),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            Text(
              _shortDate(last),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        if (hidden)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Montants masqués',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

class _ActivityPainter extends CustomPainter {
  const _ActivityPainter({
    required this.points,
    required this.incomingColor,
    required this.outgoingColor,
    required this.gridColor,
  });

  final List<Map<String, dynamic>> points;
  final Color incomingColor;
  final Color outgoingColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 6.0;
    final chartSize = Size(size.width - inset * 2, size.height - inset * 2);
    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    for (var line = 0; line < 4; line++) {
      final y = inset + chartSize.height * line / 3;
      canvas.drawLine(
        Offset(inset, y),
        Offset(size.width - inset, y),
        gridPaint,
      );
    }

    final incoming = points
        .map(
          (point) => double.tryParse(point['incoming']?.toString() ?? '') ?? 0,
        )
        .toList();
    final outgoing = points
        .map(
          (point) => double.tryParse(point['outgoing']?.toString() ?? '') ?? 0,
        )
        .toList();
    final maximum = math.max(
      1.0,
      [...incoming, ...outgoing].fold<double>(0, math.max),
    );
    Offset pointAt(int index, double value) {
      final x = points.length < 2
          ? size.width / 2
          : inset + chartSize.width * index / (points.length - 1);
      final y = inset + chartSize.height * (1 - value / maximum);
      return Offset(x, y);
    }

    void drawSeries(List<double> values, Color color) {
      if (values.isEmpty) return;
      final path = Path()
        ..moveTo(pointAt(0, values.first).dx, pointAt(0, values.first).dy);
      for (var i = 1; i < values.length; i++) {
        path.lineTo(pointAt(i, values[i]).dx, pointAt(i, values[i]).dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke,
      );
      if (values.length == 1) {
        canvas.drawCircle(
          pointAt(0, values.first),
          3.5,
          Paint()..color = color,
        );
      }
    }

    drawSeries(incoming, incomingColor);
    drawSeries(outgoing, outgoingColor);
  }

  @override
  bool shouldRepaint(covariant _ActivityPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.incomingColor != incomingColor ||
      oldDelegate.outgoingColor != outgoingColor ||
      oldDelegate.gridColor != gridColor;
}

class _CurrencyBalance extends StatelessWidget {
  const _CurrencyBalance({
    required this.currency,
    required this.amount,
    required this.hidden,
  });

  final String currency;
  final Object? amount;
  final bool hidden;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: CircleAvatar(
        backgroundColor: Theme.of(context).colorScheme.primary
            .withValues(alpha: 0.12),
        child: Icon(
          Icons.payments_outlined,
          color: Theme.of(context).colorScheme.primary,
          size: 20,
        ),
      ),
      title: Text(currency),
      trailing: Text(
        hidden ? '•••••• $currency' : '${_formatAmount(amount)} $currency',
        style: Theme.of(context).textTheme.titleSmall,
      ),
    ),
  );
}

class _TransactionTile extends StatelessWidget {
  const _TransactionTile({required this.item, required this.hidden});

  final Map<String, dynamic> item;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final direction = item['direction']?.toString() ?? 'opération';
    final incoming = direction == 'entrant';
    final outgoing = direction == 'sortant';
    final both = direction == 'entrant et sortant';
    final iconColor = incoming ? const Color(0xFF2D9B78) : scheme.primary;
    final createdAt = DateTime.tryParse(item['created_at']?.toString() ?? '');
    final amount = _formatAmount(item['amount']);
    final currency = item['currency']?.toString() ?? 'MGA';
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      leading: CircleAvatar(
        backgroundColor: iconColor.withValues(alpha: 0.12),
        foregroundColor: iconColor,
        child: Icon(
          both
              ? Icons.swap_horiz_rounded
              : incoming
              ? Icons.south_west_rounded
              : Icons.north_east_rounded,
          size: 19,
        ),
      ),
      title: Text(
        _kindLabel(item['kind']?.toString() ?? ''),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          item['institution']?.toString() ?? 'MadaBank',
          item['reference']?.toString() ?? '',
          if (createdAt != null)
            '${createdAt.day.toString().padLeft(2, '0')}/${createdAt.month.toString().padLeft(2, '0')}',
        ].where((part) => part.isNotEmpty).join(' • '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 130),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                hidden
                    ? '••••••'
                    : '${incoming
                          ? '+'
                          : outgoing
                          ? '-'
                          : ''}$amount $currency',
                style: Theme.of(context).textTheme.labelLarge
                    ?.copyWith(color: iconColor),
              ),
            ),
            Text(
              item['status']?.toString() ?? '',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

Map<String, dynamic> _asMap(Object? value) {
  if (value is! Map) return <String, dynamic>{};
  return value.map((key, value) => MapEntry(key.toString(), value));
}

List<Map<String, dynamic>> _asList(Object? value) {
  if (value is! Iterable) return <Map<String, dynamic>>[];
  return value.map(_asMap).toList();
}

String _formatAmount(Object? value) {
  final amount = double.tryParse(value?.toString() ?? '');
  if (amount == null || !amount.isFinite) return '0';
  final fixed = amount.abs().toStringAsFixed(2).split('.');
  final grouped = fixed.first.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ' ',
  );
  final decimals = fixed.last == '00' ? '' : ',${fixed.last}';
  return '${amount < 0 ? '-' : ''}$grouped$decimals';
}

String _weekday(int weekday) => const [
  'lundi',
  'mardi',
  'mercredi',
  'jeudi',
  'vendredi',
  'samedi',
  'dimanche',
][weekday - 1];

String _month(int month) => const [
  'janvier',
  'février',
  'mars',
  'avril',
  'mai',
  'juin',
  'juillet',
  'août',
  'septembre',
  'octobre',
  'novembre',
  'décembre',
][month - 1];

String _shortDate(DateTime? date) {
  if (date == null) return '';
  return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}';
}

String _kindLabel(String kind) => switch (kind) {
  'internal' => 'Virement interne',
  'external' => 'Virement externe simulé',
  'qr_payment' => 'Paiement QR simulé',
  'reward' => 'Récompense fidélité',
  'initial' => 'Solde initial',
  'demo_credit' => 'Bonus de démonstration',
  _ => kind.isEmpty ? 'Opération' : kind,
};
