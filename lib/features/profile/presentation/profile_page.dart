import '../../../shared/widgets/profile_share_actions.dart';
import '../../../shared/widgets/photo_preview.dart';
import '../../../core/utils/open_web_link.dart';
import '../../../core/repositories/feed_repository.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/models/booking_visibility.dart';
import '../../../core/models/profile.dart';
import '../../../core/models/work.dart';
import '../../../core/repositories/profile_repository.dart';
import '../../../core/utils/event_day_display.dart';
import '../../../core/utils/error_message.dart';
import '../../../core/utils/upload_image_data.dart';
import '../../../core/utils/user_action.dart';
import '../../../core/utils/public_app_link.dart';
import '../../../core/utils/participant_role_style.dart';
import '../../../core/utils/picked_image_provider.dart';
import '../../../shared/widgets/cos_ui.dart';
import '../../../shared/widgets/mimi_mascot.dart';
import '../../../core/providers/same_work_providers.dart';
import '../../../core/providers/partner_discovery_providers.dart';
import '../../social/presentation/friendship_widgets.dart'
    show refreshFriendships;
import '../../../core/theme/app_theme.dart';
import '../../works/presentation/work_selector.dart';
import 'profile_readiness_celebration.dart';

const _profileRegionOptions = ['北部', '中部', '南部', '離島', '海外'];
const _genderLabels = {'male': '生理男', 'female': '生理女', 'private': '不公開'};
const _bookingVisibilityLabels = {'public': '全部人', 'circle': '僅小圈圈'};
const _profileRoleOptions = ['coser', 'photographer', 'manager', 'self'];

final bookingFollowersProvider =
    FutureProvider.autoDispose<List<BookingFollowerGroup>>((ref) {
      return ref.watch(profileRepositoryProvider).fetchBookingFollowers();
    });

final blockedUsersProvider = FutureProvider.autoDispose<List<BlockedUser>>((
  ref,
) {
  return ref.watch(profileRepositoryProvider).fetchBlockedUsers();
});

