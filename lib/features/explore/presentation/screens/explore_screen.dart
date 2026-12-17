import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/reel_video_manager.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../home/presentation/controllers/home_controller.dart';
import '../../domain/models/explore_stream_model.dart';
import '../controllers/explore_controller.dart';
import '../controllers/posts_controller.dart';
import '../widgets/explore_header.dart';
import '../widgets/explore_reel_card.dart';
import '../widgets/upload_video_sheet.dart';

/// Unified full-screen vertical Reels feed backed by MySQL.
class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key});

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> with WidgetsBindingObserver {
  final PageController _pages = PageController();
  final Set<String> _recordedViewIds = <String>{};
  Timer? _searchDebounce;
  Timer? _liveSyncTimer;
  int _currentPage = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final feed = ref.read(exploreStreamsProvider);
      if (feed.isNotEmpty) {
        _prewarmWindow(0, feed);
        _markViewIfNeeded(feed[0]);
      }
    });
    _liveSyncTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted) return;
      final isVisible = Navigator.of(context).canPop()
          ? (ModalRoute.of(context)?.isCurrent ?? false)
          : ref.read(bottomNavIndexProvider) == 0;
      if (!isVisible) return;
      final q = ref.read(exploreSearchProvider).trim();
      ref.read(postsControllerProvider.notifier).refresh(
            query: q.isEmpty ? null : q,
            silent: true,
          );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    if (state == AppLifecycleState.resumed) {
      final isExploreVisible = Navigator.of(context).canPop() || ref.read(bottomNavIndexProvider) == 0;
      if (isExploreVisible) {
        final q = ref.read(exploreSearchProvider).trim();
        ref.read(postsControllerProvider.notifier).refresh(
              query: q.isEmpty ? null : q,
              silent: true,
            );
      }
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      ReelVideoManager.instance.pauseAll();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _liveSyncTimer?.cancel();
    _searchDebounce?.cancel();
    _pages.dispose();
    ReelVideoManager.instance.pauseAll();
    super.dispose();
  }

  void _prewarmWindow(int center, List<ExploreStreamModel> feed) {
    final m = ReelVideoManager.instance;
    if (center - 1 >= 0 && feed[center - 1].videoAssetPath != null) {
      m.prewarm(feed[center - 1].videoAssetPath!);
    }
    if (center + 1 < feed.length && feed[center + 1].videoAssetPath != null) {
      m.prewarm(feed[center + 1].videoAssetPath!);
    }
  }

  void _markViewIfNeeded(ExploreStreamModel item) {
    if (item.post == null) return;
    if (_recordedViewIds.add(item.id)) {
      ref.read(postsControllerProvider.notifier).recordView(item.id);
    }
  }

  void _onPageSettled(int index, List<ExploreStreamModel> feed) {
    if (index < 0 || index >= feed.length) return;
    setState(() => _currentPage = index);
    _prewarmWindow(index, feed);
    _markViewIfNeeded(feed[index]);

    if (index >= feed.length - 3) {
      final q = ref.read(exploreSearchProvider).trim();
      ref.read(postsControllerProvider.notifier).loadMore(query: q.isEmpty ? null : q);
    }
  }

  void _jumpToTop() {
    _currentPage = 0;
    if (_pages.hasClients) {
      _pages.jumpToPage(0);
    }
  }

  void _onSearchChanged(String raw) {
    ref.read(exploreSearchProvider.notifier).state = raw;
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      final q = raw.trim();
      _jumpToTop();
      ref.read(postsControllerProvider.notifier).refresh(query: q.isEmpty ? null : q);
    });
  }

  Future<void> _manualRefresh() async {
    final q = ref.read(exploreSearchProvider).trim();
    await ref.read(postsControllerProvider.notifier).refresh(query: q.isEmpty ? null : q);
    if (mounted) _jumpToTop();
  }

  @override
  Widget build(BuildContext context) {
    final isVisibleTab = !Navigator.of(context).canPop()
        ? ref.watch(bottomNavIndexProvider) == 0
        : true;

    ref.listen<int>(bottomNavIndexProvider, (prev, next) {
      if (!mounted || Navigator.of(context).canPop()) return;
      if (next == 0) {
        final q = ref.read(exploreSearchProvider).trim();
        ref.read(postsControllerProvider.notifier).refresh(
              query: q.isEmpty ? null : q,
              silent: true,
            );
        final feed = ref.read(exploreStreamsProvider);
        if (feed.isNotEmpty) {
          _prewarmWindow(_currentPage.clamp(0, feed.length - 1), feed);
        }
      } else {
        ReelVideoManager.instance.pauseAll();
      }
    });

    ref.listen<List<ExploreStreamModel>>(exploreStreamsProvider, (prev, next) {
      if (!mounted) return;
      if (next.isNotEmpty && _currentPage >= next.length) {
        setState(() => _currentPage = next.length - 1);
      }
      if ((prev == null || prev.isEmpty) && next.isNotEmpty && isVisibleTab) {
        _prewarmWindow(0, next);
        _markViewIfNeeded(next[0]);
      }
    });

    final postsState = ref.watch(postsControllerProvider);
    final feed = ref.watch(exploreStreamsProvider);
    final searchQuery = ref.watch(exploreSearchProvider);
    final safeCurrent = feed.isEmpty ? 0 : _currentPage.clamp(0, feed.length - 1);
    final canPop = Navigator.of(context).canPop();
    final mq = MediaQuery.of(context);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildBody(postsState, feed, searchQuery, safeCurrent, isVisibleTab),
              Positioned(
                top: mq.padding.top + 6,
                left: 0,
                right: 0,
                child: ExploreHeader(
                  onBack: canPop ? () => Navigator.of(context).pop() : null,
                  searchQuery: searchQuery,
                  onSearchChanged: _onSearchChanged,
                  onUpload: () => UploadVideoSheet.show(context),
                  onRefresh: _manualRefresh,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    PostsState postsState,
    List<ExploreStreamModel> feed,
    String searchQuery,
    int safeCurrent,
    bool isVisibleTab,
  ) {
    if (postsState.isLoading && feed.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: AppColors.primaryYellow),
            SizedBox(height: 14),
            Text(
              'Loading reels...',
              style: TextStyle(color: Colors.white70, fontSize: 13.5),
            ),
          ],
        ),
      );
    }

    if (postsState.loadError != null && feed.isEmpty) {
      return _FeedMessageState(
        icon: Icons.wifi_off_rounded,
        title: 'Could not load reels',
        message: postsState.loadError!,
        actionLabel: 'Retry',
        onAction: _manualRefresh,
      );
    }

    if (feed.isEmpty) {
      if (searchQuery.trim().isNotEmpty) {
        return _FeedMessageState(
          icon: Icons.search_off_rounded,
          title: 'No reels match "${searchQuery.trim()}"',
          message: 'Try another keyword, creator name, or hashtag.',
          actionLabel: 'Clear search',
          onAction: () => _onSearchChanged(''),
        );
      }
      return _FeedMessageState(
        icon: Icons.video_library_outlined,
        title: 'No reels yet',
        message: 'Be the first to share a reel with Tivoo!',
        actionLabel: 'Upload reel',
        onAction: () => UploadVideoSheet.show(context),
        secondaryLabel: 'Refresh',
        onSecondary: _manualRefresh,
      );
    }

    return RefreshIndicator(
      color: AppColors.primaryYellow,
      backgroundColor: const Color(0xFF141824),
      onRefresh: _manualRefresh,
      child: PageView.builder(
        controller: _pages,
        scrollDirection: Axis.vertical,
        physics: const BouncingScrollPhysics(parent: PageScrollPhysics()),
        itemCount: feed.length,
        onPageChanged: (index) => _onPageSettled(index, feed),
        itemBuilder: (context, index) => ExploreReelCard(
          key: ValueKey(feed[index].id),
          stream: feed[index],
          isActive: isVisibleTab && index == safeCurrent,
        ),
      ),
    );
  }
}

class _FeedMessageState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  const _FeedMessageState({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.06),
                border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
              ),
              child: Icon(icon, color: AppColors.primaryYellow, size: 32),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white60, fontSize: 13.5, height: 1.4),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryYellow,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                  ),
                  onPressed: onAction,
                  child: Text(actionLabel, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                if (secondaryLabel != null && onSecondary != null)
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white24),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                    ),
                    onPressed: onSecondary,
                    child: Text(secondaryLabel!),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
