import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import '../providers/session_provider.dart';
import '../services/api_service.dart';

class SlideViewer extends ConsumerWidget {
  const SlideViewer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);

    if (session.totalSlides == 0) {
      return ShadCard(
        child: SizedBox(
          height: 400,
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.slideshow_outlined,
                  size: 64,
                  color: ShadTheme.of(context).colorScheme.mutedForeground,
                ),
                const SizedBox(height: 16),
                Text(
                  'No slides loaded',
                  style: ShadTheme.of(context).textTheme.muted,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final imageUrl = ApiService.getSlideUrl(session.currentSlideIndex);

    return ShadCard(
      padding: const EdgeInsets.all(8),
      child: Column(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(
                imageUrl,
                fit: BoxFit.contain,
                width: double.infinity,
                loadingBuilder: (context, child, progress) {
                  if (progress == null) return child;
                  return const Center(child: CircularProgressIndicator());
                },
                errorBuilder: (context, error, stack) {
                  return Center(
                    child: Text(
                      'Failed to load slide',
                      style: ShadTheme.of(context).textTheme.muted,
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Slide ${session.currentSlideIndex + 1} of ${session.totalSlides}',
            style: ShadTheme.of(context).textTheme.muted,
          ),
        ],
      ),
    );
  }
}
