import 'dart:convert';
import 'dart:typed_data';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../analysis/net_density_analyzer.dart';
import '../config.dart';

class DriveException implements Exception {
  final String message;
  final int? statusCode;
  DriveException(this.message, [this.statusCode]);
  DriveException.sessionExpired()
      : message = 'Your Google session has expired. Open Settings, sign out, then sign in again and retry. '
            'Your photo is still kept.',
        statusCode = 401;
  @override
  String toString() => message;
}

/// Sends one capture's artifacts (original photo, segmented cutout, GNG
/// overlay, metrics JSON) plus a CSV row to the Apps Script relay, which
/// writes them into the shared Drive folder. The user's Google ID token
/// identifies who uploaded; no Drive permission is requested from the user.
class DriveUploader {
  final GoogleSignInAccount account;
  DriveUploader(this.account);

  Future<void> uploadCaptureBundle({
    required String captureIndex,
    required int hst,
    required DateTime capturedAt,
    required Uint8List originalPng,
    required Uint8List segmentedPng,
    required Uint8List visualizationPng,
    required NetDensityMetrics metrics,
  }) async {
    final index = captureIndex.trim();
    final prefix = 'melon-$index-HST$hst-${DateFormat("yyyyMMdd'T'HHmmss").format(capturedAt)}';
    final timestamp = DateFormat('dd_MM_yyyy HH:mm:ss').format(capturedAt);
    final m = metrics;
    final json = const JsonEncoder.withIndent('  ').convert({
      'captureIndex': index,
      'hst': hst,
      'date': timestamp,
      'uploadedAt': DateTime.now().toUtc().toIso8601String(),
      'polarity': m.invertPolarity ? 'light' : 'dark',
      'nodeCount': m.nodeCount,
      'prunedEdgeCount': m.prunedEdgeCount,
      'roiAreaPx': m.roiAreaPx,
      'branchDensity': m.branchDensity,
      'lengthDensity': m.lengthDensity,
      'dataFractionOfROI': m.dataFractionOfROI,
      'strokeWidthPx': m.strokeWidthPx,
      'dEq': m.dEq,
      'meanL': m.meanL,
      'meanA': m.meanA,
      'meanB': m.meanB,
    });
    String b64(Uint8List d) => base64Encode(d);
    final payload = <String, dynamic>{
      'dateFolder': DateFormat('dd_MM_yyyy').format(capturedAt),
      'files': [
        {'name': '$prefix-original.png', 'mime': 'image/png', 'dataBase64': b64(originalPng)},
        {'name': '$prefix-segmented.png', 'mime': 'image/png', 'dataBase64': b64(segmentedPng)},
        {'name': '$prefix-gng.png', 'mime': 'image/png', 'dataBase64': b64(visualizationPng)},
        {'name': '$prefix-metrics.json', 'mime': 'application/json', 'dataBase64': b64(Uint8List.fromList(utf8.encode(json)))},
      ],
      'row': [
        index, timestamp, m.invertPolarity ? 'light' : 'dark', m.nodeCount, m.prunedEdgeCount, m.roiAreaPx,
        m.branchDensity, m.lengthDensity, m.dataFractionOfROI, m.strokeWidthPx, m.dEq, m.meanL, m.meanA, m.meanB, hst,
      ],
    };

    try {
      await _send(account, payload);
    } on DriveException catch (e) {
      if (e.statusCode != 401) rethrow;
      // ID tokens last about an hour; get a fresh one silently and retry once.
      final fresh = await GoogleSignIn.instance.attemptLightweightAuthentication();
      if (fresh == null) throw DriveException.sessionExpired();
      try {
        await _send(fresh, payload);
      } on DriveException catch (e2) {
        if (e2.statusCode == 401) throw DriveException.sessionExpired();
        rethrow;
      }
    }
  }

  Future<void> _send(GoogleSignInAccount acct, Map<String, dynamic> payload) async {
    if (uploadEndpoint.isEmpty) throw DriveException('Upload endpoint is not configured in this build.');
    final idToken = acct.authentication.idToken;
    if (idToken == null) throw DriveException.sessionExpired();
    final body = jsonEncode({...payload, 'idToken': idToken});
    final client = http.Client();
    try {
      // Apps Script answers a POST with a 302 to the result; follow it with GET.
      var req = http.Request('POST', Uri.parse(uploadEndpoint))
        ..headers['Content-Type'] = 'text/plain;charset=utf-8'
        ..body = body
        ..followRedirects = false;
      var res = await http.Response.fromStream(await client.send(req).timeout(const Duration(minutes: 3)));
      for (var i = 0; i < 5 && res.isRedirect; i++) {
        final loc = res.headers['location'];
        if (loc == null) break;
        res = await client.get(Uri.parse(loc));
      }
      Map<String, dynamic> out;
      try {
        out = jsonDecode(res.body) as Map<String, dynamic>;
      } catch (_) {
        throw DriveException('Upload failed (HTTP ${res.statusCode}): unexpected response from the upload service.', res.statusCode);
      }
      if (out['ok'] == true) return;
      final err = '${out['error'] ?? 'unknown error'}';
      if (err.startsWith('auth:')) throw DriveException(err, 401);
      throw DriveException('Upload failed: $err', res.statusCode);
    } finally {
      client.close();
    }
  }
}
