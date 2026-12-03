import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/client.dart';
import '../providers/garage_provider.dart';
import '../utils/responsive.dart';
import 'client_detail_screen.dart';
import 'new_client_screen.dart';

class ClientsListScreen extends StatefulWidget {
  const ClientsListScreen({super.key});

  @override
  State<ClientsListScreen> createState() => _ClientsListScreenState();
}

class _ClientsListScreenState extends State<ClientsListScreen> {
  List<Client> _clients = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final clients = await context.read<GarageProvider>().repo.getClients();
    if (!mounted) return;
    setState(() {
      _clients = clients;
      _loading = false;
    });
  }

  Future<void> _openNewClient() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const NewClientScreen()),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Клиенты')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Responsive.constrainContent(
              context: context,
              child: RefreshIndicator(
                onRefresh: _load,
                child: _clients.isEmpty
                    ? ListView(
                        children: const [
                          SizedBox(height: 80),
                          Center(child: Text('Клиентов пока нет')),
                        ],
                      )
                    : _buildClientList(context),
              ),
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openNewClient,
        icon: const Icon(Icons.person_add),
        label: const Text('Клиент'),
      ),
    );
  }

  Widget _buildClientList(BuildContext context) {
    final pad = Responsive.pagePadding(context);
    final columns = Responsive.listColumns(context);

    Widget tile(Client c) => ListTile(
          tileColor: Theme.of(context).colorScheme.surfaceContainerHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          leading: const Icon(Icons.person_outline, size: 32),
          title: Text(
            c.name,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 17,
            ),
          ),
          subtitle: Text(c.phone ?? 'Телефон не указан'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ClientDetailScreen(clientId: c.id!),
              ),
            );
            await _load();
          },
        );

    if (columns > 1) {
      return GridView.builder(
        padding: EdgeInsets.all(pad),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          mainAxisExtent: 80,
        ),
        itemCount: _clients.length,
        itemBuilder: (ctx, i) => tile(_clients[i]),
      );
    }

    return ListView.separated(
      padding: EdgeInsets.all(pad),
      itemCount: _clients.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (ctx, i) => tile(_clients[i]),
    );
  }
}
