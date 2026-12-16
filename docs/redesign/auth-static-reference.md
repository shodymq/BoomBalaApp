# Статичная витрина onboarding и QR

Витрина открывается только из каталога offline demo. Она не подключена к production-навигации и не меняет OnboardingPage. Выбор кадров служит просмотру композиции A. Порядок реального знакомства и motion остаются открытыми решениями владельца.

| Кадр Figma | Локальный просмотр | Ограничение |
|---|---|---|
| [24:10](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=24-10) | Детство на максимум | Статичная композиция A |
| [24:29](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=24-29) | Больше времени вместе | Статичная композиция A |
| [24:48](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=24-48) | Праздники, которые помнят | Статичная композиция A |
| [24:551](https://www.figma.com/design/o1e8H1ZFj2BZ8GccfP5BJ8?node-id=24-551) | Билет для входа | Состояние без QR. Показана исходная иллюстрация билета, действующий код не создаётся. Кнопка открывает локальные билеты. |

Использованы исходные фотографии из слоёв Figma. Порядок файлов figma_review_photo_1…8 соответствует asset ID 46fc706725f6f32a, c6291f4e83e784b8, d8ed38498f178743, 7f42b35b212e2a86, e3e356380536bb51, 608162689638f7d2, 11899f0949cecc9d, a3a4e3c6c79fd289. Иллюстрация билета имеет asset ID c57babbe97a66f7c.

[Пары Figma и живого WebKit](../../evidence/auth-static-reference/) приведены к 390×844. Системная строка и нижний индикатор остаются только на стороне Figma. Цвет и мягкость свечения кнопок немного различаются при растеризации. В Flutter используется существующая кнопка FigmaFooter. На мобильной платформе этот просмотр не проходил проверку RC.

Из mobile_app сборка и запуск

```sh
python3 test/previews/build_branch_preview.py --target test/previews/local_full_demo.dart --output build/full-demo-v1-reviewed
python3 test/previews/serve_local_auth_preview.py --directory build/full-demo-v1-reviewed --port 8797
```

[Каталог](http://127.0.0.1:8797/?view=catalog) открывает витрину по строке «Макеты onboarding A и QR». Обычный адрес [демо](http://127.0.0.1:8797/) начинает с локального входа. WebKit проверил переключение трёх кадров, возврат и переход к локальным билетам. Flutter-тест проверяет переключение кадров и обработчик билетов без HTTP-запросов.
