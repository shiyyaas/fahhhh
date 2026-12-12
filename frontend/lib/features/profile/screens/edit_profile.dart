import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

// Design
import 'package:fahhhh/core/theme_data/app_colors.dart';
import 'package:fahhhh/core/theme_data/app_radius.dart';
import 'package:fahhhh/core/theme_data/app_text_styles.dart';

// Providers
import 'package:fahhhh/features/auth/providers/auth_provider.dart';

// Widgets
import 'package:fahhhh/core/widgets/blue_btn.dart';
import '../../../core/widgets/app_back_header.dart';

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _emailController;
  late String _initialEmail;
  final _passwordController = TextEditingController();
  XFile? _pickedImage;
  Uint8List? _pickedImageBytes;
  bool _isUploading = false;

  @override
  void initState() {
    super.initState();
    final user = ref.read(authProvider).user;
    _nameController = TextEditingController(text: user?.name ?? '');
    _phoneController = TextEditingController(text: user?.phone ?? '');
    _initialEmail = user?.email ?? '';
    _emailController = TextEditingController(text: _initialEmail);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    try {
      final picker = ImagePicker();

      final XFile? picked = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 800,
      );

      if (picked == null) return;

      final bytes = await picked.readAsBytes();

      if (!mounted) return;

      setState(() {
        _pickedImage = picked;
        _pickedImageBytes = bytes;
      });
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Unable to select image: $e')));
    }
  }

  Widget _buildAvatar(String? imageUrl) {
    ImageProvider? provider;

    if (_pickedImageBytes != null) {
      provider = MemoryImage(_pickedImageBytes!);
    } else if (imageUrl != null && imageUrl.startsWith('http')) {
      provider = NetworkImage(imageUrl);
    } else if (imageUrl != null && imageUrl.isNotEmpty) {
      provider = AssetImage(imageUrl);
    }

    return GestureDetector(
      onTap: _isUploading ? null : _pickImage,
      child: Stack(
        alignment: Alignment.bottomRight,
        children: [
          CircleAvatar(
            radius: 55,
            backgroundColor: Colors.grey.shade300,
            backgroundImage: provider,
            child: provider == null
                ? const Icon(Icons.person, size: 60, color: Colors.white)
                : null,
          ),
          Container(
            decoration: const BoxDecoration(
              color: AppColors.primary,
              shape: BoxShape.circle,
            ),
            padding: const EdgeInsets.all(6),
            child: const Icon(Icons.camera_alt, size: 18, color: Colors.white),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;

    if (user == null) {
      return const Scaffold(
        body: Center(child: Text('No authenticated user session found.')),
      );
    }

    final changesEmail =
        _emailController.text.trim().toLowerCase() !=
        _initialEmail.trim().toLowerCase();

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            AppBackHeader(
              title: 'Edit Profile',
              onBack: () {
                if (!context.mounted) return;
                context.pop();
              },
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Column(
                          children: [
                            _buildAvatar(user.imageUrl),
                            const SizedBox(height: 8),
                            Text(
                              'Tap to change photo',
                              style: AppTextStyles.small.copyWith(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Modify your core credentials below',
                              style: AppTextStyles.small.copyWith(
                                fontSize: 14,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 30),

                      // NAME FIELD
                      _buildLabel('Full Name'),
                      const SizedBox(height: 6),
                      _buildTextFormField(
                        controller: _nameController,
                        hintText: 'Enter your name',
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Name cannot be empty';
                          }
                          if (value.trim().length < 2) {
                            return 'Please enter a valid name';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 20),

                      // EMAIL FIELD
                      _buildLabel('Email Address'),
                      const SizedBox(height: 6),
                      _buildTextFormField(
                        controller: _emailController,
                        hintText: 'Enter your email address',
                        keyboardType: TextInputType.emailAddress,
                        onChanged: (_) => setState(() {}),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Email address cannot be empty';
                          }
                          final trimmed = value.trim();
                          if (!trimmed.contains('@') ||
                              !trimmed.contains('.')) {
                            return 'Please enter a valid email address';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 20),

                      if (changesEmail) ...[
                        _buildLabel('Current Password'),
                        const SizedBox(height: 8),
                        _buildTextFormField(
                          controller: _passwordController,
                          hintText:
                              'Enter your current password to change your email',
                          obscureText: true,
                          validator: (value) => value == null || value.isEmpty
                              ? 'Current password is required'
                              : null,
                        ),
                        const SizedBox(height: 20),
                      ],

                      // PHONE FIELD
                      _buildLabel('Phone Number'),
                      const SizedBox(height: 6),
                      _buildTextFormField(
                        controller: _phoneController,
                        hintText: 'Enter your phone number',
                        keyboardType: TextInputType.phone,
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Phone number cannot be empty';
                          }
                          final trimmed = value.trim();
                          if (trimmed.length < 8) {
                            return 'Please enter a valid phone number';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 40),

                      // SAVE BUTTON
                      if (_isUploading)
                        const Center(child: CircularProgressIndicator())
                      else
                        BlueBtn(
                          text: "Save Changes",
                          onPressed: () async {
                            if (_formKey.currentState!.validate()) {
                              setState(() => _isUploading = true);
                              final messenger = ScaffoldMessenger.of(context);
                              final pickedImage = _pickedImage;
                              var savedProfile = false;
                              try {
                                await ref
                                    .read(authNotifierProvider.notifier)
                                    .updateProfile(
                                      name: _nameController.text.trim(),
                                      email: changesEmail
                                          ? _emailController.text.trim()
                                          : null,
                                      phone: _phoneController.text.trim(),
                                      currentPassword: changesEmail
                                          ? _passwordController.text
                                          : null,
                                    );
                                savedProfile = true;
                                if (!mounted) {
                                  if (pickedImage != null &&
                                      messenger.mounted) {
                                    messenger.showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Profile details saved. The avatar still needs to be uploaded.',
                                        ),
                                      ),
                                    );
                                  }
                                  return;
                                }
                                setState(() {
                                  _initialEmail =
                                      ref.read(authProvider).user?.email ??
                                      _initialEmail;
                                  _passwordController.clear();
                                });
                                if (pickedImage != null) {
                                  await ref
                                      .read(authNotifierProvider.notifier)
                                      .uploadAvatar(pickedImage);
                                }
                              } catch (e) {
                                if (!context.mounted) return;
                                final errorData = e is DioException
                                    ? e.response?.data
                                    : null;
                                final message = errorData is Map
                                    ? errorData['message'] as String?
                                    : null;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    backgroundColor: AppColors.danger,
                                    content: Text(
                                      savedProfile
                                          ? 'Profile details saved. Unable to upload the avatar.'
                                          : message ??
                                                (e is DioException
                                                    ? e.message
                                                    : null) ??
                                                'Unable to save profile.',
                                    ),
                                  ),
                                );
                                return;
                              } finally {
                                if (mounted) {
                                  setState(() => _isUploading = false);
                                }
                              }
                              if (!context.mounted) return;
                              context.pop();
                            }
                          },
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 14,
                          ),
                          mainAxisAlignment: MainAxisAlignment.center,
                        ),
                      const SizedBox(height: 20),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLabel(String label) {
    return Text(
      label,
      style: AppTextStyles.body.copyWith(
        fontSize: 16,
        color: AppColors.labelText,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  Widget _buildTextFormField({
    required TextEditingController controller,
    required String hintText,
    required String? Function(String?) validator,
    TextInputType keyboardType = TextInputType.text,
    bool obscureText = false,
    ValueChanged<String>? onChanged,
  }) {
    return TextFormField(
      cursorColor: AppColors.primary,
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscureText,
      onChanged: onChanged,
      validator: validator,
      decoration: InputDecoration(
        hintText: hintText,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          vertical: 12,
          horizontal: 16,
        ),
        hintStyle: AppTextStyles.small.copyWith(
          color: AppColors.hintText,
          fontSize: 14,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.pill),
          borderSide: const BorderSide(
            color: AppColors.enabledBorder,
            width: 2,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.pill),
          borderSide: const BorderSide(color: AppColors.border, width: 1),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.pill),
          borderSide: const BorderSide(color: AppColors.danger, width: 2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.pill),
          borderSide: const BorderSide(color: AppColors.danger, width: 2),
        ),
      ),
    );
  }
}
