import 'package:flutter/material.dart';

class DemoNotice extends StatelessWidget {
  const DemoNotice({super.key});

  static const message =
      'ENVIRONNEMENT DE DÉMONSTRATION — SOLDES FICTIFS SANS VALEUR MONÉTAIRE RÉELLE. Aucun retrait ni conversion réelle n’est possible.';

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: colors.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, color: colors.onTertiaryContainer),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onTertiaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
