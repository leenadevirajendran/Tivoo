import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';

/// Floating header on the Explore Reels screen with Following / For You tabs and search.
class ExploreHeader extends StatefulWidget {
  final VoidCallback? onBack;
  final String activeFeedType; // 'for_you' | 'following'
  final ValueChanged<String> onFeedChanged;
  final String searchQuery;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback? onUpload;

  const ExploreHeader({
    super.key,
    this.onBack,
    required this.activeFeedType,
    required this.onFeedChanged,
    required this.searchQuery,
    required this.onSearchChanged,
    this.onUpload,
  });

  @override
  State<ExploreHeader> createState() => _ExploreHeaderState();
}

class _ExploreHeaderState extends State<ExploreHeader> {
  bool _searching = false;
  late final TextEditingController _searchCtrl = TextEditingController(text: widget.searchQuery);
  final FocusNode _focus = FocusNode();

  @override
  void didUpdateWidget(covariant ExploreHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searchQuery != _searchCtrl.text) {
      _searchCtrl.text = widget.searchQuery;
      _searchCtrl.selection = TextSelection.collapsed(offset: _searchCtrl.text.length);
    }
    if (widget.searchQuery.isNotEmpty && !_searching) {
      _searching = true;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _openSearch() {
    setState(() => _searching = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _closeSearch() {
    _searchCtrl.clear();
    widget.onSearchChanged('');
    _focus.unfocus();
    setState(() => _searching = false);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: _searching ? _buildSearchBar() : _buildTabsRow(),
    );
  }

  Widget _buildTabsRow() {
    return Row(
      children: [
        if (widget.onBack != null)
          _HeaderIconButton(
            icon: Icons.arrow_back_ios_new_rounded,
            tooltip: 'Back',
            onTap: widget.onBack!,
          )
        else if (widget.onUpload != null)
          _HeaderIconButton(
            icon: Icons.add_rounded,
            tooltip: 'Upload reel',
            onTap: widget.onUpload!,
          )
        else
          const SizedBox(width: 38),
        const Spacer(),
        _FeedTabs(
          activeFeedType: widget.activeFeedType,
          onChanged: widget.onFeedChanged,
        ),
        const Spacer(),
        if (widget.onBack != null && widget.onUpload != null) ...[
          _HeaderIconButton(
            icon: Icons.add_rounded,
            tooltip: 'Upload reel',
            onTap: widget.onUpload!,
          ),
          const SizedBox(width: 6),
        ],
        _HeaderIconButton(
          icon: Icons.search_rounded,
          tooltip: 'Search reels',
          onTap: _openSearch,
        ),
      ],
    );
  }

  Widget _buildSearchBar() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.52),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
          ),
          child: Row(
            children: [
              const Icon(Icons.search_rounded, color: AppColors.primaryYellow, size: 19),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  focusNode: _focus,
                  style: const TextStyle(color: Colors.white, fontSize: 13.5),
                  cursorColor: AppColors.primaryYellow,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    hintText: 'Search captions, creators, #tags...',
                    hintStyle: TextStyle(color: Colors.white54, fontSize: 13),
                  ),
                  onChanged: widget.onSearchChanged,
                ),
              ),
              GestureDetector(
                onTap: _closeSearch,
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.close_rounded, color: Colors.white70, size: 18),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FeedTabs extends StatelessWidget {
  final String activeFeedType;
  final ValueChanged<String> onChanged;

  const _FeedTabs({required this.activeFeedType, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.36),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _TabPill(
            label: 'Following',
            selected: activeFeedType == 'following',
            onTap: () => onChanged('following'),
          ),
          const SizedBox(width: 4),
          _TabPill(
            label: 'For You',
            selected: activeFeedType != 'following',
            onTap: () => onChanged('for_you'),
          ),
        ],
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TabPill({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? Colors.white.withValues(alpha: 0.16) : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                color: selected ? Colors.white : Colors.white60,
                fontSize: 13.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                shadows: const [Shadow(color: Colors.black54, blurRadius: 4)],
              ),
            ),
            const SizedBox(height: 2),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: 2.2,
              width: selected ? 18 : 0,
              decoration: BoxDecoration(
                color: AppColors.primaryYellow,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _HeaderIconButton({required this.icon, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.black.withValues(alpha: 0.42),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: Icon(icon, color: Colors.white, size: 18),
        ),
      ),
    );
  }
}
