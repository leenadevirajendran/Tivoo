import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/custom_avatar.dart';
import '../../../../core/widgets/glow_icon_button.dart';
import '../../../../core/widgets/gradient_button.dart';
import '../../../profile/presentation/controllers/profile_controller.dart';
import '../../../profile/presentation/widgets/profile_photo_sheet.dart';

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameController;
  late final TextEditingController _usernameController;
  late final TextEditingController _bioController;
  final List<TextEditingController> _linkControllers = [];

  late String _initialName;
  late String _initialUsername;
  late String _initialBio;
  late List<String> _initialLinks;
  late String _initialGender;
  DateTime? _initialDob;
  late String _initialCategory;

  String _selectedGender = '';
  DateTime? _selectedDob;
  String _selectedCategory = '';

  Timer? _usernameDebounce;
  bool _checkingUsername = false;
  bool? _usernameAvailable;
  String? _usernameStatusMsg;
  String? _serverError;
  bool _isSaving = false;

  static const List<String> _genderOptions = [
    '',
    'Female',
    'Male',
    'Non-binary',
    'Prefer not to say',
    'Custom',
  ];

  static const List<String> _categoryOptions = [
    '',
    'Creator',
    'Entertainment',
    'Music',
    'Gaming',
    'Comedy',
    'Education',
    'Lifestyle',
    'Beauty & Fashion',
    'Fitness',
    'Technology',
    'Food & Travel',
  ];

  @override
  void initState() {
    super.initState();
    final profile = ref.read(profileControllerProvider).profile;
    _initialName = profile.name.trim();
    _initialUsername = profile.username.replaceAll('@', '').trim();
    _initialBio = profile.bio.trim();
    _initialLinks = List<String>.from(profile.links);
    _initialGender = profile.gender.trim();
    _initialDob = profile.dateOfBirth;
    _initialCategory = profile.category.trim();

    _nameController = TextEditingController(text: _initialName)
      ..addListener(_onFormChanged);
    _usernameController = TextEditingController(text: _initialUsername)
      ..addListener(_onUsernameChanged);
    _bioController = TextEditingController(text: _initialBio)
      ..addListener(_onFormChanged);

    for (final link in _initialLinks) {
      _linkControllers.add(
        TextEditingController(text: link)..addListener(_onFormChanged),
      );
    }

    _selectedGender = _initialGender;
    _selectedDob = _initialDob;
    _selectedCategory = _initialCategory;
  }

  @override
  void dispose() {
    _usernameDebounce?.cancel();
    _nameController.dispose();
    _usernameController.dispose();
    _bioController.dispose();
    for (final c in _linkControllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _onFormChanged() {
    if (mounted) {
      setState(() => _serverError = null);
    }
  }

  void _onUsernameChanged() {
    if (!mounted) return;
    setState(() => _serverError = null);

    _usernameDebounce?.cancel();
    final current = _cleanUsername(_usernameController.text);

    if (current == _initialUsername) {
      setState(() {
        _checkingUsername = false;
        _usernameAvailable = null;
        _usernameStatusMsg = null;
      });
      return;
    }

    if (!RegExp(r'^[a-zA-Z0-9._]{3,50}$').hasMatch(current)) {
      setState(() {
        _checkingUsername = false;
        _usernameAvailable = false;
        _usernameStatusMsg =
            'Use 3-50 letters, numbers, dots (.) or underscores (_).';
      });
      return;
    }

    setState(() {
      _checkingUsername = true;
      _usernameAvailable = null;
      _usernameStatusMsg = 'Checking availability...';
    });

    _usernameDebounce = Timer(const Duration(milliseconds: 400), () async {
      final res = await ref
          .read(profileControllerProvider.notifier)
          .checkUsernameAvailability(current);
      if (!mounted || _cleanUsername(_usernameController.text) != current) {
        return;
      }
      setState(() {
        _checkingUsername = false;
        if (res != null) {
          _usernameAvailable = res.available;
          _usernameStatusMsg = res.message.isNotEmpty
              ? res.message
              : (res.available
                  ? 'Username is available'
                  : 'Username is already taken');
        } else {
          _usernameAvailable = null;
          _usernameStatusMsg = null;
        }
      });
    });
  }

  String _cleanUsername(String raw) =>
      raw.replaceAll('@', '').trim().toLowerCase();

  List<String> get _currentLinks => _linkControllers
      .map((c) => c.text.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  bool get _hasChanges {
    if (_nameController.text.trim() != _initialName) return true;
    if (_cleanUsername(_usernameController.text) !=
        _initialUsername.toLowerCase()) {
      return true;
    }
    if (_bioController.text.trim() != _initialBio) return true;
    if (_selectedGender != _initialGender) return true;
    if (_selectedCategory != _initialCategory) return true;

    final aDob = _selectedDob;
    final bDob = _initialDob;
    final sameDob = (aDob == null && bDob == null) ||
        (aDob != null &&
            bDob != null &&
            aDob.year == bDob.year &&
            aDob.month == bDob.month &&
            aDob.day == bDob.day);
    if (!sameDob) return true;

    final nowLinks = _currentLinks;
    if (nowLinks.length != _initialLinks.length) return true;
    for (var i = 0; i < nowLinks.length; i++) {
      if (nowLinks[i] != _initialLinks[i]) return true;
    }
    return false;
  }

  bool get _canSave =>
      _hasChanges &&
      !_isSaving &&
      !_checkingUsername &&
      _usernameAvailable != false;

  void _addLinkField() {
    if (_linkControllers.length >= 5) return;
    setState(() {
      _linkControllers.add(TextEditingController()..addListener(_onFormChanged));
    });
  }

  void _removeLinkField(int index) {
    setState(() {
      final ctrl = _linkControllers.removeAt(index);
      ctrl.dispose();
    });
  }

  Future<void> _pickDateOfBirth() async {
    final now = DateTime.now();
    final initial = _selectedDob ?? DateTime(now.year - 18, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(now) ? now : initial,
      firstDate: DateTime(1920),
      lastDate: now,
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.dark(
              primary: AppColors.primaryYellow,
              onPrimary: Colors.black,
              surface: Color(0xFF15122C),
              onSurface: Colors.white,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDob = picked;
        _serverError = null;
      });
    }
  }

  Future<void> _openSelector({
    required String title,
    required List<String> options,
    required String current,
    required ValueChanged<String> onSelected,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          top: false,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              for (final opt in options)
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  title: Text(
                    opt.isEmpty ? 'None' : opt,
                    style: TextStyle(
                      color: opt == current
                          ? AppColors.primaryYellow
                          : AppColors.textPrimary,
                      fontWeight:
                          opt == current ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  trailing: opt == current
                      ? const Icon(
                          Icons.check_rounded,
                          color: AppColors.primaryYellow,
                        )
                      : null,
                  onTap: () {
                    Navigator.pop(ctx);
                    onSelected(opt);
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  String _formatDob(DateTime? d) {
    if (d == null) return '';
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  Future<void> _onSave() async {
    if (!_canSave) return;
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isSaving = true;
      _serverError = null;
    });

    final controller = ref.read(profileControllerProvider.notifier);
    final success = await controller.saveProfile(
      name: _nameController.text.trim(),
      username: _usernameController.text.replaceAll('@', '').trim(),
      bio: _bioController.text.trim(),
      links: _currentLinks,
      gender: _selectedGender,
      dateOfBirth: _selectedDob,
      clearDateOfBirth: _selectedDob == null && _initialDob != null,
      category: _selectedCategory,
    );

    if (!mounted) return;
    setState(() => _isSaving = false);

    if (success) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            backgroundColor: AppColors.cardBackground,
            behavior: SnackBarBehavior.floating,
            content: Row(
              children: [
                Icon(Icons.check_circle_rounded, color: AppColors.primaryYellow),
                SizedBox(width: 10),
                Text(
                  'Profile updated successfully.',
                  style: TextStyle(color: AppColors.textPrimary),
                ),
              ],
            ),
            duration: Duration(seconds: 2),
          ),
        );
      Navigator.pop(context);
    } else {
      final err =
          ref.read(profileControllerProvider).errorMessage ??
          'Failed to update profile. Please try again.';
      setState(() => _serverError = err);
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFFF453A),
            behavior: SnackBarBehavior.floating,
            content: Text(err),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileState = ref.watch(profileControllerProvider);
    final profile = profileState.profile;
    final canSave = _canSave;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: GlowIconButton(
          icon: Icons.arrow_back_ios_new_rounded,
          size: 38,
          backgroundColor: AppColors.cardBackground,
          iconColor: AppColors.textPrimary,
          onTap: () => Navigator.pop(context),
        ),
        title: const Text(
          'Edit Profile',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Avatar Section ("Edit picture" like Instagram)
              Center(
                child: Column(
                  children: [
                    GestureDetector(
                      onTap: profileState.isUploading
                          ? null
                          : () => showProfilePhotoOptionsSheet(
                              context,
                              ref,
                              avatarUrl: profile.avatarUrl,
                              displayName: profile.name.isNotEmpty
                                  ? profile.name
                                  : profile.username,
                              username: profile.username,
                            ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(3),
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: AppColors.storyRingGradient,
                            ),
                            child: CustomAvatar(
                              radius: 48,
                              imageUrl: profile.avatarUrl,
                              fallbackText: profile.name.isNotEmpty
                                  ? profile.name
                                  : profile.username,
                            ),
                          ),
                          if (profileState.isUploading)
                            Container(
                              width: 96,
                              height: 96,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.black.withValues(alpha: 0.55),
                              ),
                              child: const Center(
                                child: SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: AppColors.primaryYellow,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextButton(
                      onPressed: profileState.isUploading
                          ? null
                          : () => showProfilePhotoOptionsSheet(
                              context,
                              ref,
                              avatarUrl: profile.avatarUrl,
                              displayName: profile.name.isNotEmpty
                                  ? profile.name
                                  : profile.username,
                              username: profile.username,
                            ),
                      child: const Text(
                        'Edit picture',
                        style: TextStyle(
                          color: AppColors.primaryYellow,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // Name
              _buildTextField(
                controller: _nameController,
                label: 'Name',
                hint: 'Your display name',
                icon: Icons.person_outline_rounded,
                validator: (val) {
                  final v = val?.trim() ?? '';
                  if (v.length < 2) {
                    return 'Name must be at least 2 characters';
                  }
                  return null;
                },
              ),

              const SizedBox(height: 16),

              // Username + live availability indicator
              _buildTextField(
                controller: _usernameController,
                label: 'Username',
                hint: 'username',
                icon: Icons.alternate_email_rounded,
                suffix: _checkingUsername
                    ? const Padding(
                        padding: EdgeInsets.all(14),
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primaryYellow,
                          ),
                        ),
                      )
                    : _usernameAvailable == true
                    ? const Icon(
                        Icons.check_circle_rounded,
                        color: Color(0xFF34C759),
                        size: 20,
                      )
                    : _usernameAvailable == false
                    ? const Icon(
                        Icons.cancel_rounded,
                        color: Color(0xFFFF453A),
                        size: 20,
                      )
                    : null,
                validator: (val) {
                  final v = _cleanUsername(val ?? '');
                  if (!RegExp(r'^[a-zA-Z0-9._]{3,50}$').hasMatch(v)) {
                    return 'Use 3-50 letters, numbers, dots (.) or underscores (_)';
                  }
                  return null;
                },
              ),
              if (_usernameStatusMsg != null) ...[
                const SizedBox(height: 6),
                Text(
                  _usernameStatusMsg!,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _checkingUsername
                        ? AppColors.textSecondary
                        : (_usernameAvailable == true
                            ? const Color(0xFF34C759)
                            : const Color(0xFFFF453A)),
                  ),
                ),
              ],

              const SizedBox(height: 16),

              // Bio with explicit counter
              _buildTextField(
                controller: _bioController,
                label: 'Bio',
                hint: 'Tell people about yourself...',
                icon: Icons.edit_note_rounded,
                maxLines: 3,
                maxLength: 300,
              ),

              const SizedBox(height: 16),

              // Links
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Links',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (_linkControllers.length < 5)
                    TextButton.icon(
                      onPressed: _addLinkField,
                      icon: const Icon(
                        Icons.add_link_rounded,
                        size: 17,
                        color: AppColors.primaryYellow,
                      ),
                      label: const Text(
                        'Add link',
                        style: TextStyle(
                          color: AppColors.primaryYellow,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
              if (_linkControllers.isEmpty)
                GestureDetector(
                  onTap: _addLinkField,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.cardBackground,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.08),
                        width: 0.8,
                      ),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.link_rounded,
                          color: AppColors.primaryYellow,
                          size: 20,
                        ),
                        SizedBox(width: 12),
                        Text(
                          'Add external link or website',
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                Column(
                  children: [
                    for (var i = 0; i < _linkControllers.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: TextFormField(
                          controller: _linkControllers[i],
                          keyboardType: TextInputType.url,
                          style: const TextStyle(
                            fontSize: 14,
                            color: AppColors.textPrimary,
                          ),
                          decoration: _fieldDecoration(
                            hint: 'https://example.com',
                            icon: Icons.link_rounded,
                            suffix: IconButton(
                              onPressed: () => _removeLinkField(i),
                              icon: const Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),

              const SizedBox(height: 16),

              // Gender
              _buildSelectorField(
                label: 'Gender',
                value: _selectedGender.isEmpty ? 'Select gender' : _selectedGender,
                isPlaceholder: _selectedGender.isEmpty,
                icon: Icons.wc_rounded,
                onTap: () => _openSelector(
                  title: 'Gender',
                  options: _genderOptions,
                  current: _selectedGender,
                  onSelected: (v) => setState(() {
                    _selectedGender = v;
                    _serverError = null;
                  }),
                ),
              ),

              const SizedBox(height: 16),

              // Date of birth
              _buildSelectorField(
                label: 'Date of birth',
                value: _selectedDob == null
                    ? 'Select date of birth'
                    : _formatDob(_selectedDob),
                isPlaceholder: _selectedDob == null,
                icon: Icons.cake_outlined,
                onTap: _pickDateOfBirth,
                onClear: _selectedDob != null
                    ? () => setState(() {
                          _selectedDob = null;
                          _serverError = null;
                        })
                    : null,
              ),

              const SizedBox(height: 16),

              // Category
              _buildSelectorField(
                label: 'Category',
                value: _selectedCategory.isEmpty
                    ? 'Select creator category'
                    : _selectedCategory,
                isPlaceholder: _selectedCategory.isEmpty,
                icon: Icons.category_outlined,
                onTap: () => _openSelector(
                  title: 'Creator Category',
                  options: _categoryOptions,
                  current: _selectedCategory,
                  onSelected: (v) => setState(() {
                    _selectedCategory = v;
                    _serverError = null;
                  }),
                ),
              ),

              if (_serverError != null) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0x22FF453A),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0x88FF453A)),
                  ),
                  child: Text(
                    _serverError!,
                    style: const TextStyle(
                      color: Color(0xFFFF6961),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 28),

              Opacity(
                opacity: canSave ? 1.0 : 0.42,
                child: GradientButton(
                  text: 'Save',
                  isLoading: _isSaving,
                  onPressed: canSave ? _onSave : null,
                ),
              ),

              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSelectorField({
    required String label,
    required String value,
    required bool isPlaceholder,
    required IconData icon,
    required VoidCallback onTap,
    VoidCallback? onClear,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              color: AppColors.cardBackground,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.08),
                width: 0.8,
              ),
            ),
            child: Row(
              children: [
                Icon(icon, color: AppColors.primaryYellow, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    value,
                    style: TextStyle(
                      color: isPlaceholder
                          ? AppColors.textMuted
                          : AppColors.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (onClear != null)
                  GestureDetector(
                    onTap: onClear,
                    child: const Padding(
                      padding: EdgeInsets.only(right: 6),
                      child: Icon(
                        Icons.close_rounded,
                        color: AppColors.textSecondary,
                        size: 18,
                      ),
                    ),
                  ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.textSecondary,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  InputDecoration _fieldDecoration({
    required String hint,
    required IconData icon,
    Widget? suffix,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 14),
      filled: true,
      fillColor: AppColors.cardBackground,
      prefixIcon: Icon(icon, color: AppColors.primaryYellow, size: 20),
      suffixIcon: suffix,
      counterStyle: const TextStyle(color: AppColors.textMuted, fontSize: 11),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(
          color: Colors.white.withValues(alpha: 0.08),
          width: 0.8,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(
          color: AppColors.primaryYellow,
          width: 1.2,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Colors.redAccent, width: 1),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Colors.redAccent, width: 1.2),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    int maxLines = 1,
    int? maxLength,
    TextInputType? keyboardType,
    Widget? suffix,
    String? Function(String?)? validator,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: controller,
          maxLines: maxLines,
          maxLength: maxLength,
          keyboardType: keyboardType,
          validator: validator,
          style: const TextStyle(
            fontSize: 14.5,
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w500,
          ),
          decoration: _fieldDecoration(
            hint: hint,
            icon: icon,
            suffix: suffix,
          ),
        ),
      ],
    );
  }
}
