# Главная пользователя V1

Композиция адаптирована под разделы V1 по решению владельца. Кадры Figma в файле [BoomBala 2.0](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8) задают внешний вид.

| Состояние | Figma | Сравнение 390 × 844 | Flutter 320 × 640, текст 1,5× |
|---|---|---|---|
| RU светлая | [50:2](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=50-2) | [пара](../../evidence/home-v1/ru-light.png) | [кадр](../../evidence/home-v1/ru-light-320-large.png) |
| KK светлая | [108:543](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=108-543) | [пара](../../evidence/home-v1/kk-light.png) | [кадр](../../evidence/home-v1/kk-light-320-large.png) |
| RU тёмная | [108:2703](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=108-2703) | [пара](../../evidence/home-v1/ru-dark.png) | [кадр](../../evidence/home-v1/ru-dark-320-large.png) |
| KK тёмная | [108:4863](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=108-4863) | [пара](../../evidence/home-v1/kk-dark.png) | [кадр](../../evidence/home-v1/kk-dark-320-large.png) |

Слева Figma, справа Flutter widget render. Для сравнения кадр Figma 440 × 894 обрезан до 390 × 844 без внешней рамки. Flutter снят при DPR 1, с отступами 44/34. Отдельные кадры WebKit сняты в WKWebView, [вход](../../evidence/home-v1/webkit/auth.png), [главная](../../evidence/home-v1/webkit/home.png), [праздники](../../evidence/home-v1/webkit/birthdays.png), [сравнение](../../evidence/home-v1/webkit/compare.png), [детали](../../evidence/home-v1/webkit/detail.png), [форма](../../evidence/home-v1/webkit/request.png).

## Действия и границы

- «Сравнить пакеты» открывает существующий маршрут праздников. «Цены на вход» показывает цены выбранного филиала без покупки. «Филиалы» открывает выбор филиала, «Акции» — список акций. «Семья» открывает существующий экран семьи с общим контроллером детей.
- В верхней полосе использованы исходные иллюстрации Figma. Цена и праздники доступны также из полосы. Первая иллюстрация декоративная.
- Прототипные покупки, бонусы, комнаты и уведомления с балансом отсутствуют. Имя берётся из профиля. Вместо карточек комнат показаны четыре раздела V1, последний переносится на следующую строку. Нижняя панель использует существующую навигацию приложения. Поэтому полное совпадение с прототипом не заявляется.
- Проверены порядок блоков, контраст подписей в обеих темах и обрезка горизонтальной полосы. Для длинной подписи KK кнопка подгоняет строку по ширине при обычном масштабе. В узком режиме текст переносится, а декоративная картинка скрыта. Шрифты используют локальные Rubik и Nunito. Системная строка в паре присутствует только в кадре Figma.
- Ограничение ширины подписей нижней панели исправлено в общем `FigmaTabBar`, чтобы они не заходили на соседние вкладки при крупном тексте.
- В узком режиме с крупным текстом карточки идут по одной. Декоративная картинка на кнопке скрывается, чтобы сохранить место для текста.
- В локальном демо вход ведёт на настоящий HomePage. Каталог доступен через `?view=catalog`. Данные находятся в памяти, внешние действия отключены. Маршруты карточек праздников используют ID выбранного пакета.

## Проверки и запуск

Из `mobile_app`:

```sh
flutter test --no-pub
flutter analyze --no-pub
flutter test --no-pub test/previews/figma_home_matrix_test.dart
flutter test --no-pub test/previews/local_full_demo_test.dart
python3 test/previews/build_branch_preview.py --target test/previews/local_full_demo.dart --output build/full-demo-home-v2
python3 test/previews/serve_local_auth_preview.py --directory build/full-demo-home-v2 --port 8774
```

Открыть [локальное демо](http://127.0.0.1:8774/). Вымышленный номер `+77000000000`, пароль `violet comet fern 2048`. Неверный пароль показывает ошибку. Отправку заявки в демо не выполнять.

Для проверки WebKit при работающем сервере:

```sh
mkdir -p /tmp/boombala-home-webkit
swift test/previews/home_webkit_smoke.swift /tmp/boombala-home-webkit
```

Тесты демо проверяют RU light и KK dark, пять переходов и Back, а также HAPPY, STAR и BOOM BALA из обзора и сравнения до формы с исходным ID. Сетевой клиент в widget-тесте заблокирован. WebKit использует непостоянный профиль и локальные ресурсы. CSP блокирует загрузку внешнего Google SDK. Полная iOS-сборка в этом пакете не запускалась.
