// GENERATED from the Figma prototype reactions (tool/figma_gen/links_raw.json).
// A target is a generated screen slug, 'BACK', or 'ext:<figma id>' for a frame
// implemented by hand elsewhere in the app.
const Map<String, List<(String, int, String)>> figmaGenLinks = {
  'saved': [('Action / Готово', 1, 'ext:26:5')],
  'language': [
    ('Action / Русский', 1, 'welcome'),
    ('Action / Қазақша', 1, 'welcome')
  ],
  'welcome': [
    ('Action / Войти или зарегистрироваться', 1, 'ext:24:90'),
    ('Action / Посмотреть парк', 1, 'guesthome')
  ],
  'sms': [('Action / Подтвердить', 1, 'ext:24:168')],
  'restore': [('Action / Получить код', 1, 'sms')],
  'success': [('Action / В парк!', 1, 'ext:107:74')],
  'waotp': [('Action / Подтвердить', 1, 'success')],
  'qr': [('Action / К билетам', 1, 'ext:24:461')],
  'ticketdetail': [
    ('‹', 1, 'BACK'),
    ('Action / Уточнить в парке', 1, 'purchased')
  ],
  'onb1': [('Action / Далее', 1, 'onb2')],
  'onb2': [('Action / Далее', 1, 'onb3')],
  'onb3': [('Action / Начать', 1, 'language')],
  'passes': [
    ('‹', 1, 'BACK'),
    ('Action / Узнать об абонементе', 1, 'passdetail')
  ],
  'passdetail': [('‹', 1, 'BACK')],
  'purchased': [('Action / Открыть билет', 1, 'qr')],
  'request': [('Action / Открыть WhatsApp', 1, 'whatsapp')],
  'whatsapp': [('Action / Открыть чат', 1, 'packageselected')],
  'weekend': [
    ('Package / HAPPY PARTY', 1, 'ext:74:2'),
    ('Package / STAR PARTY', 1, 'ext:74:46'),
    ('Package / BOOM BALA PARTY', 1, 'ext:74:95')
  ],
  'packageselected': [('Action / Открыть чат', 1, 'ext:76:88')],
  'calculator': [('‹', 1, 'BACK'), ('Action / Проверить заявку', 1, 'request')],
  'rooms': [
    ('Room card / Roblox Room', 1, 'room_roblox'),
    ('Room card / Ice Room', 1, 'room_ice'),
    ('Room card / Magic Room', 1, 'room_magic'),
    ('Room card / Rapunzel Room', 1, 'room_rapunzel')
  ],
  'room_roblox': [
    ('‹', 1, 'BACK'),
    ('Action / Узнать о бронировании', 1, 'ext:79:2')
  ],
  'room_ice': [
    ('‹', 1, 'BACK'),
    ('Action / Узнать о бронировании', 1, 'ext:79:2')
  ],
  'room_magic': [
    ('‹', 1, 'BACK'),
    ('Action / Узнать о бронировании', 1, 'ext:79:2')
  ],
  'room_rapunzel': [
    ('‹', 1, 'BACK'),
    ('Action / Узнать о бронировании', 1, 'ext:79:2')
  ],
  'faq': [('‹', 1, 'BACK')],
  'attractions': [
    ('‹', 1, 'BACK'),
    ('Ограничения указаны на табличках у аттра', 1, 'menu')
  ],
  'menu': [('‹', 1, 'BACK')],
  'sessionexpired': [('Action / Войти снова', 1, 'welcome')],
  'requests': [
    ('‹', 1, 'BACK'),
    ('Request / STAR PARTY', 1, 'requestdetail'),
    ('Sticky CTA', 1, 'requestcontacts')
  ],
  'requestdetail': [('‹', 1, 'BACK'), ('Sticky CTA', 1, 'requests')],
  'requestcontacts': [('‹', 1, 'BACK'), ('Sticky CTA', 1, 'requests')],
  'legal': [
    ('‹', 1, 'BACK'),
    ('Doc / Политика конфиденциальности', 1, 'legaldoc')
  ],
  'legaldoc': [('‹', 1, 'BACK')],
  'consent': [('Action / Продолжить', 1, 'ext:107:101')],
  'langtheme': [('Action / Готово', 1, 'ext:26:167')],
  'guesthome': [
    ('Story / Билеты', 1, 'ext:24:494'),
    ('Story / Праздники', 1, 'ext:76:88'),
    ('Card / Билеты', 1, 'ext:24:461'),
    ('Card / Праздники', 1, 'ext:76:88'),
    ('Card / Бонусы', 1, 'ext:26:152'),
    ('Action / Войти', 1, 'ext:24:90'),
    ('Card / Купить билет', 1, 'ext:24:494'),
    ('Room tile / Roblox', 1, 'rooms'),
    ('Room tile / Ice', 1, 'rooms'),
    ('Room tile / Magic', 1, 'rooms'),
    ('Room tile / Rapunzel', 1, 'rooms'),
    ('Quests card', 1, 'ext:107:101')
  ],
};
