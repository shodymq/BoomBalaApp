# Праздники и просмотр комнат

## Источник и маршрут

- [76:88](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=76-88) → Праздники
- [25:44](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=25-44) → выбор пакета
- [74:2](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=74-2), [74:46](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=74-46), [74:95](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=74-95) → детали HAPPY, STAR, BOOM BALA
- [79:2](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=79-2) → дата и гости в действующей форме заявки
- [68:4](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=68-4), [68:34](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=68-34), [68:60](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=68-60), [68:86](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=68-86), [68:114](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=68-114) → список и четыре комнаты только в offline preview.

[Пары Figma и живого WebKit](../../evidence/party-rooms-v1/) показывают экспорт слева и Flutter справа. Экспорт 440×894 и верхняя часть длинных кадров обрезаны до 390×844 по границам телефона. WebKit снят при 390×844, DPR 2 и уменьшен до логического размера. Системная строка и нижний индикатор принадлежат экспорту Figma и не рисуются во Flutter. Варианты локали и темы используют тот же макет и локальные тестовые данные.

## Поведение и расхождения

- Детали передают ID выбранного пакета в действующую форму заявки. Заявка не создаёт бронь. Реальные цены и состав приходят из существующего репозитория.
- В контракте нет цен по дням, скидок, количества аниматоров и калькулятора. Поэтому переключатель будней и выходных, цены на датах и расчёт стоимости не воспроизводятся. Кнопка формы отправляет заявку согласно действующей логике. Поля ребёнка, филиала, пакета и контактов сохранены.
- Комнаты показаны только в отдельном локальном просмотре. Их выбор не сохраняется в заявку. Видео и бронирование недоступны. В production нет нового маршрута или функции бронирования комнат.
- В списке пакетов выбран STAR для сравнения с Figma. На главной праздников и в деталях могут отличаться опубликованные тексты и состав программы. Отсутствующие сведения не подставляются из макета.

## Проверки

Живой WKWebView прошёл путь вход → праздники → HAPPY / STAR / BOOM BALA → форма → Back → комнаты → каждая из четырёх деталей → Back → главная при RU/KK × light/dark, 390×844. RU light 320×640 прошёл повторно после исправления ожидания навигации в smoke. [Узкие кадры](../../evidence/party-rooms-v1/ru-narrow/). Для вариантов [RU dark](../../evidence/party-rooms-v1/ru-dark/), [KK light](../../evidence/party-rooms-v1/kk-light/), [KK dark](../../evidence/party-rooms-v1/kk-dark/) сохранены пары четырёх основных экранов. В WebKit CSP блокирует попытку загрузки Google SDK. Внешних запросов не разрешено.

`flutter test --no-pub --concurrency=4` прошёл, 914 тестов, 18 пропущены. `flutter analyze --no-pub` сообщает прежний info об импорте в sk_theme.dart:12. Сценарии также проверены в `test/previews/local_full_demo_test.dart`. Для локального запуска используйте отдельный entrypoint из реестра. При проверке кандидата WebKit использовал порт 8777.