class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key, this.isVisible = true});

  final bool isVisible;

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  final _nickname = TextEditingController();
  final _facebook = TextEditingController();
  final _bio = TextEditingController();
  final _age = TextEditingController();
  bool _agePublic = true;
  final _landmine = TextEditingController();
  String _avatarUrl = '';
  XFile? _pickedAvatar;
  List<WorkTag> _deepPitWorks = const [];
  List<WorkTag> _shallowPitWorks = const [];
  List<String> _regions = const [];
  List<String> _travelRegions = const [];
  bool _travelSameRegion = false;
  String _gender = 'private';
  List<String> _profileRoles = const [];
  String _bookingVisibility = 'public';
  List<String> _otherPhotoUrls = const [];
  final List<XFile?> _pickedOtherPhotos = List<XFile?>.filled(3, null);
  late Future<UserProfile?> _profileFuture;
  ProfileOperation? _profileOperation;
  bool _initialized = false;
  bool _editing = false;
  bool _saving = false;
  String? _saveError;
  String? _editTarget;
  final _fieldKeys = {
    for (final label in [
      '暱稱',
      '頭像',
      '自介',
      '身份',
      '座標',
      '跑場',
      '深坑',
      '淺坑',
      '照片',
      '場次安全',
      '雷點',
    ])
      label: GlobalKey(),
  };

  @override
  void initState() {
    super.initState();
    _profileFuture = _fetchProfile();
  }

  @override
  void dispose() {
    _profileOperation?.cancel();
    _nickname.dispose();
    _facebook.dispose();
    _bio.dispose();
    _age.dispose();
    _landmine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _profileFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const _ProfileLoadingState();
        }
        if (snapshot.hasError || snapshot.data == null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.wifi_off_outlined, size: 40),
                  const SizedBox(height: 12),
                  Text(
                    snapshot.hasError
                        ? '名片載入失敗：${userFacingError(snapshot.error!)}'
                        : '無法取得名片資料',
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => setState(() {
                      _profileFuture = _fetchProfile();
                    }),
                    icon: const Icon(Icons.refresh),
                    label: const Text('重試'),
                  ),
                ],
              ),
            ),
          );
        }
        final profile = snapshot.data!;
        if (!_initialized) {
          _loadProfile(profile);
        }

        return Column(
          children: [
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.all(16),
                children: [
                  CosPageHeader(
                    title: '我的名片',
                    subtitle: '在場次裡，讓彼此更好認',
                    leading: const CosIconBubble(icon: Icons.badge_outlined),
                    actions: [
                      IconButton(
                        tooltip: '設定',
                        onPressed: () => context.push('/settings'),
                        icon: const Icon(Icons.settings_outlined),
                      ),
                      IconButton.filledTonal(
                        tooltip: '分享個人資訊',
                        onPressed: () => _showShareSheet(context, profile),
                        icon: const Icon(Icons.qr_code_2),
                      ),
                      IconButton.filledTonal(
                        tooltip: '掃描個人 QRCode',
                        onPressed: () => context.push('/scan-profile'),
                        icon: const Icon(Icons.qr_code_scanner),
                      ),
                      IconButton.filled(
                        tooltip: _editing ? '取消編輯' : '編輯',
                        onPressed: _saving
                            ? null
                            : () {
                                setState(() {
                                  if (_editing) _loadProfile(profile);
                                  _editTarget = null;
                                  _saveError = null;
                                  _editing = !_editing;
                                });
                              },
                        icon: Icon(_editing ? Icons.close : Icons.edit),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    child: _editing
                        ? AbsorbPointer(
                            absorbing: _saving,
                            child: _EditProfileForm(
                              key: const ValueKey('profile-edit'),
                              avatarUrl: _avatarUrl,
                              pickedAvatar: _pickedAvatar,
                              nickname: _nickname,
                              facebook: _facebook,
                              bio: _bio,
                              age: _age,
                              agePublic: _agePublic,
                              onAgePublicChanged: (value) =>
                                  setState(() => _agePublic = value),
                              landmine: _landmine,
                              deepPitWorks: _deepPitWorks,
                              shallowPitWorks: _shallowPitWorks,
                              regions: _regions,
                              travelRegions: _travelRegions,
                              travelSameRegion: _travelSameRegion,
                              gender: _gender,
                              profileRoles: _profileRoles,
                              bookingVisibility: _bookingVisibility,
                              otherPhotoUrls: _otherPhotoUrls,
                              pickedOtherPhotos: _pickedOtherPhotos,
                              onPickAvatar: _pickAvatar,
                              onDeepPitWorksChanged: (works) =>
                                  setState(() => _deepPitWorks = works),
                              onShallowPitWorksChanged: (works) =>
                                  setState(() => _shallowPitWorks = works),
                              onRegionsChanged: (regions) =>
                                  setState(() => _regions = regions),
                              onTravelRegionsChanged: (regions) => setState(() {
                                _travelRegions = regions;
                                _travelSameRegion = _sameStringSet(
                                  _regions,
                                  regions,
                                );
                              }),
                              onUseSameRegions: () => setState(() {
                                _travelRegions = List<String>.from(_regions);
                                _travelSameRegion = _regions.isNotEmpty;
                              }),
                              onGenderChanged: (value) =>
                                  setState(() => _gender = value),
                              onProfileRolesChanged: (roles) =>
                                  setState(() => _profileRoles = roles),
                              onBookingVisibilityChanged: (value) =>
                                  setState(() => _bookingVisibility = value),
                              onPickOtherPhoto: _pickOtherPhoto,
                              onRemoveOtherPhoto: _removeOtherPhoto,
                              saving: _saving,
                              fieldKeys: _fieldKeys,
                              initialTarget: _editTarget,
                            ),
                          )
                        : _ProfileSummary(
                            key: const ValueKey('profile-summary'),
                            profile: profile,
                            onEditItem: _editProfileItem,
                            onShare: () => _showShareSheet(context, profile),
                          ),
                  ),
                ],
              ),
            ),
            if (_editing)
              Material(
                key: const ValueKey('profile-save-bar'),
                color: Theme.of(context).colorScheme.surfaceContainerLowest,
                child: SafeArea(
                  top: false,
                  minimum: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: SizedBox(
                    width: double.infinity,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_saveError != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              _saveError!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        _ProfileSaveButton(
                          saving: _saving,
                          onPressed: _saving
                              ? null
                              : () => _saveProfile(context, profile),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Future<UserProfile?> _fetchProfile() async {
    _profileOperation?.cancel();
    final operation = ref.read(profileRepositoryProvider).beginOperation();
    _profileOperation = operation;
    return operation.currentProfile();
  }

  Future<void> _editProfileItem(String label) async {
    setState(() {
      _editTarget = label;
      _saveError = null;
      _editing = true;
    });
    // The outgoing summary must stop determining the scroll extent first.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !_editing || _editTarget != label) return;
    final target = _fieldKeys[label]?.currentContext;
    if (target != null && target.mounted) {
      await Scrollable.ensureVisible(
        target,
        alignment: 0.08,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _loadProfile(UserProfile profile) {
    _nickname.text = profile.nickname;
    _facebook.text = profile.facebookUrl;
    _bio.text = profile.bio;
    _age.text = profile.age;
    _agePublic = profile.agePublic;
    _landmine.text = profile.landmine;
    _avatarUrl = profile.avatarUrl;
    _pickedAvatar = null;
    _deepPitWorks = profile.deepPitWorks;
    _shallowPitWorks = profile.shallowPitWorks;
    _regions = profile.regions;
    _travelRegions = profile.travelRegions;
    _travelSameRegion = profile.travelSameRegion;
    _gender = _genderLabels.containsKey(profile.gender)
        ? profile.gender
        : 'private';
    _profileRoles = _normalizeProfileRoles(profile.profileRoles);
    _bookingVisibility =
        _bookingVisibilityLabels.containsKey(profile.bookingVisibility)
        ? profile.bookingVisibility
        : 'public';
    _otherPhotoUrls = List<String>.from(profile.otherPhotoUrls.take(3));
    for (var index = 0; index < _pickedOtherPhotos.length; index += 1) {
      _pickedOtherPhotos[index] = null;
    }
    _initialized = true;
  }

  Future<void> _saveProfile(BuildContext context, UserProfile profile) async {
    var becameReady = false;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final repository = _profileOperation!;
      repository.checkActive();
      var avatarUrl = _avatarUrl;
      final pickedAvatar = _pickedAvatar;
      if (pickedAvatar != null) {
        final image = await readUploadImage(pickedAvatar);
        repository.checkActive();
        final uploadedUrl = await repository.uploadImage(
          bytes: image.bytes,
          mimeType: image.mimeType,
        );
        if (uploadedUrl.isNotEmpty) {
          avatarUrl = uploadedUrl;
          _avatarUrl = uploadedUrl;
          _pickedAvatar = null;
        }
      }
      final otherPhotoUrls = List<String>.from(_otherPhotoUrls);
      while (otherPhotoUrls.length < 3) {
        otherPhotoUrls.add('');
      }
      for (var index = 0; index < _pickedOtherPhotos.length; index += 1) {
        final picked = _pickedOtherPhotos[index];
        if (picked == null) continue;
        final image = await readUploadImage(picked);
        repository.checkActive();
        final uploadedUrl = await repository.uploadImage(
          bytes: image.bytes,
          mimeType: image.mimeType,
        );
        if (uploadedUrl.isNotEmpty) {
          otherPhotoUrls[index] = uploadedUrl;
          while (_otherPhotoUrls.length <= index) {
            _otherPhotoUrls.add('');
          }
          _otherPhotoUrls[index] = uploadedUrl;
          _pickedOtherPhotos[index] = null;
        }
      }

      final saved = await repository.saveProfile(
        profile.copyWith(
          nickname: _nickname.text.trim(),
          avatarUrl: avatarUrl,
          facebookUrl: _facebook.text.trim(),
          bio: _bio.text.trim(),
          deepPitWorks: _deepPitWorks,
          shallowPitWorks: _shallowPitWorks,
          age: _age.text.trim(),
          agePublic: _agePublic,
          regions: _regions,
          travelRegions: _travelRegions,
          travelSameRegion: _travelSameRegion,
          landmine: _landmine.text.trim(),
          gender: _gender,
          profileRoles: _profileRoles,
          bookingVisibility: _bookingVisibility,
          otherPhotoUrls: otherPhotoUrls
              .map((url) => url.trim())
              .where((url) => url.isNotEmpty)
              .take(3)
              .toList(),
        ),
      );
      if (!mounted) return;
      ref.invalidate(feedRevisionProvider);
      ref.invalidate(sameWorkUsersProvider);
      ref.invalidate(partnerWorksProvider);
      ref.invalidate(partnerWorkUsersProvider);
      setState(() {
        _editing = false;
        _loadProfile(saved);
        _profileFuture = Future.value(saved);
      });
      becameReady =
          _profileReadinessCues(profile).any((cue) => !cue.ready) &&
          _profileReadinessCues(saved).every((cue) => cue.ready);
    } catch (error) {
      if (!context.mounted) return;
      setState(() => _saveError = '個人資訊儲存失敗：${userFacingError(error)}');
      return;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!context.mounted ||
        !widget.isVisible ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    if (becameReady) {
      FocusManager.instance.primaryFocus?.unfocus();
      showDialog<void>(
        context: context,
        animationStyle: MediaQuery.disableAnimationsOf(context)
            ? AnimationStyle.noAnimation
            : null,
        builder: (_) => const ProfileReadinessCelebration(),
      );
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已同步更新個人資訊')));
    }
  }

  Future<void> _pickAvatar() async {
    final image = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 82,
    );
    if (image == null || !mounted) return;
    if (!await _validatePickedImage(image)) return;
    setState(() {
      _avatarUrl = image.path;
      _pickedAvatar = image;
    });
  }

  Future<void> _pickOtherPhoto(int index) async {
    final image = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 82,
    );
    if (image == null || !mounted) return;
    if (!await _validatePickedImage(image)) return;
    setState(() {
      while (_otherPhotoUrls.length <= index) {
        _otherPhotoUrls = [..._otherPhotoUrls, ''];
      }
      _otherPhotoUrls[index] = image.path;
      _pickedOtherPhotos[index] = image;
    });
  }

  void _removeOtherPhoto(int index) {
    setState(() {
      if (index < _otherPhotoUrls.length) {
        final urls = List<String>.from(_otherPhotoUrls);
        urls[index] = '';
        _otherPhotoUrls = urls;
      }
      _pickedOtherPhotos[index] = null;
    });
  }

  Future<bool> _validatePickedImage(XFile image) async {
    try {
      await readUploadImage(image);
      return mounted;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
      return false;
    }
  }

  bool _sameStringSet(List<String> left, List<String> right) {
    return left.length == right.length && left.every(right.contains);
  }

  List<String> _normalizeProfileRoles(List<String> roles) {
    return [
      for (final role in _profileRoleOptions)
        if (roles.contains(role)) role,
    ];
  }

  void _showShareSheet(BuildContext context, UserProfile profile) {
    if (profile.publicCode.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('尚未取得分享碼，請稍後再試')));
      return;
    }
    final url = publicAppLink('/profiles/${profile.publicCode}');
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.9,
            ),
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: CosGradientPanel(
                  icon: Icons.qr_code_2,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CosSectionHeader(
                        title: '分享 Cos 名片',
                        subtitle: '讓同好掃描後快速看見你的坑單和照片牆',
                        icon: Icons.badge_outlined,
                      ),
                      const SizedBox(height: 16),
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 238),
                          child: AspectRatio(
                            aspectRatio: 1,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(
                                  CosUi.radiusLg,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: QrImageView(
                                  data: url,
                                  version: QrVersions.auto,
                                  backgroundColor: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        profile.nickname.isEmpty
                            ? 'CosCircle 名片'
                            : profile.nickname,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        url,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      ProfileShareActions(
                        url: url,
                        nickname: profile.nickname.isEmpty
                            ? 'CosCircle'
                            : profile.nickname,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ProfileSummary extends StatelessWidget {
  const _ProfileSummary({
    super.key,
    required this.profile,
    required this.onEditItem,
    required this.onShare,
  });

  final UserProfile profile;
  final ValueChanged<String> onEditItem;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CosReveal(
          child: _ProfileHeroCard(profile: profile, onShare: onShare),
        ),
        const SizedBox(height: 14),
        if (_profileReadinessCues(profile).any((cue) => !cue.ready)) ...[
          CosReveal(
            delay: const Duration(milliseconds: 45),
            child: _ProfileReadinessCard(
              profile: profile,
              onEditItem: onEditItem,
            ),
          ),
          const SizedBox(height: 12),
        ],
        CosReveal(
          delay: const Duration(milliseconds: 60),
          child: _ProfileConnectionSignalCard(
            profile: profile,
            onEditItem: onEditItem,
          ),
        ),
        const SizedBox(height: 12),
        CosReveal(
          delay: const Duration(milliseconds: 75),
          child: _BookingPrivacyDashboard(
            profile: profile,
            onEdit: () => onEditItem('場次安全'),
          ),
        ),
        const SizedBox(height: 12),
        CosReveal(
          delay: const Duration(milliseconds: 90),
          child: CosCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CosSectionHeader(
                  title: '交流資訊',
                  subtitle: '讓同好知道怎麼和你開話題',
                  icon: Icons.forum_outlined,
                ),
                const SizedBox(height: 12),
                _InfoTile(
                  icon: Icons.article_outlined,
                  label: '自我介紹',
                  value: profile.bio.isEmpty ? '尚未填寫自我介紹' : profile.bio,
                ),
                _InfoTile(
                  icon: Icons.cake_outlined,
                  label: '年齡',
                  value: profile.ageLabel,
                ),
                _InfoTile(
                  icon: Icons.explore_outlined,
                  label: '座標',
                  value: profile.regions.isEmpty
                      ? '尚未設定'
                      : profile.regions.join('、'),
                ),
                _InfoTile(
                  icon: Icons.directions_run_outlined,
                  label: '跑場範圍',
                  value: profile.travelRegions.isEmpty
                      ? '尚未設定'
                      : profile.travelRegions.join('、'),
                ),
                _InfoTile(
                  icon: Icons.facebook,
                  label: 'Facebook',
                  onTap: profile.facebookUrl.isEmpty
                      ? null
                      : () => openWebLink(context, profile.facebookUrl),
                  value: profile.facebookUrl.isEmpty
                      ? '尚未設定'
                      : profile.facebookUrl,
                ),
                _InfoTile(
                  icon: Icons.warning_amber_outlined,
                  label: '雷點',
                  value: profile.landmine.isEmpty ? '尚未填寫' : profile.landmine,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        CosReveal(
          delay: const Duration(milliseconds: 140),
          child: CosCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CosSectionHeader(
                  title: '坑單',
                  subtitle: '深坑是最好開口的共同語言',
                  icon: Icons.label_important_outline,
                ),
                const SizedBox(height: 12),
                _WorkTagSection(
                  title: '深坑',
                  emptyText: '尚未新增深坑',
                  works: profile.deepPitWorks,
                  color: scheme.primary,
                ),
                const SizedBox(height: 12),
                _WorkTagSection(
                  title: '淺坑',
                  emptyText: '尚未新增淺坑',
                  works: profile.shallowPitWorks,
                  color: scheme.secondary,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        CosReveal(
          delay: const Duration(milliseconds: 190),
          child: CosCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CosSectionHeader(
                  title: '照片牆',
                  subtitle: '用代表作讓同好在現場更快認出你',
                  icon: Icons.photo_library_outlined,
                ),
                const SizedBox(height: 12),
                if (profile.otherPhotoUrls.isEmpty)
                  const _PhotoEmptyState()
                else
                  _OtherPhotoGrid(photoUrls: profile.otherPhotoUrls),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ProfileLoadingState extends StatelessWidget {
  const _ProfileLoadingState();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const CosPageHeader(
          title: 'Cos 名片',
          subtitle: '正在整理你的同好識別資料',
          leading: CosIconBubble(icon: Icons.badge_outlined),
        ),
        const SizedBox(height: 12),
        CosGradientPanel(
          icon: Icons.theater_comedy_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 94,
                    height: 94,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLowest.withValues(
                        alpha: 0.62,
                      ),
                      borderRadius: BorderRadius.circular(CosUi.radiusXl),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _ProfileSkeletonLine(widthFactor: 0.42),
                        const SizedBox(height: 10),
                        _ProfileSkeletonLine(widthFactor: 0.86, height: 22),
                        const SizedBox(height: 10),
                        _ProfileSkeletonLine(widthFactor: 0.62),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: const [
                  Expanded(child: _ProfileSkeletonMetric()),
                  SizedBox(width: 8),
                  Expanded(child: _ProfileSkeletonMetric()),
                  SizedBox(width: 8),
                  Expanded(child: _ProfileSkeletonMetric()),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const CosCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ProfileSkeletonLine(widthFactor: 0.42, height: 18),
              SizedBox(height: 14),
              _ProfileSkeletonLine(widthFactor: 0.95),
              SizedBox(height: 10),
              _ProfileSkeletonLine(widthFactor: 0.72),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProfileSkeletonMetric extends StatelessWidget {
  const _ProfileSkeletonMetric();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest.withValues(alpha: 0.48),
        borderRadius: BorderRadius.circular(CosUi.radiusMd),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.3)),
      ),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _ProfileSkeletonLine(widthFactor: 0.58, height: 16),
            SizedBox(height: 8),
            _ProfileSkeletonLine(widthFactor: 0.82, height: 10),
          ],
        ),
      ),
    );
  }
}

class _ProfileSkeletonLine extends StatelessWidget {
  const _ProfileSkeletonLine({required this.widthFactor, this.height = 12});

  final double widthFactor;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FractionallySizedBox(
      widthFactor: widthFactor,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.onSurface.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(CosUi.radiusSm),
        ),
        child: SizedBox(height: height),
      ),
    );
  }
}

class _ProfileHeroCard extends StatelessWidget {
  const _ProfileHeroCard({required this.profile, required this.onShare});

  final UserProfile profile;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CosCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(CosUi.radiusXl),
                  color: scheme.secondary,
                  boxShadow: [CosUi.softShadow(scheme.primary)],
                ),
                child: MimiAvatar(
                  radius: 36,
                  backgroundColor: scheme.surfaceContainerLowest,
                  image: pickedImageProvider(profile.avatarUrl),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profile.nickname.isEmpty ? '尚未設定暱稱' : profile.nickname,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w900, height: 1.02),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      profile.bio.isEmpty ? '寫下一句自介，讓同好認識你' : profile.bio,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: _ProfileRoleBadgeWrap(roles: profile.profileRoles),
          ),
          const SizedBox(height: 12),
          _ProfileSignalRow(profile: profile),
          if (profile.publicCode.isNotEmpty) ...[
            const SizedBox(height: 14),
            _ProfileQrInvite(profile: profile, onShare: onShare),
          ],
        ],
      ),
    );
  }
}

List<_ProfileReadinessCue> _profileReadinessCues(UserProfile profile) => [
  _ProfileReadinessCue(
    label: '暱稱',
    ready: profile.nickname.trim().isNotEmpty,
    icon: Icons.badge_outlined,
  ),
  _ProfileReadinessCue(
    label: '頭像',
    ready: profile.avatarUrl.trim().isNotEmpty,
    icon: Icons.face_retouching_natural_outlined,
  ),
  _ProfileReadinessCue(
    label: '自介',
    ready: profile.bio.trim().isNotEmpty,
    icon: Icons.article_outlined,
  ),
  _ProfileReadinessCue(
    label: '身份',
    ready: profile.profileRoles.isNotEmpty,
    icon: Icons.diversity_3_outlined,
  ),
  _ProfileReadinessCue(
    label: '座標',
    ready: profile.regions.isNotEmpty,
    icon: Icons.explore_outlined,
  ),
  _ProfileReadinessCue(
    label: '跑場',
    ready: profile.travelRegions.isNotEmpty,
    icon: Icons.directions_run_outlined,
  ),
  _ProfileReadinessCue(
    label: '深坑',
    ready: profile.deepPitWorks.isNotEmpty,
    icon: Icons.label_important_outline,
  ),
  _ProfileReadinessCue(
    label: '淺坑',
    ready: profile.shallowPitWorks.isNotEmpty,
    icon: Icons.sell_outlined,
  ),
  _ProfileReadinessCue(
    label: '照片',
    ready: profile.otherPhotoUrls.isNotEmpty,
    icon: Icons.photo_library_outlined,
  ),
];

class _ProfileReadinessCard extends StatelessWidget {
  const _ProfileReadinessCard({
    required this.profile,
    required this.onEditItem,
  });

  final UserProfile profile;
  final ValueChanged<String> onEditItem;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cues = _profileReadinessCues(profile);
    final readyCount = cues.where((cue) => cue.ready).length;
    final progress = readyCount / cues.length;
    final nextCue = cues.where((cue) => !cue.ready).firstOrNull;

    return CosCard(
      color: scheme.tertiaryContainer,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CosIconBubble(
                icon: Icons.radar_outlined,
                color: scheme.secondary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '認親準備度',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      nextCue == null ? '名片準備好了' : '下一步：${nextCue.label}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '$readyCount/${cues.length}',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(CosUi.radiusSm),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: scheme.surfaceContainerHighest,
              color: scheme.primary,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final cue in cues)
                _ProfileReadinessChip(
                  cue: cue,
                  color: scheme.primary,
                  onTap: () => onEditItem(cue.label),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProfileRoleBadgeWrap extends StatelessWidget {
  const _ProfileRoleBadgeWrap({required this.roles});

  final List<String> roles;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final normalized = [
      for (final role in _profileRoleOptions)
        if (roles.contains(role)) role,
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (normalized.isEmpty)
          _ProfileRolePill(
            label: '身份待補',
            icon: Icons.diversity_3_outlined,
            color: scheme.primary,
          )
        else
          for (final role in normalized)
            _ProfileRolePill(
              label: participantRoleLabel(role),
              icon: participantRoleIcon(role),
              color: participantRoleColorForScheme(role, scheme),
            ),
      ],
    );
  }
}

class _ProfileRolePill extends StatelessWidget {
  const _ProfileRolePill({
    required this.label,
    required this.icon,
    required this.color,
  });

  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final foreground =
        ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : AppTheme.ink;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(CosUi.radiusMd),
        border: Border.all(color: color.withValues(alpha: 0.62), width: 1.4),
        boxShadow: [CosUi.softShadow(color)],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22, color: foreground),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                label,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileReadinessCue {
  const _ProfileReadinessCue({
    required this.label,
    required this.ready,
    required this.icon,
  });

  final String label;
  final bool ready;
  final IconData icon;
}

class _ProfileReadinessChip extends StatelessWidget {
  const _ProfileReadinessChip({
    required this.cue,
    required this.color,
    required this.onTap,
  });

  final _ProfileReadinessCue cue;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = cue.ready ? color : scheme.onSurfaceVariant;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('profile-readiness-${cue.label}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(CosUi.radiusSm),
        child: Ink(
          decoration: BoxDecoration(
            color: accent.withValues(alpha: cue.ready ? 0.12 : 0.06),
            borderRadius: BorderRadius.circular(CosUi.radiusSm),
            border: Border.all(color: accent.withValues(alpha: 0.22)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  cue.ready ? Icons.check_circle : cue.icon,
                  size: 15,
                  color: accent,
                ),
                const SizedBox(width: 5),
                Text(
                  cue.label,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: cue.ready
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileConnectionSignalCard extends StatelessWidget {
  const _ProfileConnectionSignalCard({
    required this.profile,
    required this.onEditItem,
  });

  final UserProfile profile;
  final ValueChanged<String> onEditItem;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final favoriteWork =
        profile.deepPitWorks.firstOrNull ?? profile.shallowPitWorks.firstOrNull;
    final travelText = profile.travelRegions.isNotEmpty
        ? profile.travelRegions.join('、')
        : profile.regions.isNotEmpty
        ? profile.regions.join('、')
        : '尚未設定跑場';
    final boundaryText = profile.landmine.trim().isEmpty
        ? '尚未填寫雷點'
        : profile.landmine.trim();

    return CosCard(
      key: const ValueKey('profile-signals-edit'),
      onTap: () => onEditItem('深坑'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: CosSectionHeader(
                  title: '同好訊號',
                  subtitle: '把最容易開場的資訊排在一起',
                  icon: Icons.diversity_3_outlined,
                ),
              ),
              IconButton(
                tooltip: '編輯同好訊號',
                onPressed: () => onEditItem('深坑'),
                icon: const Icon(Icons.edit_outlined),
              ),
            ],
          ),
          const SizedBox(height: 12),
          InkWell(
            key: const ValueKey('profile-signal-works'),
            onTap: () => onEditItem(
              profile.deepPitWorks.isEmpty && profile.shallowPitWorks.isNotEmpty
                  ? '淺坑'
                  : '深坑',
            ),
            borderRadius: BorderRadius.circular(CosUi.radiusMd),
            child: _ProfileConnectionHero(
              title: favoriteWork == null ? '等你補上主坑' : favoriteWork.name,
              subtitle: favoriteWork == null
                  ? '深坑或淺坑會成為同好最快的開場點'
                  : profile.deepPitWorks.contains(favoriteWork)
                  ? '主坑訊號，最適合拿來找同作品同好'
                  : '淺坑訊號，適合讓同好知道你也有興趣',
              color: scheme.primary,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  key: const ValueKey('profile-signal-travel'),
                  onTap: () => onEditItem('跑場'),
                  borderRadius: BorderRadius.circular(CosUi.radiusMd),
                  child: _ProfileSignalCueTile(
                    icon: Icons.directions_run_outlined,
                    label: '跑場',
                    value: travelText,
                    color: scheme.secondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: InkWell(
                  key: const ValueKey('profile-signal-photos'),
                  onTap: () => onEditItem('照片'),
                  borderRadius: BorderRadius.circular(CosUi.radiusMd),
                  child: _ProfileSignalCueTile(
                    icon: Icons.photo_library_outlined,
                    label: '辨識',
                    value: profile.otherPhotoUrls.isEmpty
                        ? '照片待補'
                        : '${profile.otherPhotoUrls.length} 張代表作',
                    color: scheme.tertiary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          InkWell(
            key: const ValueKey('profile-signal-boundaries'),
            onTap: () => onEditItem('雷點'),
            borderRadius: BorderRadius.circular(CosUi.radiusMd),
            child: _ProfileSignalCueTile(
              icon: Icons.warning_amber_outlined,
              label: '界線',
              value: boundaryText,
              color: scheme.error,
              maxLines: 2,
            ),
          ),
        ],
      ),
    );
  }
}

class _BookingPrivacyDashboard extends ConsumerWidget {
  const _BookingPrivacyDashboard({required this.profile, required this.onEdit});

  final UserProfile profile;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final groups = ref.watch(bookingFollowersProvider);
    final blockedUsers = ref.watch(blockedUsersProvider);
    final visibilityLabel = profile.bookingVisibility == 'circle'
        ? '僅小圈圈看得到'
        : '大家都看得到';
    final followerCount = groups.whenOrNull(
      data: (items) =>
          items.fold<int>(0, (total, group) => total + group.followers.length),
    );
    final blockedCount = blockedUsers.whenOrNull(data: (items) => items.length);

    return CosCard(
      key: const ValueKey('booking-safety-edit'),
      onTap: onEdit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CosSectionHeader(
            title: '場次安全',
            subtitle: '封鎖者除外',
            icon: Icons.shield_outlined,
            trailing: CosBadge(
              label: visibilityLabel,
              icon: profile.bookingVisibility == 'circle'
                  ? Icons.groups_outlined
                  : Icons.public_outlined,
              color: scheme.primary,
              highlighted: true,
            ),
          ),
          const SizedBox(height: 14),
          _SafetySignalStrip(
            visibilityLabel: visibilityLabel,
            visibilityIcon: profile.bookingVisibility == 'circle'
                ? Icons.groups_2_outlined
                : Icons.public_outlined,
            followerCount: followerCount,
            blockedCount: blockedCount,
          ),
          const SizedBox(height: 14),
          ExpansionTile(
            key: const PageStorageKey('booking-followers-expanded'),
            tilePadding: EdgeInsets.zero,
            title: const Text('追蹤者'),
            subtitle: Text(
              followerCount == null
                  ? '讀取中'
                  : followerCount == 0
                  ? '目前沒有追蹤者'
                  : '$followerCount 筆追蹤資訊',
            ),
            children: [
              groups.when(
                data: (items) {
                  if (items.isEmpty) {
                    return const _BookingPrivacyEmptyState();
                  }
                  return Column(
                    children: [
                      for (final group in items) ...[
                        _BookingFollowerGroupTile(
                          group: group,
                          isPublic: profile.bookingVisibility == 'public',
                        ),
                        if (group != items.last) const SizedBox(height: 10),
                      ],
                    ],
                  );
                },
                error: (error, stack) => _BookingPrivacyMessage(
                  icon: Icons.wifi_off_outlined,
                  message: '追蹤資訊載入失敗',
                  actionLabel: '重新整理',
                  onAction: () => ref.invalidate(bookingFollowersProvider),
                ),
                loading: () => const _BookingPrivacyLoadingState(),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(color: scheme.outlineVariant.withValues(alpha: 0.5)),
          const SizedBox(height: 12),
          CosSectionHeader(
            title: '黑名單',
            subtitle: '被封鎖的人不能看見你的名片、場次預定與現場訊號',
            icon: Icons.block_outlined,
            trailing: blockedUsers.whenOrNull(
              data: (items) => CosBadge(
                label: '${items.length}',
                icon: Icons.shield_outlined,
                color: scheme.error,
              ),
            ),
          ),
          const SizedBox(height: 10),
          blockedUsers.when(
            data: (items) {
              if (items.isEmpty) {
                return const _BookingPrivacyMessage(
                  icon: Icons.verified_user_outlined,
                  message: '目前沒有封鎖任何使用者。',
                );
              }
              return Column(
                children: [
                  for (final user in items)
                    _BlockedUserRow(
                      user: user,
                      onUnblock: () => _confirmUnblockUser(context, ref, user),
                    ),
                ],
              );
            },
            error: (error, stack) => _BookingPrivacyMessage(
              icon: Icons.wifi_off_outlined,
              message: '黑名單載入失敗',
              actionLabel: '重新整理',
              onAction: () => ref.invalidate(blockedUsersProvider),
            ),
            loading: () => const _BookingPrivacyLoadingState(),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmUnblockUser(
    BuildContext context,
    WidgetRef ref,
    BlockedUser user,
  ) async {
    final confirmed = await _confirmSafetyAction(
      context,
      title: '解除封鎖 ${user.nickname}？',
      message: '解除後對方仍不會自動恢復關注，但可以依你的可見範圍重新看到公開資訊。',
      actionLabel: '解除封鎖',
    );
    if (!confirmed) return;
    if (!context.mounted) return;
    if (!await runUserAction(
      context,
      () => ref.read(profileRepositoryProvider).unblockUser(user.userId),
    )) {
      return;
    }
    if (!context.mounted) return;
    refreshFriendships(ref);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已解除封鎖')));
  }
}

class _BookingFollowerGroupTile extends ConsumerWidget {
  const _BookingFollowerGroupTile({
    required this.group,
    required this.isPublic,
  });

  final BookingFollowerGroup group;
  final bool isPublic;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(CosUi.radiusLg),
        border: Border.all(color: scheme.secondary.withValues(alpha: 0.2)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CosIconBubble(
                  icon: Icons.event_available_outlined,
                  color: scheme.secondary,
                  size: 38,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cleanEventName(group.eventName),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_compactDate(group.startDate)} · Day ${group.dayIndex}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                CosBadge(
                  label: '${group.followers.length} 位追蹤者',
                  icon: Icons.visibility_outlined,
                  color: scheme.secondary,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(isPublic ? '大家都看得到' : '僅小圈圈看得到'),
            const SizedBox(height: 8),
            if (group.followers.isEmpty)
              Text('目前沒有追蹤者', style: Theme.of(context).textTheme.bodySmall)
            else
              Column(
                children: [
                  for (final follower in group.followers)
                    _BookingFollowerRow(
                      follower: follower,
                      onRemove: () =>
                          _confirmRemoveFollower(context, ref, follower),
                      onBlock: () =>
                          _confirmBlockFollower(context, ref, follower),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmRemoveFollower(
    BuildContext context,
    WidgetRef ref,
    BookingFollower follower,
  ) async {
    final confirmed = await _confirmSafetyAction(
      context,
      title: '取消 ${follower.nickname} 的關注？',
      message: '對方會從你的追蹤者中移除，但仍可依你的可見範圍看到公開資訊。',
      actionLabel: '取消關注',
    );
    if (!confirmed) return;
    if (!context.mounted) return;
    if (!await runUserAction(
      context,
      () => ref.read(profileRepositoryProvider).removeFollower(follower.userId),
    )) {
      return;
    }
    if (!context.mounted) return;
    refreshFriendships(ref);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已移除追蹤者')));
  }

  Future<void> _confirmBlockFollower(
    BuildContext context,
    WidgetRef ref,
    BookingFollower follower,
  ) async {
    final confirmed = await _confirmSafetyAction(
      context,
      title: '封鎖 ${follower.nickname}？',
      message: '封鎖後對方將看不到你的個人資訊、場次預定與現場訊號，也不能再關注你。',
      actionLabel: '封鎖',
      destructive: true,
    );
    if (!confirmed) return;
    if (!context.mounted) return;
    if (!await runUserAction(
      context,
      () => ref.read(profileRepositoryProvider).blockUser(follower.userId),
    )) {
      return;
    }
    if (!context.mounted) return;
    refreshFriendships(ref);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已封鎖使用者')));
  }
}

class _BookingFollowerRow extends StatelessWidget {
  const _BookingFollowerRow({
    required this.follower,
    required this.onRemove,
    required this.onBlock,
  });

  final BookingFollower follower;
  final VoidCallback onRemove;
  final VoidCallback onBlock;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final nickname = follower.nickname.isEmpty ? '未命名使用者' : follower.nickname;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLowest.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(CosUi.radiusMd),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              MimiAvatar(
                radius: 18,
                backgroundColor: scheme.primaryContainer,
                image: pickedImageProvider(follower.avatarUrl),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nickname,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '正在關注你的場次預定',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                tooltip: '取消關注',
                onPressed: onRemove,
                icon: const Icon(Icons.person_remove_outlined),
              ),
              const SizedBox(width: 4),
              IconButton.filledTonal(
                tooltip: '封鎖',
                onPressed: onBlock,
                color: scheme.error,
                icon: const Icon(Icons.block_outlined),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SafetySignalStrip extends StatelessWidget {
  const _SafetySignalStrip({
    required this.visibilityLabel,
    required this.visibilityIcon,
    required this.followerCount,
    required this.blockedCount,
  });

  final String visibilityLabel;
  final IconData visibilityIcon;
  final int? followerCount;
  final int? blockedCount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 360;
        final metrics = [
          _SafetySignalMetric(
            icon: visibilityIcon,
            label: '可見',
            value: visibilityLabel,
            color: scheme.primary,
          ),
          _SafetySignalMetric(
            icon: Icons.visibility_outlined,
            label: '關注中',
            value: followerCount == null ? '讀取中' : '$followerCount 人',
            color: scheme.secondary,
          ),
          _SafetySignalMetric(
            icon: Icons.block_outlined,
            label: '已封鎖',
            value: blockedCount == null ? '讀取中' : '$blockedCount 人',
            color: scheme.error,
          ),
        ];
        if (compact) {
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final metric in metrics)
                SizedBox(width: (constraints.maxWidth - 8) / 2, child: metric),
            ],
          );
        }
        return Row(
          children: [
            for (final metric in metrics) ...[
              Expanded(child: metric),
              if (metric != metrics.last) const SizedBox(width: 8),
            ],
          ],
        );
      },
    );
  }
}

class _SafetySignalMetric extends StatelessWidget {
  const _SafetySignalMetric({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(CosUi.radiusMd),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(height: 8),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BlockedUserRow extends StatelessWidget {
  const _BlockedUserRow({required this.user, required this.onUnblock});

  final BlockedUser user;
  final VoidCallback onUnblock;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final nickname = user.nickname.isEmpty ? '未命名使用者' : user.nickname;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.errorContainer.withValues(alpha: 0.25),
          borderRadius: BorderRadius.circular(CosUi.radiusMd),
          border: Border.all(color: scheme.error.withValues(alpha: 0.18)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              MimiAvatar(
                radius: 18,
                backgroundColor: scheme.errorContainer,
                image: pickedImageProvider(user.avatarUrl),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nickname,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      user.blockedAt.isEmpty
                          ? '已加入黑名單'
                          : '封鎖於 ${user.blockedAt}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: onUnblock,
                icon: const Icon(Icons.lock_open_outlined),
                label: const Text('解除'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookingPrivacyEmptyState extends StatelessWidget {
  const _BookingPrivacyEmptyState();

  @override
  Widget build(BuildContext context) {
    return const _BookingPrivacyMessage(
      icon: Icons.visibility_off_outlined,
      message: '目前沒有出席預定可列出。',
    );
  }
}

class _BookingPrivacyLoadingState extends StatelessWidget {
  const _BookingPrivacyLoadingState();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.34),
        borderRadius: BorderRadius.circular(CosUi.radiusMd),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            CosLoadingPulse(color: scheme.secondary, size: 24),
            const SizedBox(width: 10),
            Text(
              '正在整理追蹤訊號',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    );
  }
}

class _BookingPrivacyMessage extends StatelessWidget {
  const _BookingPrivacyMessage({
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        CosIconBubble(icon: icon, size: 36),
        const SizedBox(width: 10),
        Expanded(child: Text(message)),
        if (actionLabel != null && onAction != null)
          TextButton(onPressed: onAction, child: Text(actionLabel!)),
      ],
    );
  }
}

String _compactDate(DateTime date) {
  if (date.millisecondsSinceEpoch == 0) return '日期未定';
  return '${date.month}/${date.day}';
}

Future<bool> _confirmSafetyAction(
  BuildContext context, {
  required String title,
  required String message,
  required String actionLabel,
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => CosSafetyConfirmDialog(
      title: title,
      message: message,
      actionLabel: actionLabel,
      icon: destructive ? Icons.block_outlined : Icons.verified_user_outlined,
      destructive: destructive,
    ),
  );
  return result ?? false;
}

class _ProfileConnectionHero extends StatelessWidget {
  const _ProfileConnectionHero({
    required this.title,
    required this.subtitle,
    required this.color,
  });

  final String title;
  final String subtitle;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(CosUi.radiusLg),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            CosIconBubble(icon: Icons.auto_awesome, color: color, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileSignalCueTile extends StatelessWidget {
  const _ProfileSignalCueTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    this.maxLines = 1,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.36),
        borderRadius: BorderRadius.circular(CosUi.radiusMd),
        border: Border.all(color: color.withValues(alpha: 0.16)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    maxLines: maxLines,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileSignalRow extends StatelessWidget {
  const _ProfileSignalRow({required this.profile});

  final UserProfile profile;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final totalWorks =
        profile.deepPitWorks.length + profile.shallowPitWorks.length;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        CosBadge(
          icon: Icons.place_outlined,
          label: profile.regions.isEmpty ? '座標待補' : profile.regions.join('、'),
          color: scheme.secondary,
        ),
        CosBadge(
          icon: Icons.person_outline,
          label: _genderLabels[profile.gender] ?? '不公開',
          color: scheme.secondary,
        ),
        CosBadge(
          icon: Icons.label_important_outline,
          label: '坑單 $totalWorks',
          color: scheme.primary,
        ),
        CosBadge(
          icon: Icons.photo_library_outlined,
          label: '照片 ${profile.otherPhotoUrls.length}',
          color: scheme.secondary,
        ),
        CosBadge(
          icon: Icons.directions_run_outlined,
          label: '跑場 ${profile.travelRegions.length}',
          color: scheme.tertiary,
        ),
      ],
    );
  }
}

class _ProfileQrInvite extends StatelessWidget {
  const _ProfileQrInvite({required this.profile, required this.onShare});

  final UserProfile profile;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: profile.publicCode.isEmpty ? null : onShare,
        icon: const Icon(Icons.qr_code_2_rounded),
        label: const Text('我的 QRCode'),
      ),
    );
  }
}

class _PhotoEmptyState extends StatelessWidget {
  const _PhotoEmptyState();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(CosUi.radiusMd),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            CosIconBubble(
              icon: Icons.add_photo_alternate_outlined,
              color: scheme.secondary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '尚未新增照片，可以放幾張代表作，讓同好更快認出你的角色。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkTagSection extends StatelessWidget {
  const _WorkTagSection({
    required this.title,
    required this.emptyText,
    required this.works,
    required this.color,
  });

  final String title;
  final String emptyText;
  final List<WorkTag> works;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 8),
        if (works.isEmpty)
          DecoratedBox(
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(CosUi.radiusMd),
              border: Border.all(color: color.withValues(alpha: 0.18)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Icon(Icons.auto_awesome, color: color, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      emptyText,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final work in works)
                CosBadge(label: work.name, color: color),
            ],
          ),
      ],
    );
  }
}

class _EditProfileForm extends StatelessWidget {
  const _EditProfileForm({
    super.key,
    required this.fieldKeys,
    required this.initialTarget,
    required this.avatarUrl,
    required this.pickedAvatar,
    required this.nickname,
    required this.facebook,
    required this.bio,
    required this.age,
    required this.agePublic,
    required this.onAgePublicChanged,
    required this.landmine,
    required this.deepPitWorks,
    required this.shallowPitWorks,
    required this.regions,
    required this.travelRegions,
    required this.travelSameRegion,
    required this.gender,
    required this.profileRoles,
    required this.bookingVisibility,
    required this.otherPhotoUrls,
    required this.pickedOtherPhotos,
    required this.onPickAvatar,
    required this.onDeepPitWorksChanged,
    required this.onShallowPitWorksChanged,
    required this.onRegionsChanged,
    required this.onTravelRegionsChanged,
    required this.onUseSameRegions,
    required this.onGenderChanged,
    required this.onProfileRolesChanged,
    required this.onBookingVisibilityChanged,
    required this.onPickOtherPhoto,
    required this.onRemoveOtherPhoto,
    required this.saving,
  });

  final Map<String, GlobalKey> fieldKeys;
  final String? initialTarget;
  final String avatarUrl;
  final XFile? pickedAvatar;
  final TextEditingController nickname;
  final TextEditingController facebook;
  final TextEditingController bio;
  final TextEditingController age;
  final bool agePublic;
  final ValueChanged<bool> onAgePublicChanged;
  final TextEditingController landmine;
  final List<WorkTag> deepPitWorks;
  final List<WorkTag> shallowPitWorks;
  final List<String> regions;
  final List<String> travelRegions;
  final bool travelSameRegion;
  final String gender;
  final List<String> profileRoles;
  final String bookingVisibility;
  final List<String> otherPhotoUrls;
  final List<XFile?> pickedOtherPhotos;
  final VoidCallback onPickAvatar;
  final ValueChanged<List<WorkTag>> onDeepPitWorksChanged;
  final ValueChanged<List<WorkTag>> onShallowPitWorksChanged;
  final ValueChanged<List<String>> onRegionsChanged;
  final ValueChanged<List<String>> onTravelRegionsChanged;
  final VoidCallback onUseSameRegions;
  final ValueChanged<String> onGenderChanged;
  final ValueChanged<List<String>> onProfileRolesChanged;
  final ValueChanged<String> onBookingVisibilityChanged;
  final ValueChanged<int> onPickOtherPhoto;
  final ValueChanged<int> onRemoveOtherPhoto;
  final bool saving;

  @override
  Widget build(BuildContext context) {
    final totalWorks = deepPitWorks.length + shallowPitWorks.length;
    final photoCount = otherPhotoUrls.where((url) => url.isNotEmpty).length;
    return Column(
      children: [
        _EditProfilePassPanel(
          nickname: nickname.text,
          regions: regions,
          travelRegions: travelRegions,
          totalWorks: totalWorks,
          photoCount: photoCount,
        ),
        const SizedBox(height: 12),
        _ProfileFormSection(
          title: '基本資料',
          icon: Icons.badge_outlined,
          initiallyExpanded: true,
          children: [
            Center(
              key: fieldKeys['頭像'],
              child: Stack(
                alignment: Alignment.bottomRight,
                children: [
                  _EditableAvatarPreview(
                    avatarUrl: avatarUrl,
                    pickedAvatar: pickedAvatar,
                  ),
                  IconButton.filled(
                    tooltip: '上傳頭像',
                    onPressed: saving ? null : onPickAvatar,
                    icon: const Icon(Icons.photo_camera),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: fieldKeys['暱稱'],
              controller: nickname,
              decoration: const InputDecoration(labelText: '暱稱'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: age,
              decoration: InputDecoration(
                labelText: '年齡',
                helperText: agePublic ? null : '不公開時，其他人看不到你的年齡',
              ),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('公開年齡'),
              value: agePublic,
              onChanged: saving ? null : onAgePublicChanged,
            ),
            const SizedBox(height: 10),
            _GenderSelector(
              value: _genderLabels.containsKey(gender) ? gender : 'private',
              enabled: !saving,
              onChanged: onGenderChanged,
            ),
            const SizedBox(height: 10),
            _ProfileRoleSelector(
              key: fieldKeys['身份'],
              selected: profileRoles,
              enabled: !saving,
              onChanged: onProfileRolesChanged,
            ),
            const SizedBox(height: 10),
            TextField(
              key: fieldKeys['自介'],
              controller: bio,
              decoration: const InputDecoration(labelText: '自我介紹'),
              maxLines: 4,
            ),
          ],
        ),
        _ProfileFormSection(
          title: '地區與跑場',
          initiallyExpanded: ['座標', '跑場'].contains(initialTarget),
          icon: Icons.explore_outlined,
          children: [
            _RegionSelector(
              key: fieldKeys['座標'],
              label: '座標',
              selected: regions,
              onChanged: onRegionsChanged,
              enabled: !saving,
            ),
            const SizedBox(height: 10),
            _RegionSelector(
              key: fieldKeys['跑場'],
              label: '跑場範圍',
              selected: travelRegions,
              onChanged: onTravelRegionsChanged,
              enabled: !saving,
              action: TextButton.icon(
                onPressed: saving || regions.isEmpty ? null : onUseSameRegions,
                icon: const Icon(Icons.copy_all_outlined),
                label: Text(travelSameRegion ? '已同座標' : '同座標'),
              ),
            ),
          ],
        ),
        _ProfileFormSection(
          title: '坑單',
          initiallyExpanded: ['深坑', '淺坑'].contains(initialTarget),
          icon: Icons.label_important_outline,
          children: [
            WorkMultiSelector(
              key: fieldKeys['深坑'],
              label: '深坑',
              selected: deepPitWorks,
              onChanged: onDeepPitWorksChanged,
            ),
            const SizedBox(height: 10),
            WorkMultiSelector(
              key: fieldKeys['淺坑'],
              label: '淺坑',
              selected: shallowPitWorks,
              onChanged: onShallowPitWorksChanged,
            ),
          ],
        ),
        _ProfileFormSection(
          title: '社群與雷點',
          initiallyExpanded: initialTarget == '雷點',
          icon: Icons.forum_outlined,
          children: [
            TextField(
              controller: facebook,
              decoration: const InputDecoration(labelText: 'Facebook 網址'),
            ),
            const SizedBox(height: 10),
            TextField(
              key: fieldKeys['雷點'],
              controller: landmine,
              decoration: const InputDecoration(labelText: '雷點'),
              maxLines: 3,
            ),
          ],
        ),
        _ProfileFormSection(
          title: '安全與可見範圍',
          initiallyExpanded: initialTarget == '場次安全',
          icon: Icons.shield_outlined,
          children: [
            _BookingVisibilitySelector(
              key: fieldKeys['場次安全'],
              value: bookingVisibility,
              enabled: !saving,
              onChanged: onBookingVisibilityChanged,
            ),
          ],
        ),
        _ProfileFormSection(
          title: '其他照片',
          initiallyExpanded: initialTarget == '照片',
          icon: Icons.photo_library_outlined,
          children: [
            _EditableOtherPhotoGrid(
              key: fieldKeys['照片'],
              photoUrls: otherPhotoUrls,
              pickedPhotos: pickedOtherPhotos,
              enabled: !saving,
              onPick: onPickOtherPhoto,
              onRemove: onRemoveOtherPhoto,
            ),
          ],
        ),
      ],
    );
  }
}

class _EditableAvatarPreview extends StatelessWidget {
  const _EditableAvatarPreview({
    required this.avatarUrl,
    required this.pickedAvatar,
  });

  final String avatarUrl;
  final XFile? pickedAvatar;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final file = pickedAvatar;
    if (file == null) {
      return MimiAvatar(
        preview: false,
        radius: 42,
        backgroundColor: scheme.surfaceContainerHighest,
        image: pickedImageProvider(avatarUrl),
      );
    }
    return FutureBuilder<Uint8List>(
      future: file.readAsBytes(),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        return MimiAvatar(
          preview: false,
          radius: 42,
          backgroundColor: scheme.surfaceContainerHighest,
          image: bytes == null ? null : MemoryImage(bytes),
        );
      },
    );
  }
}

class _PickedXFileImage extends StatelessWidget {
  const _PickedXFileImage({required this.file});

  final XFile file;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: file.readAsBytes(),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null) {
          return const Center(
            child: SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        }
        return PhotoPreview(
          image: MemoryImage(bytes),
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) =>
              const Center(child: Icon(Icons.broken_image_outlined)),
        );
      },
    );
  }
}

class _GenderSelector extends StatelessWidget {
  const _GenderSelector({
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final String value;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '性別',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: scheme.onSurfaceVariant,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final entry in _genderLabels.entries)
              CosChoicePill(
                label: entry.value,
                selected: value == entry.key,
                enabled: enabled,
                icon: switch (entry.key) {
                  'male' => Icons.male,
                  'female' => Icons.female,
                  _ => Icons.visibility_off_outlined,
                },
                onTap: () => onChanged(entry.key),
              ),
          ],
        ),
      ],
    );
  }
}

class _ProfileRoleSelector extends StatelessWidget {
  const _ProfileRoleSelector({
    super.key,
    required this.selected,
    required this.enabled,
    required this.onChanged,
  });

  final List<String> selected;
  final bool enabled;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '身份',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: scheme.onSurfaceVariant,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final role in _profileRoleOptions)
              CosChoicePill(
                label: participantRoleLabel(role),
                selected: selected.contains(role),
                enabled: enabled,
                icon: participantRoleIcon(role),
                color: participantRoleColorForScheme(role, scheme),
                onTap: () {
                  final next = selected.contains(role)
                      ? selected.where((item) => item != role).toList()
                      : [
                          for (final item in _profileRoleOptions)
                            if (selected.contains(item) || item == role) item,
                        ];
                  onChanged(next);
                },
              ),
          ],
        ),
      ],
    );
  }
}

