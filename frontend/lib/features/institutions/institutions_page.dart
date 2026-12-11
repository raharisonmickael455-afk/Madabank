import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'dart:async';

import '../../main.dart';
import '../../shared/demo_notice.dart';
import '../../shared/institution_logo.dart';

class InstitutionsPage extends ConsumerStatefulWidget {
  const InstitutionsPage({super.key});

  @override
  ConsumerState<InstitutionsPage> createState() => _InstitutionsPageState();
}

class _InstitutionsPageState extends ConsumerState<InstitutionsPage> {
  String category = 'bank';
  String search = '';
  List<dynamic> institutions = [];
  bool loading = true;
  String? error;
  Timer? _searchTimer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => loading = true);
    try {
      final response = await ref
          .read(apiClientProvider)
          .get(
            '/api/institutions/',
            query: {
              'category': category,
              if (search.isNotEmpty) 'search': search,
            },
          );
      setState(() {
        institutions = response.data;
        loading = false;
        error = null;
      });
    } on DioException catch (exception) {
      if (!mounted) return;
      setState(() {
        loading = false;
        error = exception.response?.data is Map
            ? exception.response?.data['detail']?.toString()
            : null;
        error ??= 'Impossible de charger les institutions.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        loading = false;
        error = 'Impossible de charger les institutions.';
      });
    }
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    super.dispose();
  }

  Future<void> _associate(Map<String, dynamic> institution) async {
    final holder = TextEditingController();
    final identifier = TextEditingController();
    final balance = TextEditingController(text: '100000');
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Associer ${institution['name']}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const DemoNotice(),
              InstitutionLogo(institution: institution, size: 72),
              const SizedBox(height: 10),
              const SizedBox(height: 10),
              TextField(
                controller: holder,
                decoration: const InputDecoration(
                  labelText: 'Nom du titulaire',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: identifier,
                decoration: const InputDecoration(
                  labelText: 'Numéro / identifiant fictif',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: balance,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Solde initial simulé',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Associer'),
          ),
        ],
      ),
    );
    if (result != true) return;
    try {
      final api = ref.read(apiClientProvider);
      final payload = <String, dynamic>{
        'institution': institution['id'],
        'holder_name': holder.text,
        'account_number': identifier.text,
        'initial_balance': balance.text,
        'account_type': category == 'mobile_money' ? 'wallet' : 'checking',
        'currency': 'MGA',
      };
      try {
        await api.post('/api/institutions/link/', payload);
      } on DioException catch (error) {
        if (error.response?.statusCode != 409) rethrow;
        if (!mounted) return;
        final replace = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Remplacer l’institution associée ?'),
            content: Text(
              '${error.response?.data['existing_institution'] ?? 'L’institution actuelle'} sera dissociée. '
              'Son historique sera conservé. Continuer ?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Annuler'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Remplacer'),
              ),
            ],
          ),
        );
        if (replace != true) return;
        await api.post('/api/institutions/link/', {
          ...payload,
          'replace_existing': true,
        });
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Compte associé avec succès')),
      );
      await _load();
    } on DioException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(
        SnackBar(
          content: Text(
            error.response?.data['detail']?.toString() ??
                'Association impossible',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Association impossible')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            void selectCategory(String value) {
              if (value == category) return;
              setState(() => category = value);
              _load();
            }

            if (constraints.maxWidth < 520) {
              return DropdownButtonFormField<String>(
                initialValue: category,
                decoration: const InputDecoration(labelText: 'Catégorie'),
                items: const [
                  DropdownMenuItem(value: 'bank', child: Text('Banques')),
                  DropdownMenuItem(
                    value: 'microfinance',
                    child: Text('Microfinances'),
                  ),
                  DropdownMenuItem(
                    value: 'mobile_money',
                    child: Text('Mobile Money'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) selectCategory(value);
                },
              );
            }

            return SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'bank', label: Text('Banques')),
                ButtonSegment(
                  value: 'microfinance',
                  label: Text('Microfinances'),
                ),
                ButtonSegment(
                  value: 'mobile_money',
                  label: Text('Mobile Money'),
                ),
              ],
              selected: {category},
              onSelectionChanged: (value) => selectCategory(value.first),
            );
          },
        ),
        const SizedBox(height: 12),
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Rechercher',
          ),
          onChanged: (value) {
            search = value;
            _searchTimer?.cancel();
            _searchTimer = Timer(const Duration(milliseconds: 400), _load);
          },
          onSubmitted: (_) => _load(),
        ),
        const SizedBox(height: 12),
        if (loading)
          const Center(child: CircularProgressIndicator())
        else if (error != null)
          Card(
            child: ListTile(
              leading: const Icon(Icons.cloud_off_outlined),
              title: Text(error!),
              trailing: IconButton(
                tooltip: 'Réessayer',
                onPressed: _load,
                icon: const Icon(Icons.refresh),
              ),
            ),
          )
        else
          ...institutions.map((item) {
            final institution = Map<String, dynamic>.from(item);
            return Card(
              child: ListTile(
                leading: InstitutionLogo(institution: institution),
                title: Text(institution['name']),
                subtitle: Text(institution['description'] ?? ''),
                trailing: FilledButton.tonal(
                  onPressed: () => _associate(institution),
                  child: const Text('Associer'),
                ),
              ),
            );
          }),
      ],
    );
  }
}
