# Boom: арт-дирекшн ТЗ на новые позы маскота

Статус: ТЗ. В приложение ничего не добавлено, заглушек нет. Источники аудита: код PR #48 (`BBMascot` / `BBHeroSlab`),
скриншоты `docs/redesign/screens/` (галереи 01 до 05, iPhone 17 Pro Max), текущие файлы `mobile_app/assets/brand/*.webp`.

## 1. Визуальный аудит

### 1.1. Текущие 5 поз (все 1086×1448, WebP с альфой)

| Файл | Что на самом деле в кадре | Силуэт (ширина/высота по альфе) |
|---|---|---|
| `wave` | стоит прямо, левая рука машет, правая опущена, ноги на ширине плеч | 0.54, вертикальный столбик |
| `jump` | прыжок, обе руки вверх, одна нога поджата | 0.69, единственный по-настоящему другой силуэт |
| `present` | стоит, рука на бедре, вторая рука "представляет" вбок | 0.58, почти тот же столбик, что и wave |
| `thumbs` | стоит прямо, два больших пальца вверх | 0.49, самый узкий столбик |
| `wow` | стоит прямо, обе руки раскрыты, рот "о" | 0.59, снова столбик |

Вывод: 4 из 5 поз это один и тот же силуэт (фронтальный, ноги на ширине плеч, весь рост, камера на уровне груди), меняются руки и
выражение. Это именно то, что вы заметили. В интерфейсе это читается как повтор уже на втором экране.

### 1.2. Где Boom сейчас используется

| Экран / состояние | Поза | Высота в UI | Вердикт |
|---|---|---|---|
| Splash | wave | 260 pt | подходит, это приветствие. Оставить |
| Auth (вход) | wave (по умолчанию в `BBHeroSlab`) | ~250 pt | повтор Splash сразу после него. Заменить |
| Onboarding, welcome | thumbs | ~250 pt | поза "всё ок" не приглашает идти дальше. Заменить |
| Home, новая семья | wave | 236 pt | третий wave подряд (Splash, Auth, Home). Заменить |
| Home, вернувшаяся семья | jump | 236 pt | подходит. Оставить |
| Home, визит активен | thumbs | 236 pt | допустимо, но нет ощущения "мы внутри, играем". Улучшить |
| Home, активный билет | нет | n/a | правильно: данные важнее картинки |
| Tickets, пусто | present | 150 pt | неверная семантика: "представляю" вместо "ничего нет". Заменить |
| Tickets, список | нет | n/a | правильно |
| Ticket detail, QR | нет | n/a | правильно, QR должен быть единственным акцентом |
| Birthdays, hero | present | 250 pt | поза нейтральная, нет праздника. Заменить |
| Birthdays, нет пакетов | wow | 140 pt | допустимо ("вау, скоро"), но wow уже занят. Оставить пока |
| Birthdays, успех заявки | нет (только конфетти) | n/a | здесь Boom даёт больше всего эмоции. Добавить |
| Promotions, hero | jump | 220 pt | дублирует Home returning. Заменить |
| Promotions, пусто / ошибка | wow | 140 pt | "ошибка с восторженным лицом" это ошибка тона. Заменить для ошибок |
| Profile, нет детей | wave | 84 pt | слишком мелко, шум в карточке. Заменить на спокойную позу |
| Onboarding, шаги 1 до 3 | нет | n/a | правильно (формы) |
| Branches / Menu / Contacts / Notifications / History, ошибки | `BBStatePanel` по умолчанию wow | 120 pt | везде один wow на любое состояние. Развести по смыслу |
| Offline | нет специального состояния | n/a | пробел |

### 1.3. Где Boom усиливает UX, а где создаёт шум

Усиливает: hero-карточки (первое впечатление), пустые состояния (смягчают тупик), ошибки (снимают тревогу), успех отправки заявки,
онбординг (ведёт за собой).

Шум, не добавлять: списки и карточки с данными (билеты, пакеты, заявки), экран деталей билета и QR, формы заявки, настройки,
любые платёжные и юридические экраны, навигация, любые состояния меньше ~120 pt (на такой высоте поза не читается).

Правила: один Boom на экран; не два уровня навигации подряд с Boom; в блокирующих ошибках Boom сочувствует, но не шутит; ни одного
изображения "ради изображения": у каждого ассета ниже есть конкретное состояние.

## 2. Итоговый набор: 11 новых поз

