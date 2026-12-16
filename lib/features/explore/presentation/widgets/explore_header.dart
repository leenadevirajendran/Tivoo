import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';

/// Floating header on the Explore Reels screen with title, upload, refresh, and search.
class ExploreHeader extends StatefulWidget {
  final VoidCallback? onBack;
  final String searchQuery;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback? onUpload;
  final VoidCallback? onRefresh;

  const ExploreHeader({
    super.key,
    this.onBack,
    required this.searchQuery,
    required this.onSearchChanged,
    this.onUpload,
    this.onRefresh,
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
      child: _searching ? _buildSearchBar() : _buildHeaderRow(),
    );
  }

  Widget _buildHeaderRow() {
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
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.36),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.explore_rounded, color: AppColors.primaryYellow, size: 15),
              SizedBox(width: 6),
              Text(
                'Reels',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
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
        if (widget.onRefresh != null) ...[
          _HeaderIconButton(
            icon: Icons.refresh_rounded,
            tooltip: 'Refresh reels',
            onTap: widget.onRefresh!,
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
