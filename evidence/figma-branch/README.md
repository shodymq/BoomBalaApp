# Детали филиала

Источник визуала — [Figma 83:27](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=83-27).
Маршрут `/branches/details` открывает `BranchDetailsPage`. Заголовок,
адрес, часы и контакты берутся из выбранного филиала и его контактных
ссылок. Карта, звонок и WhatsApp используют существующий
`ExternalLinkService`. «Посмотреть цены» открывает существующий
`showTicketPricesSheet`, который показывает цены без покупки.

## Сравнение

- [Сравнение рядом](comparison.png) — слева Figma, справа Flutter.
- [Figma 390×844](figma-390x844.png) и [исходный экспорт](figma-source.png).
- [Flutter 390×844](flutter.png) — рендер widget test с локальными шрифтами и ассетами.
- [Загрузка](loading.png) и [нет данных](empty.png) — рендеры Flutter.

Экспорт Figma 440×894 обрезан до границ кадра 390×844. Flutter
отрисован при DPR 1 без системной строки. Надпись 9:41 остаётся в
исходном кадре Figma. Тестовый филиал использует адрес из кадра для
сравнения и вымышленные часы работы.

В модели филиала нет ссылки Instagram и отдельного поля с названием
ТРК. Кнопка Instagram скрыта, под адресом показаны реальные часы работы,
если они переданы. Название карты зависит от `routeLabel`, ссылки без
контактов отключены. Старые ссылки на меню, контакты и праздники и
галерея не показаны на этом экране, поскольку в кадре их нет. Их
маршруты сохранены.

## Локальный просмотр

Из `mobile_app/` выполнить

```sh
flutter build web --no-pub --no-web-resources-cdn \
  --output="$PWD/build/branch-preview" -t test/previews/local_branch_preview.dart
python3 test/previews/serve_local_auth_preview.py \
  --directory build/branch-preview --port 8767
```

Открыть <http://127.0.0.1:8767>. В меню доступны филиал, загрузка и
отсутствие данных. Preview использует вымышленный филиал. Действия
показывают локальные диалоги, цены доступны только для просмотра.
Сервер ограничивает внешние ресурсы политикой Content Security Policy.

В браузере проверены открытие экрана, локальное действие карты и
просмотр цен. Скриншоты сравнения получены Flutter widget test, iOS
Simulator в этой проверке не использовался.

## Проверки

```sh
flutter test --no-pub --dart-define=EVIDENCE_DIR=../evidence/figma-branch \
  test/previews/local_branch_details_test.dart \
  test/features/branches/presentation/controllers/selected_branch_controller_test.dart \
  test/features/branches/branch_placeholder_test.dart
flutter analyze --no-pub lib/features/branches/presentation/pages/branch_details_page.dart \
  lib/features/branches/presentation/pages/figma_branch_details.dart \
  test/previews/local_branch_preview.dart test/previews/local_branch_details_test.dart
```

Тесты проверяют вызовы действий, загрузку, отсутствие данных,
отключённые действия и доступность маршрута при 320×640 с масштабом
текста 1,5. Web-сборка прошла с предупреждением о
несовместимости `dart:html` с WebAssembly в отдельной проверке.
Сборка основного `lib/main.dart` для Web также прошла с `--no-pub`.
