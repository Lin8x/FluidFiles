import '../core/names.dart';
import 'oauth.dart';
import 'provider.dart';
import 's3.dart';
import 'secrets.dart';
import 'sftp.dart';
import 'webdav.dart';

/// The services an account can be of.
enum CloudKind {
  gdrive('Google Drive', 0xFF1A73E8, 'G', signIn: SignInService.google),
  onedrive('OneDrive', 0xFF0364B8, 'O', signIn: SignInService.microsoft),
  dropbox('Dropbox', 0xFF0061FE, 'D', signIn: SignInService.dropbox),
  webdav('WebDAV or Nextcloud', 0xFF0082C9, 'W'),
  s3('S3 (AWS, B2, Wasabi, R2)', 0xFFC2640A, 'S3'),
  sftp('SFTP server', 0xFF5F6368, '>_');

  final String label;
  final int color;
  final String letter;
  final SignInService? signIn;
  const CloudKind(this.label, this.color, this.letter, {this.signIn});

  /// "S3", "WebDAV": what fits in the sidebar.
  String get short => switch (this) {
    webdav => 'WebDAV',
    s3 => 'S3',
    sftp => 'SFTP',
    _ => label,
  };
}

enum KeepMode { opened, mirror, upload }

enum ConflictRule { both, newest, local, cloud, ask }

/// One cloud account and how it's kept in step. Its password or sign-in is in the keychain.
class CloudAccount {
  final String id;
  final CloudKind kind;

  /// Where it is: `url`, `user`, `bucket`, `region`, `key`, `prefix`.
  final Map<String, String> at;

  /// Who it belongs to: an email address, or name@server.
  String email;
  String nick;
  int? used, total;

  /// The folder on this device.
  String root;
  KeepMode mode;

  /// Top folders that stay in the cloud only.
  Set<String> skipFolders;

  /// Patterns of files that never go up, like .gitignore's simplest ones.
  List<String> skip;
  int upLimit, downLimit; // bytes per second, 0 for none
  bool nightOnly;
  ConflictRule conflict;
  bool encrypt;
  String? salt; // base64, for the encryption key
  String metered; // pause | small | go
  String versions; // service | 30 | forever
  bool unfolded, paused;

  CloudAccount({
    required this.id,
    required this.kind,
    required this.at,
    required this.email,
    required this.root,
    this.nick = '',
    this.used,
    this.total,
    this.mode = KeepMode.opened,
    Set<String>? skipFolders,
    List<String>? skip,
    this.upLimit = 0,
    this.downLimit = 0,
    this.nightOnly = false,
    this.conflict = ConflictRule.both,
    this.encrypt = false,
    this.salt,
    this.metered = 'pause',
    this.versions = 'service',
    this.unfolded = true,
    this.paused = false,
  }) : skipFolders = skipFolders ?? {},
       skip = skip ?? [...usualSkips];

  static const usualSkips = ['node_modules/', '*.tmp', r'~$*', '.DS_Store', 'Thumbs.db', 'desktop.ini'];

  String get name => nick.isEmpty ? kind.short : nick;

  Map<String, dynamic> toJson() => {
    'id': id, 'kind': kind.name, 'at': at, 'email': email, 'root': root, 'nick': nick, 'used': used, 'total': total, 'mode': mode.name, //
    'skipFolders': skipFolders.toList(), 'skip': skip, 'upLimit': upLimit, 'downLimit': downLimit, 'nightOnly': nightOnly, 'conflict': conflict.name,
    'encrypt': encrypt, 'salt': salt, 'metered': metered, 'versions': versions, 'unfolded': unfolded, 'paused': paused,
  };

