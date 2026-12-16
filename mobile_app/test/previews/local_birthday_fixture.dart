import 'package:star_kids_mobile/features/birthdays/domain/birthday_package.dart';

const previewPackages = [
  BirthdayPackage(
    id: 'preview-happy',
    name: 'HAPPY PARTY',
    priceLabel: '38 430 ₸',
    guestLabel: '6 детей · 1 час',
    description: 'Для небольшой компании',
    highlights: ['Комната 4 ч', 'Анимация', 'Поздравление'],
    imagePath: '',
  ),
  BirthdayPackage(
    id: 'preview-star',
    name: 'STAR PARTY',
    priceLabel: '55 930 ₸',
    guestLabel: '7 детей · 1,5 часа',
    description: 'Праздник для компании',
    highlights: ['Анимация', 'Шоу'],
    imagePath: '',
    isFeatured: true,
  ),
  BirthdayPackage(
    id: 'preview-boom',
    name: 'BOOM BALA PARTY',
    priceLabel: '80 430 ₸',
    guestLabel: '10 детей · 2,5 часа',
    description: 'Большой праздник',
    highlights: ['Поздравление', 'Шарики'],
    imagePath: '',
  ),
];
