import '../../features/social/presentation/social_page.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';
import '../api/api_client.dart';
import '../utils/circle_invite_link.dart';
import '../../features/settings/presentation/settings_page.dart';
import '../../features/feed/presentation/feed_page.dart';
import '../services/auth_state.dart';
import '../../features/settings/presentation/login_methods_page.dart';
import '../config/app_environment.dart';
import '../../features/social/presentation/join_circle_page.dart';

import '../../features/admin/presentation/admin_dashboard_page.dart';
import '../../features/auth/presentation/login_page.dart';
import '../../features/auth/presentation/email_action_page.dart';
import '../../features/current_event/presentation/current_event_page.dart';
import '../../features/events/presentation/event_detail_page.dart';
import '../../features/home/presentation/home_shell_page.dart';
import '../../features/profile/presentation/onboarding_profile_page.dart';
import '../../features/profile/presentation/public_profile_page.dart';
import '../../features/profile/presentation/profile_qr_scanner_page.dart';
import '../../features/social/presentation/circle_qr_scanner_page.dart';
import '../../features/safety/presentation/delete_account_page.dart';
import '../../features/safety/presentation/legal_page.dart';
import '../../features/safety/presentation/legal_acceptance_page.dart';

final appRouter = GoRouter(
  initialLocation: '/login',
  refreshListenable: sessionExpired,
  redirect: (context, state) async {
    final invitePath = circleInvitePath(state.uri);
    if (invitePath != null && state.uri.toString() != invitePath) {
      return invitePath;
    }
    final publicRoute =
        [
          '/login',
          '/forgot-password',
          '/verify-email',
          '/reset-password',
          '/privacy',
          '/terms',
        ].contains(state.uri.path) ||
        state.uri.path.startsWith('/profiles/');
    if (publicRoute) return null;
    final token = await ProviderScope.containerOf(
      context,
    ).read(apiClientProvider).restoreAuthToken();
    if (sessionExpired.value || token == null || token.isEmpty) {
      return Uri(
        path: '/login',
        queryParameters: {'next': state.uri.toString()},
      ).toString();
    }
    return null;
  },
  routes: [
    GoRoute(
      path: '/circles',
      builder: (context, state) => LegalAcceptanceGate(
        child: Scaffold(
          appBar: AppBar(title: const Text('小圈圈')),
          body: const SafeArea(child: SocialPage()),
        ),
      ),
    ),
    GoRoute(
      path: '/friends',
      builder: (context, state) => LegalAcceptanceGate(
        child: Scaffold(
          appBar: AppBar(
            title: const Text('戳友'),
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () => context.go('/'),
            ),
          ),
          body: const SafeArea(child: SocialPage(initialIndex: 2)),
        ),
      ),
    ),
    GoRoute(
      path: '/feed/:id',
      builder: (context, state) => LegalAcceptanceGate(
        child: FeedDetailPage(postId: state.pathParameters['id']!),
      ),
    ),
    GoRoute(
      path: '/events/:id/feed',
      builder: (context, state) => LegalAcceptanceGate(
        child: Scaffold(
          appBar: AppBar(title: const Text('活動動態')),
          body: FeedPage(eventId: state.pathParameters['id']!),
        ),
      ),
    ),
    GoRoute(
      path: '/settings',
      builder: (context, state) => Scaffold(
        appBar: AppBar(title: const Text('設定')),
        body: const SettingsPage(),
      ),
    ),
    GoRoute(
      path: '/join/:code',
      builder: (context, state) => LegalAcceptanceGate(
        child: JoinCirclePage(inviteCode: state.pathParameters['code']!),
      ),
    ),
    GoRoute(
      path: '/login-methods',
      builder: (context, state) => const LoginMethodsPage(),
    ),
    GoRoute(path: '/login', builder: (context, state) => const LoginPage()),
    GoRoute(
      path: '/privacy',
      builder: (context, state) =>
          const LegalPage(document: LegalDocument.privacy),
    ),
    GoRoute(
      path: '/terms',
      builder: (context, state) =>
          const LegalPage(document: LegalDocument.terms),
    ),
    if (accountSafetyEnabled)
      GoRoute(
        path: '/delete-account',
        builder: (context, state) => const DeleteAccountPage(),
      ),
    GoRoute(
      path: '/forgot-password',
      builder: (context, state) => EmailActionPage(
        mode: EmailActionMode.forgot,
        email: state.uri.queryParameters['email'] ?? '',
      ),
    ),
    GoRoute(
      path: '/verify-email',
      builder: (context, state) => EmailActionPage(
        mode: EmailActionMode.verify,
        token: state.uri.queryParameters['token'],
      ),
    ),
    GoRoute(
      path: '/reset-password',
      builder: (context, state) => EmailActionPage(
        mode: EmailActionMode.reset,
        token: state.uri.queryParameters['token'],
      ),
    ),
    GoRoute(
      path: '/admin',
      builder: (context, state) => const AdminDashboardPage(),
    ),
    GoRoute(
      path: '/onboarding',
      builder: (context, state) =>
          const LegalAcceptanceGate(child: OnboardingProfilePage()),
    ),
    GoRoute(
      path: '/',
      builder: (context, state) => LegalAcceptanceGate(
        child: HomeShellPage(
          initialIndex: state.uri.queryParameters['tab'] == 'events' ? 1 : 0,
        ),
      ),
    ),
    GoRoute(
      path: '/events/:id',
      builder: (context, state) => LegalAcceptanceGate(
        child: EventDetailPage(eventId: state.pathParameters['id']!),
      ),
    ),
    GoRoute(
      path: '/current/:id',
      builder: (context, state) => LegalAcceptanceGate(
        child: CurrentEventPage(
          eventId: state.pathParameters['id'],
          dayIndex:
              int.tryParse(state.uri.queryParameters['dayIndex'] ?? '') ?? 1,
        ),
      ),
    ),
    GoRoute(
      path: '/profiles/:code',
      builder: (context, state) => PublicProfilePage(
        publicCode: state.pathParameters['code']!,
        eventId: state.uri.queryParameters['eventId'],
        dayIndex: int.tryParse(state.uri.queryParameters['dayIndex'] ?? ''),
      ),
    ),
    GoRoute(
      path: '/scan-profile',
      builder: (context, state) =>
          const LegalAcceptanceGate(child: ProfileQrScannerPage()),
    ),
    GoRoute(
      path: '/scan-circle',
      builder: (context, state) =>
          const LegalAcceptanceGate(child: CircleQrScannerPage()),
    ),
  ],
);