class _ProfileSaveButton extends StatelessWidget {
  const _ProfileSaveButton({required this.saving, required this.onPressed});

  final bool saving;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FilledButton.icon(
      onPressed: onPressed,
      icon: saving
          ? CosLoadingPulse(color: scheme.onPrimary, size: 20)
          : const Icon(Icons.save),
      label: Text(saving ? '儲存中' : '儲存'),
    );
  }
}

class _EditProfilePassPanel extends StatelessWidget {
  const _EditProfilePassPanel({
    required this.nickname,
    required this.regions,
    required this.travelRegions,
    required this.totalWorks,
    required this.photoCount,
  });

  final String nickname;
  final List<String> regions;
  final List<String> travelRegions;
  final int totalWorks;
  final int photoCount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CosReveal(
      child: CosGradientPanel(
        icon: Icons.edit_note_outlined,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CosIconBubble(
                  icon: Icons.theater_comedy_outlined,
                  color: scheme.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        nickname.trim().isEmpty ? '名片調整台' : nickname.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '調整同好能快速辨識你的資訊，不會改變任何公開範圍設定。',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: CosMetricTile(
                    icon: Icons.explore_outlined,
                    label: '座標',
                    value: regions.isEmpty ? '未設' : regions.join('、'),
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: CosMetricTile(
                    icon: Icons.label_important_outline,
                    label: '坑單',
                    value: '$totalWorks',
                    color: scheme.secondary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: CosMetricTile(
                    icon: Icons.photo_library_outlined,
                    label: '照片',
                    value: '$photoCount',
                    color: scheme.tertiary,
                  ),
                ),
              ],
            ),
            if (travelRegions.isNotEmpty) ...[
              const SizedBox(height: 12),
              CosBadge(
                label: '可跑場：${travelRegions.join('、')}',
                icon: Icons.directions_run_outlined,
                color: scheme.secondary,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ProfileFormSection extends StatefulWidget {
  const _ProfileFormSection({
    required this.title,
    required this.icon,
    required this.children,
    this.initiallyExpanded = false,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;
  final bool initiallyExpanded;

  @override
  State<_ProfileFormSection> createState() => _ProfileFormSectionState();
}

class _ProfileFormSectionState extends State<_ProfileFormSection> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: CosCard(
        padding: EdgeInsets.zero,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(CosUi.radiusLg),
          child: Column(
            children: [
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: AnimatedContainer(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
                    decoration: BoxDecoration(
                      color: _expanded
                          ? scheme.secondaryContainer
                          : scheme.surfaceContainerLowest,
                    ),
                    child: Row(
                      children: [
                        CosIconBubble(icon: widget.icon, size: 38),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w900),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _expanded ? '正在編輯這段資訊' : '點一下展開設定',
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                      fontWeight: FontWeight.w800,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        AnimatedRotation(
                          turns: _expanded ? 0.5 : 0,
                          duration: reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          child: Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (reduceMotion)
                if (_expanded)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    child: Column(children: widget.children),
                  )
                else
                  const SizedBox(width: double.infinity)
              else
                AnimatedSize(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: _expanded
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                          child: Column(children: widget.children),
                        )
                      : const SizedBox(width: double.infinity),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookingVisibilitySelector extends StatelessWidget {
  const _BookingVisibilitySelector({
    super.key,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final String value;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('場次預定可見範圍', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        _BookingVisibilityOption(
          icon: Icons.public_outlined,
          title: '全部人',
          subtitle: '所有登入使用者都能在活動頁看到你的場次預定。',
          selected: value != 'circle',
          enabled: enabled,
          color: scheme.primary,
          onTap: () => onChanged('public'),
        ),
        const SizedBox(height: 8),
        _BookingVisibilityOption(
          icon: Icons.groups_outlined,
          title: '僅小圈圈',
          subtitle: '只有和你同小圈圈的人能看到你的場次預定與現場訊號。',
          selected: value == 'circle',
          enabled: enabled,
          color: scheme.secondary,
          onTap: () => onChanged('circle'),
        ),
      ],
    );
  }
}

class _BookingVisibilityOption extends StatelessWidget {
  const _BookingVisibilityOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.enabled,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final bool enabled;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(CosUi.radiusMd),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: 0.12)
              : scheme.surfaceContainerHighest.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(CosUi.radiusMd),
          border: Border.all(
            color: selected
                ? color.withValues(alpha: 0.45)
                : scheme.outlineVariant.withValues(alpha: 0.55),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              CosIconBubble(icon: icon, color: color, size: 38),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: selected ? color : scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RegionSelector extends StatelessWidget {
  const _RegionSelector({
    super.key,
    required this.label,
    required this.selected,
    required this.onChanged,
    required this.enabled,
    this.action,
  });

  final String label;
  final List<String> selected;
  final ValueChanged<List<String>> onChanged;
  final bool enabled;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: Theme.of(context).textTheme.titleSmall),
            ),
            if (action != null) action!,
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final region in _profileRegionOptions)
              CosChoicePill(
                label: region,
                selected: selected.contains(region),
                enabled: enabled,
                icon: Icons.place_outlined,
                onTap: () {
                  final next = List<String>.from(selected);
                  if (next.contains(region)) {
                    next.remove(region);
                  } else {
                    next.add(region);
                  }
                  onChanged(next);
                },
              ),
          ],
        ),
      ],
    );
  }
}

class _OtherPhotoGrid extends StatelessWidget {
  const _OtherPhotoGrid({required this.photoUrls});

  final List<String> photoUrls;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: photoUrls.length.clamp(0, 3),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
        childAspectRatio: 0.82,
      ),
      itemBuilder: (context, index) {
        return CosReveal(
          delay: Duration(milliseconds: 40 * index),
          offset: const Offset(0, 8),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(CosUi.radiusMd),
              boxShadow: [
                CosUi.softShadow(Theme.of(context).colorScheme.shadow),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(CosUi.radiusMd),
              child: PhotoPreview(
                gallery: photoUrls
                    .map((url) => pickedImageProvider(url)!)
                    .toList(),
                initialIndex: index,
                image: pickedImageProvider(photoUrls[index])!,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => Container(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: const Icon(Icons.broken_image_outlined),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _EditableOtherPhotoGrid extends StatelessWidget {
  const _EditableOtherPhotoGrid({
    super.key,
    required this.photoUrls,
    required this.pickedPhotos,
    required this.enabled,
    required this.onPick,
    required this.onRemove,
  });

  final List<String> photoUrls;
  final List<XFile?> pickedPhotos;
  final bool enabled;
  final ValueChanged<int> onPick;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('其他照片', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: 3,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            childAspectRatio: 0.82,
          ),
          itemBuilder: (context, index) {
            final url = index < photoUrls.length ? photoUrls[index] : '';
            final picked = index < pickedPhotos.length
                ? pickedPhotos[index]
                : null;
            return _EditablePhotoSlot(
              imageUrl: url,
              pickedImage: picked,
              enabled: enabled,
              onPick: () => onPick(index),
              onRemove: url.isEmpty && picked == null
                  ? null
                  : () => onRemove(index),
            );
          },
        ),
      ],
    );
  }
}

class _EditablePhotoSlot extends StatelessWidget {
  const _EditablePhotoSlot({
    required this.imageUrl,
    required this.pickedImage,
    required this.enabled,
    required this.onPick,
    required this.onRemove,
  });

  final String imageUrl;
  final XFile? pickedImage;
  final bool enabled;
  final VoidCallback onPick;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: enabled ? onPick : null,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (pickedImage != null)
                _PickedXFileImage(file: pickedImage!)
              else if (imageUrl.isEmpty)
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.add_photo_alternate_outlined,
                      color: scheme.primary,
                    ),
                    const SizedBox(height: 6),
                    Text('新增', style: Theme.of(context).textTheme.labelMedium),
                  ],
                )
              else
                PhotoPreview(
                  image: pickedImageProvider(imageUrl)!,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) =>
                      const Center(child: Icon(Icons.broken_image_outlined)),
                ),
              if (onRemove != null && enabled)
                Positioned(
                  top: 4,
                  right: 4,
                  child: IconButton.filledTonal(
                    visualDensity: VisualDensity.compact,
                    onPressed: onRemove,
                    icon: const Icon(Icons.close, size: 16),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: CosInfoTile(icon: icon, label: label, value: value, onTap: onTap),
    );
  }
}