### MUST HAVE (первая партия, 6 шт.)

| Экран | Поза | Действие | Размер (исходник) | Приоритет | Имя файла |
|---|---|---|---|---|---|
| Home, новая семья (hero) | наклон вперёд, одна нога сзади | протягивает зрителю большой билет | 1500×2000 (3:4) | P0 | `boom_ticket_offer.png` |
| Tickets, пусто | стоит, плечи вверх, голова набок | пожимает плечами, пустые ладони вверх, ищет билет | 1600×2000 (4:5) | P0 | `boom_empty_hands.png` |
| Birthdays, hero | шаг вперёд, одна нога приподнята | в одной руке большая коробка с подарком, в другой связка шаров | 1500×2000 (3:4) | P0 | `boom_gift_balloons.png` |
| Birthdays, успех заявки | прыжок в воздухе, тело дугой назад | хлопушка в руке, откинутая голова, смех | 1800×1800 (1:1) | P0 | `boom_celebrate.png` |
| Promotions, hero | широкая диагональная стойка | кричит в мегафон, другая рука делает размах вбок | 1500×2000 (3:4) | P0 | `boom_megaphone.png` |
| Onboarding, welcome | шаг на ходу, корпус вполоборота спиной | оглядывается и манит рукой "за мной" | 1500×2000 (3:4) | P0 | `boom_beckon_walk.png` |

### NICE TO HAVE (вторая партия, 5 шт.)

| Экран | Поза | Действие | Размер (исходник) | Приоритет | Имя файла |
|---|---|---|---|---|---|
| Ошибка / не загрузилось (Promotions, Menu, Branches, Notifications) | присел, согнутые колени | чешет затылок, голова набок, брови домиком | 1600×2000 (4:5) | P1 | `boom_confused.png` |
| Offline | лёжа на боку, свернулся калачиком | спит, ладонь под щекой, лёгкая улыбка | 2000×1500 (4:3) | P1 | `boom_sleeping.png` |
| Profile / Family, нет детей | сидит, ноги скрещены, корпус прямой | спокойно улыбается, мягкий жест приглашения | 1500×1500 (1:1) | P1 | `boom_sitting_calm.png` |
| Home, визит активен | бег в профиль, широкий шаг | бежит играть, руки в движении | 1800×1800 (1:1) | P2 | `boom_running.png` |
| Auth | выглядывает снизу, по пояс | машет пальцами из-за нижней кромки | 2000×1333 (3:2) | P2 | `boom_peek.png` |

### REUSE (текущих достаточно, перераспределить)

| Файл | Где оставить | Где снять |
|---|---|---|
| `wave` | Splash | Auth, Home new, Profile |
| `jump` | Home, вернувшаяся семья | Promotions hero |
| `thumbs` | Home "визит активен" до появления `boom_running`; малые "готово" | Onboarding welcome |
| `present` | Birthdays, нет пакетов | Tickets empty, Birthdays hero |
| `wow` | Promotions, "скоро появятся" | все состояния ошибок |

Силуэты новых поз намеренно разные: вертикаль с наклоном (ticket_offer), диагональ (megaphone), широкая дуга в воздухе (celebrate), шаг
через плечо (beckon_walk), компактная вертикаль с сомкнутыми руками (empty_hands), "вынос" вперёд с двумя предметами (gift_balloons),
присед (confused), горизонталь лёжа (sleeping), сидя (sitting_calm), бег в профиль (running), по пояс из-за кромки (peek).
Тест на приёмке: залить все силуэты чёрным в одну строку. Никакие два не должны совпадать по общему контуру и отношению ширины к высоте.

## 3. Блокировка идентичности (общая для всех ассетов)

Boom остаётся тем же персонажем, что на boombala.kz (эталон: файлы `wave`, `jump`, `present`, `thumbs`, `wow`). Нельзя менять:

- Голова: большая, стилизованный 3D-мультяшный мальчик, тёплая загорелая кожа, крупные блестящие карие глаза с бликами, густые
  тёмные брови, маленький нос, широкая улыбка. Голова в тёмно-угольном капюшоне с фактурой обсидиана, сверху огненная "корона":
  глянцевые оранжево-жёлтые языки пламени, вытянутые вверх и чуть вперёд.
- Костюм: плюшевый матовый флисовый комбинезон угольно-чёрного цвета, по рукам, ногам и торсу светящиеся оранжевые "жилы лавы".
  На груди светящаяся эмблема из трёх лепестков (совпадает с `Burst` из логотипа).
