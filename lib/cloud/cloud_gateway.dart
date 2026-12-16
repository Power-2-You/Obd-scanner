import 'dart:async';
import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

/// The answer from an edge function. Calling one never throws: [status] is the
/// HTTP status, or 0 when the request never got an answer (offline, timeout,
/// or no backend in this build).
class FunctionResult {
  const FunctionResult(this.status, [this.body = const {}]);

  static const unreachable = FunctionResult(0);

  final int status;
  final Map<String, Object?> body;

  bool get ok => status >= 200 && status < 300;

  /// Worth trying again later: no answer, rate limited, or a server fault.
  bool get shouldRetry => status == 0 || status == 429 || status >= 500;
}

/// Everything the app sends to or reads from the backend. Kept behind an
/// interface so sync, analytics and contributions are testable without a
/// network.
abstract interface class CloudGateway {
  bool get isAvailable;

  /// Anonymous, consent-gated usage events (no user id, no VIN).
  Future<void> insertEvents(List<Map<String, Object?>> rows);

  /// One anonymous diagnostic contribution (no user id, no VIN).
  Future<void> insertContribution(Map<String, Object?> row);

  // Account-scoped backup (row-level security: you only ever see your rows).
  Future<List<Map<String, Object?>>> fetchVehicles();
  Future<void> upsertVehicles(List<Map<String, Object?>> rows);
  Future<void> deleteVehicles(List<String> ids);
  Future<List<Map<String, Object?>>> fetchReports();
  Future<void> upsertReports(List<Map<String, Object?>> rows);
  Future<void> deleteReports(List<String> ids);

  // Customer profile (row-level security: you only ever see your own rows).
  Future<Map<String, Object?>?> fetchCustomer();
  Future<void> upsertCustomer(Map<String, Object?> row);
  Future<List<Map<String, Object?>>> fetchOwnedProducts();
  Future<void> upsertOwnedProducts(List<Map<String, Object?>> rows);
  Future<void> deleteOwnedProducts(List<String> ids);

  /// Deletes the signed-in user's profile row and owned products. The consent
  /// log is append-only and is not touched.
  Future<void> deleteCustomerData();

  /// The signed-in user's consent history, oldest first.
  Future<List<Map<String, Object?>>> fetchConsentLog();

  /// Appends consent records. A record already stored (same kind, time and
  /// answer) is left as it is, so retries are safe.
  Future<void> appendConsentLog(List<Map<String, Object?>> rows);

  /// Calls an edge function (`sync-customer`, `capture-lead`). Never throws.
  Future<FunctionResult> invokeFunction(String name, Map<String, Object?> body);

  /// Everything the backend holds for the signed-in user, for "Export my
  /// data".
  Future<Map<String, Object?>> exportMine();

  /// Deletes the signed-in user's backed-up vehicles, reports and customer
  /// profile (the account itself is kept).
  Future<void> deleteMine();
}

class OfflineCloudGateway implements CloudGateway {
  const OfflineCloudGateway();
  @override
  bool get isAvailable => false;
  @override
  Future<void> insertEvents(List<Map<String, Object?>> rows) async {}
  @override
  Future<void> insertContribution(Map<String, Object?> row) async {}
  @override
  Future<List<Map<String, Object?>>> fetchVehicles() async => const [];
  @override
  Future<void> upsertVehicles(List<Map<String, Object?>> rows) async {}
  @override
  Future<void> deleteVehicles(List<String> ids) async {}
  @override
  Future<List<Map<String, Object?>>> fetchReports() async => const [];
  @override
  Future<void> upsertReports(List<Map<String, Object?>> rows) async {}
  @override
  Future<void> deleteReports(List<String> ids) async {}
  @override
  Future<Map<String, Object?>?> fetchCustomer() async => null;
  @override
  Future<void> upsertCustomer(Map<String, Object?> row) async {}
  @override
  Future<List<Map<String, Object?>>> fetchOwnedProducts() async => const [];
  @override
  Future<void> upsertOwnedProducts(List<Map<String, Object?>> rows) async {}
  @override
  Future<void> deleteOwnedProducts(List<String> ids) async {}
  @override
  Future<void> deleteCustomerData() async {}
  @override
  Future<List<Map<String, Object?>>> fetchConsentLog() async => const [];
  @override
  Future<void> appendConsentLog(List<Map<String, Object?>> rows) async {}
  @override
  Future<FunctionResult> invokeFunction(
    String name,
    Map<String, Object?> body,
  ) async => FunctionResult.unreachable;
  @override
  Future<Map<String, Object?>> exportMine() async => const {};
  @override
  Future<void> deleteMine() async {}
}

class SupabaseCloudGateway implements CloudGateway {
  SupabaseCloudGateway(this._client);

  final sb.SupabaseClient _client;
  static const _timeout = Duration(seconds: 20);

  @override
  bool get isAvailable => true;

  @override
  Future<void> insertEvents(List<Map<String, Object?>> rows) async {
    if (rows.isEmpty) return;
    await _client.from('app_events').insert(rows).timeout(_timeout);
  }

  @override
  Future<void> insertContribution(Map<String, Object?> row) async {
    await _client
        .from('diagnostic_contributions')
        .insert(row)
        .timeout(_timeout);
  }

