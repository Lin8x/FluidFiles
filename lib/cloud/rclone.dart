import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:pointycastle/export.dart';

import '../files/places.dart' show homePath;
import 'provider.dart';

/// One remote of an rclone.conf that can be used here, or [why] it can't.
class RcloneRemote {
  final String name, type;
  final Map<String, String> v;
  final String? why;
  const RcloneRemote(this.name, this.type, this.v, [this.why]);
}

/// Where rclone keeps its settings on this computer, when it does.
String? rcloneConfigPath() {
  final env = Platform.environment;
  for (final x in [
    ?env['RCLONE_CONFIG'],
    if (env['APPDATA'] != null) p.join(env['APPDATA']!, 'rclone', 'rclone.conf'),
    p.join(env['XDG_CONFIG_HOME'] ?? p.join(homePath, '.config'), 'rclone', 'rclone.conf'),
    p.join(homePath, '.rclone.conf'),
  ]) {
    if (File(x).existsSync()) return x;
  }
  return null;
}

/// rclone hides passwords with a key everyone knows, so they aren't readable at a glance.
String reveal(String hidden) {
  const key = [0x9c, 0x93, 0x5b, 0x48, 0x73, 0x0a, 0x55, 0x4d, 0x6b, 0xfd, 0x7c, 0x63, 0xc8, 0x86, 0xa9, 0x2b, 0xd3, 0x90, 0x19, 0x8e, 0xb8, 0x12, 0x8a, 0xfb, 0xf4, 0xde, 0x16, 0x2b, 0x8b, 0x95, 0xf6, 0x38];
  if (hidden.isEmpty) return '';
  final Uint8List b;
  try {
    b = base64Url.decode(base64Url.normalize(hidden));
  } on FormatException {
    throw const CloudError('A password in rclone.conf can’t be read.');
  }
  if (b.length < 16) throw const CloudError('A password in rclone.conf can’t be read.');
  final c = CTRStreamCipher(AESEngine())..init(false, ParametersWithIV(KeyParameter(Uint8List.fromList(key)), b.sublist(0, 16)));
  return utf8.decode(c.process(b.sublist(16)), allowMalformed: true);
}

List<RcloneRemote> readRclone(String text) {
  if (text.contains('RCLONE_ENCRYPT_V0:')) throw const CloudError('Your rclone.conf has a password. Take it off in rclone first (rclone config, s), then import.');
  final out = <RcloneRemote>[];
  String? name;
  var v = <String, String>{};
  void end() {
    final n = name;
    if (n == null) return;
    final type = v['type'] ?? '';
    out.add(RcloneRemote(n, type, v, switch (type) {
      'webdav' => v['url'] == null ? 'It has no address.' : v['bearer_token'] != null || v['bearer_token_command'] != null ? 'It signs in with a token, which isn’t supported.' : null,
      's3' => v['env_auth'] == 'true' || v['access_key_id'] == null ? 'It has no keys in rclone.conf.' : null,
      'sftp' => v['host'] == null ? 'It has no server.' : v['key_pem'] != null || v['key_file'] != null ? 'It names its own key file. Add that key to ~/.ssh/config, then add the server by hand.' : null,
      'drive' || 'onedrive' || 'dropbox' => 'Sign in to it with “Add account”.',
      'crypt' || 'alias' || 'union' || 'combine' || 'chunker' || 'compress' => 'It’s a layer on top of another remote.',
      _ => '“$type” isn’t supported yet.',
    }));
  }

  for (final raw in const LineSplitter().convert(text)) {
    final l = raw.trim();
    if (l.isEmpty || l.startsWith('#') || l.startsWith(';')) continue;
    if (l.startsWith('[') && l.endsWith(']')) {
      end();
      name = l.substring(1, l.length - 1);
      v = {};
    } else if (l.indexOf('=') case final at when at > 0) {
      v[l.substring(0, at).trim()] = l.substring(at + 1).trim();
    }
  }
  end();
  return out;
}