- Руки: чёрные плюшевые перчатки-варежки с отдельными пальцами, скруглённые.
- Ноги: крупные тёмные плюшевые ботинки со светящимися оранжевыми носками и подошвой.
- Пропорции: большая голова (около четырёх с половиной голов в росте), тонкие конечности, крупные ботинки. Не вытягивать и не
  делать более "реалистичным".
- Рендер: мягкий 3D CGI, студийный софтбокс спереди сверху слева, светящиеся элементы эмиссивные (оранжевый свет, без блума на
  всё изображение).
- Палитра: чёрно-угольный, оранжевый, жёлтый огня, тёплый тон кожи. Дополнительные цвета допустимы только у предметов в руках
  (подарок, шары, билет, мегафон) и должны быть из палитры бренда: фиолетовый `#4D1BA3`, жёлтый `#FFC60A`, белый, оранжевый `#FF7A1A`.

## 4. Технические требования к файлам

- PNG с альфой, sRGB, 8 бит. Фон полностью прозрачный. Края без белого и тёмного ореола: проверить наложением на `#4D1BA3` и на
  белый `#FFFFFF`.
- Без встроенных надписей, логотипов, "?" и "!" значков, фоновых плашек, пола, рамок.
- Без запечённой тени. Мягкая контактная тень добавляется в Flutter (так проще менять фон). Исключение нет.
- Один источник света во всех позах (спереди сверху слева), одинаковая насыщенность эмиссии.
- Персонаж не обрезан по краям кадра, поля вокруг минимум 4 процента (кроме `boom_peek`, где нижняя кромка прямая).
- Отдельно не нужны 1x/2x/3x: я сделаю WebP (качество 85, с альфой), цель до 200 КБ на файл, весь набор до 2,5 МБ. При
  необходимости изменю размер до 1086 по короткой стороне (как у текущих).
- Передавать оригинальные PNG и, если есть, исходник без шумоподавления. Имена строго как в таблице.

Композиция hero-поз. Boom стоит у правого края hero-карточки, текст слева. Поэтому для `ticket_offer`, `gift_balloons`,
`megaphone`: корпус повёрнут вполоборота к левому краю кадра, взгляд и жест направлены влево и к зрителю, правая треть кадра
свободна от предметов. Нижний край и ноги могут быть обрезаны карточкой (проектирую обрезку по бёдрам или по голеням), поэтому
главный жест должен быть в верхних двух третях. Предметы в руках не должны уходить за правый край.

## 5. ТЗ по ассетам первой партии

Общая структура prompt: `PROMPT = BLOCK A + POSE + BLOCK B`.

**BLOCK A (вставлять в начало каждого prompt)**

```
Use the attached reference image of the mascot "Boom" as a strict identity reference. Keep exactly the same character: stylized 3D cartoon boy with warm tan skin, large glossy brown eyes with highlights, thick dark eyebrows, small nose and a wide friendly smile; head wrapped in a charcoal obsidian-textured hood topped with a glossy orange-yellow flame crown; plush matte charcoal-black fleece jumpsuit with glowing orange lava-vein lines along the arms, legs and torso; a glowing orange three-petal burst emblem on the chest; black rounded plush mitten gloves with separate fingers; oversized dark plush boots with glowing orange toe caps and soles; big head, slim limbs, large boots, about four and a half heads tall. Do not change the face, proportions, colors, costume, material or the soft studio 3D CGI render style. Same lighting as the reference: soft studio key light from the upper left front, emissive orange glow only on the lava lines, emblem, flame crown and boot soles.
```

**BLOCK B (вставлять в конец каждого prompt)**

```
Isolated on a fully transparent background (PNG with alpha), clean edges without halo, no floor, no ground shadow, no background elements, no text, no letters, no logos, no speech bubbles, no watermark. Full character inside the frame with at least 4 percent margin on every side, sharp focus, high detail, consistent scale. Negative: different face, different outfit, realistic human proportions, anime style, flat vector style, extra fingers, extra limbs, deformed hands, blurry, low resolution, text, caption, background, shadow on the ground, colored backdrop, purple backdrop.
```

