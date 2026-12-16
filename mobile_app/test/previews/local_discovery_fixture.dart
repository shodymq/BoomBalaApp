import 'package:star_kids_mobile/features/branches/domain/branch_option.dart';
import 'package:star_kids_mobile/features/promotions/domain/promotion_offer.dart';
import 'package:star_kids_mobile/features/tickets/domain/branch_ticket_config.dart';

const branch = BranchOption(
  id: 'test-almaty',
  name: 'Boom Bala · Алматы',
  address: 'ул. Шолохова, 29',
  shortLabel: 'ТРК «Жибек жолы», 3 этаж',
  workingHours: '',
  description: '',
  phone: '',
  whatsAppPhone: '',
  heroImagePath: '',
  galleryImagePaths: [],
  facilities: [],
);
const prices = BranchTicketConfig(
  branchId: 'test-almaty',
  items: [
    TicketConfigItem(
        id: 'baby',
        title: 'До 1 года',
        priceTenge: 0,
        description: '',
        badgeLabels: []),
    TicketConfigItem(
        id: 'weekday',
        title: '1–2 года',
        priceTenge: 3000,
        description: '',
        badgeLabels: ['Будни']),
    TicketConfigItem(
        id: 'weekday-child',
        title: '3–15 лет',
        priceTenge: 4000,
        description: '',
        badgeLabels: ['Будни']),
    TicketConfigItem(
        id: 'weekend',
        title: '3–15 лет',
        priceTenge: 5000,
        description: '',
        badgeLabels: ['Выходные']),
    TicketConfigItem(
        id: 'adult',
        title: 'Сопровождающий',
        priceTenge: 500,
        description: '',
        badgeLabels: []),
  ],
  notes: ['Оплата на кассе'],
);
const offers = [
  PromotionOffer(
      id: 'weekday',
      title: '−30% на праздники',
      description: 'В будние дни',
      badgeLabel: 'в будние дни',
      imagePath: '',
      branchIds: [],
      ctaLabel: 'Выбрать пакет'),
  PromotionOffer(
      id: 'family',
      title: 'Многодетным семьям',
      description: '',
      badgeLabel: 'скидка 30%',
      imagePath: '',
      branchIds: [],
      ctaLabel: ''),
  PromotionOffer(
      id: 'birthday',
      title: 'Именинникам',
      description: '',
      badgeLabel: 'вход бесплатно',
      imagePath: '',
      branchIds: [],
      ctaLabel: ''),
  PromotionOffer(
      id: 'special',
      title: 'Особенные дети',
      description: '',
      badgeLabel: 'вход бесплатно',
      imagePath: '',
      branchIds: [],
      ctaLabel: ''),
];