  static CloudAccount? fromJson(Map j) {
    final kind = CloudKind.values.asNameMap()[j['kind']];
    if (kind == null || j['id'] is! String || j['root'] is! String) return null;
    return CloudAccount(
      id: j['id'],
      kind: kind,
      at: Map<String, String>.from(j['at'] ?? const {}),
      email: '${j['email'] ?? ''}',
      root: j['root'],
      nick: '${j['nick'] ?? ''}',
      used: j['used'],
      total: j['total'],
      mode: KeepMode.values.asNameMap()[j['mode']] ?? KeepMode.opened,
      skipFolders: Set<String>.from(j['skipFolders'] ?? const []),
      skip: List<String>.from(j['skip'] ?? usualSkips),
      upLimit: j['upLimit'] ?? 0,
      downLimit: j['downLimit'] ?? 0,
      nightOnly: j['nightOnly'] ?? false,
      conflict: ConflictRule.values.asNameMap()[j['conflict']] ?? ConflictRule.both,
      encrypt: j['encrypt'] ?? false,
      salt: j['salt'],
      metered: '${j['metered'] ?? 'pause'}',
      versions: '${j['versions'] ?? 'service'}',
      unfolded: j['unfolded'] ?? true,
      paused: j['paused'] ?? false,
    );
  }

  /// Our own files and folders, which never sync.
  static const marker = '.fluidfiles-cloud', partEnd = '.ffpart', versionsDir = '.fluidfiles-versions';

  /// Whether something at [rel] is left alone: ours, a skipped folder, or a skip pattern.
  bool ignores(String rel, {bool dir = false}) {
    final parts = rel.split('/');
    if (parts.last == marker || parts.last.endsWith(partEnd) || parts.first == versionsDir || parts.first == backupsName || skipFolders.contains(parts.first)) return true;
    for (final raw in skip) {
      var pat = raw.trim();
      if (pat.isEmpty || pat.startsWith('#')) continue;
      final folders = pat.endsWith('/');
      if (folders) pat = pat.substring(0, pat.length - 1);
      if (pat.startsWith('/')) pat = pat.substring(1);
      if (pat.contains('/')) {
        for (var i = 1; i <= parts.length; i++) {
          if ((!folders || i < parts.length || dir) && _glob(pat, parts.sublist(0, i).join('/'))) return true;
        }
      } else {
        for (final (i, s) in parts.indexed) {
          if ((!folders || i < parts.length - 1 || dir) && _glob(pat, s)) return true;
        }
      }
    }
    return false;
  }

  static final _globs = <String, RegExp>{};
  static bool _glob(String pat, String s) => (_globs[pat] ??= RegExp('^${RegExp.escape(pat).replaceAll(r'\*', '.*').replaceAll(r'\?', '.')}\$', caseSensitive: false)).hasMatch(s);

  /// Makes the connection. Throws when the keychain doesn't have the secret any more.
  Future<CloudProvider> connect(Secrets secrets, String privateDir) async {
    final secret = await secrets.find(id);
    if (kind == CloudKind.sftp) return _sftp(secret ?? '', privateDir);
    if (secret == null || secret.isEmpty) throw const CloudError('Sign in again: the keychain doesn’t have this account any more.', signIn: true);
    Future<void> renew(String t) => secrets.save(id, t);
    return switch (kind) {
      CloudKind.gdrive => GoogleDrive(secret, onRefresh: renew),
      CloudKind.onedrive => OneDrive(secret, onRefresh: renew),
      CloudKind.dropbox => Dropbox(secret, onRefresh: renew),
      CloudKind.webdav => WebDav(at['url']!, at['user'] ?? '', secret),
      CloudKind.s3 => S3(at['url']!, bucket: at['bucket']!, accessKey: at['key']!, secret: secret, region: at['region'], prefix: at['prefix'] ?? ''),
      CloudKind.sftp => _sftp(secret, privateDir),
    };
  }

  Sftp _sftp(String secret, String privateDir) {
    final a = Sftp.read(at['url']!);
    return Sftp(host: a.host, user: at['user'] ?? a.user ?? '', port: a.port, root: a.root, password: secret.isEmpty ? null : secret, privateDir: privateDir);
  }
}

/// Where backups go inside an account.
const backupsName = '$appName Backups';