### 5.1. `boom_ticket_offer.png`: P0, Home, новая семья (hero)
- Состояние: первый визит, нет билетов, CTA "Купить билет". Boom приглашает купить билет.
- Поза: ноги широким шагом, правая нога впереди, левая сзади на носке; корпус наклонён вперёд на 15 до 20 градусов, вес на передней ноге.
  Правая (на кадре левая) рука вытянута вперёд и вниз к зрителю, на ладони-варежке большой билет, повёрнутый лицевой стороной к зрителю
  (билет без текста, просто закруглённый прямоугольник с перфорацией сбоку, фиолетовый `#4D1BA3` с жёлтой полосой `#FFC60A`).
  Вторая рука слегка отведена назад для баланса. Голова повёрнута к зрителю и чуть наклонена, взгляд в камеру.
- Эмоция: тёплое, азартное приглашение, улыбка с зубами, брови приподняты.
- Ракурс: полный рост, камера чуть ниже уровня груди (персонаж ощущается крупнее), три четверти.
- Пространство под текст: левая треть кадра свободна, билет выходит в левую половину.
- Размер: 1500×2000 (3:4), прозрачный фон.

Prompt:
```
[BLOCK A] Full-body shot, three-quarter view, camera slightly below chest level. Boom leans forward 15 to 20 degrees in a wide lunging step: right leg forward bent, left leg behind on the toes, weight on the front leg. His right arm stretches forward and slightly down toward the viewer, and in the plush mitten he holds out a large rounded-rectangle ticket with a perforated notch on one side, deep violet (#4D1BA3) with a yellow (#FFC60A) stripe, blank without any text, tilted so its face is visible to the viewer. His other arm swings back for balance. Head turned toward the viewer and tilted slightly, eyes looking into the camera, eyebrows raised, big excited friendly toothy smile, inviting and energetic mood. Silhouette is a diagonal forward lean with the extended arm and ticket leading to the left side of the frame; keep the right third of the frame empty. [BLOCK B]
```

### 5.2. `boom_empty_hands.png`: P0, Tickets, пустое состояние
- Состояние: "У вас пока нет билетов". Boom ищет билет, развёл руками.
- Поза: стоит почти прямо, но корпус чуть сжат: плечи подняты к ушам, локти прижаты к бокам, обе ладони раскрыты вверх на уровне пояса
  (пустые руки), голова склонена на левое плечо, колени слегка согнуты, носок одной ноги вбок. Взгляд в сторону и вверх (ищет),
  один глаз чуть прищурен.
- Эмоция: добродушное недоумение, "куда он делся?", лёгкая виноватая улыбка. Не грустный.
- Ракурс: полный рост, фронтально, камера на уровне груди (специально отличается от hero-поз).
- Пространство: центрированный кадр, пустые ладони читаются как главный жест. Текст будет под персонажем.
- Размер: 1600×2000 (4:5), прозрачный фон. Используется ~150 pt высотой, жест должен читаться в уменьшении.

Prompt:
```
[BLOCK A] Full-body shot, front view, camera at chest level. Boom shrugs: shoulders raised toward his ears, elbows pressed to his sides, both mitten hands open with palms facing up at waist height and clearly empty, head tilted onto his left shoulder, knees slightly bent, one foot turned out to the side. His eyes look off to the side and slightly upward as if searching, one eye slightly squinted, eyebrows lifted in the middle, a sheepish good-natured half smile. The mood is gentle bewilderment, not sad. Compact, slightly squeezed silhouette with the two open empty palms as the main readable gesture. Centered composition. [BLOCK B]
```

### 5.3. `boom_gift_balloons.png`: P0, Birthdays, hero
- Состояние: экран "Дни рождения" (hero с заголовком "Балалар ұмытпайтын мереке" / "Праздник, который дети запомнят").
- Поза: широкий шаг вперёд с приподнятой задней ногой (как будто "несёт праздник"), корпус вполоборота. В правой руке (на кадре
  слева) большая подарочная коробка в обёртке: фиолетовая `#4D1BA3` с жёлтой лентой `#FFC60A` и бантом, в левой руке (на кадре
  справа) связка из 4 до 5 глянцевых шаров (жёлтый, фиолетовый, оранжевый, белый) на нитях, шары уходят вверх за плечо. Голова
  повёрнута к зрителю, подбородок чуть вверх.
- Эмоция: радость и гордость, широкая улыбка.
- Ракурс: полный рост, три четверти, камера немного снизу.
- Пространство: шары уходят вверх-вправо, коробка слева-внизу; левая верхняя четверть свободна для заголовка. Шары не должны
  быть обрезаны, оставить запас сверху.
