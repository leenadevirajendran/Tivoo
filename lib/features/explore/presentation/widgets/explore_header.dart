import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/theme/app_colors.dart';

/// Floating header on the Reels screen: title and search. Pull down on the first reel to
/// refresh; uploading lives in the centre + button of the bottom bar.
class ExploreHeader extends StatefulWidget {
  final VoidCallback? onBack;
  final String searchQuery;
  final ValueChanged<String> onSearchChanged;

  const ExploreHeader({
    super.key,
    this.onBack,
    required this.searchQuery,
    required this.onSearchChanged,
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
        if (widget.onBack != null) ...[
          _HeaderIconButton(
            icon: Icons.arrow_back_ios_new_rounded,
            tooltip: 'Back',
            onTap: widget.onBack!,
          ),
          const SizedBox(width: 10),
        ] else
          const SizedBox(width: 4),
        Text(
          'Reels',
          style: GoogleFonts.outfit(
            color: Colors.white,
            fontSize: 24,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            shadows: const [Shadow(color: Color(0x99000000), blurRadius: 10)],
          ),
        ),
        const SizedBox(width: 6),
        Container(
          width: 6,
          height: 6,
          margin: const EdgeInsets.only(top: 8),
          decoration: const BoxDecoration(shape: BoxShape.circle, gradient: AppColors.vipGoldGradient),
        ),
        const Spacer(),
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
        child: ClipOval(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black.withValues(alpha: 0.30),
                border: Border.all(color: AppColors.primaryYellow.withValues(alpha: 0.35), width: 1),
              ),
              child: Icon(icon, color: Colors.white, size: 20),
            ),
          ),
        ),
      ),
    );
  }
}
