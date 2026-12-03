import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/repair_list_item.dart';
import '../widgets/garage_logo.dart';
import '../providers/garage_provider.dart';
import '../utils/formatters.dart';
import '../utils/responsive.dart';
import 'car_detail_screen.dart';
import 'client_detail_screen.dart';
import 'clients_list_screen.dart';
import 'new_repair_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  Timer? _debounce;

  List<RepairListItem> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController
      ..removeListener(_onSearchChanged)
      ..dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), _load);
    setState(() {});
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final items = await context.read<GarageProvider>().repo.getRecentRepairs(
            query: _searchController.text,
            limit: 20,
          );
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _openNewRepair() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const NewRepairScreen()),
    );
    if (created == true && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            GarageLogo(size: 28),
            SizedBox(width: 8),
            Text('Гараж CRM'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Клиенты',
            icon: const Icon(Icons.people_outline, size: 28),
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ClientsListScreen()),
              );
              if (mounted) await _load();
            },
          ),
        ],
      ),
      body: Responsive.constrainContent(
        context: context,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                Responsive.pagePadding(context),
                8,
                Responsive.pagePadding(context),
                16,
              ),
              child: SearchBar(
                controller: _searchController,
                focusNode: _searchFocus,
                hintText: 'Госномер, имя или телефон',
                leading: const Icon(Icons.search, size: 28),
                trailing: [
                  if (_searchController.text.isNotEmpty)
                    IconButton(
                      tooltip: 'Очистить',
                      icon: const Icon(Icons.close, size: 24),
                      onPressed: () {
                        _searchController.clear();
                        _searchFocus.unfocus();
                      },
                    ),
                ],
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                ),
                elevation: const WidgetStatePropertyAll(0),
                backgroundColor:
                    WidgetStatePropertyAll(scheme.surfaceContainerHigh),
                onSubmitted: (_) => _load(),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                Responsive.pagePadding(context),
                0,
                Responsive.pagePadding(context),
                8,
              ),
              child: Text(
                _searchController.text.trim().isEmpty
                    ? 'Последние ремонты'
                    : 'Результаты поиска',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
            Expanded(child: _buildBody(scheme)),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.large(
        onPressed: _openNewRepair,
        tooltip: 'Новый ремонт',
        child: const Icon(Icons.add, size: 36),
      ),
    );
  }

  Widget _buildBody(ColorScheme scheme) {
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 48, color: scheme.error),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh),
                label: const Text('Повторить'),
              ),
            ],
          ),
        ),
      );
    }

    if (_items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.build_circle_outlined, size: 72, color: scheme.onSurfaceVariant),
              const SizedBox(height: 16),
              Text(
                _searchController.text.trim().isEmpty
                    ? 'Ремонтов пока нет'
                    : 'Ничего не найдено',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ],
          ),
        ),
      );
    }

    final pad = Responsive.pagePadding(context);
    final columns = Responsive.listColumns(context);

    Widget tileFor(RepairListItem item) => _RepairTile(
          item: item,
          onTapCar: () async {
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => CarDetailScreen(carId: item.carId),
              ),
            );
            if (mounted) await _load();
          },
          onTapClient: () async {
            final clientId = item.clientId;
            if (clientId == null) return;
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ClientDetailScreen(clientId: clientId),
              ),
            );
            if (mounted) await _load();
          },
        );

    if (columns > 1) {
      return RefreshIndicator(
        onRefresh: _load,
        child: GridView.builder(
          padding: EdgeInsets.fromLTRB(pad, 4, pad, 100),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            mainAxisExtent: 148,
          ),
          itemCount: _items.length,
          itemBuilder: (context, index) => tileFor(_items[index]),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: EdgeInsets.fromLTRB(pad, 4, pad, 100),
        itemCount: _items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) => tileFor(_items[index]),
      ),
    );
  }
}

class _RepairTile extends StatelessWidget {
  const _RepairTile({
    required this.item,
    required this.onTapCar,
    required this.onTapClient,
  });

  final RepairListItem item;
  final VoidCallback onTapCar;
  final VoidCallback onTapClient;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTapCar,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.plateNumber,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.carTitle.isEmpty ? 'Авто не указано' : item.carTitle,
                      style: textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      item.primaryWork,
                      style: textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        InkWell(
                          onTap: onTapClient,
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.person_outline,
                                  size: 16,
                                  color: scheme.primary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  item.clientName,
                                  style: textTheme.bodyMedium?.copyWith(
                                    color: scheme.primary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          formatDate(item.date),
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                formatMoney(item.totalEarned),
                style: textTheme.titleMedium?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