- Размер: 1500×2000 (3:4), прозрачный фон. Если шары требуют высоты, допустимо 1600×2200.

Prompt:
```
[BLOCK A] Full-body shot, three-quarter view, camera slightly below eye level. Boom takes a big proud step forward with the back leg lifted off the ground, as if carrying a party to the viewer. In his right hand (viewer's left) he carries a large gift box wrapped in deep violet (#4D1BA3) paper with a yellow (#FFC60A) ribbon and a bow, held against his hip. In his left hand (viewer's right) he holds a bunch of four to five glossy balloons in yellow, violet, orange and white on thin strings that rise up past his shoulder to the upper right and stay fully inside the frame. Head turned toward the viewer with the chin slightly raised, big joyful proud smile. Silhouette is a forward step with two carried objects, asymmetric, with the balloons forming a tall cluster on one side. Keep the upper left quarter of the frame empty. [BLOCK B]
```

### 5.4. `boom_celebrate.png`: P0, Birthdays, успех заявки
- Состояние: после отправки заявки ("Заявка отправлена"). Заменяет статичный экран подтверждения, дополняет существующее конфетти.
- Поза: прыжок в воздухе, тело выгнуто дугой назад, голова запрокинута, обе ноги поджаты в разные стороны (как в прыжке
  от радости), одна рука высоко над головой с хлопушкой (конус-хлопушка, фиолетово-жёлтая, из неё вылетают 5 до 6 коротких лент
  и несколько жёлтых и оранжевых конфетти прямо у раструба), вторая рука отведена вбок.
- Эмоция: смех, глаза зажмурены от радости или прищурены.
- Ракурс: полный рост в воздухе, чуть снизу, по центру.
- Пространство: квадрат с запасом вокруг; ленты и конфетти ограничить зоной в одну ладонь от раструба (остальное нарисует
  Flutter-конфетти).
- Размер: 1800×1800 (1:1), прозрачный фон.

Prompt:
```
[BLOCK A] Full-body shot in mid-air, slightly low camera angle, centered. Boom is caught at the peak of a joyful jump: body arched backward in a smooth curve, head thrown back laughing with eyes squeezed shut, knees tucked with the legs kicked in two different directions. One arm is raised high over his head holding a party popper cone (violet and yellow, blank), with five to six short curled streamers and a few small yellow and orange confetti pieces bursting out only within one hand-width of the cone opening. The other arm is flung out to the side. Silhouette is a wide airborne arc with a clear backward curve, very different from a standing pose. Pure joy and celebration. Square composition with generous margin. [BLOCK B]
```

### 5.5. `boom_megaphone.png`: P0, Promotions, hero
- Состояние: экран "Акции" ("Келуіңізге арналған ұсыныстар" / "Предложения для вашего визита"). Boom объявляет акцию.
- Поза: широкая диагональная стойка (ноги шире плеч), корпус наклонён к левому краю кадра, одна рука подносит к губам
  небольшой яркий мегафон (оранжевый `#FF7A1A` с жёлтым кольцом, без надписей), раструб направлен влево-вверх, вторая рука выброшена
  вбок и вниз размашистым жестом "всем-всем". Голова слегка запрокинута, рот широко открыт (кричит в мегафон).
- Эмоция: азарт и энергия, брови высоко.
- Ракурс: полный рост, камера снизу под 10 градусов, три четверти.
- Пространство: раструб направлен в свободную левую часть (там будет текст); от мегафона не рисовать звуковые волны.
- Размер: 1500×2000 (3:4), прозрачный фон.

Prompt:
```
[BLOCK A] Full-body shot, three-quarter view, low camera angle of about 10 degrees. Boom stands in a wide diagonal stance with legs wider than shoulders, torso leaning toward the left edge of the frame. One mitten hand brings a small bright orange (#FF7A1A) megaphone with a yellow (#FFC60A) ring to his mouth, the megaphone bell pointing up and to the left, blank and without any writing. The other arm is flung out sideways and downward in a sweeping "announce to everyone" gesture. Head tilted slightly back, mouth wide open as if shouting into the megaphone, eyebrows raised high, energetic excited expression. Strong diagonal silhouette. Do not draw sound waves or speech effects. Keep the left part of the frame empty. [BLOCK B]
```

