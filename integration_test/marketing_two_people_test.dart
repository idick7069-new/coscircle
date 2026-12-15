// Capture-only entry point. Real production UI and HTTPS APIs; emulator GPS and
// image-picker input use synthetic demo data. Never build a store from this entry.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:geolocator/geolocator.dart';
import 'package:coscircle/firebase_options.dart';
import 'package:coscircle/app/cos_circle_app.dart';
import 'package:coscircle/features/current_event/presentation/local_map_location.dart';
import 'package:coscircle/core/router/app_router.dart';
import 'package:coscircle/core/services/token_store.dart';
import 'package:coscircle/core/models/work.dart';
import 'package:coscircle/features/current_event/presentation/map_person_display.dart';
import 'package:coscircle/features/works/presentation/work_selector.dart';

class _DemoPhoto extends ImagePickerPlatform {
  _DemoPhoto(this.path);
  final String path;
  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => XFile(path);
}

class _DemoGps implements LocalLocationSource {
  _DemoGps(this.coser);
  final bool coser;
  Position fix() => Position(
    latitude: coser ? 25.0370 : 25.0358,
    longitude: coser ? 121.5638 : 121.5641,
    timestamp: DateTime.now(),
    accuracy: 5,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
  @override
  Future<bool> serviceEnabled() async => true;
  @override
  Future<LocationPermission> permission() async =>
      LocationPermission.whileInUse;
  @override
  Future<LocationPermission> requestPermission() async =>
      LocationPermission.whileInUse;
  @override
  Future<Position> current() async => fix();
  @override
  Stream<Position> watch() =>
      Stream.periodic(const Duration(seconds: 3), (_) => fix());
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'two attendees publish a booking, share and find each other',
    (tester) async {
      final dir = await getApplicationDocumentsDirectory();
      final sessionFile = File('${dir.path}/marketing-session.json');
      final config =
          jsonDecode(await sessionFile.readAsString()) as Map<String, dynamic>;
      await sessionFile.delete();
      final actor = config['MARKETING_ACTOR'] as String;
      final event = config['MARKETING_EVENT'] as String;
      final stage = File('${dir.path}/marketing-stage.json');
      final result = File('${dir.path}/marketing-result.json');
      Future<void> pause([int ms = 1000]) async {
        for (var elapsed = 0; elapsed < ms; elapsed += 200) {
          await tester.pump(const Duration(milliseconds: 200));
        }
      }

      Future<void> until(bool Function() condition, [int seconds = 30]) async {
        for (var i = 0; i < seconds * 5; i++) {
          if (condition()) return;
          await pause(200);
        }
        expect(
          condition(),
          true,
          reason: 'Demo UI did not reach expected state',
        );
      }

      Future<void> capture(String name, {bool record = true}) async {
        final ack = File('${dir.path}/marketing-ack-$name');
        if (await ack.exists()) await ack.delete();
        await pause(1200);
        await stage.writeAsString(
          jsonEncode({'actor': actor, 'name': name, 'record': record}),
        );
        for (var i = 0; i < 100; i++) {
          if (await ack.exists()) return;
          await pause(200);
        }
        throw StateError('Capture host did not acknowledge $name');
      }

      Future<void> reveal(Finder finder) async {
        for (var i = 0; i < 18 && finder.evaluate().isEmpty; i++) {
          await tester.drag(
            find.byType(Scrollable).last,
            const Offset(0, -240),
          );
          await pause(300);
        }
      }

      Future<void> tap(Finder finder) async {
        await reveal(finder);
        await until(() => finder.evaluate().isNotEmpty);
        final target = finder.last;
        final button = find.ancestor(
          of: target,
          matching: find.byWidgetPredicate(
            (w) => w is ButtonStyleButton || w is IconButton,
          ),
        );
        final candidate = button.evaluate().isNotEmpty ? button.first : target;
        final widget = tester.widget(candidate);
        if (widget is ButtonStyleButton && widget.onPressed != null) {
          widget.onPressed!();
        } else if (widget is IconButton && widget.onPressed != null) {
          widget.onPressed!();
        } else {
          if (target.hitTestable().evaluate().isEmpty) {
            await tester.ensureVisible(target);
            await pause(400);
          }
          await tester.tap(finder.last);
        }
        await pause(1500);
      }

      Finder field(String label) => find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == label,
      );
      Future<void> text(String label, String value) async {
        final f = field(label);
        await reveal(f);
        await until(() => f.evaluate().isNotEmpty);
        await tester.ensureVisible(f.first);
        await tester.enterText(f.first, value);
        FocusManager.instance.primaryFocus?.unfocus();
        await SystemChannels.textInput.invokeMethod('TextInput.hide');
        await pause(600);
      }

      try {
        await TokenStore().write(config['MARKETING_TOKEN'] as String);
        final data = await rootBundle.load('assets/mimi/cute-v1/portrait.png');
        final photo = File('${dir.path}/marketing-photo.png');
        await photo.writeAsBytes(data.buffer.asUint8List());
        ImagePickerPlatform.instance = _DemoPhoto(photo.path);
        await initializeDateFormatting('zh_TW');
        try {
          await Firebase.initializeApp(
            options: DefaultFirebaseOptions.currentPlatform,
          );
        } catch (_) {}
        runApp(
          ProviderScope(
            overrides: [
              localLocationSourceProvider.overrideWithValue(
                _DemoGps(actor == 'coser'),
              ),
            ],
            child: const CosCircleApp(),
          ),
        );
        await pause(8000);
        if (config['MARKETING_ROUTE_ONLY'] == true) {
          appRouter.go('/current/$event?dayIndex=1');
          await until(() => find.byType(GoogleMap).evaluate().isNotEmpty, 60);
          await pause(5000);
          if (find.text('暫時不要').evaluate().isNotEmpty) {
            await tap(find.text('暫時不要'));
          }
          await tap(find.byTooltip('地圖人物顯示'));
          await tap(
            find.widgetWithText(
              CheckedPopupMenuItem<MapPersonDisplayMode>,
              '出角圖片',
            ),
          );
          final markerId = 'user-${config['MARKETING_COSER_ID']}';
          await until(
            () => tester
                .widget<GoogleMap>(find.byType(GoogleMap))
                .markers
                .any((m) => m.markerId.value == markerId),
            60,
          );
          await capture('route-start');
          tester
              .widget<GoogleMap>(find.byType(GoogleMap))
              .markers
              .firstWhere((m) => m.markerId.value == markerId)
              .onTap!();
          await pause(1500);
          await tap(find.text('導航'));
          await until(() => find.text('查看路線').evaluate().isNotEmpty, 30);
          await capture('route-disclosure');
          await tap(find.text('查看路線'));
          await until(
            () => tester
                .widget<GoogleMap>(find.byType(GoogleMap))
                .polylines
                .isNotEmpty,
            60,
          );
          expect(
            find.text('路線由 Google 提供，可能未涵蓋部分人行道或步道，請依現場路況行走。'),
            findsOneWidget,
          );
          await pause(3000);
          await capture('11-walking-route');
          await pause(5000);
        } else {
          appRouter.go('/events/$event');
          await until(
            () => find
                .byKey(const ValueKey('detail-booking-1'))
                .evaluate()
                .isNotEmpty,
          );
          await capture(actor == 'coser' ? '01-event' : '06-finder-event');
          await tap(find.byKey(const ValueKey('detail-booking-1')));
          if (actor == 'coser') {
            await reveal(find.byType(WorkSingleSelector));
            await until(
              () => find.byType(WorkSingleSelector).evaluate().isNotEmpty,
            );
            tester
                .widget<WorkSingleSelector>(find.byType(WorkSingleSelector))
                .onChanged(
                  WorkTag(id: config['MARKETING_WORK'], name: 'CosCircle 冬日旅人'),
                );
            await text('角色名', '希希・冬日旅人');
            await text('預計出沒時間', '今天 13:00－18:00');
            await tap(find.text('當天長這樣'));
            await until(() => find.text('已選擇照片').evaluate().isNotEmpty);
            await text('備註', '在廣場等同坑的你，歡迎一起合照！');
            await capture('02-booking-details');
          } else {
            await tap(find.text('攝影').first);
            await text('預計出沒時間', '今天 13:00－18:00');
            await text('備註', '想找到一起拍照的希希，現場見！');
          }
          await tap(
            find.ancestor(
              of: find.text('發佈預訂'),
              matching: find.byWidgetPredicate((w) => w is FilledButton),
            ),
          );
          await until(
            () =>
                find
                    .byKey(const ValueKey('detail-booking-1'))
                    .evaluate()
                    .isNotEmpty &&
                find.text('角色名').evaluate().isEmpty,
          );
          await capture(
            actor == 'coser' ? '03-booking-published' : '06b-finder-joined',
          );
          appRouter.go('/current/$event?dayIndex=1');
          await until(() => find.byType(GoogleMap).evaluate().isNotEmpty, 60);
          await pause(5000);
          if (find.text('暫時不要').evaluate().isNotEmpty) {
            await tap(find.text('暫時不要'));
          }
          if (actor == 'coser') {
            await tap(find.byTooltip('分享位置'));
            if (find.text('設定分享').evaluate().isNotEmpty) {
              await tap(find.text('設定分享'));
            }
            await capture('04-sharing-settings');
            await tap(find.text('分享'));
            for (var i = 0; i < 20; i++) {
              if (find.byTooltip('停止分享').evaluate().isNotEmpty) break;
              if (find.text('仍要分享').evaluate().isNotEmpty) {
                await tap(find.text('仍要分享'));
              }
              if (find.text('確認分享').evaluate().isNotEmpty) {
                await tap(find.text('確認分享'));
              }
              await pause(1000);
            }
            await until(() => find.byTooltip('停止分享').evaluate().isNotEmpty, 60);
            await capture('05-coser-location');
            await capture('hold', record: false);
            for (var i = 0; i < 1800; i++) {
              if (find.text('快來').evaluate().isNotEmpty) {
                await capture('09-invitation');
                await tap(find.text('快來'));
                await capture('10-reply');
                while (!await File('${dir.path}/marketing-finish').exists()) {
                  await pause(200);
                }
                break;
              }
              if (await File('${dir.path}/marketing-finish').exists()) break;
              await pause(200);
            }
          } else {
            await tap(find.byTooltip('地圖人物顯示'));
            await tap(
              find.widgetWithText(
                CheckedPopupMenuItem<MapPersonDisplayMode>,
                '出角圖片',
              ),
            );
            await pause(7000);
            final markerId = 'user-${config['MARKETING_COSER_ID']}';
            await until(
              () => tester
                  .widget<GoogleMap>(find.byType(GoogleMap))
                  .markers
                  .any((m) => m.markerId.value == markerId),
              90,
            );
            await capture('07-character-on-map');
            tester
                .widget<GoogleMap>(find.byType(GoogleMap))
                .markers
                .firstWhere((m) => m.markerId.value == markerId)
                .onTap!();
            await pause(1200);
            await capture('08-found-coser');
            await tap(find.text('我要認親'));
            await until(() => find.text('查看路線').evaluate().isNotEmpty, 30);
            await tap(find.text('查看路線'));
            await until(
              () => tester
                  .widget<GoogleMap>(find.byType(GoogleMap))
                  .polylines
                  .isNotEmpty,
              60,
            );
            await pause(3000);
            await capture('11-walking-route');
          }
        }
        await capture('done', record: false);
        await result.writeAsString(jsonEncode({'actor': actor, 'ok': true}));
      } catch (error) {
        await result.writeAsString(
          jsonEncode({'actor': actor, 'ok': false, 'error': error.toString()}),
        );
        rethrow;
      }
    },
    timeout: const Timeout(Duration(minutes: 15)),
  );
}
