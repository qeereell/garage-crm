import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Golden capture at Redmi Note 14 portrait size (1080×2400 ≈ 411×914 logical @ 2.625×).
void main() {
  testWidgets('Redmi Note 14 home portrait screenshot', (tester) async {
    const logical = Size(411, 914);
    await tester.binding.setSurfaceSize(logical);
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1080 / 411;
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF4CAF50),
      brightness: Brightness.dark,
    );

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          colorScheme: colorScheme,
          scaffoldBackgroundColor: colorScheme.surface,
        ),
        home: Scaffold(
          appBar: AppBar(
            title: const Text('Гараж CRM'),
            actions: const [
              Padding(
                padding: EdgeInsets.only(right: 12),
                child: Icon(Icons.people_outline, size: 28),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.large(
            onPressed: () {},
            child: const Icon(Icons.add, size: 36),
          ),
          body: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SearchBar(
                  hintText: 'Госномер, имя или телефон',
                  leading: const Icon(Icons.search, size: 28),
                  elevation: const WidgetStatePropertyAll(0),
                  backgroundColor: WidgetStatePropertyAll(
                    colorScheme.surfaceContainerHigh,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Последние ремонты',
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: ListView(
                    children: [
                      for (final item in const [
                        ('А123ВС77', 'Toyota Camry', 'Замена масла', '4 500 ₽'),
                        ('К456МН199', 'Lada Vesta', 'Тормозные колодки', '8 200 ₽'),
                        ('О789ТУ777', 'Haval Jolion', 'Диагностика', '1 500 ₽'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Material(
                            color: colorScheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(16),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.$1,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 16,
                                          ),
                                        ),
                                        Text(
                                          item.$2,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 16,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          item.$3,
                                          style: TextStyle(
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    item.$4,
                                    style: TextStyle(
                                      color: colorScheme.primary,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 16,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/redmi_note14_home_portrait.png'),
    );
  });
}
