import 'package:flutter/material.dart';
import 'package:star_kids_mobile/features/branches/domain/branch_option.dart';
import 'package:star_kids_mobile/features/branches/presentation/pages/figma_branch_details.dart';

const previewBranch = BranchOption(
  id: 'preview-branch',
  name: 'Boom Bala · Алматы',
  shortLabel: 'Тестовый парк',
  address: 'ул. Шолохова, 29',
  workingHours: '10:00–21:00',
  description: 'Вымышленный филиал для локального просмотра.',
  phone: '+7 000 000 00 00',
  whatsAppPhone: '+7 000 000 00 00',
  heroImagePath: '',
  galleryImagePaths: [],
  facilities: [],
);

void main() => runApp(const LocalBranchPreview());

class LocalBranchPreview extends StatelessWidget {
  const LocalBranchPreview({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'AuthRubik'),
        home: Builder(
          builder: (context) => Scaffold(
            appBar: AppBar(title: const Text('Локальный просмотр филиала')),
            body: ListView(
              children: [
                for (final state in ['Филиал', 'Загрузка', 'Нет данных'])
                  ListTile(
                    title: Text(state),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => _BranchPreviewRoute(state: state),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
}

class _BranchPreviewRoute extends StatelessWidget {
  const _BranchPreviewRoute({required this.state});

  final String state;

  @override
  Widget build(BuildContext context) {
    void showLocalAction(String action) {
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(action),
          content: Text(action == 'Цены'
              ? 'Тестовый тариф · 2 000 ₸. Только просмотр.'
              : 'Внешнее действие отключено в локальном просмотре.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Закрыть'),
            ),
          ],
        ),
      );
    }

    return FigmaBranchDetails(
      branch: state == 'Филиал' ? previewBranch : null,
      loading: state == 'Загрузка',
      mapTitle: 'Маршрут в 2ГИС',
      onBack: () => Navigator.of(context).pop(),
      onMap: () => showLocalAction('Маршрут'),
      onCall: () => showLocalAction('Звонок'),
      onWhatsApp: () => showLocalAction('WhatsApp'),
      onPrices: () => showLocalAction('Цены'),
    );
  }
}
