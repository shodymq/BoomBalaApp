import 'package:star_kids_mobile/features/birthdays/domain/birthday_package.dart';

const previewPackages = [
  BirthdayPackage(
    id: 'preview-happy',
    name: 'HAPPY PARTY',
    priceLabel: '38 430 ₸',
    guestLabel: '6 детей · 1 час',
    description: 'Для небольшой компании',
    highlights: ['Комната 4 ч', 'Анимация', 'Поздравление', 'Шоу', 'Шарики'],
    imagePath: '',
  ),
  BirthdayPackage(
    id: 'preview-star',
    name: 'STAR PARTY',
    priceLabel: '55 930 ₸',
    priceDetails: (
      weekend: '79 900 ₸',
      savings: '−23 970 ₸',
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
    priceLabel: '80 430 ₸',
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