  Future<List<Map<String, Object?>>> _all(String table) async {
    final rows = await _client.from(table).select().timeout(_timeout);
    return rows.map((r) => Map<String, Object?>.from(r)).toList();
  }

  @override
  Future<List<Map<String, Object?>>> fetchVehicles() => _all('vehicles');

  @override
  Future<void> upsertVehicles(List<Map<String, Object?>> rows) async {
    if (rows.isEmpty) return;
    await _client.from('vehicles').upsert(rows).timeout(_timeout);
  }

  @override
  Future<void> deleteVehicles(List<String> ids) async {
    if (ids.isEmpty) return;
    await _client
        .from('vehicles')
        .delete()
        .inFilter('id', ids)
        .timeout(_timeout);
  }

  @override
  Future<List<Map<String, Object?>>> fetchReports() => _all('reports');

  @override
  Future<void> upsertReports(List<Map<String, Object?>> rows) async {
    if (rows.isEmpty) return;
    await _client.from('reports').upsert(rows).timeout(_timeout);
  }

  @override
  Future<void> deleteReports(List<String> ids) async {
    if (ids.isEmpty) return;
    await _client
        .from('reports')
        .delete()
        .inFilter('id', ids)
        .timeout(_timeout);
  }

  String? get _uid => _client.auth.currentUser?.id;

  @override
  Future<Map<String, Object?>?> fetchCustomer() async {
    final uid = _uid;
    if (uid == null) return null;
    final row = await _client
        .from('customers')
        .select()
        .eq('user_id', uid)
        .maybeSingle()
        .timeout(_timeout);
    return row == null ? null : Map<String, Object?>.from(row);
  }

  @override
  Future<void> upsertCustomer(Map<String, Object?> row) async {
    await _client.from('customers').upsert(row).timeout(_timeout);
  }

  @override
  Future<List<Map<String, Object?>>> fetchOwnedProducts() =>
      _all('owned_products');

  @override
  Future<void> upsertOwnedProducts(List<Map<String, Object?>> rows) async {
    if (rows.isEmpty) return;
    await _client.from('owned_products').upsert(rows).timeout(_timeout);
  }

  @override
  Future<void> deleteOwnedProducts(List<String> ids) async {
    if (ids.isEmpty) return;
    await _client
        .from('owned_products')
        .delete()
        .inFilter('id', ids)
        .timeout(_timeout);
  }

  @override
  Future<void> deleteCustomerData() async {
    final uid = _uid;
    if (uid == null) return;
    await _client
        .from('owned_products')
        .delete()
        .eq('user_id', uid)
        .timeout(_timeout);
    await _client
        .from('customers')
        .delete()
        .eq('user_id', uid)
        .timeout(_timeout);
  }

  @override
  Future<List<Map<String, Object?>>> fetchConsentLog() async {
    final rows = await _client
        .from('consent_log')
        .select('kind, granted, text_version, channel, at')
        .order('at', ascending: true)
        .timeout(_timeout);
    return rows.map((r) => Map<String, Object?>.from(r)).toList();
  }

  @override
  Future<void> appendConsentLog(List<Map<String, Object?>> rows) async {
    if (rows.isEmpty) return;
    await _client
        .from('consent_log')
        .upsert(
          rows,
          onConflict: 'user_id,kind,at,granted',
          ignoreDuplicates: true,
        )
        .timeout(_timeout);
  }

  @override
  Future<FunctionResult> invokeFunction(
    String name,
    Map<String, Object?> body,
  ) async {
    try {
      final res = await _client.functions
          .invoke(name, body: body)
          .timeout(_timeout);
      return FunctionResult(res.status, _asMap(res.data));
    } on sb.FunctionException catch (e) {
      return FunctionResult(e.status, _asMap(e.details));
    } catch (_) {
      return FunctionResult.unreachable;
    }
  }

  static Map<String, Object?> _asMap(Object? v) {
    try {
      final decoded = v is String ? jsonDecode(v) : v;
      return decoded is Map ? Map<String, Object?>.from(decoded) : const {};
    } catch (_) {
      return const {};
    }
  }

  /// Runs an extra export/delete step without letting a missing table (the
  /// customer migration not applied yet) break the rest.
  Future<T> _tolerant<T>(Future<T> Function() run, T fallback) async {
    try {
      return await run();
    } catch (_) {
      return fallback;
    }
  }

  @override
  Future<Map<String, Object?>> exportMine() async => {
    'vehicles': await fetchVehicles(),
    'reports': await fetchReports(),
    'customer': await _tolerant(fetchCustomer, null),
    'owned_products': await _tolerant(fetchOwnedProducts, const []),
    'consent_log': await _tolerant(fetchConsentLog, const []),
  };

  @override
  Future<void> deleteMine() async {
    final uid = _uid;
    if (uid == null) return;
    await _client.from('reports').delete().eq('user_id', uid).timeout(_timeout);
    await _client
        .from('vehicles')
        .delete()
        .eq('user_id', uid)
        .timeout(_timeout);
    await _tolerant(deleteCustomerData, null);
  }
}
