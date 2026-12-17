import 'package:star_kids_mobile/features/birthdays/domain/birthday_package.dart';

// Checked 2026-12-17 against boombala.kz/birthdays and /kk/birthdays.
const previewPackagePrices = {
  'preview-happy': (weekday: 38430, weekend: 54900),
  'preview-star': (weekday: 55930, weekend: 79900),
  'preview-boom': (weekday: 80430, weekend: 114900),
};

String previewTenge(int amount) =>
    '${amount.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ')} ₸';

final previewPackages = [
  BirthdayPackage(
    id: 'preview-happy',
    name: 'HAPPY PARTY',
    priceLabel: previewTenge(previewPackagePrices['preview-happy']!.weekday),
    guestLabel: '6 детей · 1 час',
    description: 'Для небольшой компании',
    highlights: ['Комната 4 ч', 'Анимация', 'Поздравление', 'Шоу', 'Шарики'],
    imagePath: '',
  ),
  BirthdayPackage(
    id: 'preview-star',
    name: 'STAR PARTY',
    priceLabel: previewTenge(previewPackagePrices['preview-star']!.weekday),
    priceDetails: (
      weekend: previewTenge(previewPackagePrices['preview-star']!.weekend),
      savings:
          '−${previewTenge(previewPackagePrices['preview-star']!.weekend - previewPackagePrices['preview-star']!.weekday)}',
      discountPercent: 30
    ),
    guestLabel: '7 детей · 1,5 часа',
    stats: [
      (value: '7', label: 'детей', labelKk: 'бала'),
      (value: '1,5 ч', label: 'программа', labelKk: 'бағдарлама'),
      (value: '2', label: 'аниматора', labelKk: 'аниматор'),
    ],
    description: 'Праздник для компании',
    highlights: [
      'Комната 4 ч',
      'Поздравление',
      'Анимация',
      '2 WOW-шоу',
      'Челлендж',
      'Финал и пиньята'
    ],
    imagePath: '',
    isFeatured: true,
  ),
  BirthdayPackage(
    id: 'preview-boom',
    name: 'BOOM BALA PARTY',
    priceLabel: previewTenge(previewPackagePrices['preview-boom']!.weekday),
    guestLabel: '10 детей · 2,5 часа',
    description: 'Большой праздник',
    highlights: [
      'Welcome',
      'Поздравление',
      'Анимация',
      '2 шоу',
      'Мастер-класс',
      'Челлендж',
      'Финал и пиньята',
      'Приглашение',
      'Комната 4 ч'
    ],
    imagePath: '',
  ),
];
