import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:entitlehub/entitlehub.dart';

void main() {
  CustomerInfo info(String s) => CustomerInfo.fromJson(jsonDecode(s) as Map<String, dynamic>);

  test('decodes active entitlements', () {
    final ci = info('''
      {"app_user_id":"user_1","active_entitlements":[
        {"entitlement":"pro","status":"active","store":"play","product":"com.x.pro",
         "expires_at":"2026-02-01T00:00:00Z","will_renew":true,"since":"2026-01-01T00:00:00Z","is_sandbox":false}
      ]}''');
    expect(ci.appUserId, 'user_1');
    expect(ci.isActive('pro'), true);
    expect(ci.isActive('team'), false);
    expect(ci.activeEntitlementIds, ['pro']);
    expect(ci.active['pro']!.isLifetime, false);
    expect(ci.active['pro']!.expirationDate, isNotNull);
  });

  test('lifetime, sandbox, and empty', () {
    final ci = info('''
      {"app_user_id":"u","active_entitlements":[
        {"entitlement":"life","product":"p","expires_at":null,"is_sandbox":true}
      ]}''');
    final e = ci.active['life']!;
    expect(e.isLifetime, true);
    expect(e.expirationDate, isNull);
    expect(e.isSandbox, true);

    final empty = info('{"app_user_id":"u","active_entitlements":[]}');
    expect(empty.activeEntitlementIds, isEmpty);
    expect(empty.isActive('pro'), false);
  });

  test('check result decodes reason', () {
    final r = CheckResult.fromJson(jsonDecode(
      '{"app_user_id":"u","entitlement":"pro","active":false,"will_renew":false,"reason":"no_active_grant"}',
    ) as Map<String, dynamic>);
    expect(r.active, false);
    expect(r.reason, 'no_active_grant');
  });

  test('version is set', () {
    expect(entitleHubSdkVersion.isNotEmpty, true);
  });
}
