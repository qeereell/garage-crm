# Гараж CRM

Локальный журнал выполненных работ для автосервиса. В настольной версии доступны поиск по автомобилям и клиентам, история заказов, календарь поступлений и резервные копии базы.

## Установка на Windows

1. Скачайте архив Windows x64 на странице [GitHub Releases](https://github.com/qeereell/garage-crm/releases).
2. Распакуйте архив целиком в отдельную папку.
3. Запустите `garage_crm.exe` из распакованной папки.

## Сборка из исходников

Понадобятся Flutter SDK и компоненты Visual Studio для разработки настольных приложений на C++.

```powershell
flutter pub get
flutter build windows --release
dart analyze
flutter test
```

Проектные задачи и результаты проверок описаны в [docs/tasks](docs/tasks/index.md).
