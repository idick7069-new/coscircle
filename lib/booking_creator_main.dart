// Public, isolated web entry. Reuses the App editor without authentication,
// Firebase, account uploads, bookings writes, or location permissions.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'core/models/event.dart';
import 'core/theme/app_theme.dart';
import 'features/events/presentation/guest_booking_creator.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('zh_TW');
  runApp(const BookingCreatorApp());
}

class BookingCreatorApp extends StatefulWidget {
  const BookingCreatorApp({super.key});
  @override
  State<BookingCreatorApp> createState() => _BookingCreatorAppState();
}

class _BookingCreatorAppState extends State<BookingCreatorApp> {
  late final Future<List<CosEvent>> _events = _loadEvents();
  Future<List<CosEvent>> _loadEvents() async {
    final client = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 8),
      ),
    );
    try {
      final response = await client.get(
        Uri.base.resolve('/official/events-preview.json').toString(),
      );
      final rows = (response.data as Map)['events'] as List;
      return rows
          .map((e) => CosEvent.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const []; // Custom event creation remains available offline.
    } finally {
      client.close();
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'CosCircle 預定圖製作',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.dark,
    builder: (context, child) => ColoredBox(
      color: AppTheme.midnight,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: child!,
        ),
      ),
    ),
    locale: const Locale('zh', 'TW'),
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: const [Locale('zh', 'TW')],
    home: FutureBuilder<List<CosEvent>>(
      future: _events,
      builder: (context, snapshot) =>
          snapshot.connectionState == ConnectionState.waiting
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : GuestBookingCreatorPage(events: snapshot.data ?? const []),
    ),
  );
}
