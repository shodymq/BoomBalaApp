import 'package:flutter/material.dart';

class V1StateView extends StatelessWidget {
  const V1StateView.loading({super.key, this.message = 'Загружаем данные…'})
      : error = null,
        onRetry = null,
        isEmpty = false;

  const V1StateView.empty({
    super.key,
    this.message = 'Пока ничего нет',
  })  : error = null,
        onRetry = null,
        isEmpty = true;

  const V1StateView.error({
    super.key,
    this.error = 'Не удалось загрузить данные',
    this.onRetry,
  })  : message = null,
        isEmpty = false;

  final String? message;
  final String? error;
  final VoidCallback? onRetry;
  final bool isEmpty;

  @override
  Widget build(BuildContext context) {
    final text = error ?? message ?? 'Пока ничего нет';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (error == null && !isEmpty)
              const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(),
              )
            else
              Icon(
                error == null ? Icons.inbox_outlined : Icons.cloud_off_rounded,
                size: 36,
              ),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              TextButton(onPressed: onRetry, child: const Text('Повторить')),
            ],
          ],
        ),
      ),
    );
  }
}