### 5.6. `boom_beckon_walk.png`: P0, Onboarding, welcome
- Состояние: первый запуск, "Добро пожаловать". Boom ведёт за собой в приложение.
- Поза: движение на ходу, корпус повёрнут вполоборота спиной к зрителю, вес на передней ноге, задняя нога оторвана от земли в
  середине шага. Голова повёрнута через плечо назад к зрителю. Одна рука вытянута вперёд-вбок (в сторону хода) и согнута
  кистью к себе жестом "иди за мной", вторая рука качается. Фигура уходит влево-вперёд, взгляд назад.
- Эмоция: дружеский азарт, подмигивание (один глаз прищурен) и улыбка.
- Ракурс: полный рост, вид три четверти сзади-сбоку, камера на уровне пояса.
- Пространство: движение направлено влево (к тексту и кнопке), справа свободное поле.
- Размер: 1500×2000 (3:4), прозрачный фон.

Prompt:
```
[BLOCK A] Full-body shot caught mid-stride, three-quarter view from behind and the side, camera at waist level. Boom is walking toward the left side of the frame with his torso turned away from the viewer and his body weight on the front leg, the back leg lifted off the ground in the middle of a step. His head is turned back over his shoulder toward the viewer, one eye in a friendly wink, warm inviting smile. One arm extends forward to the side of travel with the mitten curled in a "come with me" beckoning gesture, the other arm swings naturally. Silhouette is an S-curved walking figure leaving the frame diagonally while looking back. Friendly, adventurous, inviting mood. [BLOCK B]
```

## 6. Краткие ТЗ второй партии (prompts дам после первой)

- `boom_confused.png` (P1, ошибки): присел, колени согнуты, одна рука чешет затылок, вторая на колене, голова набок, брови домиком,
  растерянная кривая улыбка. 4:5, 1600×2000. Не печальный, чтобы не пугать пользователя в блокирующей ошибке.
- `boom_sleeping.png` (P1, offline): лёжит на боку, свернувшись калачиком, ладонь под щекой, ботинки вместе, глаза закрыты, лёгкая
  улыбка, огненная корона слегка приглушена (меньше эмиссии), без "Zzz". 4:3, 2000×1500, горизонтальный силуэт.
- `boom_sitting_calm.png` (P1, профиль): сидит, ноги скрещены, корпус прямой, руки на коленях, одна ладонь мягко приглашает,
  спокойная тёплая улыбка. 1:1, 1500×1500, читается на 120 pt.
- `boom_running.png` (P2, визит активен): бег в профиль, широкий шаг, руки в движении, азартная улыбка. 1:1, 1800×1800.
- `boom_peek.png` (P2, auth): по пояс, облокотился на нижнюю кромку кадра (кромка прямая, будет прятаться за карточкой),
  выглядывает и машет пальцами. 3:2, 2000×1333.

## 7. Что я сделаю после получения файлов

1. Конвертация в WebP с альфой (качество 85), проверка веса (цель до 200 КБ), ореолов и швов на фиолетовом и белом фоне.
2. Расширю `BBMascotPose` и переназначу позы по таблице раздела 1.2 (Splash `wave`, Home `ticket_offer`, Tickets empty `empty_hands`,
   Birthdays hero `gift_balloons`, Birthdays success `celebrate`, Promotions hero `megaphone`, Onboarding `beckon_walk`). Состояния
   ошибок получают `confused` по мере готовности. Старые файлы удалять не буду, пока ни один экран на них не ссылается.
3. Подберу высоту и обрезку для каждого hero (позиция относительно кромки слайда, текст слева), текстовая колонка не должна
   перекрываться жестом.
4. Производительность: `precacheImage` для hero Home, `cacheWidth` по реальному размеру, отсутствие скачка раскладки при загрузке,
   замер размера бандла до и после.
5. Новые скриншоты iPhone Simulator для каждого экрана и состояния, тест на 130 процентов текста и на казахских строках,
   повторная галерея в `docs/redesign/screens/`.

## 8. Приёмка присланных ассетов (чек-лист)

- Узнаваемый Boom: сверка лица, эмблемы, перчаток и ботинок с эталоном, тот же рендер.
- Прозрачный фон, нет ореола на `#4D1BA3` и на белом.
- Нет текста и значков, нет запечённой тени и пола.
- Силуэты различаются (тест чёрных силуэтов в один ряд).
- Жест читается в уменьшении до 140 pt по высоте.
- Свободное место под текст соответствует разделу 4.
- Имена и размеры как в таблицах.
