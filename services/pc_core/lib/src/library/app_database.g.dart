// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $LibraryRootsTable extends LibraryRoots
    with TableInfo<$LibraryRootsTable, LibraryRootRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LibraryRootsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pathMeta = const VerificationMeta('path');
  @override
  late final GeneratedColumn<String> path = GeneratedColumn<String>(
    'path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('music'),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastScanAtMeta = const VerificationMeta(
    'lastScanAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastScanAt = GeneratedColumn<DateTime>(
    'last_scan_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [id, path, kind, createdAt, lastScanAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'library_roots';
  @override
  VerificationContext validateIntegrity(
    Insertable<LibraryRootRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('path')) {
      context.handle(
        _pathMeta,
        path.isAcceptableOrUnknown(data['path']!, _pathMeta),
      );
    } else if (isInserting) {
      context.missing(_pathMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('last_scan_at')) {
      context.handle(
        _lastScanAtMeta,
        lastScanAt.isAcceptableOrUnknown(
          data['last_scan_at']!,
          _lastScanAtMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LibraryRootRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LibraryRootRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      path: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}path'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      lastScanAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_scan_at'],
      ),
    );
  }

  @override
  $LibraryRootsTable createAlias(String alias) {
    return $LibraryRootsTable(attachedDatabase, alias);
  }
}

class LibraryRootRow extends DataClass implements Insertable<LibraryRootRow> {
  final String id;
  final String path;

  /// `music` (default, manually added library root) or `upload` (a root
  /// created only because the user picked an upload directory outside every
  /// existing root).
  final String kind;
  final DateTime createdAt;
  final DateTime? lastScanAt;
  const LibraryRootRow({
    required this.id,
    required this.path,
    required this.kind,
    required this.createdAt,
    this.lastScanAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['path'] = Variable<String>(path);
    map['kind'] = Variable<String>(kind);
    map['created_at'] = Variable<DateTime>(createdAt);
    if (!nullToAbsent || lastScanAt != null) {
      map['last_scan_at'] = Variable<DateTime>(lastScanAt);
    }
    return map;
  }

  LibraryRootsCompanion toCompanion(bool nullToAbsent) {
    return LibraryRootsCompanion(
      id: Value(id),
      path: Value(path),
      kind: Value(kind),
      createdAt: Value(createdAt),
      lastScanAt: lastScanAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastScanAt),
    );
  }

  factory LibraryRootRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LibraryRootRow(
      id: serializer.fromJson<String>(json['id']),
      path: serializer.fromJson<String>(json['path']),
      kind: serializer.fromJson<String>(json['kind']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      lastScanAt: serializer.fromJson<DateTime?>(json['lastScanAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'path': serializer.toJson<String>(path),
      'kind': serializer.toJson<String>(kind),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'lastScanAt': serializer.toJson<DateTime?>(lastScanAt),
    };
  }

  LibraryRootRow copyWith({
    String? id,
    String? path,
    String? kind,
    DateTime? createdAt,
    Value<DateTime?> lastScanAt = const Value.absent(),
  }) => LibraryRootRow(
    id: id ?? this.id,
    path: path ?? this.path,
    kind: kind ?? this.kind,
    createdAt: createdAt ?? this.createdAt,
    lastScanAt: lastScanAt.present ? lastScanAt.value : this.lastScanAt,
  );
  LibraryRootRow copyWithCompanion(LibraryRootsCompanion data) {
    return LibraryRootRow(
      id: data.id.present ? data.id.value : this.id,
      path: data.path.present ? data.path.value : this.path,
      kind: data.kind.present ? data.kind.value : this.kind,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      lastScanAt: data.lastScanAt.present
          ? data.lastScanAt.value
          : this.lastScanAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LibraryRootRow(')
          ..write('id: $id, ')
          ..write('path: $path, ')
          ..write('kind: $kind, ')
          ..write('createdAt: $createdAt, ')
          ..write('lastScanAt: $lastScanAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, path, kind, createdAt, lastScanAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LibraryRootRow &&
          other.id == this.id &&
          other.path == this.path &&
          other.kind == this.kind &&
          other.createdAt == this.createdAt &&
          other.lastScanAt == this.lastScanAt);
}

class LibraryRootsCompanion extends UpdateCompanion<LibraryRootRow> {
  final Value<String> id;
  final Value<String> path;
  final Value<String> kind;
  final Value<DateTime> createdAt;
  final Value<DateTime?> lastScanAt;
  final Value<int> rowid;
  const LibraryRootsCompanion({
    this.id = const Value.absent(),
    this.path = const Value.absent(),
    this.kind = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.lastScanAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LibraryRootsCompanion.insert({
    required String id,
    required String path,
    this.kind = const Value.absent(),
    required DateTime createdAt,
    this.lastScanAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       path = Value(path),
       createdAt = Value(createdAt);
  static Insertable<LibraryRootRow> custom({
    Expression<String>? id,
    Expression<String>? path,
    Expression<String>? kind,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? lastScanAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (path != null) 'path': path,
      if (kind != null) 'kind': kind,
      if (createdAt != null) 'created_at': createdAt,
      if (lastScanAt != null) 'last_scan_at': lastScanAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LibraryRootsCompanion copyWith({
    Value<String>? id,
    Value<String>? path,
    Value<String>? kind,
    Value<DateTime>? createdAt,
    Value<DateTime?>? lastScanAt,
    Value<int>? rowid,
  }) {
    return LibraryRootsCompanion(
      id: id ?? this.id,
      path: path ?? this.path,
      kind: kind ?? this.kind,
      createdAt: createdAt ?? this.createdAt,
      lastScanAt: lastScanAt ?? this.lastScanAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (path.present) {
      map['path'] = Variable<String>(path.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (lastScanAt.present) {
      map['last_scan_at'] = Variable<DateTime>(lastScanAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LibraryRootsCompanion(')
          ..write('id: $id, ')
          ..write('path: $path, ')
          ..write('kind: $kind, ')
          ..write('createdAt: $createdAt, ')
          ..write('lastScanAt: $lastScanAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TracksTable extends Tracks with TableInfo<$TracksTable, TrackRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TracksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _rootIdMeta = const VerificationMeta('rootId');
  @override
  late final GeneratedColumn<String> rootId = GeneratedColumn<String>(
    'root_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _relativePathMeta = const VerificationMeta(
    'relativePath',
  );
  @override
  late final GeneratedColumn<String> relativePath = GeneratedColumn<String>(
    'relative_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fileNameMeta = const VerificationMeta(
    'fileName',
  );
  @override
  late final GeneratedColumn<String> fileName = GeneratedColumn<String>(
    'file_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fileSizeMeta = const VerificationMeta(
    'fileSize',
  );
  @override
  late final GeneratedColumn<int> fileSize = GeneratedColumn<int>(
    'file_size',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fileMtimeNsMeta = const VerificationMeta(
    'fileMtimeNs',
  );
  @override
  late final GeneratedColumn<int> fileMtimeNs = GeneratedColumn<int>(
    'file_mtime_ns',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _artistMeta = const VerificationMeta('artist');
  @override
  late final GeneratedColumn<String> artist = GeneratedColumn<String>(
    'artist',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _albumMeta = const VerificationMeta('album');
  @override
  late final GeneratedColumn<String> album = GeneratedColumn<String>(
    'album',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _albumArtistMeta = const VerificationMeta(
    'albumArtist',
  );
  @override
  late final GeneratedColumn<String> albumArtist = GeneratedColumn<String>(
    'album_artist',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _genreMeta = const VerificationMeta('genre');
  @override
  late final GeneratedColumn<String> genre = GeneratedColumn<String>(
    'genre',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _yearMeta = const VerificationMeta('year');
  @override
  late final GeneratedColumn<int> year = GeneratedColumn<int>(
    'year',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _trackNumberMeta = const VerificationMeta(
    'trackNumber',
  );
  @override
  late final GeneratedColumn<int> trackNumber = GeneratedColumn<int>(
    'track_number',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _discNumberMeta = const VerificationMeta(
    'discNumber',
  );
  @override
  late final GeneratedColumn<int> discNumber = GeneratedColumn<int>(
    'disc_number',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _durationMsMeta = const VerificationMeta(
    'durationMs',
  );
  @override
  late final GeneratedColumn<int> durationMs = GeneratedColumn<int>(
    'duration_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sampleRateMeta = const VerificationMeta(
    'sampleRate',
  );
  @override
  late final GeneratedColumn<int> sampleRate = GeneratedColumn<int>(
    'sample_rate',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _channelsMeta = const VerificationMeta(
    'channels',
  );
  @override
  late final GeneratedColumn<int> channels = GeneratedColumn<int>(
    'channels',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _bitDepthMeta = const VerificationMeta(
    'bitDepth',
  );
  @override
  late final GeneratedColumn<int> bitDepth = GeneratedColumn<int>(
    'bit_depth',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _coverRelPathMeta = const VerificationMeta(
    'coverRelPath',
  );
  @override
  late final GeneratedColumn<String> coverRelPath = GeneratedColumn<String>(
    'cover_rel_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _coverMimeMeta = const VerificationMeta(
    'coverMime',
  );
  @override
  late final GeneratedColumn<String> coverMime = GeneratedColumn<String>(
    'cover_mime',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _coverSha256Meta = const VerificationMeta(
    'coverSha256',
  );
  @override
  late final GeneratedColumn<String> coverSha256 = GeneratedColumn<String>(
    'cover_sha256',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isMissingMeta = const VerificationMeta(
    'isMissing',
  );
  @override
  late final GeneratedColumn<bool> isMissing = GeneratedColumn<bool>(
    'is_missing',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_missing" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _missingAtMeta = const VerificationMeta(
    'missingAt',
  );
  @override
  late final GeneratedColumn<DateTime> missingAt = GeneratedColumn<DateTime>(
    'missing_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _addedAtMeta = const VerificationMeta(
    'addedAt',
  );
  @override
  late final GeneratedColumn<DateTime> addedAt = GeneratedColumn<DateTime>(
    'added_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastSeenAtMeta = const VerificationMeta(
    'lastSeenAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastSeenAt = GeneratedColumn<DateTime>(
    'last_seen_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _manualRankMeta = const VerificationMeta(
    'manualRank',
  );
  @override
  late final GeneratedColumn<int> manualRank = GeneratedColumn<int>(
    'manual_rank',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _sortTitleMeta = const VerificationMeta(
    'sortTitle',
  );
  @override
  late final GeneratedColumn<String> sortTitle = GeneratedColumn<String>(
    'sort_title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _sortArtistMeta = const VerificationMeta(
    'sortArtist',
  );
  @override
  late final GeneratedColumn<String> sortArtist = GeneratedColumn<String>(
    'sort_artist',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _sortAlbumMeta = const VerificationMeta(
    'sortAlbum',
  );
  @override
  late final GeneratedColumn<String> sortAlbum = GeneratedColumn<String>(
    'sort_album',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _searchTextMeta = const VerificationMeta(
    'searchText',
  );
  @override
  late final GeneratedColumn<String> searchText = GeneratedColumn<String>(
    'search_text',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _contentSha256Meta = const VerificationMeta(
    'contentSha256',
  );
  @override
  late final GeneratedColumn<String> contentSha256 = GeneratedColumn<String>(
    'content_sha256',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _metadataVersionMeta = const VerificationMeta(
    'metadataVersion',
  );
  @override
  late final GeneratedColumn<int> metadataVersion = GeneratedColumn<int>(
    'metadata_version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _volumeSerialHexMeta = const VerificationMeta(
    'volumeSerialHex',
  );
  @override
  late final GeneratedColumn<String> volumeSerialHex = GeneratedColumn<String>(
    'volume_serial_hex',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _fileIdHexMeta = const VerificationMeta(
    'fileIdHex',
  );
  @override
  late final GeneratedColumn<String> fileIdHex = GeneratedColumn<String>(
    'file_id_hex',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    rootId,
    relativePath,
    fileName,
    fileSize,
    fileMtimeNs,
    title,
    artist,
    album,
    albumArtist,
    genre,
    year,
    trackNumber,
    discNumber,
    durationMs,
    sampleRate,
    channels,
    bitDepth,
    coverRelPath,
    coverMime,
    coverSha256,
    isMissing,
    missingAt,
    addedAt,
    updatedAt,
    lastSeenAt,
    manualRank,
    sortTitle,
    sortArtist,
    sortAlbum,
    searchText,
    contentSha256,
    metadataVersion,
    volumeSerialHex,
    fileIdHex,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'tracks';
  @override
  VerificationContext validateIntegrity(
    Insertable<TrackRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('root_id')) {
      context.handle(
        _rootIdMeta,
        rootId.isAcceptableOrUnknown(data['root_id']!, _rootIdMeta),
      );
    } else if (isInserting) {
      context.missing(_rootIdMeta);
    }
    if (data.containsKey('relative_path')) {
      context.handle(
        _relativePathMeta,
        relativePath.isAcceptableOrUnknown(
          data['relative_path']!,
          _relativePathMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_relativePathMeta);
    }
    if (data.containsKey('file_name')) {
      context.handle(
        _fileNameMeta,
        fileName.isAcceptableOrUnknown(data['file_name']!, _fileNameMeta),
      );
    } else if (isInserting) {
      context.missing(_fileNameMeta);
    }
    if (data.containsKey('file_size')) {
      context.handle(
        _fileSizeMeta,
        fileSize.isAcceptableOrUnknown(data['file_size']!, _fileSizeMeta),
      );
    } else if (isInserting) {
      context.missing(_fileSizeMeta);
    }
    if (data.containsKey('file_mtime_ns')) {
      context.handle(
        _fileMtimeNsMeta,
        fileMtimeNs.isAcceptableOrUnknown(
          data['file_mtime_ns']!,
          _fileMtimeNsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_fileMtimeNsMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('artist')) {
      context.handle(
        _artistMeta,
        artist.isAcceptableOrUnknown(data['artist']!, _artistMeta),
      );
    }
    if (data.containsKey('album')) {
      context.handle(
        _albumMeta,
        album.isAcceptableOrUnknown(data['album']!, _albumMeta),
      );
    }
    if (data.containsKey('album_artist')) {
      context.handle(
        _albumArtistMeta,
        albumArtist.isAcceptableOrUnknown(
          data['album_artist']!,
          _albumArtistMeta,
        ),
      );
    }
    if (data.containsKey('genre')) {
      context.handle(
        _genreMeta,
        genre.isAcceptableOrUnknown(data['genre']!, _genreMeta),
      );
    }
    if (data.containsKey('year')) {
      context.handle(
        _yearMeta,
        year.isAcceptableOrUnknown(data['year']!, _yearMeta),
      );
    }
    if (data.containsKey('track_number')) {
      context.handle(
        _trackNumberMeta,
        trackNumber.isAcceptableOrUnknown(
          data['track_number']!,
          _trackNumberMeta,
        ),
      );
    }
    if (data.containsKey('disc_number')) {
      context.handle(
        _discNumberMeta,
        discNumber.isAcceptableOrUnknown(data['disc_number']!, _discNumberMeta),
      );
    }
    if (data.containsKey('duration_ms')) {
      context.handle(
        _durationMsMeta,
        durationMs.isAcceptableOrUnknown(data['duration_ms']!, _durationMsMeta),
      );
    }
    if (data.containsKey('sample_rate')) {
      context.handle(
        _sampleRateMeta,
        sampleRate.isAcceptableOrUnknown(data['sample_rate']!, _sampleRateMeta),
      );
    }
    if (data.containsKey('channels')) {
      context.handle(
        _channelsMeta,
        channels.isAcceptableOrUnknown(data['channels']!, _channelsMeta),
      );
    }
    if (data.containsKey('bit_depth')) {
      context.handle(
        _bitDepthMeta,
        bitDepth.isAcceptableOrUnknown(data['bit_depth']!, _bitDepthMeta),
      );
    }
    if (data.containsKey('cover_rel_path')) {
      context.handle(
        _coverRelPathMeta,
        coverRelPath.isAcceptableOrUnknown(
          data['cover_rel_path']!,
          _coverRelPathMeta,
        ),
      );
    }
    if (data.containsKey('cover_mime')) {
      context.handle(
        _coverMimeMeta,
        coverMime.isAcceptableOrUnknown(data['cover_mime']!, _coverMimeMeta),
      );
    }
    if (data.containsKey('cover_sha256')) {
      context.handle(
        _coverSha256Meta,
        coverSha256.isAcceptableOrUnknown(
          data['cover_sha256']!,
          _coverSha256Meta,
        ),
      );
    }
    if (data.containsKey('is_missing')) {
      context.handle(
        _isMissingMeta,
        isMissing.isAcceptableOrUnknown(data['is_missing']!, _isMissingMeta),
      );
    }
    if (data.containsKey('missing_at')) {
      context.handle(
        _missingAtMeta,
        missingAt.isAcceptableOrUnknown(data['missing_at']!, _missingAtMeta),
      );
    }
    if (data.containsKey('added_at')) {
      context.handle(
        _addedAtMeta,
        addedAt.isAcceptableOrUnknown(data['added_at']!, _addedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_addedAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('last_seen_at')) {
      context.handle(
        _lastSeenAtMeta,
        lastSeenAt.isAcceptableOrUnknown(
          data['last_seen_at']!,
          _lastSeenAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_lastSeenAtMeta);
    }
    if (data.containsKey('manual_rank')) {
      context.handle(
        _manualRankMeta,
        manualRank.isAcceptableOrUnknown(data['manual_rank']!, _manualRankMeta),
      );
    }
    if (data.containsKey('sort_title')) {
      context.handle(
        _sortTitleMeta,
        sortTitle.isAcceptableOrUnknown(data['sort_title']!, _sortTitleMeta),
      );
    }
    if (data.containsKey('sort_artist')) {
      context.handle(
        _sortArtistMeta,
        sortArtist.isAcceptableOrUnknown(data['sort_artist']!, _sortArtistMeta),
      );
    }
    if (data.containsKey('sort_album')) {
      context.handle(
        _sortAlbumMeta,
        sortAlbum.isAcceptableOrUnknown(data['sort_album']!, _sortAlbumMeta),
      );
    }
    if (data.containsKey('search_text')) {
      context.handle(
        _searchTextMeta,
        searchText.isAcceptableOrUnknown(data['search_text']!, _searchTextMeta),
      );
    }
    if (data.containsKey('content_sha256')) {
      context.handle(
        _contentSha256Meta,
        contentSha256.isAcceptableOrUnknown(
          data['content_sha256']!,
          _contentSha256Meta,
        ),
      );
    }
    if (data.containsKey('metadata_version')) {
      context.handle(
        _metadataVersionMeta,
        metadataVersion.isAcceptableOrUnknown(
          data['metadata_version']!,
          _metadataVersionMeta,
        ),
      );
    }
    if (data.containsKey('volume_serial_hex')) {
      context.handle(
        _volumeSerialHexMeta,
        volumeSerialHex.isAcceptableOrUnknown(
          data['volume_serial_hex']!,
          _volumeSerialHexMeta,
        ),
      );
    }
    if (data.containsKey('file_id_hex')) {
      context.handle(
        _fileIdHexMeta,
        fileIdHex.isAcceptableOrUnknown(data['file_id_hex']!, _fileIdHexMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {rootId, relativePath},
  ];
  @override
  TrackRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TrackRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      rootId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}root_id'],
      )!,
      relativePath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}relative_path'],
      )!,
      fileName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_name'],
      )!,
      fileSize: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}file_size'],
      )!,
      fileMtimeNs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}file_mtime_ns'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      artist: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}artist'],
      ),
      album: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}album'],
      ),
      albumArtist: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}album_artist'],
      ),
      genre: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}genre'],
      ),
      year: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}year'],
      ),
      trackNumber: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}track_number'],
      ),
      discNumber: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}disc_number'],
      ),
      durationMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_ms'],
      ),
      sampleRate: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sample_rate'],
      ),
      channels: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}channels'],
      ),
      bitDepth: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}bit_depth'],
      ),
      coverRelPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_rel_path'],
      ),
      coverMime: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_mime'],
      ),
      coverSha256: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_sha256'],
      ),
      isMissing: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_missing'],
      )!,
      missingAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}missing_at'],
      ),
      addedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}added_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      lastSeenAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_seen_at'],
      )!,
      manualRank: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}manual_rank'],
      )!,
      sortTitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sort_title'],
      )!,
      sortArtist: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sort_artist'],
      )!,
      sortAlbum: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sort_album'],
      )!,
      searchText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}search_text'],
      )!,
      contentSha256: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content_sha256'],
      ),
      metadataVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}metadata_version'],
      )!,
      volumeSerialHex: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}volume_serial_hex'],
      ),
      fileIdHex: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_id_hex'],
      ),
    );
  }

  @override
  $TracksTable createAlias(String alias) {
    return $TracksTable(attachedDatabase, alias);
  }
}

class TrackRow extends DataClass implements Insertable<TrackRow> {
  final String id;
  final String rootId;
  final String relativePath;
  final String fileName;
  final int fileSize;
  final int fileMtimeNs;
  final String title;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final String? genre;
  final int? year;
  final int? trackNumber;
  final int? discNumber;
  final int? durationMs;
  final int? sampleRate;
  final int? channels;
  final int? bitDepth;
  final String? coverRelPath;
  final String? coverMime;
  final String? coverSha256;
  final bool isMissing;
  final DateTime? missingAt;
  final DateTime addedAt;
  final DateTime updatedAt;
  final DateTime lastSeenAt;

  /// 1-based position in the user's manual order. New tracks append with
  /// max + 1; [LibraryStore.saveManualOrder] compacts to 1..N.
  final int manualRank;

  /// Stored normalized sort keys (see `sort_keys.dart`).
  final String sortTitle;
  final String sortArtist;
  final String sortAlbum;

  /// Stored normalized search haystack (title, artist, album, album artist).
  final String searchText;

  /// Lowercase 64-hex SHA-256 of the file content; NULL means unknown or
  /// stale (for example after a scan re-read the file).
  final String? contentSha256;

  /// Starts at 1. Incremented when stored tags or cover change so that
  /// optimistic tag-edit drafts can be invalidated.
  final int metadataVersion;

  /// `FILE_ID_INFO.VolumeSerialNumber`, lowercase 16 hex; NULL = unknown.
  final String? volumeSerialHex;

  /// `FILE_ID_INFO.FileId`, lowercase 32 hex; NULL = unknown.
  final String? fileIdHex;
  const TrackRow({
    required this.id,
    required this.rootId,
    required this.relativePath,
    required this.fileName,
    required this.fileSize,
    required this.fileMtimeNs,
    required this.title,
    this.artist,
    this.album,
    this.albumArtist,
    this.genre,
    this.year,
    this.trackNumber,
    this.discNumber,
    this.durationMs,
    this.sampleRate,
    this.channels,
    this.bitDepth,
    this.coverRelPath,
    this.coverMime,
    this.coverSha256,
    required this.isMissing,
    this.missingAt,
    required this.addedAt,
    required this.updatedAt,
    required this.lastSeenAt,
    required this.manualRank,
    required this.sortTitle,
    required this.sortArtist,
    required this.sortAlbum,
    required this.searchText,
    this.contentSha256,
    required this.metadataVersion,
    this.volumeSerialHex,
    this.fileIdHex,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['root_id'] = Variable<String>(rootId);
    map['relative_path'] = Variable<String>(relativePath);
    map['file_name'] = Variable<String>(fileName);
    map['file_size'] = Variable<int>(fileSize);
    map['file_mtime_ns'] = Variable<int>(fileMtimeNs);
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || artist != null) {
      map['artist'] = Variable<String>(artist);
    }
    if (!nullToAbsent || album != null) {
      map['album'] = Variable<String>(album);
    }
    if (!nullToAbsent || albumArtist != null) {
      map['album_artist'] = Variable<String>(albumArtist);
    }
    if (!nullToAbsent || genre != null) {
      map['genre'] = Variable<String>(genre);
    }
    if (!nullToAbsent || year != null) {
      map['year'] = Variable<int>(year);
    }
    if (!nullToAbsent || trackNumber != null) {
      map['track_number'] = Variable<int>(trackNumber);
    }
    if (!nullToAbsent || discNumber != null) {
      map['disc_number'] = Variable<int>(discNumber);
    }
    if (!nullToAbsent || durationMs != null) {
      map['duration_ms'] = Variable<int>(durationMs);
    }
    if (!nullToAbsent || sampleRate != null) {
      map['sample_rate'] = Variable<int>(sampleRate);
    }
    if (!nullToAbsent || channels != null) {
      map['channels'] = Variable<int>(channels);
    }
    if (!nullToAbsent || bitDepth != null) {
      map['bit_depth'] = Variable<int>(bitDepth);
    }
    if (!nullToAbsent || coverRelPath != null) {
      map['cover_rel_path'] = Variable<String>(coverRelPath);
    }
    if (!nullToAbsent || coverMime != null) {
      map['cover_mime'] = Variable<String>(coverMime);
    }
    if (!nullToAbsent || coverSha256 != null) {
      map['cover_sha256'] = Variable<String>(coverSha256);
    }
    map['is_missing'] = Variable<bool>(isMissing);
    if (!nullToAbsent || missingAt != null) {
      map['missing_at'] = Variable<DateTime>(missingAt);
    }
    map['added_at'] = Variable<DateTime>(addedAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    map['last_seen_at'] = Variable<DateTime>(lastSeenAt);
    map['manual_rank'] = Variable<int>(manualRank);
    map['sort_title'] = Variable<String>(sortTitle);
    map['sort_artist'] = Variable<String>(sortArtist);
    map['sort_album'] = Variable<String>(sortAlbum);
    map['search_text'] = Variable<String>(searchText);
    if (!nullToAbsent || contentSha256 != null) {
      map['content_sha256'] = Variable<String>(contentSha256);
    }
    map['metadata_version'] = Variable<int>(metadataVersion);
    if (!nullToAbsent || volumeSerialHex != null) {
      map['volume_serial_hex'] = Variable<String>(volumeSerialHex);
    }
    if (!nullToAbsent || fileIdHex != null) {
      map['file_id_hex'] = Variable<String>(fileIdHex);
    }
    return map;
  }

  TracksCompanion toCompanion(bool nullToAbsent) {
    return TracksCompanion(
      id: Value(id),
      rootId: Value(rootId),
      relativePath: Value(relativePath),
      fileName: Value(fileName),
      fileSize: Value(fileSize),
      fileMtimeNs: Value(fileMtimeNs),
      title: Value(title),
      artist: artist == null && nullToAbsent
          ? const Value.absent()
          : Value(artist),
      album: album == null && nullToAbsent
          ? const Value.absent()
          : Value(album),
      albumArtist: albumArtist == null && nullToAbsent
          ? const Value.absent()
          : Value(albumArtist),
      genre: genre == null && nullToAbsent
          ? const Value.absent()
          : Value(genre),
      year: year == null && nullToAbsent ? const Value.absent() : Value(year),
      trackNumber: trackNumber == null && nullToAbsent
          ? const Value.absent()
          : Value(trackNumber),
      discNumber: discNumber == null && nullToAbsent
          ? const Value.absent()
          : Value(discNumber),
      durationMs: durationMs == null && nullToAbsent
          ? const Value.absent()
          : Value(durationMs),
      sampleRate: sampleRate == null && nullToAbsent
          ? const Value.absent()
          : Value(sampleRate),
      channels: channels == null && nullToAbsent
          ? const Value.absent()
          : Value(channels),
      bitDepth: bitDepth == null && nullToAbsent
          ? const Value.absent()
          : Value(bitDepth),
      coverRelPath: coverRelPath == null && nullToAbsent
          ? const Value.absent()
          : Value(coverRelPath),
      coverMime: coverMime == null && nullToAbsent
          ? const Value.absent()
          : Value(coverMime),
      coverSha256: coverSha256 == null && nullToAbsent
          ? const Value.absent()
          : Value(coverSha256),
      isMissing: Value(isMissing),
      missingAt: missingAt == null && nullToAbsent
          ? const Value.absent()
          : Value(missingAt),
      addedAt: Value(addedAt),
      updatedAt: Value(updatedAt),
      lastSeenAt: Value(lastSeenAt),
      manualRank: Value(manualRank),
      sortTitle: Value(sortTitle),
      sortArtist: Value(sortArtist),
      sortAlbum: Value(sortAlbum),
      searchText: Value(searchText),
      contentSha256: contentSha256 == null && nullToAbsent
          ? const Value.absent()
          : Value(contentSha256),
      metadataVersion: Value(metadataVersion),
      volumeSerialHex: volumeSerialHex == null && nullToAbsent
          ? const Value.absent()
          : Value(volumeSerialHex),
      fileIdHex: fileIdHex == null && nullToAbsent
          ? const Value.absent()
          : Value(fileIdHex),
    );
  }

  factory TrackRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TrackRow(
      id: serializer.fromJson<String>(json['id']),
      rootId: serializer.fromJson<String>(json['rootId']),
      relativePath: serializer.fromJson<String>(json['relativePath']),
      fileName: serializer.fromJson<String>(json['fileName']),
      fileSize: serializer.fromJson<int>(json['fileSize']),
      fileMtimeNs: serializer.fromJson<int>(json['fileMtimeNs']),
      title: serializer.fromJson<String>(json['title']),
      artist: serializer.fromJson<String?>(json['artist']),
      album: serializer.fromJson<String?>(json['album']),
      albumArtist: serializer.fromJson<String?>(json['albumArtist']),
      genre: serializer.fromJson<String?>(json['genre']),
      year: serializer.fromJson<int?>(json['year']),
      trackNumber: serializer.fromJson<int?>(json['trackNumber']),
      discNumber: serializer.fromJson<int?>(json['discNumber']),
      durationMs: serializer.fromJson<int?>(json['durationMs']),
      sampleRate: serializer.fromJson<int?>(json['sampleRate']),
      channels: serializer.fromJson<int?>(json['channels']),
      bitDepth: serializer.fromJson<int?>(json['bitDepth']),
      coverRelPath: serializer.fromJson<String?>(json['coverRelPath']),
      coverMime: serializer.fromJson<String?>(json['coverMime']),
      coverSha256: serializer.fromJson<String?>(json['coverSha256']),
      isMissing: serializer.fromJson<bool>(json['isMissing']),
      missingAt: serializer.fromJson<DateTime?>(json['missingAt']),
      addedAt: serializer.fromJson<DateTime>(json['addedAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      lastSeenAt: serializer.fromJson<DateTime>(json['lastSeenAt']),
      manualRank: serializer.fromJson<int>(json['manualRank']),
      sortTitle: serializer.fromJson<String>(json['sortTitle']),
      sortArtist: serializer.fromJson<String>(json['sortArtist']),
      sortAlbum: serializer.fromJson<String>(json['sortAlbum']),
      searchText: serializer.fromJson<String>(json['searchText']),
      contentSha256: serializer.fromJson<String?>(json['contentSha256']),
      metadataVersion: serializer.fromJson<int>(json['metadataVersion']),
      volumeSerialHex: serializer.fromJson<String?>(json['volumeSerialHex']),
      fileIdHex: serializer.fromJson<String?>(json['fileIdHex']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'rootId': serializer.toJson<String>(rootId),
      'relativePath': serializer.toJson<String>(relativePath),
      'fileName': serializer.toJson<String>(fileName),
      'fileSize': serializer.toJson<int>(fileSize),
      'fileMtimeNs': serializer.toJson<int>(fileMtimeNs),
      'title': serializer.toJson<String>(title),
      'artist': serializer.toJson<String?>(artist),
      'album': serializer.toJson<String?>(album),
      'albumArtist': serializer.toJson<String?>(albumArtist),
      'genre': serializer.toJson<String?>(genre),
      'year': serializer.toJson<int?>(year),
      'trackNumber': serializer.toJson<int?>(trackNumber),
      'discNumber': serializer.toJson<int?>(discNumber),
      'durationMs': serializer.toJson<int?>(durationMs),
      'sampleRate': serializer.toJson<int?>(sampleRate),
      'channels': serializer.toJson<int?>(channels),
      'bitDepth': serializer.toJson<int?>(bitDepth),
      'coverRelPath': serializer.toJson<String?>(coverRelPath),
      'coverMime': serializer.toJson<String?>(coverMime),
      'coverSha256': serializer.toJson<String?>(coverSha256),
      'isMissing': serializer.toJson<bool>(isMissing),
      'missingAt': serializer.toJson<DateTime?>(missingAt),
      'addedAt': serializer.toJson<DateTime>(addedAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'lastSeenAt': serializer.toJson<DateTime>(lastSeenAt),
      'manualRank': serializer.toJson<int>(manualRank),
      'sortTitle': serializer.toJson<String>(sortTitle),
      'sortArtist': serializer.toJson<String>(sortArtist),
      'sortAlbum': serializer.toJson<String>(sortAlbum),
      'searchText': serializer.toJson<String>(searchText),
      'contentSha256': serializer.toJson<String?>(contentSha256),
      'metadataVersion': serializer.toJson<int>(metadataVersion),
      'volumeSerialHex': serializer.toJson<String?>(volumeSerialHex),
      'fileIdHex': serializer.toJson<String?>(fileIdHex),
    };
  }

  TrackRow copyWith({
    String? id,
    String? rootId,
    String? relativePath,
    String? fileName,
    int? fileSize,
    int? fileMtimeNs,
    String? title,
    Value<String?> artist = const Value.absent(),
    Value<String?> album = const Value.absent(),
    Value<String?> albumArtist = const Value.absent(),
    Value<String?> genre = const Value.absent(),
    Value<int?> year = const Value.absent(),
    Value<int?> trackNumber = const Value.absent(),
    Value<int?> discNumber = const Value.absent(),
    Value<int?> durationMs = const Value.absent(),
    Value<int?> sampleRate = const Value.absent(),
    Value<int?> channels = const Value.absent(),
    Value<int?> bitDepth = const Value.absent(),
    Value<String?> coverRelPath = const Value.absent(),
    Value<String?> coverMime = const Value.absent(),
    Value<String?> coverSha256 = const Value.absent(),
    bool? isMissing,
    Value<DateTime?> missingAt = const Value.absent(),
    DateTime? addedAt,
    DateTime? updatedAt,
    DateTime? lastSeenAt,
    int? manualRank,
    String? sortTitle,
    String? sortArtist,
    String? sortAlbum,
    String? searchText,
    Value<String?> contentSha256 = const Value.absent(),
    int? metadataVersion,
    Value<String?> volumeSerialHex = const Value.absent(),
    Value<String?> fileIdHex = const Value.absent(),
  }) => TrackRow(
    id: id ?? this.id,
    rootId: rootId ?? this.rootId,
    relativePath: relativePath ?? this.relativePath,
    fileName: fileName ?? this.fileName,
    fileSize: fileSize ?? this.fileSize,
    fileMtimeNs: fileMtimeNs ?? this.fileMtimeNs,
    title: title ?? this.title,
    artist: artist.present ? artist.value : this.artist,
    album: album.present ? album.value : this.album,
    albumArtist: albumArtist.present ? albumArtist.value : this.albumArtist,
    genre: genre.present ? genre.value : this.genre,
    year: year.present ? year.value : this.year,
    trackNumber: trackNumber.present ? trackNumber.value : this.trackNumber,
    discNumber: discNumber.present ? discNumber.value : this.discNumber,
    durationMs: durationMs.present ? durationMs.value : this.durationMs,
    sampleRate: sampleRate.present ? sampleRate.value : this.sampleRate,
    channels: channels.present ? channels.value : this.channels,
    bitDepth: bitDepth.present ? bitDepth.value : this.bitDepth,
    coverRelPath: coverRelPath.present ? coverRelPath.value : this.coverRelPath,
    coverMime: coverMime.present ? coverMime.value : this.coverMime,
    coverSha256: coverSha256.present ? coverSha256.value : this.coverSha256,
    isMissing: isMissing ?? this.isMissing,
    missingAt: missingAt.present ? missingAt.value : this.missingAt,
    addedAt: addedAt ?? this.addedAt,
    updatedAt: updatedAt ?? this.updatedAt,
    lastSeenAt: lastSeenAt ?? this.lastSeenAt,
    manualRank: manualRank ?? this.manualRank,
    sortTitle: sortTitle ?? this.sortTitle,
    sortArtist: sortArtist ?? this.sortArtist,
    sortAlbum: sortAlbum ?? this.sortAlbum,
    searchText: searchText ?? this.searchText,
    contentSha256: contentSha256.present
        ? contentSha256.value
        : this.contentSha256,
    metadataVersion: metadataVersion ?? this.metadataVersion,
    volumeSerialHex: volumeSerialHex.present
        ? volumeSerialHex.value
        : this.volumeSerialHex,
    fileIdHex: fileIdHex.present ? fileIdHex.value : this.fileIdHex,
  );
  TrackRow copyWithCompanion(TracksCompanion data) {
    return TrackRow(
      id: data.id.present ? data.id.value : this.id,
      rootId: data.rootId.present ? data.rootId.value : this.rootId,
      relativePath: data.relativePath.present
          ? data.relativePath.value
          : this.relativePath,
      fileName: data.fileName.present ? data.fileName.value : this.fileName,
      fileSize: data.fileSize.present ? data.fileSize.value : this.fileSize,
      fileMtimeNs: data.fileMtimeNs.present
          ? data.fileMtimeNs.value
          : this.fileMtimeNs,
      title: data.title.present ? data.title.value : this.title,
      artist: data.artist.present ? data.artist.value : this.artist,
      album: data.album.present ? data.album.value : this.album,
      albumArtist: data.albumArtist.present
          ? data.albumArtist.value
          : this.albumArtist,
      genre: data.genre.present ? data.genre.value : this.genre,
      year: data.year.present ? data.year.value : this.year,
      trackNumber: data.trackNumber.present
          ? data.trackNumber.value
          : this.trackNumber,
      discNumber: data.discNumber.present
          ? data.discNumber.value
          : this.discNumber,
      durationMs: data.durationMs.present
          ? data.durationMs.value
          : this.durationMs,
      sampleRate: data.sampleRate.present
          ? data.sampleRate.value
          : this.sampleRate,
      channels: data.channels.present ? data.channels.value : this.channels,
      bitDepth: data.bitDepth.present ? data.bitDepth.value : this.bitDepth,
      coverRelPath: data.coverRelPath.present
          ? data.coverRelPath.value
          : this.coverRelPath,
      coverMime: data.coverMime.present ? data.coverMime.value : this.coverMime,
      coverSha256: data.coverSha256.present
          ? data.coverSha256.value
          : this.coverSha256,
      isMissing: data.isMissing.present ? data.isMissing.value : this.isMissing,
      missingAt: data.missingAt.present ? data.missingAt.value : this.missingAt,
      addedAt: data.addedAt.present ? data.addedAt.value : this.addedAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      lastSeenAt: data.lastSeenAt.present
          ? data.lastSeenAt.value
          : this.lastSeenAt,
      manualRank: data.manualRank.present
          ? data.manualRank.value
          : this.manualRank,
      sortTitle: data.sortTitle.present ? data.sortTitle.value : this.sortTitle,
      sortArtist: data.sortArtist.present
          ? data.sortArtist.value
          : this.sortArtist,
      sortAlbum: data.sortAlbum.present ? data.sortAlbum.value : this.sortAlbum,
      searchText: data.searchText.present
          ? data.searchText.value
          : this.searchText,
      contentSha256: data.contentSha256.present
          ? data.contentSha256.value
          : this.contentSha256,
      metadataVersion: data.metadataVersion.present
          ? data.metadataVersion.value
          : this.metadataVersion,
      volumeSerialHex: data.volumeSerialHex.present
          ? data.volumeSerialHex.value
          : this.volumeSerialHex,
      fileIdHex: data.fileIdHex.present ? data.fileIdHex.value : this.fileIdHex,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TrackRow(')
          ..write('id: $id, ')
          ..write('rootId: $rootId, ')
          ..write('relativePath: $relativePath, ')
          ..write('fileName: $fileName, ')
          ..write('fileSize: $fileSize, ')
          ..write('fileMtimeNs: $fileMtimeNs, ')
          ..write('title: $title, ')
          ..write('artist: $artist, ')
          ..write('album: $album, ')
          ..write('albumArtist: $albumArtist, ')
          ..write('genre: $genre, ')
          ..write('year: $year, ')
          ..write('trackNumber: $trackNumber, ')
          ..write('discNumber: $discNumber, ')
          ..write('durationMs: $durationMs, ')
          ..write('sampleRate: $sampleRate, ')
          ..write('channels: $channels, ')
          ..write('bitDepth: $bitDepth, ')
          ..write('coverRelPath: $coverRelPath, ')
          ..write('coverMime: $coverMime, ')
          ..write('coverSha256: $coverSha256, ')
          ..write('isMissing: $isMissing, ')
          ..write('missingAt: $missingAt, ')
          ..write('addedAt: $addedAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('lastSeenAt: $lastSeenAt, ')
          ..write('manualRank: $manualRank, ')
          ..write('sortTitle: $sortTitle, ')
          ..write('sortArtist: $sortArtist, ')
          ..write('sortAlbum: $sortAlbum, ')
          ..write('searchText: $searchText, ')
          ..write('contentSha256: $contentSha256, ')
          ..write('metadataVersion: $metadataVersion, ')
          ..write('volumeSerialHex: $volumeSerialHex, ')
          ..write('fileIdHex: $fileIdHex')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    rootId,
    relativePath,
    fileName,
    fileSize,
    fileMtimeNs,
    title,
    artist,
    album,
    albumArtist,
    genre,
    year,
    trackNumber,
    discNumber,
    durationMs,
    sampleRate,
    channels,
    bitDepth,
    coverRelPath,
    coverMime,
    coverSha256,
    isMissing,
    missingAt,
    addedAt,
    updatedAt,
    lastSeenAt,
    manualRank,
    sortTitle,
    sortArtist,
    sortAlbum,
    searchText,
    contentSha256,
    metadataVersion,
    volumeSerialHex,
    fileIdHex,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TrackRow &&
          other.id == this.id &&
          other.rootId == this.rootId &&
          other.relativePath == this.relativePath &&
          other.fileName == this.fileName &&
          other.fileSize == this.fileSize &&
          other.fileMtimeNs == this.fileMtimeNs &&
          other.title == this.title &&
          other.artist == this.artist &&
          other.album == this.album &&
          other.albumArtist == this.albumArtist &&
          other.genre == this.genre &&
          other.year == this.year &&
          other.trackNumber == this.trackNumber &&
          other.discNumber == this.discNumber &&
          other.durationMs == this.durationMs &&
          other.sampleRate == this.sampleRate &&
          other.channels == this.channels &&
          other.bitDepth == this.bitDepth &&
          other.coverRelPath == this.coverRelPath &&
          other.coverMime == this.coverMime &&
          other.coverSha256 == this.coverSha256 &&
          other.isMissing == this.isMissing &&
          other.missingAt == this.missingAt &&
          other.addedAt == this.addedAt &&
          other.updatedAt == this.updatedAt &&
          other.lastSeenAt == this.lastSeenAt &&
          other.manualRank == this.manualRank &&
          other.sortTitle == this.sortTitle &&
          other.sortArtist == this.sortArtist &&
          other.sortAlbum == this.sortAlbum &&
          other.searchText == this.searchText &&
          other.contentSha256 == this.contentSha256 &&
          other.metadataVersion == this.metadataVersion &&
          other.volumeSerialHex == this.volumeSerialHex &&
          other.fileIdHex == this.fileIdHex);
}

class TracksCompanion extends UpdateCompanion<TrackRow> {
  final Value<String> id;
  final Value<String> rootId;
  final Value<String> relativePath;
  final Value<String> fileName;
  final Value<int> fileSize;
  final Value<int> fileMtimeNs;
  final Value<String> title;
  final Value<String?> artist;
  final Value<String?> album;
  final Value<String?> albumArtist;
  final Value<String?> genre;
  final Value<int?> year;
  final Value<int?> trackNumber;
  final Value<int?> discNumber;
  final Value<int?> durationMs;
  final Value<int?> sampleRate;
  final Value<int?> channels;
  final Value<int?> bitDepth;
  final Value<String?> coverRelPath;
  final Value<String?> coverMime;
  final Value<String?> coverSha256;
  final Value<bool> isMissing;
  final Value<DateTime?> missingAt;
  final Value<DateTime> addedAt;
  final Value<DateTime> updatedAt;
  final Value<DateTime> lastSeenAt;
  final Value<int> manualRank;
  final Value<String> sortTitle;
  final Value<String> sortArtist;
  final Value<String> sortAlbum;
  final Value<String> searchText;
  final Value<String?> contentSha256;
  final Value<int> metadataVersion;
  final Value<String?> volumeSerialHex;
  final Value<String?> fileIdHex;
  final Value<int> rowid;
  const TracksCompanion({
    this.id = const Value.absent(),
    this.rootId = const Value.absent(),
    this.relativePath = const Value.absent(),
    this.fileName = const Value.absent(),
    this.fileSize = const Value.absent(),
    this.fileMtimeNs = const Value.absent(),
    this.title = const Value.absent(),
    this.artist = const Value.absent(),
    this.album = const Value.absent(),
    this.albumArtist = const Value.absent(),
    this.genre = const Value.absent(),
    this.year = const Value.absent(),
    this.trackNumber = const Value.absent(),
    this.discNumber = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.sampleRate = const Value.absent(),
    this.channels = const Value.absent(),
    this.bitDepth = const Value.absent(),
    this.coverRelPath = const Value.absent(),
    this.coverMime = const Value.absent(),
    this.coverSha256 = const Value.absent(),
    this.isMissing = const Value.absent(),
    this.missingAt = const Value.absent(),
    this.addedAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.lastSeenAt = const Value.absent(),
    this.manualRank = const Value.absent(),
    this.sortTitle = const Value.absent(),
    this.sortArtist = const Value.absent(),
    this.sortAlbum = const Value.absent(),
    this.searchText = const Value.absent(),
    this.contentSha256 = const Value.absent(),
    this.metadataVersion = const Value.absent(),
    this.volumeSerialHex = const Value.absent(),
    this.fileIdHex = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TracksCompanion.insert({
    required String id,
    required String rootId,
    required String relativePath,
    required String fileName,
    required int fileSize,
    required int fileMtimeNs,
    required String title,
    this.artist = const Value.absent(),
    this.album = const Value.absent(),
    this.albumArtist = const Value.absent(),
    this.genre = const Value.absent(),
    this.year = const Value.absent(),
    this.trackNumber = const Value.absent(),
    this.discNumber = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.sampleRate = const Value.absent(),
    this.channels = const Value.absent(),
    this.bitDepth = const Value.absent(),
    this.coverRelPath = const Value.absent(),
    this.coverMime = const Value.absent(),
    this.coverSha256 = const Value.absent(),
    this.isMissing = const Value.absent(),
    this.missingAt = const Value.absent(),
    required DateTime addedAt,
    required DateTime updatedAt,
    required DateTime lastSeenAt,
    this.manualRank = const Value.absent(),
    this.sortTitle = const Value.absent(),
    this.sortArtist = const Value.absent(),
    this.sortAlbum = const Value.absent(),
    this.searchText = const Value.absent(),
    this.contentSha256 = const Value.absent(),
    this.metadataVersion = const Value.absent(),
    this.volumeSerialHex = const Value.absent(),
    this.fileIdHex = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       rootId = Value(rootId),
       relativePath = Value(relativePath),
       fileName = Value(fileName),
       fileSize = Value(fileSize),
       fileMtimeNs = Value(fileMtimeNs),
       title = Value(title),
       addedAt = Value(addedAt),
       updatedAt = Value(updatedAt),
       lastSeenAt = Value(lastSeenAt);
  static Insertable<TrackRow> custom({
    Expression<String>? id,
    Expression<String>? rootId,
    Expression<String>? relativePath,
    Expression<String>? fileName,
    Expression<int>? fileSize,
    Expression<int>? fileMtimeNs,
    Expression<String>? title,
    Expression<String>? artist,
    Expression<String>? album,
    Expression<String>? albumArtist,
    Expression<String>? genre,
    Expression<int>? year,
    Expression<int>? trackNumber,
    Expression<int>? discNumber,
    Expression<int>? durationMs,
    Expression<int>? sampleRate,
    Expression<int>? channels,
    Expression<int>? bitDepth,
    Expression<String>? coverRelPath,
    Expression<String>? coverMime,
    Expression<String>? coverSha256,
    Expression<bool>? isMissing,
    Expression<DateTime>? missingAt,
    Expression<DateTime>? addedAt,
    Expression<DateTime>? updatedAt,
    Expression<DateTime>? lastSeenAt,
    Expression<int>? manualRank,
    Expression<String>? sortTitle,
    Expression<String>? sortArtist,
    Expression<String>? sortAlbum,
    Expression<String>? searchText,
    Expression<String>? contentSha256,
    Expression<int>? metadataVersion,
    Expression<String>? volumeSerialHex,
    Expression<String>? fileIdHex,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (rootId != null) 'root_id': rootId,
      if (relativePath != null) 'relative_path': relativePath,
      if (fileName != null) 'file_name': fileName,
      if (fileSize != null) 'file_size': fileSize,
      if (fileMtimeNs != null) 'file_mtime_ns': fileMtimeNs,
      if (title != null) 'title': title,
      if (artist != null) 'artist': artist,
      if (album != null) 'album': album,
      if (albumArtist != null) 'album_artist': albumArtist,
      if (genre != null) 'genre': genre,
      if (year != null) 'year': year,
      if (trackNumber != null) 'track_number': trackNumber,
      if (discNumber != null) 'disc_number': discNumber,
      if (durationMs != null) 'duration_ms': durationMs,
      if (sampleRate != null) 'sample_rate': sampleRate,
      if (channels != null) 'channels': channels,
      if (bitDepth != null) 'bit_depth': bitDepth,
      if (coverRelPath != null) 'cover_rel_path': coverRelPath,
      if (coverMime != null) 'cover_mime': coverMime,
      if (coverSha256 != null) 'cover_sha256': coverSha256,
      if (isMissing != null) 'is_missing': isMissing,
      if (missingAt != null) 'missing_at': missingAt,
      if (addedAt != null) 'added_at': addedAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (lastSeenAt != null) 'last_seen_at': lastSeenAt,
      if (manualRank != null) 'manual_rank': manualRank,
      if (sortTitle != null) 'sort_title': sortTitle,
      if (sortArtist != null) 'sort_artist': sortArtist,
      if (sortAlbum != null) 'sort_album': sortAlbum,
      if (searchText != null) 'search_text': searchText,
      if (contentSha256 != null) 'content_sha256': contentSha256,
      if (metadataVersion != null) 'metadata_version': metadataVersion,
      if (volumeSerialHex != null) 'volume_serial_hex': volumeSerialHex,
      if (fileIdHex != null) 'file_id_hex': fileIdHex,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TracksCompanion copyWith({
    Value<String>? id,
    Value<String>? rootId,
    Value<String>? relativePath,
    Value<String>? fileName,
    Value<int>? fileSize,
    Value<int>? fileMtimeNs,
    Value<String>? title,
    Value<String?>? artist,
    Value<String?>? album,
    Value<String?>? albumArtist,
    Value<String?>? genre,
    Value<int?>? year,
    Value<int?>? trackNumber,
    Value<int?>? discNumber,
    Value<int?>? durationMs,
    Value<int?>? sampleRate,
    Value<int?>? channels,
    Value<int?>? bitDepth,
    Value<String?>? coverRelPath,
    Value<String?>? coverMime,
    Value<String?>? coverSha256,
    Value<bool>? isMissing,
    Value<DateTime?>? missingAt,
    Value<DateTime>? addedAt,
    Value<DateTime>? updatedAt,
    Value<DateTime>? lastSeenAt,
    Value<int>? manualRank,
    Value<String>? sortTitle,
    Value<String>? sortArtist,
    Value<String>? sortAlbum,
    Value<String>? searchText,
    Value<String?>? contentSha256,
    Value<int>? metadataVersion,
    Value<String?>? volumeSerialHex,
    Value<String?>? fileIdHex,
    Value<int>? rowid,
  }) {
    return TracksCompanion(
      id: id ?? this.id,
      rootId: rootId ?? this.rootId,
      relativePath: relativePath ?? this.relativePath,
      fileName: fileName ?? this.fileName,
      fileSize: fileSize ?? this.fileSize,
      fileMtimeNs: fileMtimeNs ?? this.fileMtimeNs,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      albumArtist: albumArtist ?? this.albumArtist,
      genre: genre ?? this.genre,
      year: year ?? this.year,
      trackNumber: trackNumber ?? this.trackNumber,
      discNumber: discNumber ?? this.discNumber,
      durationMs: durationMs ?? this.durationMs,
      sampleRate: sampleRate ?? this.sampleRate,
      channels: channels ?? this.channels,
      bitDepth: bitDepth ?? this.bitDepth,
      coverRelPath: coverRelPath ?? this.coverRelPath,
      coverMime: coverMime ?? this.coverMime,
      coverSha256: coverSha256 ?? this.coverSha256,
      isMissing: isMissing ?? this.isMissing,
      missingAt: missingAt ?? this.missingAt,
      addedAt: addedAt ?? this.addedAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      manualRank: manualRank ?? this.manualRank,
      sortTitle: sortTitle ?? this.sortTitle,
      sortArtist: sortArtist ?? this.sortArtist,
      sortAlbum: sortAlbum ?? this.sortAlbum,
      searchText: searchText ?? this.searchText,
      contentSha256: contentSha256 ?? this.contentSha256,
      metadataVersion: metadataVersion ?? this.metadataVersion,
      volumeSerialHex: volumeSerialHex ?? this.volumeSerialHex,
      fileIdHex: fileIdHex ?? this.fileIdHex,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (rootId.present) {
      map['root_id'] = Variable<String>(rootId.value);
    }
    if (relativePath.present) {
      map['relative_path'] = Variable<String>(relativePath.value);
    }
    if (fileName.present) {
      map['file_name'] = Variable<String>(fileName.value);
    }
    if (fileSize.present) {
      map['file_size'] = Variable<int>(fileSize.value);
    }
    if (fileMtimeNs.present) {
      map['file_mtime_ns'] = Variable<int>(fileMtimeNs.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (artist.present) {
      map['artist'] = Variable<String>(artist.value);
    }
    if (album.present) {
      map['album'] = Variable<String>(album.value);
    }
    if (albumArtist.present) {
      map['album_artist'] = Variable<String>(albumArtist.value);
    }
    if (genre.present) {
      map['genre'] = Variable<String>(genre.value);
    }
    if (year.present) {
      map['year'] = Variable<int>(year.value);
    }
    if (trackNumber.present) {
      map['track_number'] = Variable<int>(trackNumber.value);
    }
    if (discNumber.present) {
      map['disc_number'] = Variable<int>(discNumber.value);
    }
    if (durationMs.present) {
      map['duration_ms'] = Variable<int>(durationMs.value);
    }
    if (sampleRate.present) {
      map['sample_rate'] = Variable<int>(sampleRate.value);
    }
    if (channels.present) {
      map['channels'] = Variable<int>(channels.value);
    }
    if (bitDepth.present) {
      map['bit_depth'] = Variable<int>(bitDepth.value);
    }
    if (coverRelPath.present) {
      map['cover_rel_path'] = Variable<String>(coverRelPath.value);
    }
    if (coverMime.present) {
      map['cover_mime'] = Variable<String>(coverMime.value);
    }
    if (coverSha256.present) {
      map['cover_sha256'] = Variable<String>(coverSha256.value);
    }
    if (isMissing.present) {
      map['is_missing'] = Variable<bool>(isMissing.value);
    }
    if (missingAt.present) {
      map['missing_at'] = Variable<DateTime>(missingAt.value);
    }
    if (addedAt.present) {
      map['added_at'] = Variable<DateTime>(addedAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (lastSeenAt.present) {
      map['last_seen_at'] = Variable<DateTime>(lastSeenAt.value);
    }
    if (manualRank.present) {
      map['manual_rank'] = Variable<int>(manualRank.value);
    }
    if (sortTitle.present) {
      map['sort_title'] = Variable<String>(sortTitle.value);
    }
    if (sortArtist.present) {
      map['sort_artist'] = Variable<String>(sortArtist.value);
    }
    if (sortAlbum.present) {
      map['sort_album'] = Variable<String>(sortAlbum.value);
    }
    if (searchText.present) {
      map['search_text'] = Variable<String>(searchText.value);
    }
    if (contentSha256.present) {
      map['content_sha256'] = Variable<String>(contentSha256.value);
    }
    if (metadataVersion.present) {
      map['metadata_version'] = Variable<int>(metadataVersion.value);
    }
    if (volumeSerialHex.present) {
      map['volume_serial_hex'] = Variable<String>(volumeSerialHex.value);
    }
    if (fileIdHex.present) {
      map['file_id_hex'] = Variable<String>(fileIdHex.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TracksCompanion(')
          ..write('id: $id, ')
          ..write('rootId: $rootId, ')
          ..write('relativePath: $relativePath, ')
          ..write('fileName: $fileName, ')
          ..write('fileSize: $fileSize, ')
          ..write('fileMtimeNs: $fileMtimeNs, ')
          ..write('title: $title, ')
          ..write('artist: $artist, ')
          ..write('album: $album, ')
          ..write('albumArtist: $albumArtist, ')
          ..write('genre: $genre, ')
          ..write('year: $year, ')
          ..write('trackNumber: $trackNumber, ')
          ..write('discNumber: $discNumber, ')
          ..write('durationMs: $durationMs, ')
          ..write('sampleRate: $sampleRate, ')
          ..write('channels: $channels, ')
          ..write('bitDepth: $bitDepth, ')
          ..write('coverRelPath: $coverRelPath, ')
          ..write('coverMime: $coverMime, ')
          ..write('coverSha256: $coverSha256, ')
          ..write('isMissing: $isMissing, ')
          ..write('missingAt: $missingAt, ')
          ..write('addedAt: $addedAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('lastSeenAt: $lastSeenAt, ')
          ..write('manualRank: $manualRank, ')
          ..write('sortTitle: $sortTitle, ')
          ..write('sortArtist: $sortArtist, ')
          ..write('sortAlbum: $sortAlbum, ')
          ..write('searchText: $searchText, ')
          ..write('contentSha256: $contentSha256, ')
          ..write('metadataVersion: $metadataVersion, ')
          ..write('volumeSerialHex: $volumeSerialHex, ')
          ..write('fileIdHex: $fileIdHex, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ScanRunsTable extends ScanRuns
    with TableInfo<$ScanRunsTable, ScanRunRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ScanRunsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _rootIdMeta = const VerificationMeta('rootId');
  @override
  late final GeneratedColumn<String> rootId = GeneratedColumn<String>(
    'root_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _startedAtMeta = const VerificationMeta(
    'startedAt',
  );
  @override
  late final GeneratedColumn<DateTime> startedAt = GeneratedColumn<DateTime>(
    'started_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _finishedAtMeta = const VerificationMeta(
    'finishedAt',
  );
  @override
  late final GeneratedColumn<DateTime> finishedAt = GeneratedColumn<DateTime>(
    'finished_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _addedMeta = const VerificationMeta('added');
  @override
  late final GeneratedColumn<int> added = GeneratedColumn<int>(
    'added',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedMeta = const VerificationMeta(
    'updated',
  );
  @override
  late final GeneratedColumn<int> updated = GeneratedColumn<int>(
    'updated',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _unchangedMeta = const VerificationMeta(
    'unchanged',
  );
  @override
  late final GeneratedColumn<int> unchanged = GeneratedColumn<int>(
    'unchanged',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _missingMeta = const VerificationMeta(
    'missing',
  );
  @override
  late final GeneratedColumn<int> missing = GeneratedColumn<int>(
    'missing',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _errorsMeta = const VerificationMeta('errors');
  @override
  late final GeneratedColumn<int> errors = GeneratedColumn<int>(
    'errors',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _errorTextMeta = const VerificationMeta(
    'errorText',
  );
  @override
  late final GeneratedColumn<String> errorText = GeneratedColumn<String>(
    'error_text',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    rootId,
    startedAt,
    finishedAt,
    added,
    updated,
    unchanged,
    missing,
    errors,
    errorText,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'scan_runs';
  @override
  VerificationContext validateIntegrity(
    Insertable<ScanRunRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('root_id')) {
      context.handle(
        _rootIdMeta,
        rootId.isAcceptableOrUnknown(data['root_id']!, _rootIdMeta),
      );
    } else if (isInserting) {
      context.missing(_rootIdMeta);
    }
    if (data.containsKey('started_at')) {
      context.handle(
        _startedAtMeta,
        startedAt.isAcceptableOrUnknown(data['started_at']!, _startedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_startedAtMeta);
    }
    if (data.containsKey('finished_at')) {
      context.handle(
        _finishedAtMeta,
        finishedAt.isAcceptableOrUnknown(data['finished_at']!, _finishedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_finishedAtMeta);
    }
    if (data.containsKey('added')) {
      context.handle(
        _addedMeta,
        added.isAcceptableOrUnknown(data['added']!, _addedMeta),
      );
    } else if (isInserting) {
      context.missing(_addedMeta);
    }
    if (data.containsKey('updated')) {
      context.handle(
        _updatedMeta,
        updated.isAcceptableOrUnknown(data['updated']!, _updatedMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedMeta);
    }
    if (data.containsKey('unchanged')) {
      context.handle(
        _unchangedMeta,
        unchanged.isAcceptableOrUnknown(data['unchanged']!, _unchangedMeta),
      );
    } else if (isInserting) {
      context.missing(_unchangedMeta);
    }
    if (data.containsKey('missing')) {
      context.handle(
        _missingMeta,
        missing.isAcceptableOrUnknown(data['missing']!, _missingMeta),
      );
    } else if (isInserting) {
      context.missing(_missingMeta);
    }
    if (data.containsKey('errors')) {
      context.handle(
        _errorsMeta,
        errors.isAcceptableOrUnknown(data['errors']!, _errorsMeta),
      );
    } else if (isInserting) {
      context.missing(_errorsMeta);
    }
    if (data.containsKey('error_text')) {
      context.handle(
        _errorTextMeta,
        errorText.isAcceptableOrUnknown(data['error_text']!, _errorTextMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ScanRunRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ScanRunRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      rootId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}root_id'],
      )!,
      startedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}started_at'],
      )!,
      finishedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}finished_at'],
      )!,
      added: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}added'],
      )!,
      updated: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated'],
      )!,
      unchanged: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}unchanged'],
      )!,
      missing: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}missing'],
      )!,
      errors: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}errors'],
      )!,
      errorText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error_text'],
      ),
    );
  }

  @override
  $ScanRunsTable createAlias(String alias) {
    return $ScanRunsTable(attachedDatabase, alias);
  }
}

class ScanRunRow extends DataClass implements Insertable<ScanRunRow> {
  final String id;
  final String rootId;
  final DateTime startedAt;
  final DateTime finishedAt;
  final int added;
  final int updated;
  final int unchanged;
  final int missing;
  final int errors;
  final String? errorText;
  const ScanRunRow({
    required this.id,
    required this.rootId,
    required this.startedAt,
    required this.finishedAt,
    required this.added,
    required this.updated,
    required this.unchanged,
    required this.missing,
    required this.errors,
    this.errorText,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['root_id'] = Variable<String>(rootId);
    map['started_at'] = Variable<DateTime>(startedAt);
    map['finished_at'] = Variable<DateTime>(finishedAt);
    map['added'] = Variable<int>(added);
    map['updated'] = Variable<int>(updated);
    map['unchanged'] = Variable<int>(unchanged);
    map['missing'] = Variable<int>(missing);
    map['errors'] = Variable<int>(errors);
    if (!nullToAbsent || errorText != null) {
      map['error_text'] = Variable<String>(errorText);
    }
    return map;
  }

  ScanRunsCompanion toCompanion(bool nullToAbsent) {
    return ScanRunsCompanion(
      id: Value(id),
      rootId: Value(rootId),
      startedAt: Value(startedAt),
      finishedAt: Value(finishedAt),
      added: Value(added),
      updated: Value(updated),
      unchanged: Value(unchanged),
      missing: Value(missing),
      errors: Value(errors),
      errorText: errorText == null && nullToAbsent
          ? const Value.absent()
          : Value(errorText),
    );
  }

  factory ScanRunRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ScanRunRow(
      id: serializer.fromJson<String>(json['id']),
      rootId: serializer.fromJson<String>(json['rootId']),
      startedAt: serializer.fromJson<DateTime>(json['startedAt']),
      finishedAt: serializer.fromJson<DateTime>(json['finishedAt']),
      added: serializer.fromJson<int>(json['added']),
      updated: serializer.fromJson<int>(json['updated']),
      unchanged: serializer.fromJson<int>(json['unchanged']),
      missing: serializer.fromJson<int>(json['missing']),
      errors: serializer.fromJson<int>(json['errors']),
      errorText: serializer.fromJson<String?>(json['errorText']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'rootId': serializer.toJson<String>(rootId),
      'startedAt': serializer.toJson<DateTime>(startedAt),
      'finishedAt': serializer.toJson<DateTime>(finishedAt),
      'added': serializer.toJson<int>(added),
      'updated': serializer.toJson<int>(updated),
      'unchanged': serializer.toJson<int>(unchanged),
      'missing': serializer.toJson<int>(missing),
      'errors': serializer.toJson<int>(errors),
      'errorText': serializer.toJson<String?>(errorText),
    };
  }

  ScanRunRow copyWith({
    String? id,
    String? rootId,
    DateTime? startedAt,
    DateTime? finishedAt,
    int? added,
    int? updated,
    int? unchanged,
    int? missing,
    int? errors,
    Value<String?> errorText = const Value.absent(),
  }) => ScanRunRow(
    id: id ?? this.id,
    rootId: rootId ?? this.rootId,
    startedAt: startedAt ?? this.startedAt,
    finishedAt: finishedAt ?? this.finishedAt,
    added: added ?? this.added,
    updated: updated ?? this.updated,
    unchanged: unchanged ?? this.unchanged,
    missing: missing ?? this.missing,
    errors: errors ?? this.errors,
    errorText: errorText.present ? errorText.value : this.errorText,
  );
  ScanRunRow copyWithCompanion(ScanRunsCompanion data) {
    return ScanRunRow(
      id: data.id.present ? data.id.value : this.id,
      rootId: data.rootId.present ? data.rootId.value : this.rootId,
      startedAt: data.startedAt.present ? data.startedAt.value : this.startedAt,
      finishedAt: data.finishedAt.present
          ? data.finishedAt.value
          : this.finishedAt,
      added: data.added.present ? data.added.value : this.added,
      updated: data.updated.present ? data.updated.value : this.updated,
      unchanged: data.unchanged.present ? data.unchanged.value : this.unchanged,
      missing: data.missing.present ? data.missing.value : this.missing,
      errors: data.errors.present ? data.errors.value : this.errors,
      errorText: data.errorText.present ? data.errorText.value : this.errorText,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ScanRunRow(')
          ..write('id: $id, ')
          ..write('rootId: $rootId, ')
          ..write('startedAt: $startedAt, ')
          ..write('finishedAt: $finishedAt, ')
          ..write('added: $added, ')
          ..write('updated: $updated, ')
          ..write('unchanged: $unchanged, ')
          ..write('missing: $missing, ')
          ..write('errors: $errors, ')
          ..write('errorText: $errorText')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    rootId,
    startedAt,
    finishedAt,
    added,
    updated,
    unchanged,
    missing,
    errors,
    errorText,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ScanRunRow &&
          other.id == this.id &&
          other.rootId == this.rootId &&
          other.startedAt == this.startedAt &&
          other.finishedAt == this.finishedAt &&
          other.added == this.added &&
          other.updated == this.updated &&
          other.unchanged == this.unchanged &&
          other.missing == this.missing &&
          other.errors == this.errors &&
          other.errorText == this.errorText);
}

class ScanRunsCompanion extends UpdateCompanion<ScanRunRow> {
  final Value<String> id;
  final Value<String> rootId;
  final Value<DateTime> startedAt;
  final Value<DateTime> finishedAt;
  final Value<int> added;
  final Value<int> updated;
  final Value<int> unchanged;
  final Value<int> missing;
  final Value<int> errors;
  final Value<String?> errorText;
  final Value<int> rowid;
  const ScanRunsCompanion({
    this.id = const Value.absent(),
    this.rootId = const Value.absent(),
    this.startedAt = const Value.absent(),
    this.finishedAt = const Value.absent(),
    this.added = const Value.absent(),
    this.updated = const Value.absent(),
    this.unchanged = const Value.absent(),
    this.missing = const Value.absent(),
    this.errors = const Value.absent(),
    this.errorText = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ScanRunsCompanion.insert({
    required String id,
    required String rootId,
    required DateTime startedAt,
    required DateTime finishedAt,
    required int added,
    required int updated,
    required int unchanged,
    required int missing,
    required int errors,
    this.errorText = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       rootId = Value(rootId),
       startedAt = Value(startedAt),
       finishedAt = Value(finishedAt),
       added = Value(added),
       updated = Value(updated),
       unchanged = Value(unchanged),
       missing = Value(missing),
       errors = Value(errors);
  static Insertable<ScanRunRow> custom({
    Expression<String>? id,
    Expression<String>? rootId,
    Expression<DateTime>? startedAt,
    Expression<DateTime>? finishedAt,
    Expression<int>? added,
    Expression<int>? updated,
    Expression<int>? unchanged,
    Expression<int>? missing,
    Expression<int>? errors,
    Expression<String>? errorText,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (rootId != null) 'root_id': rootId,
      if (startedAt != null) 'started_at': startedAt,
      if (finishedAt != null) 'finished_at': finishedAt,
      if (added != null) 'added': added,
      if (updated != null) 'updated': updated,
      if (unchanged != null) 'unchanged': unchanged,
      if (missing != null) 'missing': missing,
      if (errors != null) 'errors': errors,
      if (errorText != null) 'error_text': errorText,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ScanRunsCompanion copyWith({
    Value<String>? id,
    Value<String>? rootId,
    Value<DateTime>? startedAt,
    Value<DateTime>? finishedAt,
    Value<int>? added,
    Value<int>? updated,
    Value<int>? unchanged,
    Value<int>? missing,
    Value<int>? errors,
    Value<String?>? errorText,
    Value<int>? rowid,
  }) {
    return ScanRunsCompanion(
      id: id ?? this.id,
      rootId: rootId ?? this.rootId,
      startedAt: startedAt ?? this.startedAt,
      finishedAt: finishedAt ?? this.finishedAt,
      added: added ?? this.added,
      updated: updated ?? this.updated,
      unchanged: unchanged ?? this.unchanged,
      missing: missing ?? this.missing,
      errors: errors ?? this.errors,
      errorText: errorText ?? this.errorText,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (rootId.present) {
      map['root_id'] = Variable<String>(rootId.value);
    }
    if (startedAt.present) {
      map['started_at'] = Variable<DateTime>(startedAt.value);
    }
    if (finishedAt.present) {
      map['finished_at'] = Variable<DateTime>(finishedAt.value);
    }
    if (added.present) {
      map['added'] = Variable<int>(added.value);
    }
    if (updated.present) {
      map['updated'] = Variable<int>(updated.value);
    }
    if (unchanged.present) {
      map['unchanged'] = Variable<int>(unchanged.value);
    }
    if (missing.present) {
      map['missing'] = Variable<int>(missing.value);
    }
    if (errors.present) {
      map['errors'] = Variable<int>(errors.value);
    }
    if (errorText.present) {
      map['error_text'] = Variable<String>(errorText.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ScanRunsCompanion(')
          ..write('id: $id, ')
          ..write('rootId: $rootId, ')
          ..write('startedAt: $startedAt, ')
          ..write('finishedAt: $finishedAt, ')
          ..write('added: $added, ')
          ..write('updated: $updated, ')
          ..write('unchanged: $unchanged, ')
          ..write('missing: $missing, ')
          ..write('errors: $errors, ')
          ..write('errorText: $errorText, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LibraryStateTable extends LibraryState
    with TableInfo<$LibraryStateTable, LibraryStateRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LibraryStateTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _orderRevisionMeta = const VerificationMeta(
    'orderRevision',
  );
  @override
  late final GeneratedColumn<int> orderRevision = GeneratedColumn<int>(
    'order_revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, orderRevision, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'library_state';
  @override
  VerificationContext validateIntegrity(
    Insertable<LibraryStateRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('order_revision')) {
      context.handle(
        _orderRevisionMeta,
        orderRevision.isAcceptableOrUnknown(
          data['order_revision']!,
          _orderRevisionMeta,
        ),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LibraryStateRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LibraryStateRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      orderRevision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}order_revision'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $LibraryStateTable createAlias(String alias) {
    return $LibraryStateTable(attachedDatabase, alias);
  }
}

class LibraryStateRow extends DataClass implements Insertable<LibraryStateRow> {
  final int id;
  final int orderRevision;
  final DateTime updatedAt;
  const LibraryStateRow({
    required this.id,
    required this.orderRevision,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['order_revision'] = Variable<int>(orderRevision);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  LibraryStateCompanion toCompanion(bool nullToAbsent) {
    return LibraryStateCompanion(
      id: Value(id),
      orderRevision: Value(orderRevision),
      updatedAt: Value(updatedAt),
    );
  }

  factory LibraryStateRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LibraryStateRow(
      id: serializer.fromJson<int>(json['id']),
      orderRevision: serializer.fromJson<int>(json['orderRevision']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'orderRevision': serializer.toJson<int>(orderRevision),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  LibraryStateRow copyWith({
    int? id,
    int? orderRevision,
    DateTime? updatedAt,
  }) => LibraryStateRow(
    id: id ?? this.id,
    orderRevision: orderRevision ?? this.orderRevision,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  LibraryStateRow copyWithCompanion(LibraryStateCompanion data) {
    return LibraryStateRow(
      id: data.id.present ? data.id.value : this.id,
      orderRevision: data.orderRevision.present
          ? data.orderRevision.value
          : this.orderRevision,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LibraryStateRow(')
          ..write('id: $id, ')
          ..write('orderRevision: $orderRevision, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, orderRevision, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LibraryStateRow &&
          other.id == this.id &&
          other.orderRevision == this.orderRevision &&
          other.updatedAt == this.updatedAt);
}

class LibraryStateCompanion extends UpdateCompanion<LibraryStateRow> {
  final Value<int> id;
  final Value<int> orderRevision;
  final Value<DateTime> updatedAt;
  const LibraryStateCompanion({
    this.id = const Value.absent(),
    this.orderRevision = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  LibraryStateCompanion.insert({
    this.id = const Value.absent(),
    this.orderRevision = const Value.absent(),
    required DateTime updatedAt,
  }) : updatedAt = Value(updatedAt);
  static Insertable<LibraryStateRow> custom({
    Expression<int>? id,
    Expression<int>? orderRevision,
    Expression<DateTime>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (orderRevision != null) 'order_revision': orderRevision,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  LibraryStateCompanion copyWith({
    Value<int>? id,
    Value<int>? orderRevision,
    Value<DateTime>? updatedAt,
  }) {
    return LibraryStateCompanion(
      id: id ?? this.id,
      orderRevision: orderRevision ?? this.orderRevision,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (orderRevision.present) {
      map['order_revision'] = Variable<int>(orderRevision.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LibraryStateCompanion(')
          ..write('id: $id, ')
          ..write('orderRevision: $orderRevision, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class $PlaybackStatesTable extends PlaybackStates
    with TableInfo<$PlaybackStatesTable, PlaybackStateRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PlaybackStatesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _queueJsonMeta = const VerificationMeta(
    'queueJson',
  );
  @override
  late final GeneratedColumn<String> queueJson = GeneratedColumn<String>(
    'queue_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _currentIndexMeta = const VerificationMeta(
    'currentIndex',
  );
  @override
  late final GeneratedColumn<int> currentIndex = GeneratedColumn<int>(
    'current_index',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _positionMsMeta = const VerificationMeta(
    'positionMs',
  );
  @override
  late final GeneratedColumn<int> positionMs = GeneratedColumn<int>(
    'position_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _playModeMeta = const VerificationMeta(
    'playMode',
  );
  @override
  late final GeneratedColumn<String> playMode = GeneratedColumn<String>(
    'play_mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _volumeMeta = const VerificationMeta('volume');
  @override
  late final GeneratedColumn<double> volume = GeneratedColumn<double>(
    'volume',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    queueJson,
    currentIndex,
    positionMs,
    playMode,
    volume,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'playback_state';
  @override
  VerificationContext validateIntegrity(
    Insertable<PlaybackStateRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('queue_json')) {
      context.handle(
        _queueJsonMeta,
        queueJson.isAcceptableOrUnknown(data['queue_json']!, _queueJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_queueJsonMeta);
    }
    if (data.containsKey('current_index')) {
      context.handle(
        _currentIndexMeta,
        currentIndex.isAcceptableOrUnknown(
          data['current_index']!,
          _currentIndexMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_currentIndexMeta);
    }
    if (data.containsKey('position_ms')) {
      context.handle(
        _positionMsMeta,
        positionMs.isAcceptableOrUnknown(data['position_ms']!, _positionMsMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMsMeta);
    }
    if (data.containsKey('play_mode')) {
      context.handle(
        _playModeMeta,
        playMode.isAcceptableOrUnknown(data['play_mode']!, _playModeMeta),
      );
    } else if (isInserting) {
      context.missing(_playModeMeta);
    }
    if (data.containsKey('volume')) {
      context.handle(
        _volumeMeta,
        volume.isAcceptableOrUnknown(data['volume']!, _volumeMeta),
      );
    } else if (isInserting) {
      context.missing(_volumeMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PlaybackStateRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PlaybackStateRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      queueJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}queue_json'],
      )!,
      currentIndex: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}current_index'],
      )!,
      positionMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position_ms'],
      )!,
      playMode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}play_mode'],
      )!,
      volume: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}volume'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $PlaybackStatesTable createAlias(String alias) {
    return $PlaybackStatesTable(attachedDatabase, alias);
  }
}

class PlaybackStateRow extends DataClass
    implements Insertable<PlaybackStateRow> {
  final int id;
  final String queueJson;
  final int currentIndex;
  final int positionMs;
  final String playMode;
  final double volume;
  final DateTime updatedAt;
  const PlaybackStateRow({
    required this.id,
    required this.queueJson,
    required this.currentIndex,
    required this.positionMs,
    required this.playMode,
    required this.volume,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['queue_json'] = Variable<String>(queueJson);
    map['current_index'] = Variable<int>(currentIndex);
    map['position_ms'] = Variable<int>(positionMs);
    map['play_mode'] = Variable<String>(playMode);
    map['volume'] = Variable<double>(volume);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  PlaybackStatesCompanion toCompanion(bool nullToAbsent) {
    return PlaybackStatesCompanion(
      id: Value(id),
      queueJson: Value(queueJson),
      currentIndex: Value(currentIndex),
      positionMs: Value(positionMs),
      playMode: Value(playMode),
      volume: Value(volume),
      updatedAt: Value(updatedAt),
    );
  }

  factory PlaybackStateRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PlaybackStateRow(
      id: serializer.fromJson<int>(json['id']),
      queueJson: serializer.fromJson<String>(json['queueJson']),
      currentIndex: serializer.fromJson<int>(json['currentIndex']),
      positionMs: serializer.fromJson<int>(json['positionMs']),
      playMode: serializer.fromJson<String>(json['playMode']),
      volume: serializer.fromJson<double>(json['volume']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'queueJson': serializer.toJson<String>(queueJson),
      'currentIndex': serializer.toJson<int>(currentIndex),
      'positionMs': serializer.toJson<int>(positionMs),
      'playMode': serializer.toJson<String>(playMode),
      'volume': serializer.toJson<double>(volume),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  PlaybackStateRow copyWith({
    int? id,
    String? queueJson,
    int? currentIndex,
    int? positionMs,
    String? playMode,
    double? volume,
    DateTime? updatedAt,
  }) => PlaybackStateRow(
    id: id ?? this.id,
    queueJson: queueJson ?? this.queueJson,
    currentIndex: currentIndex ?? this.currentIndex,
    positionMs: positionMs ?? this.positionMs,
    playMode: playMode ?? this.playMode,
    volume: volume ?? this.volume,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  PlaybackStateRow copyWithCompanion(PlaybackStatesCompanion data) {
    return PlaybackStateRow(
      id: data.id.present ? data.id.value : this.id,
      queueJson: data.queueJson.present ? data.queueJson.value : this.queueJson,
      currentIndex: data.currentIndex.present
          ? data.currentIndex.value
          : this.currentIndex,
      positionMs: data.positionMs.present
          ? data.positionMs.value
          : this.positionMs,
      playMode: data.playMode.present ? data.playMode.value : this.playMode,
      volume: data.volume.present ? data.volume.value : this.volume,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PlaybackStateRow(')
          ..write('id: $id, ')
          ..write('queueJson: $queueJson, ')
          ..write('currentIndex: $currentIndex, ')
          ..write('positionMs: $positionMs, ')
          ..write('playMode: $playMode, ')
          ..write('volume: $volume, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    queueJson,
    currentIndex,
    positionMs,
    playMode,
    volume,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PlaybackStateRow &&
          other.id == this.id &&
          other.queueJson == this.queueJson &&
          other.currentIndex == this.currentIndex &&
          other.positionMs == this.positionMs &&
          other.playMode == this.playMode &&
          other.volume == this.volume &&
          other.updatedAt == this.updatedAt);
}

class PlaybackStatesCompanion extends UpdateCompanion<PlaybackStateRow> {
  final Value<int> id;
  final Value<String> queueJson;
  final Value<int> currentIndex;
  final Value<int> positionMs;
  final Value<String> playMode;
  final Value<double> volume;
  final Value<DateTime> updatedAt;
  const PlaybackStatesCompanion({
    this.id = const Value.absent(),
    this.queueJson = const Value.absent(),
    this.currentIndex = const Value.absent(),
    this.positionMs = const Value.absent(),
    this.playMode = const Value.absent(),
    this.volume = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  PlaybackStatesCompanion.insert({
    this.id = const Value.absent(),
    required String queueJson,
    required int currentIndex,
    required int positionMs,
    required String playMode,
    required double volume,
    required DateTime updatedAt,
  }) : queueJson = Value(queueJson),
       currentIndex = Value(currentIndex),
       positionMs = Value(positionMs),
       playMode = Value(playMode),
       volume = Value(volume),
       updatedAt = Value(updatedAt);
  static Insertable<PlaybackStateRow> custom({
    Expression<int>? id,
    Expression<String>? queueJson,
    Expression<int>? currentIndex,
    Expression<int>? positionMs,
    Expression<String>? playMode,
    Expression<double>? volume,
    Expression<DateTime>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (queueJson != null) 'queue_json': queueJson,
      if (currentIndex != null) 'current_index': currentIndex,
      if (positionMs != null) 'position_ms': positionMs,
      if (playMode != null) 'play_mode': playMode,
      if (volume != null) 'volume': volume,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  PlaybackStatesCompanion copyWith({
    Value<int>? id,
    Value<String>? queueJson,
    Value<int>? currentIndex,
    Value<int>? positionMs,
    Value<String>? playMode,
    Value<double>? volume,
    Value<DateTime>? updatedAt,
  }) {
    return PlaybackStatesCompanion(
      id: id ?? this.id,
      queueJson: queueJson ?? this.queueJson,
      currentIndex: currentIndex ?? this.currentIndex,
      positionMs: positionMs ?? this.positionMs,
      playMode: playMode ?? this.playMode,
      volume: volume ?? this.volume,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (queueJson.present) {
      map['queue_json'] = Variable<String>(queueJson.value);
    }
    if (currentIndex.present) {
      map['current_index'] = Variable<int>(currentIndex.value);
    }
    if (positionMs.present) {
      map['position_ms'] = Variable<int>(positionMs.value);
    }
    if (playMode.present) {
      map['play_mode'] = Variable<String>(playMode.value);
    }
    if (volume.present) {
      map['volume'] = Variable<double>(volume.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PlaybackStatesCompanion(')
          ..write('id: $id, ')
          ..write('queueJson: $queueJson, ')
          ..write('currentIndex: $currentIndex, ')
          ..write('positionMs: $positionMs, ')
          ..write('playMode: $playMode, ')
          ..write('volume: $volume, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class $PlaylistsTable extends Playlists
    with TableInfo<$PlaylistsTable, PlaylistRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PlaylistsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _descriptionMeta = const VerificationMeta(
    'description',
  );
  @override
  late final GeneratedColumn<String> description = GeneratedColumn<String>(
    'description',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _createRequestIdMeta = const VerificationMeta(
    'createRequestId',
  );
  @override
  late final GeneratedColumn<String> createRequestId = GeneratedColumn<String>(
    'create_request_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    description,
    version,
    createRequestId,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'playlists';
  @override
  VerificationContext validateIntegrity(
    Insertable<PlaylistRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('description')) {
      context.handle(
        _descriptionMeta,
        description.isAcceptableOrUnknown(
          data['description']!,
          _descriptionMeta,
        ),
      );
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    }
    if (data.containsKey('create_request_id')) {
      context.handle(
        _createRequestIdMeta,
        createRequestId.isAcceptableOrUnknown(
          data['create_request_id']!,
          _createRequestIdMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {createRequestId},
  ];
  @override
  PlaylistRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PlaylistRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      description: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}description'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
      createRequestId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}create_request_id'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $PlaylistsTable createAlias(String alias) {
    return $PlaylistsTable(attachedDatabase, alias);
  }
}

class PlaylistRow extends DataClass implements Insertable<PlaylistRow> {
  final String id;
  final String name;
  final String description;
  final int version;
  final String? createRequestId;
  final DateTime createdAt;
  final DateTime updatedAt;
  const PlaylistRow({
    required this.id,
    required this.name,
    required this.description,
    required this.version,
    this.createRequestId,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    map['description'] = Variable<String>(description);
    map['version'] = Variable<int>(version);
    if (!nullToAbsent || createRequestId != null) {
      map['create_request_id'] = Variable<String>(createRequestId);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  PlaylistsCompanion toCompanion(bool nullToAbsent) {
    return PlaylistsCompanion(
      id: Value(id),
      name: Value(name),
      description: Value(description),
      version: Value(version),
      createRequestId: createRequestId == null && nullToAbsent
          ? const Value.absent()
          : Value(createRequestId),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory PlaylistRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PlaylistRow(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      description: serializer.fromJson<String>(json['description']),
      version: serializer.fromJson<int>(json['version']),
      createRequestId: serializer.fromJson<String?>(json['createRequestId']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'description': serializer.toJson<String>(description),
      'version': serializer.toJson<int>(version),
      'createRequestId': serializer.toJson<String?>(createRequestId),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  PlaylistRow copyWith({
    String? id,
    String? name,
    String? description,
    int? version,
    Value<String?> createRequestId = const Value.absent(),
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => PlaylistRow(
    id: id ?? this.id,
    name: name ?? this.name,
    description: description ?? this.description,
    version: version ?? this.version,
    createRequestId: createRequestId.present
        ? createRequestId.value
        : this.createRequestId,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  PlaylistRow copyWithCompanion(PlaylistsCompanion data) {
    return PlaylistRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      description: data.description.present
          ? data.description.value
          : this.description,
      version: data.version.present ? data.version.value : this.version,
      createRequestId: data.createRequestId.present
          ? data.createRequestId.value
          : this.createRequestId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PlaylistRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('description: $description, ')
          ..write('version: $version, ')
          ..write('createRequestId: $createRequestId, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    description,
    version,
    createRequestId,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PlaylistRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.description == this.description &&
          other.version == this.version &&
          other.createRequestId == this.createRequestId &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class PlaylistsCompanion extends UpdateCompanion<PlaylistRow> {
  final Value<String> id;
  final Value<String> name;
  final Value<String> description;
  final Value<int> version;
  final Value<String?> createRequestId;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const PlaylistsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.description = const Value.absent(),
    this.version = const Value.absent(),
    this.createRequestId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PlaylistsCompanion.insert({
    required String id,
    required String name,
    this.description = const Value.absent(),
    this.version = const Value.absent(),
    this.createRequestId = const Value.absent(),
    required DateTime createdAt,
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<PlaylistRow> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? description,
    Expression<int>? version,
    Expression<String>? createRequestId,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (description != null) 'description': description,
      if (version != null) 'version': version,
      if (createRequestId != null) 'create_request_id': createRequestId,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PlaylistsCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String>? description,
    Value<int>? version,
    Value<String?>? createRequestId,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return PlaylistsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      version: version ?? this.version,
      createRequestId: createRequestId ?? this.createRequestId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (description.present) {
      map['description'] = Variable<String>(description.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (createRequestId.present) {
      map['create_request_id'] = Variable<String>(createRequestId.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PlaylistsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('description: $description, ')
          ..write('version: $version, ')
          ..write('createRequestId: $createRequestId, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PlaylistItemsTable extends PlaylistItems
    with TableInfo<$PlaylistItemsTable, PlaylistItemRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PlaylistItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _playlistIdMeta = const VerificationMeta(
    'playlistId',
  );
  @override
  late final GeneratedColumn<String> playlistId = GeneratedColumn<String>(
    'playlist_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _trackIdMeta = const VerificationMeta(
    'trackId',
  );
  @override
  late final GeneratedColumn<String> trackId = GeneratedColumn<String>(
    'track_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [playlistId, trackId, position];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'playlist_items';
  @override
  VerificationContext validateIntegrity(
    Insertable<PlaylistItemRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('playlist_id')) {
      context.handle(
        _playlistIdMeta,
        playlistId.isAcceptableOrUnknown(data['playlist_id']!, _playlistIdMeta),
      );
    } else if (isInserting) {
      context.missing(_playlistIdMeta);
    }
    if (data.containsKey('track_id')) {
      context.handle(
        _trackIdMeta,
        trackId.isAcceptableOrUnknown(data['track_id']!, _trackIdMeta),
      );
    } else if (isInserting) {
      context.missing(_trackIdMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {playlistId, position};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {playlistId, trackId},
  ];
  @override
  PlaylistItemRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PlaylistItemRow(
      playlistId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}playlist_id'],
      )!,
      trackId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}track_id'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
    );
  }

  @override
  $PlaylistItemsTable createAlias(String alias) {
    return $PlaylistItemsTable(attachedDatabase, alias);
  }
}

class PlaylistItemRow extends DataClass implements Insertable<PlaylistItemRow> {
  final String playlistId;
  final String trackId;
  final int position;
  const PlaylistItemRow({
    required this.playlistId,
    required this.trackId,
    required this.position,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['playlist_id'] = Variable<String>(playlistId);
    map['track_id'] = Variable<String>(trackId);
    map['position'] = Variable<int>(position);
    return map;
  }

  PlaylistItemsCompanion toCompanion(bool nullToAbsent) {
    return PlaylistItemsCompanion(
      playlistId: Value(playlistId),
      trackId: Value(trackId),
      position: Value(position),
    );
  }

  factory PlaylistItemRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PlaylistItemRow(
      playlistId: serializer.fromJson<String>(json['playlistId']),
      trackId: serializer.fromJson<String>(json['trackId']),
      position: serializer.fromJson<int>(json['position']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'playlistId': serializer.toJson<String>(playlistId),
      'trackId': serializer.toJson<String>(trackId),
      'position': serializer.toJson<int>(position),
    };
  }

  PlaylistItemRow copyWith({
    String? playlistId,
    String? trackId,
    int? position,
  }) => PlaylistItemRow(
    playlistId: playlistId ?? this.playlistId,
    trackId: trackId ?? this.trackId,
    position: position ?? this.position,
  );
  PlaylistItemRow copyWithCompanion(PlaylistItemsCompanion data) {
    return PlaylistItemRow(
      playlistId: data.playlistId.present
          ? data.playlistId.value
          : this.playlistId,
      trackId: data.trackId.present ? data.trackId.value : this.trackId,
      position: data.position.present ? data.position.value : this.position,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PlaylistItemRow(')
          ..write('playlistId: $playlistId, ')
          ..write('trackId: $trackId, ')
          ..write('position: $position')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(playlistId, trackId, position);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PlaylistItemRow &&
          other.playlistId == this.playlistId &&
          other.trackId == this.trackId &&
          other.position == this.position);
}

class PlaylistItemsCompanion extends UpdateCompanion<PlaylistItemRow> {
  final Value<String> playlistId;
  final Value<String> trackId;
  final Value<int> position;
  final Value<int> rowid;
  const PlaylistItemsCompanion({
    this.playlistId = const Value.absent(),
    this.trackId = const Value.absent(),
    this.position = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PlaylistItemsCompanion.insert({
    required String playlistId,
    required String trackId,
    required int position,
    this.rowid = const Value.absent(),
  }) : playlistId = Value(playlistId),
       trackId = Value(trackId),
       position = Value(position);
  static Insertable<PlaylistItemRow> custom({
    Expression<String>? playlistId,
    Expression<String>? trackId,
    Expression<int>? position,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (playlistId != null) 'playlist_id': playlistId,
      if (trackId != null) 'track_id': trackId,
      if (position != null) 'position': position,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PlaylistItemsCompanion copyWith({
    Value<String>? playlistId,
    Value<String>? trackId,
    Value<int>? position,
    Value<int>? rowid,
  }) {
    return PlaylistItemsCompanion(
      playlistId: playlistId ?? this.playlistId,
      trackId: trackId ?? this.trackId,
      position: position ?? this.position,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (playlistId.present) {
      map['playlist_id'] = Variable<String>(playlistId.value);
    }
    if (trackId.present) {
      map['track_id'] = Variable<String>(trackId.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PlaylistItemsCompanion(')
          ..write('playlistId: $playlistId, ')
          ..write('trackId: $trackId, ')
          ..write('position: $position, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FavoriteTracksTable extends FavoriteTracks
    with TableInfo<$FavoriteTracksTable, FavoriteTrackRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FavoriteTracksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _trackIdMeta = const VerificationMeta(
    'trackId',
  );
  @override
  late final GeneratedColumn<String> trackId = GeneratedColumn<String>(
    'track_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<String> createdAt = GeneratedColumn<String>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [trackId, createdAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'favorite_tracks';
  @override
  VerificationContext validateIntegrity(
    Insertable<FavoriteTrackRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('track_id')) {
      context.handle(
        _trackIdMeta,
        trackId.isAcceptableOrUnknown(data['track_id']!, _trackIdMeta),
      );
    } else if (isInserting) {
      context.missing(_trackIdMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {trackId};
  @override
  FavoriteTrackRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FavoriteTrackRow(
      trackId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}track_id'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $FavoriteTracksTable createAlias(String alias) {
    return $FavoriteTracksTable(attachedDatabase, alias);
  }
}

class FavoriteTrackRow extends DataClass
    implements Insertable<FavoriteTrackRow> {
  final String trackId;
  final String createdAt;
  const FavoriteTrackRow({required this.trackId, required this.createdAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['track_id'] = Variable<String>(trackId);
    map['created_at'] = Variable<String>(createdAt);
    return map;
  }

  FavoriteTracksCompanion toCompanion(bool nullToAbsent) {
    return FavoriteTracksCompanion(
      trackId: Value(trackId),
      createdAt: Value(createdAt),
    );
  }

  factory FavoriteTrackRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FavoriteTrackRow(
      trackId: serializer.fromJson<String>(json['trackId']),
      createdAt: serializer.fromJson<String>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'trackId': serializer.toJson<String>(trackId),
      'createdAt': serializer.toJson<String>(createdAt),
    };
  }

  FavoriteTrackRow copyWith({String? trackId, String? createdAt}) =>
      FavoriteTrackRow(
        trackId: trackId ?? this.trackId,
        createdAt: createdAt ?? this.createdAt,
      );
  FavoriteTrackRow copyWithCompanion(FavoriteTracksCompanion data) {
    return FavoriteTrackRow(
      trackId: data.trackId.present ? data.trackId.value : this.trackId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteTrackRow(')
          ..write('trackId: $trackId, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(trackId, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FavoriteTrackRow &&
          other.trackId == this.trackId &&
          other.createdAt == this.createdAt);
}

class FavoriteTracksCompanion extends UpdateCompanion<FavoriteTrackRow> {
  final Value<String> trackId;
  final Value<String> createdAt;
  final Value<int> rowid;
  const FavoriteTracksCompanion({
    this.trackId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FavoriteTracksCompanion.insert({
    required String trackId,
    required String createdAt,
    this.rowid = const Value.absent(),
  }) : trackId = Value(trackId),
       createdAt = Value(createdAt);
  static Insertable<FavoriteTrackRow> custom({
    Expression<String>? trackId,
    Expression<String>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (trackId != null) 'track_id': trackId,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FavoriteTracksCompanion copyWith({
    Value<String>? trackId,
    Value<String>? createdAt,
    Value<int>? rowid,
  }) {
    return FavoriteTracksCompanion(
      trackId: trackId ?? this.trackId,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (trackId.present) {
      map['track_id'] = Variable<String>(trackId.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<String>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FavoriteTracksCompanion(')
          ..write('trackId: $trackId, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $RecentPlaysTable extends RecentPlays
    with TableInfo<$RecentPlaysTable, RecentPlayRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RecentPlaysTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _trackIdMeta = const VerificationMeta(
    'trackId',
  );
  @override
  late final GeneratedColumn<String> trackId = GeneratedColumn<String>(
    'track_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _playedAtMeta = const VerificationMeta(
    'playedAt',
  );
  @override
  late final GeneratedColumn<String> playedAt = GeneratedColumn<String>(
    'played_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [trackId, playedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'recent_plays';
  @override
  VerificationContext validateIntegrity(
    Insertable<RecentPlayRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('track_id')) {
      context.handle(
        _trackIdMeta,
        trackId.isAcceptableOrUnknown(data['track_id']!, _trackIdMeta),
      );
    } else if (isInserting) {
      context.missing(_trackIdMeta);
    }
    if (data.containsKey('played_at')) {
      context.handle(
        _playedAtMeta,
        playedAt.isAcceptableOrUnknown(data['played_at']!, _playedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_playedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {trackId};
  @override
  RecentPlayRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return RecentPlayRow(
      trackId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}track_id'],
      )!,
      playedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}played_at'],
      )!,
    );
  }

  @override
  $RecentPlaysTable createAlias(String alias) {
    return $RecentPlaysTable(attachedDatabase, alias);
  }
}

class RecentPlayRow extends DataClass implements Insertable<RecentPlayRow> {
  final String trackId;
  final String playedAt;
  const RecentPlayRow({required this.trackId, required this.playedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['track_id'] = Variable<String>(trackId);
    map['played_at'] = Variable<String>(playedAt);
    return map;
  }

  RecentPlaysCompanion toCompanion(bool nullToAbsent) {
    return RecentPlaysCompanion(
      trackId: Value(trackId),
      playedAt: Value(playedAt),
    );
  }

  factory RecentPlayRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return RecentPlayRow(
      trackId: serializer.fromJson<String>(json['trackId']),
      playedAt: serializer.fromJson<String>(json['playedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'trackId': serializer.toJson<String>(trackId),
      'playedAt': serializer.toJson<String>(playedAt),
    };
  }

  RecentPlayRow copyWith({String? trackId, String? playedAt}) => RecentPlayRow(
    trackId: trackId ?? this.trackId,
    playedAt: playedAt ?? this.playedAt,
  );
  RecentPlayRow copyWithCompanion(RecentPlaysCompanion data) {
    return RecentPlayRow(
      trackId: data.trackId.present ? data.trackId.value : this.trackId,
      playedAt: data.playedAt.present ? data.playedAt.value : this.playedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RecentPlayRow(')
          ..write('trackId: $trackId, ')
          ..write('playedAt: $playedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(trackId, playedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RecentPlayRow &&
          other.trackId == this.trackId &&
          other.playedAt == this.playedAt);
}

class RecentPlaysCompanion extends UpdateCompanion<RecentPlayRow> {
  final Value<String> trackId;
  final Value<String> playedAt;
  final Value<int> rowid;
  const RecentPlaysCompanion({
    this.trackId = const Value.absent(),
    this.playedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  RecentPlaysCompanion.insert({
    required String trackId,
    required String playedAt,
    this.rowid = const Value.absent(),
  }) : trackId = Value(trackId),
       playedAt = Value(playedAt);
  static Insertable<RecentPlayRow> custom({
    Expression<String>? trackId,
    Expression<String>? playedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (trackId != null) 'track_id': trackId,
      if (playedAt != null) 'played_at': playedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  RecentPlaysCompanion copyWith({
    Value<String>? trackId,
    Value<String>? playedAt,
    Value<int>? rowid,
  }) {
    return RecentPlaysCompanion(
      trackId: trackId ?? this.trackId,
      playedAt: playedAt ?? this.playedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (trackId.present) {
      map['track_id'] = Variable<String>(trackId.value);
    }
    if (playedAt.present) {
      map['played_at'] = Variable<String>(playedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RecentPlaysCompanion(')
          ..write('trackId: $trackId, ')
          ..write('playedAt: $playedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $UploadSettingsTable extends UploadSettings
    with TableInfo<$UploadSettingsTable, UploadSettingRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $UploadSettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _rootIdMeta = const VerificationMeta('rootId');
  @override
  late final GeneratedColumn<String> rootId = GeneratedColumn<String>(
    'root_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _relDirMeta = const VerificationMeta('relDir');
  @override
  late final GeneratedColumn<String> relDir = GeneratedColumn<String>(
    'rel_dir',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    rootId,
    relDir,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'upload_settings';
  @override
  VerificationContext validateIntegrity(
    Insertable<UploadSettingRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('root_id')) {
      context.handle(
        _rootIdMeta,
        rootId.isAcceptableOrUnknown(data['root_id']!, _rootIdMeta),
      );
    } else if (isInserting) {
      context.missing(_rootIdMeta);
    }
    if (data.containsKey('rel_dir')) {
      context.handle(
        _relDirMeta,
        relDir.isAcceptableOrUnknown(data['rel_dir']!, _relDirMeta),
      );
    } else if (isInserting) {
      context.missing(_relDirMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  UploadSettingRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return UploadSettingRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      rootId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}root_id'],
      )!,
      relDir: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}rel_dir'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $UploadSettingsTable createAlias(String alias) {
    return $UploadSettingsTable(attachedDatabase, alias);
  }
}

class UploadSettingRow extends DataClass
    implements Insertable<UploadSettingRow> {
  final int id;
  final String rootId;

  /// Posix-style directory relative to the root; `''` is the root itself.
  final String relDir;
  final DateTime createdAt;
  final DateTime updatedAt;
  const UploadSettingRow({
    required this.id,
    required this.rootId,
    required this.relDir,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['root_id'] = Variable<String>(rootId);
    map['rel_dir'] = Variable<String>(relDir);
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  UploadSettingsCompanion toCompanion(bool nullToAbsent) {
    return UploadSettingsCompanion(
      id: Value(id),
      rootId: Value(rootId),
      relDir: Value(relDir),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory UploadSettingRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return UploadSettingRow(
      id: serializer.fromJson<int>(json['id']),
      rootId: serializer.fromJson<String>(json['rootId']),
      relDir: serializer.fromJson<String>(json['relDir']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'rootId': serializer.toJson<String>(rootId),
      'relDir': serializer.toJson<String>(relDir),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  UploadSettingRow copyWith({
    int? id,
    String? rootId,
    String? relDir,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => UploadSettingRow(
    id: id ?? this.id,
    rootId: rootId ?? this.rootId,
    relDir: relDir ?? this.relDir,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  UploadSettingRow copyWithCompanion(UploadSettingsCompanion data) {
    return UploadSettingRow(
      id: data.id.present ? data.id.value : this.id,
      rootId: data.rootId.present ? data.rootId.value : this.rootId,
      relDir: data.relDir.present ? data.relDir.value : this.relDir,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('UploadSettingRow(')
          ..write('id: $id, ')
          ..write('rootId: $rootId, ')
          ..write('relDir: $relDir, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, rootId, relDir, createdAt, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is UploadSettingRow &&
          other.id == this.id &&
          other.rootId == this.rootId &&
          other.relDir == this.relDir &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class UploadSettingsCompanion extends UpdateCompanion<UploadSettingRow> {
  final Value<int> id;
  final Value<String> rootId;
  final Value<String> relDir;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  const UploadSettingsCompanion({
    this.id = const Value.absent(),
    this.rootId = const Value.absent(),
    this.relDir = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  UploadSettingsCompanion.insert({
    this.id = const Value.absent(),
    required String rootId,
    required String relDir,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) : rootId = Value(rootId),
       relDir = Value(relDir),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<UploadSettingRow> custom({
    Expression<int>? id,
    Expression<String>? rootId,
    Expression<String>? relDir,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (rootId != null) 'root_id': rootId,
      if (relDir != null) 'rel_dir': relDir,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  UploadSettingsCompanion copyWith({
    Value<int>? id,
    Value<String>? rootId,
    Value<String>? relDir,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
  }) {
    return UploadSettingsCompanion(
      id: id ?? this.id,
      rootId: rootId ?? this.rootId,
      relDir: relDir ?? this.relDir,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (rootId.present) {
      map['root_id'] = Variable<String>(rootId.value);
    }
    if (relDir.present) {
      map['rel_dir'] = Variable<String>(relDir.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('UploadSettingsCompanion(')
          ..write('id: $id, ')
          ..write('rootId: $rootId, ')
          ..write('relDir: $relDir, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class $UploadTasksTable extends UploadTasks
    with TableInfo<$UploadTasksTable, UploadTaskRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $UploadTasksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _requestIdMeta = const VerificationMeta(
    'requestId',
  );
  @override
  late final GeneratedColumn<String> requestId = GeneratedColumn<String>(
    'request_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _stateMeta = const VerificationMeta('state');
  @override
  late final GeneratedColumn<String> state = GeneratedColumn<String>(
    'state',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fileNameMeta = const VerificationMeta(
    'fileName',
  );
  @override
  late final GeneratedColumn<String> fileName = GeneratedColumn<String>(
    'file_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sizeBytesMeta = const VerificationMeta(
    'sizeBytes',
  );
  @override
  late final GeneratedColumn<int> sizeBytes = GeneratedColumn<int>(
    'size_bytes',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sha256Meta = const VerificationMeta('sha256');
  @override
  late final GeneratedColumn<String> sha256 = GeneratedColumn<String>(
    'sha256',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _offsetBytesMeta = const VerificationMeta(
    'offsetBytes',
  );
  @override
  late final GeneratedColumn<int> offsetBytes = GeneratedColumn<int>(
    'offset_bytes',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _destinationRootIdMeta = const VerificationMeta(
    'destinationRootId',
  );
  @override
  late final GeneratedColumn<String> destinationRootId =
      GeneratedColumn<String>(
        'destination_root_id',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _destinationRelDirMeta = const VerificationMeta(
    'destinationRelDir',
  );
  @override
  late final GeneratedColumn<String> destinationRelDir =
      GeneratedColumn<String>(
        'destination_rel_dir',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _tempRelPathMeta = const VerificationMeta(
    'tempRelPath',
  );
  @override
  late final GeneratedColumn<String> tempRelPath = GeneratedColumn<String>(
    'temp_rel_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _targetRelPathMeta = const VerificationMeta(
    'targetRelPath',
  );
  @override
  late final GeneratedColumn<String> targetRelPath = GeneratedColumn<String>(
    'target_rel_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _resultTrackIdMeta = const VerificationMeta(
    'resultTrackId',
  );
  @override
  late final GeneratedColumn<String> resultTrackId = GeneratedColumn<String>(
    'result_track_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _duplicateOfTrackIdMeta =
      const VerificationMeta('duplicateOfTrackId');
  @override
  late final GeneratedColumn<String> duplicateOfTrackId =
      GeneratedColumn<String>(
        'duplicate_of_track_id',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _deviceNameMeta = const VerificationMeta(
    'deviceName',
  );
  @override
  late final GeneratedColumn<String> deviceName = GeneratedColumn<String>(
    'device_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _errorCodeMeta = const VerificationMeta(
    'errorCode',
  );
  @override
  late final GeneratedColumn<String> errorCode = GeneratedColumn<String>(
    'error_code',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _errorMessageMeta = const VerificationMeta(
    'errorMessage',
  );
  @override
  late final GeneratedColumn<String> errorMessage = GeneratedColumn<String>(
    'error_message',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _recoveredMeta = const VerificationMeta(
    'recovered',
  );
  @override
  late final GeneratedColumn<int> recovered = GeneratedColumn<int>(
    'recovered',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _expiresAtMeta = const VerificationMeta(
    'expiresAt',
  );
  @override
  late final GeneratedColumn<DateTime> expiresAt = GeneratedColumn<DateTime>(
    'expires_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _completedAtMeta = const VerificationMeta(
    'completedAt',
  );
  @override
  late final GeneratedColumn<DateTime> completedAt = GeneratedColumn<DateTime>(
    'completed_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    requestId,
    state,
    fileName,
    sizeBytes,
    sha256,
    offsetBytes,
    destinationRootId,
    destinationRelDir,
    tempRelPath,
    targetRelPath,
    resultTrackId,
    duplicateOfTrackId,
    deviceName,
    errorCode,
    errorMessage,
    recovered,
    createdAt,
    updatedAt,
    expiresAt,
    completedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'upload_tasks';
  @override
  VerificationContext validateIntegrity(
    Insertable<UploadTaskRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('request_id')) {
      context.handle(
        _requestIdMeta,
        requestId.isAcceptableOrUnknown(data['request_id']!, _requestIdMeta),
      );
    } else if (isInserting) {
      context.missing(_requestIdMeta);
    }
    if (data.containsKey('state')) {
      context.handle(
        _stateMeta,
        state.isAcceptableOrUnknown(data['state']!, _stateMeta),
      );
    } else if (isInserting) {
      context.missing(_stateMeta);
    }
    if (data.containsKey('file_name')) {
      context.handle(
        _fileNameMeta,
        fileName.isAcceptableOrUnknown(data['file_name']!, _fileNameMeta),
      );
    } else if (isInserting) {
      context.missing(_fileNameMeta);
    }
    if (data.containsKey('size_bytes')) {
      context.handle(
        _sizeBytesMeta,
        sizeBytes.isAcceptableOrUnknown(data['size_bytes']!, _sizeBytesMeta),
      );
    } else if (isInserting) {
      context.missing(_sizeBytesMeta);
    }
    if (data.containsKey('sha256')) {
      context.handle(
        _sha256Meta,
        sha256.isAcceptableOrUnknown(data['sha256']!, _sha256Meta),
      );
    } else if (isInserting) {
      context.missing(_sha256Meta);
    }
    if (data.containsKey('offset_bytes')) {
      context.handle(
        _offsetBytesMeta,
        offsetBytes.isAcceptableOrUnknown(
          data['offset_bytes']!,
          _offsetBytesMeta,
        ),
      );
    }
    if (data.containsKey('destination_root_id')) {
      context.handle(
        _destinationRootIdMeta,
        destinationRootId.isAcceptableOrUnknown(
          data['destination_root_id']!,
          _destinationRootIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_destinationRootIdMeta);
    }
    if (data.containsKey('destination_rel_dir')) {
      context.handle(
        _destinationRelDirMeta,
        destinationRelDir.isAcceptableOrUnknown(
          data['destination_rel_dir']!,
          _destinationRelDirMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_destinationRelDirMeta);
    }
    if (data.containsKey('temp_rel_path')) {
      context.handle(
        _tempRelPathMeta,
        tempRelPath.isAcceptableOrUnknown(
          data['temp_rel_path']!,
          _tempRelPathMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_tempRelPathMeta);
    }
    if (data.containsKey('target_rel_path')) {
      context.handle(
        _targetRelPathMeta,
        targetRelPath.isAcceptableOrUnknown(
          data['target_rel_path']!,
          _targetRelPathMeta,
        ),
      );
    }
    if (data.containsKey('result_track_id')) {
      context.handle(
        _resultTrackIdMeta,
        resultTrackId.isAcceptableOrUnknown(
          data['result_track_id']!,
          _resultTrackIdMeta,
        ),
      );
    }
    if (data.containsKey('duplicate_of_track_id')) {
      context.handle(
        _duplicateOfTrackIdMeta,
        duplicateOfTrackId.isAcceptableOrUnknown(
          data['duplicate_of_track_id']!,
          _duplicateOfTrackIdMeta,
        ),
      );
    }
    if (data.containsKey('device_name')) {
      context.handle(
        _deviceNameMeta,
        deviceName.isAcceptableOrUnknown(data['device_name']!, _deviceNameMeta),
      );
    }
    if (data.containsKey('error_code')) {
      context.handle(
        _errorCodeMeta,
        errorCode.isAcceptableOrUnknown(data['error_code']!, _errorCodeMeta),
      );
    }
    if (data.containsKey('error_message')) {
      context.handle(
        _errorMessageMeta,
        errorMessage.isAcceptableOrUnknown(
          data['error_message']!,
          _errorMessageMeta,
        ),
      );
    }
    if (data.containsKey('recovered')) {
      context.handle(
        _recoveredMeta,
        recovered.isAcceptableOrUnknown(data['recovered']!, _recoveredMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('expires_at')) {
      context.handle(
        _expiresAtMeta,
        expiresAt.isAcceptableOrUnknown(data['expires_at']!, _expiresAtMeta),
      );
    } else if (isInserting) {
      context.missing(_expiresAtMeta);
    }
    if (data.containsKey('completed_at')) {
      context.handle(
        _completedAtMeta,
        completedAt.isAcceptableOrUnknown(
          data['completed_at']!,
          _completedAtMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {requestId},
  ];
  @override
  UploadTaskRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return UploadTaskRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      requestId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}request_id'],
      )!,
      state: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}state'],
      )!,
      fileName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_name'],
      )!,
      sizeBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}size_bytes'],
      )!,
      sha256: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sha256'],
      )!,
      offsetBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}offset_bytes'],
      )!,
      destinationRootId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}destination_root_id'],
      )!,
      destinationRelDir: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}destination_rel_dir'],
      )!,
      tempRelPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}temp_rel_path'],
      )!,
      targetRelPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target_rel_path'],
      ),
      resultTrackId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}result_track_id'],
      ),
      duplicateOfTrackId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}duplicate_of_track_id'],
      ),
      deviceName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_name'],
      ),
      errorCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error_code'],
      ),
      errorMessage: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error_message'],
      ),
      recovered: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}recovered'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      expiresAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}expires_at'],
      )!,
      completedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}completed_at'],
      ),
    );
  }

  @override
  $UploadTasksTable createAlias(String alias) {
    return $UploadTasksTable(attachedDatabase, alias);
  }
}

class UploadTaskRow extends DataClass implements Insertable<UploadTaskRow> {
  final String id;
  final String requestId;
  final String state;
  final String fileName;
  final int sizeBytes;
  final String sha256;
  final int offsetBytes;
  final String destinationRootId;
  final String destinationRelDir;
  final String tempRelPath;
  final String? targetRelPath;
  final String? resultTrackId;
  final String? duplicateOfTrackId;
  final String? deviceName;
  final String? errorCode;
  final String? errorMessage;
  final int recovered;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime expiresAt;
  final DateTime? completedAt;
  const UploadTaskRow({
    required this.id,
    required this.requestId,
    required this.state,
    required this.fileName,
    required this.sizeBytes,
    required this.sha256,
    required this.offsetBytes,
    required this.destinationRootId,
    required this.destinationRelDir,
    required this.tempRelPath,
    this.targetRelPath,
    this.resultTrackId,
    this.duplicateOfTrackId,
    this.deviceName,
    this.errorCode,
    this.errorMessage,
    required this.recovered,
    required this.createdAt,
    required this.updatedAt,
    required this.expiresAt,
    this.completedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['request_id'] = Variable<String>(requestId);
    map['state'] = Variable<String>(state);
    map['file_name'] = Variable<String>(fileName);
    map['size_bytes'] = Variable<int>(sizeBytes);
    map['sha256'] = Variable<String>(sha256);
    map['offset_bytes'] = Variable<int>(offsetBytes);
    map['destination_root_id'] = Variable<String>(destinationRootId);
    map['destination_rel_dir'] = Variable<String>(destinationRelDir);
    map['temp_rel_path'] = Variable<String>(tempRelPath);
    if (!nullToAbsent || targetRelPath != null) {
      map['target_rel_path'] = Variable<String>(targetRelPath);
    }
    if (!nullToAbsent || resultTrackId != null) {
      map['result_track_id'] = Variable<String>(resultTrackId);
    }
    if (!nullToAbsent || duplicateOfTrackId != null) {
      map['duplicate_of_track_id'] = Variable<String>(duplicateOfTrackId);
    }
    if (!nullToAbsent || deviceName != null) {
      map['device_name'] = Variable<String>(deviceName);
    }
    if (!nullToAbsent || errorCode != null) {
      map['error_code'] = Variable<String>(errorCode);
    }
    if (!nullToAbsent || errorMessage != null) {
      map['error_message'] = Variable<String>(errorMessage);
    }
    map['recovered'] = Variable<int>(recovered);
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    map['expires_at'] = Variable<DateTime>(expiresAt);
    if (!nullToAbsent || completedAt != null) {
      map['completed_at'] = Variable<DateTime>(completedAt);
    }
    return map;
  }

  UploadTasksCompanion toCompanion(bool nullToAbsent) {
    return UploadTasksCompanion(
      id: Value(id),
      requestId: Value(requestId),
      state: Value(state),
      fileName: Value(fileName),
      sizeBytes: Value(sizeBytes),
      sha256: Value(sha256),
      offsetBytes: Value(offsetBytes),
      destinationRootId: Value(destinationRootId),
      destinationRelDir: Value(destinationRelDir),
      tempRelPath: Value(tempRelPath),
      targetRelPath: targetRelPath == null && nullToAbsent
          ? const Value.absent()
          : Value(targetRelPath),
      resultTrackId: resultTrackId == null && nullToAbsent
          ? const Value.absent()
          : Value(resultTrackId),
      duplicateOfTrackId: duplicateOfTrackId == null && nullToAbsent
          ? const Value.absent()
          : Value(duplicateOfTrackId),
      deviceName: deviceName == null && nullToAbsent
          ? const Value.absent()
          : Value(deviceName),
      errorCode: errorCode == null && nullToAbsent
          ? const Value.absent()
          : Value(errorCode),
      errorMessage: errorMessage == null && nullToAbsent
          ? const Value.absent()
          : Value(errorMessage),
      recovered: Value(recovered),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      expiresAt: Value(expiresAt),
      completedAt: completedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(completedAt),
    );
  }

  factory UploadTaskRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return UploadTaskRow(
      id: serializer.fromJson<String>(json['id']),
      requestId: serializer.fromJson<String>(json['requestId']),
      state: serializer.fromJson<String>(json['state']),
      fileName: serializer.fromJson<String>(json['fileName']),
      sizeBytes: serializer.fromJson<int>(json['sizeBytes']),
      sha256: serializer.fromJson<String>(json['sha256']),
      offsetBytes: serializer.fromJson<int>(json['offsetBytes']),
      destinationRootId: serializer.fromJson<String>(json['destinationRootId']),
      destinationRelDir: serializer.fromJson<String>(json['destinationRelDir']),
      tempRelPath: serializer.fromJson<String>(json['tempRelPath']),
      targetRelPath: serializer.fromJson<String?>(json['targetRelPath']),
      resultTrackId: serializer.fromJson<String?>(json['resultTrackId']),
      duplicateOfTrackId: serializer.fromJson<String?>(
        json['duplicateOfTrackId'],
      ),
      deviceName: serializer.fromJson<String?>(json['deviceName']),
      errorCode: serializer.fromJson<String?>(json['errorCode']),
      errorMessage: serializer.fromJson<String?>(json['errorMessage']),
      recovered: serializer.fromJson<int>(json['recovered']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      expiresAt: serializer.fromJson<DateTime>(json['expiresAt']),
      completedAt: serializer.fromJson<DateTime?>(json['completedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'requestId': serializer.toJson<String>(requestId),
      'state': serializer.toJson<String>(state),
      'fileName': serializer.toJson<String>(fileName),
      'sizeBytes': serializer.toJson<int>(sizeBytes),
      'sha256': serializer.toJson<String>(sha256),
      'offsetBytes': serializer.toJson<int>(offsetBytes),
      'destinationRootId': serializer.toJson<String>(destinationRootId),
      'destinationRelDir': serializer.toJson<String>(destinationRelDir),
      'tempRelPath': serializer.toJson<String>(tempRelPath),
      'targetRelPath': serializer.toJson<String?>(targetRelPath),
      'resultTrackId': serializer.toJson<String?>(resultTrackId),
      'duplicateOfTrackId': serializer.toJson<String?>(duplicateOfTrackId),
      'deviceName': serializer.toJson<String?>(deviceName),
      'errorCode': serializer.toJson<String?>(errorCode),
      'errorMessage': serializer.toJson<String?>(errorMessage),
      'recovered': serializer.toJson<int>(recovered),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'expiresAt': serializer.toJson<DateTime>(expiresAt),
      'completedAt': serializer.toJson<DateTime?>(completedAt),
    };
  }

  UploadTaskRow copyWith({
    String? id,
    String? requestId,
    String? state,
    String? fileName,
    int? sizeBytes,
    String? sha256,
    int? offsetBytes,
    String? destinationRootId,
    String? destinationRelDir,
    String? tempRelPath,
    Value<String?> targetRelPath = const Value.absent(),
    Value<String?> resultTrackId = const Value.absent(),
    Value<String?> duplicateOfTrackId = const Value.absent(),
    Value<String?> deviceName = const Value.absent(),
    Value<String?> errorCode = const Value.absent(),
    Value<String?> errorMessage = const Value.absent(),
    int? recovered,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? expiresAt,
    Value<DateTime?> completedAt = const Value.absent(),
  }) => UploadTaskRow(
    id: id ?? this.id,
    requestId: requestId ?? this.requestId,
    state: state ?? this.state,
    fileName: fileName ?? this.fileName,
    sizeBytes: sizeBytes ?? this.sizeBytes,
    sha256: sha256 ?? this.sha256,
    offsetBytes: offsetBytes ?? this.offsetBytes,
    destinationRootId: destinationRootId ?? this.destinationRootId,
    destinationRelDir: destinationRelDir ?? this.destinationRelDir,
    tempRelPath: tempRelPath ?? this.tempRelPath,
    targetRelPath: targetRelPath.present
        ? targetRelPath.value
        : this.targetRelPath,
    resultTrackId: resultTrackId.present
        ? resultTrackId.value
        : this.resultTrackId,
    duplicateOfTrackId: duplicateOfTrackId.present
        ? duplicateOfTrackId.value
        : this.duplicateOfTrackId,
    deviceName: deviceName.present ? deviceName.value : this.deviceName,
    errorCode: errorCode.present ? errorCode.value : this.errorCode,
    errorMessage: errorMessage.present ? errorMessage.value : this.errorMessage,
    recovered: recovered ?? this.recovered,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    expiresAt: expiresAt ?? this.expiresAt,
    completedAt: completedAt.present ? completedAt.value : this.completedAt,
  );
  UploadTaskRow copyWithCompanion(UploadTasksCompanion data) {
    return UploadTaskRow(
      id: data.id.present ? data.id.value : this.id,
      requestId: data.requestId.present ? data.requestId.value : this.requestId,
      state: data.state.present ? data.state.value : this.state,
      fileName: data.fileName.present ? data.fileName.value : this.fileName,
      sizeBytes: data.sizeBytes.present ? data.sizeBytes.value : this.sizeBytes,
      sha256: data.sha256.present ? data.sha256.value : this.sha256,
      offsetBytes: data.offsetBytes.present
          ? data.offsetBytes.value
          : this.offsetBytes,
      destinationRootId: data.destinationRootId.present
          ? data.destinationRootId.value
          : this.destinationRootId,
      destinationRelDir: data.destinationRelDir.present
          ? data.destinationRelDir.value
          : this.destinationRelDir,
      tempRelPath: data.tempRelPath.present
          ? data.tempRelPath.value
          : this.tempRelPath,
      targetRelPath: data.targetRelPath.present
          ? data.targetRelPath.value
          : this.targetRelPath,
      resultTrackId: data.resultTrackId.present
          ? data.resultTrackId.value
          : this.resultTrackId,
      duplicateOfTrackId: data.duplicateOfTrackId.present
          ? data.duplicateOfTrackId.value
          : this.duplicateOfTrackId,
      deviceName: data.deviceName.present
          ? data.deviceName.value
          : this.deviceName,
      errorCode: data.errorCode.present ? data.errorCode.value : this.errorCode,
      errorMessage: data.errorMessage.present
          ? data.errorMessage.value
          : this.errorMessage,
      recovered: data.recovered.present ? data.recovered.value : this.recovered,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      expiresAt: data.expiresAt.present ? data.expiresAt.value : this.expiresAt,
      completedAt: data.completedAt.present
          ? data.completedAt.value
          : this.completedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('UploadTaskRow(')
          ..write('id: $id, ')
          ..write('requestId: $requestId, ')
          ..write('state: $state, ')
          ..write('fileName: $fileName, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('sha256: $sha256, ')
          ..write('offsetBytes: $offsetBytes, ')
          ..write('destinationRootId: $destinationRootId, ')
          ..write('destinationRelDir: $destinationRelDir, ')
          ..write('tempRelPath: $tempRelPath, ')
          ..write('targetRelPath: $targetRelPath, ')
          ..write('resultTrackId: $resultTrackId, ')
          ..write('duplicateOfTrackId: $duplicateOfTrackId, ')
          ..write('deviceName: $deviceName, ')
          ..write('errorCode: $errorCode, ')
          ..write('errorMessage: $errorMessage, ')
          ..write('recovered: $recovered, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('expiresAt: $expiresAt, ')
          ..write('completedAt: $completedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    requestId,
    state,
    fileName,
    sizeBytes,
    sha256,
    offsetBytes,
    destinationRootId,
    destinationRelDir,
    tempRelPath,
    targetRelPath,
    resultTrackId,
    duplicateOfTrackId,
    deviceName,
    errorCode,
    errorMessage,
    recovered,
    createdAt,
    updatedAt,
    expiresAt,
    completedAt,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is UploadTaskRow &&
          other.id == this.id &&
          other.requestId == this.requestId &&
          other.state == this.state &&
          other.fileName == this.fileName &&
          other.sizeBytes == this.sizeBytes &&
          other.sha256 == this.sha256 &&
          other.offsetBytes == this.offsetBytes &&
          other.destinationRootId == this.destinationRootId &&
          other.destinationRelDir == this.destinationRelDir &&
          other.tempRelPath == this.tempRelPath &&
          other.targetRelPath == this.targetRelPath &&
          other.resultTrackId == this.resultTrackId &&
          other.duplicateOfTrackId == this.duplicateOfTrackId &&
          other.deviceName == this.deviceName &&
          other.errorCode == this.errorCode &&
          other.errorMessage == this.errorMessage &&
          other.recovered == this.recovered &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.expiresAt == this.expiresAt &&
          other.completedAt == this.completedAt);
}

class UploadTasksCompanion extends UpdateCompanion<UploadTaskRow> {
  final Value<String> id;
  final Value<String> requestId;
  final Value<String> state;
  final Value<String> fileName;
  final Value<int> sizeBytes;
  final Value<String> sha256;
  final Value<int> offsetBytes;
  final Value<String> destinationRootId;
  final Value<String> destinationRelDir;
  final Value<String> tempRelPath;
  final Value<String?> targetRelPath;
  final Value<String?> resultTrackId;
  final Value<String?> duplicateOfTrackId;
  final Value<String?> deviceName;
  final Value<String?> errorCode;
  final Value<String?> errorMessage;
  final Value<int> recovered;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  final Value<DateTime> expiresAt;
  final Value<DateTime?> completedAt;
  final Value<int> rowid;
  const UploadTasksCompanion({
    this.id = const Value.absent(),
    this.requestId = const Value.absent(),
    this.state = const Value.absent(),
    this.fileName = const Value.absent(),
    this.sizeBytes = const Value.absent(),
    this.sha256 = const Value.absent(),
    this.offsetBytes = const Value.absent(),
    this.destinationRootId = const Value.absent(),
    this.destinationRelDir = const Value.absent(),
    this.tempRelPath = const Value.absent(),
    this.targetRelPath = const Value.absent(),
    this.resultTrackId = const Value.absent(),
    this.duplicateOfTrackId = const Value.absent(),
    this.deviceName = const Value.absent(),
    this.errorCode = const Value.absent(),
    this.errorMessage = const Value.absent(),
    this.recovered = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.expiresAt = const Value.absent(),
    this.completedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  UploadTasksCompanion.insert({
    required String id,
    required String requestId,
    required String state,
    required String fileName,
    required int sizeBytes,
    required String sha256,
    this.offsetBytes = const Value.absent(),
    required String destinationRootId,
    required String destinationRelDir,
    required String tempRelPath,
    this.targetRelPath = const Value.absent(),
    this.resultTrackId = const Value.absent(),
    this.duplicateOfTrackId = const Value.absent(),
    this.deviceName = const Value.absent(),
    this.errorCode = const Value.absent(),
    this.errorMessage = const Value.absent(),
    this.recovered = const Value.absent(),
    required DateTime createdAt,
    required DateTime updatedAt,
    required DateTime expiresAt,
    this.completedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       requestId = Value(requestId),
       state = Value(state),
       fileName = Value(fileName),
       sizeBytes = Value(sizeBytes),
       sha256 = Value(sha256),
       destinationRootId = Value(destinationRootId),
       destinationRelDir = Value(destinationRelDir),
       tempRelPath = Value(tempRelPath),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt),
       expiresAt = Value(expiresAt);
  static Insertable<UploadTaskRow> custom({
    Expression<String>? id,
    Expression<String>? requestId,
    Expression<String>? state,
    Expression<String>? fileName,
    Expression<int>? sizeBytes,
    Expression<String>? sha256,
    Expression<int>? offsetBytes,
    Expression<String>? destinationRootId,
    Expression<String>? destinationRelDir,
    Expression<String>? tempRelPath,
    Expression<String>? targetRelPath,
    Expression<String>? resultTrackId,
    Expression<String>? duplicateOfTrackId,
    Expression<String>? deviceName,
    Expression<String>? errorCode,
    Expression<String>? errorMessage,
    Expression<int>? recovered,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
    Expression<DateTime>? expiresAt,
    Expression<DateTime>? completedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (requestId != null) 'request_id': requestId,
      if (state != null) 'state': state,
      if (fileName != null) 'file_name': fileName,
      if (sizeBytes != null) 'size_bytes': sizeBytes,
      if (sha256 != null) 'sha256': sha256,
      if (offsetBytes != null) 'offset_bytes': offsetBytes,
      if (destinationRootId != null) 'destination_root_id': destinationRootId,
      if (destinationRelDir != null) 'destination_rel_dir': destinationRelDir,
      if (tempRelPath != null) 'temp_rel_path': tempRelPath,
      if (targetRelPath != null) 'target_rel_path': targetRelPath,
      if (resultTrackId != null) 'result_track_id': resultTrackId,
      if (duplicateOfTrackId != null)
        'duplicate_of_track_id': duplicateOfTrackId,
      if (deviceName != null) 'device_name': deviceName,
      if (errorCode != null) 'error_code': errorCode,
      if (errorMessage != null) 'error_message': errorMessage,
      if (recovered != null) 'recovered': recovered,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (expiresAt != null) 'expires_at': expiresAt,
      if (completedAt != null) 'completed_at': completedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  UploadTasksCompanion copyWith({
    Value<String>? id,
    Value<String>? requestId,
    Value<String>? state,
    Value<String>? fileName,
    Value<int>? sizeBytes,
    Value<String>? sha256,
    Value<int>? offsetBytes,
    Value<String>? destinationRootId,
    Value<String>? destinationRelDir,
    Value<String>? tempRelPath,
    Value<String?>? targetRelPath,
    Value<String?>? resultTrackId,
    Value<String?>? duplicateOfTrackId,
    Value<String?>? deviceName,
    Value<String?>? errorCode,
    Value<String?>? errorMessage,
    Value<int>? recovered,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
    Value<DateTime>? expiresAt,
    Value<DateTime?>? completedAt,
    Value<int>? rowid,
  }) {
    return UploadTasksCompanion(
      id: id ?? this.id,
      requestId: requestId ?? this.requestId,
      state: state ?? this.state,
      fileName: fileName ?? this.fileName,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      sha256: sha256 ?? this.sha256,
      offsetBytes: offsetBytes ?? this.offsetBytes,
      destinationRootId: destinationRootId ?? this.destinationRootId,
      destinationRelDir: destinationRelDir ?? this.destinationRelDir,
      tempRelPath: tempRelPath ?? this.tempRelPath,
      targetRelPath: targetRelPath ?? this.targetRelPath,
      resultTrackId: resultTrackId ?? this.resultTrackId,
      duplicateOfTrackId: duplicateOfTrackId ?? this.duplicateOfTrackId,
      deviceName: deviceName ?? this.deviceName,
      errorCode: errorCode ?? this.errorCode,
      errorMessage: errorMessage ?? this.errorMessage,
      recovered: recovered ?? this.recovered,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      expiresAt: expiresAt ?? this.expiresAt,
      completedAt: completedAt ?? this.completedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (requestId.present) {
      map['request_id'] = Variable<String>(requestId.value);
    }
    if (state.present) {
      map['state'] = Variable<String>(state.value);
    }
    if (fileName.present) {
      map['file_name'] = Variable<String>(fileName.value);
    }
    if (sizeBytes.present) {
      map['size_bytes'] = Variable<int>(sizeBytes.value);
    }
    if (sha256.present) {
      map['sha256'] = Variable<String>(sha256.value);
    }
    if (offsetBytes.present) {
      map['offset_bytes'] = Variable<int>(offsetBytes.value);
    }
    if (destinationRootId.present) {
      map['destination_root_id'] = Variable<String>(destinationRootId.value);
    }
    if (destinationRelDir.present) {
      map['destination_rel_dir'] = Variable<String>(destinationRelDir.value);
    }
    if (tempRelPath.present) {
      map['temp_rel_path'] = Variable<String>(tempRelPath.value);
    }
    if (targetRelPath.present) {
      map['target_rel_path'] = Variable<String>(targetRelPath.value);
    }
    if (resultTrackId.present) {
      map['result_track_id'] = Variable<String>(resultTrackId.value);
    }
    if (duplicateOfTrackId.present) {
      map['duplicate_of_track_id'] = Variable<String>(duplicateOfTrackId.value);
    }
    if (deviceName.present) {
      map['device_name'] = Variable<String>(deviceName.value);
    }
    if (errorCode.present) {
      map['error_code'] = Variable<String>(errorCode.value);
    }
    if (errorMessage.present) {
      map['error_message'] = Variable<String>(errorMessage.value);
    }
    if (recovered.present) {
      map['recovered'] = Variable<int>(recovered.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (expiresAt.present) {
      map['expires_at'] = Variable<DateTime>(expiresAt.value);
    }
    if (completedAt.present) {
      map['completed_at'] = Variable<DateTime>(completedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('UploadTasksCompanion(')
          ..write('id: $id, ')
          ..write('requestId: $requestId, ')
          ..write('state: $state, ')
          ..write('fileName: $fileName, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('sha256: $sha256, ')
          ..write('offsetBytes: $offsetBytes, ')
          ..write('destinationRootId: $destinationRootId, ')
          ..write('destinationRelDir: $destinationRelDir, ')
          ..write('tempRelPath: $tempRelPath, ')
          ..write('targetRelPath: $targetRelPath, ')
          ..write('resultTrackId: $resultTrackId, ')
          ..write('duplicateOfTrackId: $duplicateOfTrackId, ')
          ..write('deviceName: $deviceName, ')
          ..write('errorCode: $errorCode, ')
          ..write('errorMessage: $errorMessage, ')
          ..write('recovered: $recovered, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('expiresAt: $expiresAt, ')
          ..write('completedAt: $completedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CoverStagesTable extends CoverStages
    with TableInfo<$CoverStagesTable, CoverStageRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CoverStagesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sha256Meta = const VerificationMeta('sha256');
  @override
  late final GeneratedColumn<String> sha256 = GeneratedColumn<String>(
    'sha256',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _mimeMeta = const VerificationMeta('mime');
  @override
  late final GeneratedColumn<String> mime = GeneratedColumn<String>(
    'mime',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sizeBytesMeta = const VerificationMeta(
    'sizeBytes',
  );
  @override
  late final GeneratedColumn<int> sizeBytes = GeneratedColumn<int>(
    'size_bytes',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _relPathMeta = const VerificationMeta(
    'relPath',
  );
  @override
  late final GeneratedColumn<String> relPath = GeneratedColumn<String>(
    'rel_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _expiresAtMeta = const VerificationMeta(
    'expiresAt',
  );
  @override
  late final GeneratedColumn<DateTime> expiresAt = GeneratedColumn<DateTime>(
    'expires_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _claimedByJobIdMeta = const VerificationMeta(
    'claimedByJobId',
  );
  @override
  late final GeneratedColumn<String> claimedByJobId = GeneratedColumn<String>(
    'claimed_by_job_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    sha256,
    mime,
    sizeBytes,
    relPath,
    createdAt,
    expiresAt,
    claimedByJobId,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'cover_stage';
  @override
  VerificationContext validateIntegrity(
    Insertable<CoverStageRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('sha256')) {
      context.handle(
        _sha256Meta,
        sha256.isAcceptableOrUnknown(data['sha256']!, _sha256Meta),
      );
    } else if (isInserting) {
      context.missing(_sha256Meta);
    }
    if (data.containsKey('mime')) {
      context.handle(
        _mimeMeta,
        mime.isAcceptableOrUnknown(data['mime']!, _mimeMeta),
      );
    } else if (isInserting) {
      context.missing(_mimeMeta);
    }
    if (data.containsKey('size_bytes')) {
      context.handle(
        _sizeBytesMeta,
        sizeBytes.isAcceptableOrUnknown(data['size_bytes']!, _sizeBytesMeta),
      );
    } else if (isInserting) {
      context.missing(_sizeBytesMeta);
    }
    if (data.containsKey('rel_path')) {
      context.handle(
        _relPathMeta,
        relPath.isAcceptableOrUnknown(data['rel_path']!, _relPathMeta),
      );
    } else if (isInserting) {
      context.missing(_relPathMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('expires_at')) {
      context.handle(
        _expiresAtMeta,
        expiresAt.isAcceptableOrUnknown(data['expires_at']!, _expiresAtMeta),
      );
    } else if (isInserting) {
      context.missing(_expiresAtMeta);
    }
    if (data.containsKey('claimed_by_job_id')) {
      context.handle(
        _claimedByJobIdMeta,
        claimedByJobId.isAcceptableOrUnknown(
          data['claimed_by_job_id']!,
          _claimedByJobIdMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CoverStageRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CoverStageRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      sha256: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sha256'],
      )!,
      mime: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mime'],
      )!,
      sizeBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}size_bytes'],
      )!,
      relPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}rel_path'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      expiresAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}expires_at'],
      )!,
      claimedByJobId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}claimed_by_job_id'],
      ),
    );
  }

  @override
  $CoverStagesTable createAlias(String alias) {
    return $CoverStagesTable(attachedDatabase, alias);
  }
}

class CoverStageRow extends DataClass implements Insertable<CoverStageRow> {
  final String id;
  final String sha256;
  final String mime;
  final int sizeBytes;
  final String relPath;
  final DateTime createdAt;
  final DateTime expiresAt;
  final String? claimedByJobId;
  const CoverStageRow({
    required this.id,
    required this.sha256,
    required this.mime,
    required this.sizeBytes,
    required this.relPath,
    required this.createdAt,
    required this.expiresAt,
    this.claimedByJobId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['sha256'] = Variable<String>(sha256);
    map['mime'] = Variable<String>(mime);
    map['size_bytes'] = Variable<int>(sizeBytes);
    map['rel_path'] = Variable<String>(relPath);
    map['created_at'] = Variable<DateTime>(createdAt);
    map['expires_at'] = Variable<DateTime>(expiresAt);
    if (!nullToAbsent || claimedByJobId != null) {
      map['claimed_by_job_id'] = Variable<String>(claimedByJobId);
    }
    return map;
  }

  CoverStagesCompanion toCompanion(bool nullToAbsent) {
    return CoverStagesCompanion(
      id: Value(id),
      sha256: Value(sha256),
      mime: Value(mime),
      sizeBytes: Value(sizeBytes),
      relPath: Value(relPath),
      createdAt: Value(createdAt),
      expiresAt: Value(expiresAt),
      claimedByJobId: claimedByJobId == null && nullToAbsent
          ? const Value.absent()
          : Value(claimedByJobId),
    );
  }

  factory CoverStageRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CoverStageRow(
      id: serializer.fromJson<String>(json['id']),
      sha256: serializer.fromJson<String>(json['sha256']),
      mime: serializer.fromJson<String>(json['mime']),
      sizeBytes: serializer.fromJson<int>(json['sizeBytes']),
      relPath: serializer.fromJson<String>(json['relPath']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      expiresAt: serializer.fromJson<DateTime>(json['expiresAt']),
      claimedByJobId: serializer.fromJson<String?>(json['claimedByJobId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'sha256': serializer.toJson<String>(sha256),
      'mime': serializer.toJson<String>(mime),
      'sizeBytes': serializer.toJson<int>(sizeBytes),
      'relPath': serializer.toJson<String>(relPath),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'expiresAt': serializer.toJson<DateTime>(expiresAt),
      'claimedByJobId': serializer.toJson<String?>(claimedByJobId),
    };
  }

  CoverStageRow copyWith({
    String? id,
    String? sha256,
    String? mime,
    int? sizeBytes,
    String? relPath,
    DateTime? createdAt,
    DateTime? expiresAt,
    Value<String?> claimedByJobId = const Value.absent(),
  }) => CoverStageRow(
    id: id ?? this.id,
    sha256: sha256 ?? this.sha256,
    mime: mime ?? this.mime,
    sizeBytes: sizeBytes ?? this.sizeBytes,
    relPath: relPath ?? this.relPath,
    createdAt: createdAt ?? this.createdAt,
    expiresAt: expiresAt ?? this.expiresAt,
    claimedByJobId: claimedByJobId.present
        ? claimedByJobId.value
        : this.claimedByJobId,
  );
  CoverStageRow copyWithCompanion(CoverStagesCompanion data) {
    return CoverStageRow(
      id: data.id.present ? data.id.value : this.id,
      sha256: data.sha256.present ? data.sha256.value : this.sha256,
      mime: data.mime.present ? data.mime.value : this.mime,
      sizeBytes: data.sizeBytes.present ? data.sizeBytes.value : this.sizeBytes,
      relPath: data.relPath.present ? data.relPath.value : this.relPath,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      expiresAt: data.expiresAt.present ? data.expiresAt.value : this.expiresAt,
      claimedByJobId: data.claimedByJobId.present
          ? data.claimedByJobId.value
          : this.claimedByJobId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CoverStageRow(')
          ..write('id: $id, ')
          ..write('sha256: $sha256, ')
          ..write('mime: $mime, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('relPath: $relPath, ')
          ..write('createdAt: $createdAt, ')
          ..write('expiresAt: $expiresAt, ')
          ..write('claimedByJobId: $claimedByJobId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    sha256,
    mime,
    sizeBytes,
    relPath,
    createdAt,
    expiresAt,
    claimedByJobId,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CoverStageRow &&
          other.id == this.id &&
          other.sha256 == this.sha256 &&
          other.mime == this.mime &&
          other.sizeBytes == this.sizeBytes &&
          other.relPath == this.relPath &&
          other.createdAt == this.createdAt &&
          other.expiresAt == this.expiresAt &&
          other.claimedByJobId == this.claimedByJobId);
}

class CoverStagesCompanion extends UpdateCompanion<CoverStageRow> {
  final Value<String> id;
  final Value<String> sha256;
  final Value<String> mime;
  final Value<int> sizeBytes;
  final Value<String> relPath;
  final Value<DateTime> createdAt;
  final Value<DateTime> expiresAt;
  final Value<String?> claimedByJobId;
  final Value<int> rowid;
  const CoverStagesCompanion({
    this.id = const Value.absent(),
    this.sha256 = const Value.absent(),
    this.mime = const Value.absent(),
    this.sizeBytes = const Value.absent(),
    this.relPath = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.expiresAt = const Value.absent(),
    this.claimedByJobId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CoverStagesCompanion.insert({
    required String id,
    required String sha256,
    required String mime,
    required int sizeBytes,
    required String relPath,
    required DateTime createdAt,
    required DateTime expiresAt,
    this.claimedByJobId = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       sha256 = Value(sha256),
       mime = Value(mime),
       sizeBytes = Value(sizeBytes),
       relPath = Value(relPath),
       createdAt = Value(createdAt),
       expiresAt = Value(expiresAt);
  static Insertable<CoverStageRow> custom({
    Expression<String>? id,
    Expression<String>? sha256,
    Expression<String>? mime,
    Expression<int>? sizeBytes,
    Expression<String>? relPath,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? expiresAt,
    Expression<String>? claimedByJobId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (sha256 != null) 'sha256': sha256,
      if (mime != null) 'mime': mime,
      if (sizeBytes != null) 'size_bytes': sizeBytes,
      if (relPath != null) 'rel_path': relPath,
      if (createdAt != null) 'created_at': createdAt,
      if (expiresAt != null) 'expires_at': expiresAt,
      if (claimedByJobId != null) 'claimed_by_job_id': claimedByJobId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CoverStagesCompanion copyWith({
    Value<String>? id,
    Value<String>? sha256,
    Value<String>? mime,
    Value<int>? sizeBytes,
    Value<String>? relPath,
    Value<DateTime>? createdAt,
    Value<DateTime>? expiresAt,
    Value<String?>? claimedByJobId,
    Value<int>? rowid,
  }) {
    return CoverStagesCompanion(
      id: id ?? this.id,
      sha256: sha256 ?? this.sha256,
      mime: mime ?? this.mime,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      relPath: relPath ?? this.relPath,
      createdAt: createdAt ?? this.createdAt,
      expiresAt: expiresAt ?? this.expiresAt,
      claimedByJobId: claimedByJobId ?? this.claimedByJobId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (sha256.present) {
      map['sha256'] = Variable<String>(sha256.value);
    }
    if (mime.present) {
      map['mime'] = Variable<String>(mime.value);
    }
    if (sizeBytes.present) {
      map['size_bytes'] = Variable<int>(sizeBytes.value);
    }
    if (relPath.present) {
      map['rel_path'] = Variable<String>(relPath.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (expiresAt.present) {
      map['expires_at'] = Variable<DateTime>(expiresAt.value);
    }
    if (claimedByJobId.present) {
      map['claimed_by_job_id'] = Variable<String>(claimedByJobId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CoverStagesCompanion(')
          ..write('id: $id, ')
          ..write('sha256: $sha256, ')
          ..write('mime: $mime, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('relPath: $relPath, ')
          ..write('createdAt: $createdAt, ')
          ..write('expiresAt: $expiresAt, ')
          ..write('claimedByJobId: $claimedByJobId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TagWriteJobsTable extends TagWriteJobs
    with TableInfo<$TagWriteJobsTable, TagWriteJobRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TagWriteJobsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _trackIdMeta = const VerificationMeta(
    'trackId',
  );
  @override
  late final GeneratedColumn<String> trackId = GeneratedColumn<String>(
    'track_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _requestIdMeta = const VerificationMeta(
    'requestId',
  );
  @override
  late final GeneratedColumn<String> requestId = GeneratedColumn<String>(
    'request_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _requestFingerprintMeta =
      const VerificationMeta('requestFingerprint');
  @override
  late final GeneratedColumn<String> requestFingerprint =
      GeneratedColumn<String>(
        'request_fingerprint',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _stateMeta = const VerificationMeta('state');
  @override
  late final GeneratedColumn<String> state = GeneratedColumn<String>(
    'state',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _baseVersionMeta = const VerificationMeta(
    'baseVersion',
  );
  @override
  late final GeneratedColumn<int> baseVersion = GeneratedColumn<int>(
    'base_version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _targetVersionMeta = const VerificationMeta(
    'targetVersion',
  );
  @override
  late final GeneratedColumn<int> targetVersion = GeneratedColumn<int>(
    'target_version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fieldsJsonMeta = const VerificationMeta(
    'fieldsJson',
  );
  @override
  late final GeneratedColumn<String> fieldsJson = GeneratedColumn<String>(
    'fields_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _coverActionMeta = const VerificationMeta(
    'coverAction',
  );
  @override
  late final GeneratedColumn<String> coverAction = GeneratedColumn<String>(
    'cover_action',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _coverStageIdMeta = const VerificationMeta(
    'coverStageId',
  );
  @override
  late final GeneratedColumn<String> coverStageId = GeneratedColumn<String>(
    'cover_stage_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _coverSha256Meta = const VerificationMeta(
    'coverSha256',
  );
  @override
  late final GeneratedColumn<String> coverSha256 = GeneratedColumn<String>(
    'cover_sha256',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _rootIdMeta = const VerificationMeta('rootId');
  @override
  late final GeneratedColumn<String> rootId = GeneratedColumn<String>(
    'root_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _relativePathMeta = const VerificationMeta(
    'relativePath',
  );
  @override
  late final GeneratedColumn<String> relativePath = GeneratedColumn<String>(
    'relative_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _tempNameMeta = const VerificationMeta(
    'tempName',
  );
  @override
  late final GeneratedColumn<String> tempName = GeneratedColumn<String>(
    'temp_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _backupNameMeta = const VerificationMeta(
    'backupName',
  );
  @override
  late final GeneratedColumn<String> backupName = GeneratedColumn<String>(
    'backup_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originalSha256Meta = const VerificationMeta(
    'originalSha256',
  );
  @override
  late final GeneratedColumn<String> originalSha256 = GeneratedColumn<String>(
    'original_sha256',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _writtenSha256Meta = const VerificationMeta(
    'writtenSha256',
  );
  @override
  late final GeneratedColumn<String> writtenSha256 = GeneratedColumn<String>(
    'written_sha256',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _originalVolumeSerialHexMeta =
      const VerificationMeta('originalVolumeSerialHex');
  @override
  late final GeneratedColumn<String> originalVolumeSerialHex =
      GeneratedColumn<String>(
        'original_volume_serial_hex',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _originalFileIdHexMeta = const VerificationMeta(
    'originalFileIdHex',
  );
  @override
  late final GeneratedColumn<String> originalFileIdHex =
      GeneratedColumn<String>(
        'original_file_id_hex',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _finalVolumeSerialHexMeta =
      const VerificationMeta('finalVolumeSerialHex');
  @override
  late final GeneratedColumn<String> finalVolumeSerialHex =
      GeneratedColumn<String>(
        'final_volume_serial_hex',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _finalFileIdHexMeta = const VerificationMeta(
    'finalFileIdHex',
  );
  @override
  late final GeneratedColumn<String> finalFileIdHex = GeneratedColumn<String>(
    'final_file_id_hex',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _errorCodeMeta = const VerificationMeta(
    'errorCode',
  );
  @override
  late final GeneratedColumn<String> errorCode = GeneratedColumn<String>(
    'error_code',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _errorMessageMeta = const VerificationMeta(
    'errorMessage',
  );
  @override
  late final GeneratedColumn<String> errorMessage = GeneratedColumn<String>(
    'error_message',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _recoveredMeta = const VerificationMeta(
    'recovered',
  );
  @override
  late final GeneratedColumn<int> recovered = GeneratedColumn<int>(
    'recovered',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _terminalAtMeta = const VerificationMeta(
    'terminalAt',
  );
  @override
  late final GeneratedColumn<DateTime> terminalAt = GeneratedColumn<DateTime>(
    'terminal_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    trackId,
    requestId,
    requestFingerprint,
    state,
    baseVersion,
    targetVersion,
    fieldsJson,
    coverAction,
    coverStageId,
    coverSha256,
    rootId,
    relativePath,
    tempName,
    backupName,
    originalSha256,
    writtenSha256,
    originalVolumeSerialHex,
    originalFileIdHex,
    finalVolumeSerialHex,
    finalFileIdHex,
    errorCode,
    errorMessage,
    recovered,
    createdAt,
    updatedAt,
    terminalAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'tag_write_jobs';
  @override
  VerificationContext validateIntegrity(
    Insertable<TagWriteJobRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('track_id')) {
      context.handle(
        _trackIdMeta,
        trackId.isAcceptableOrUnknown(data['track_id']!, _trackIdMeta),
      );
    } else if (isInserting) {
      context.missing(_trackIdMeta);
    }
    if (data.containsKey('request_id')) {
      context.handle(
        _requestIdMeta,
        requestId.isAcceptableOrUnknown(data['request_id']!, _requestIdMeta),
      );
    } else if (isInserting) {
      context.missing(_requestIdMeta);
    }
    if (data.containsKey('request_fingerprint')) {
      context.handle(
        _requestFingerprintMeta,
        requestFingerprint.isAcceptableOrUnknown(
          data['request_fingerprint']!,
          _requestFingerprintMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_requestFingerprintMeta);
    }
    if (data.containsKey('state')) {
      context.handle(
        _stateMeta,
        state.isAcceptableOrUnknown(data['state']!, _stateMeta),
      );
    } else if (isInserting) {
      context.missing(_stateMeta);
    }
    if (data.containsKey('base_version')) {
      context.handle(
        _baseVersionMeta,
        baseVersion.isAcceptableOrUnknown(
          data['base_version']!,
          _baseVersionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_baseVersionMeta);
    }
    if (data.containsKey('target_version')) {
      context.handle(
        _targetVersionMeta,
        targetVersion.isAcceptableOrUnknown(
          data['target_version']!,
          _targetVersionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_targetVersionMeta);
    }
    if (data.containsKey('fields_json')) {
      context.handle(
        _fieldsJsonMeta,
        fieldsJson.isAcceptableOrUnknown(data['fields_json']!, _fieldsJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_fieldsJsonMeta);
    }
    if (data.containsKey('cover_action')) {
      context.handle(
        _coverActionMeta,
        coverAction.isAcceptableOrUnknown(
          data['cover_action']!,
          _coverActionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_coverActionMeta);
    }
    if (data.containsKey('cover_stage_id')) {
      context.handle(
        _coverStageIdMeta,
        coverStageId.isAcceptableOrUnknown(
          data['cover_stage_id']!,
          _coverStageIdMeta,
        ),
      );
    }
    if (data.containsKey('cover_sha256')) {
      context.handle(
        _coverSha256Meta,
        coverSha256.isAcceptableOrUnknown(
          data['cover_sha256']!,
          _coverSha256Meta,
        ),
      );
    }
    if (data.containsKey('root_id')) {
      context.handle(
        _rootIdMeta,
        rootId.isAcceptableOrUnknown(data['root_id']!, _rootIdMeta),
      );
    } else if (isInserting) {
      context.missing(_rootIdMeta);
    }
    if (data.containsKey('relative_path')) {
      context.handle(
        _relativePathMeta,
        relativePath.isAcceptableOrUnknown(
          data['relative_path']!,
          _relativePathMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_relativePathMeta);
    }
    if (data.containsKey('temp_name')) {
      context.handle(
        _tempNameMeta,
        tempName.isAcceptableOrUnknown(data['temp_name']!, _tempNameMeta),
      );
    } else if (isInserting) {
      context.missing(_tempNameMeta);
    }
    if (data.containsKey('backup_name')) {
      context.handle(
        _backupNameMeta,
        backupName.isAcceptableOrUnknown(data['backup_name']!, _backupNameMeta),
      );
    } else if (isInserting) {
      context.missing(_backupNameMeta);
    }
    if (data.containsKey('original_sha256')) {
      context.handle(
        _originalSha256Meta,
        originalSha256.isAcceptableOrUnknown(
          data['original_sha256']!,
          _originalSha256Meta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originalSha256Meta);
    }
    if (data.containsKey('written_sha256')) {
      context.handle(
        _writtenSha256Meta,
        writtenSha256.isAcceptableOrUnknown(
          data['written_sha256']!,
          _writtenSha256Meta,
        ),
      );
    }
    if (data.containsKey('original_volume_serial_hex')) {
      context.handle(
        _originalVolumeSerialHexMeta,
        originalVolumeSerialHex.isAcceptableOrUnknown(
          data['original_volume_serial_hex']!,
          _originalVolumeSerialHexMeta,
        ),
      );
    }
    if (data.containsKey('original_file_id_hex')) {
      context.handle(
        _originalFileIdHexMeta,
        originalFileIdHex.isAcceptableOrUnknown(
          data['original_file_id_hex']!,
          _originalFileIdHexMeta,
        ),
      );
    }
    if (data.containsKey('final_volume_serial_hex')) {
      context.handle(
        _finalVolumeSerialHexMeta,
        finalVolumeSerialHex.isAcceptableOrUnknown(
          data['final_volume_serial_hex']!,
          _finalVolumeSerialHexMeta,
        ),
      );
    }
    if (data.containsKey('final_file_id_hex')) {
      context.handle(
        _finalFileIdHexMeta,
        finalFileIdHex.isAcceptableOrUnknown(
          data['final_file_id_hex']!,
          _finalFileIdHexMeta,
        ),
      );
    }
    if (data.containsKey('error_code')) {
      context.handle(
        _errorCodeMeta,
        errorCode.isAcceptableOrUnknown(data['error_code']!, _errorCodeMeta),
      );
    }
    if (data.containsKey('error_message')) {
      context.handle(
        _errorMessageMeta,
        errorMessage.isAcceptableOrUnknown(
          data['error_message']!,
          _errorMessageMeta,
        ),
      );
    }
    if (data.containsKey('recovered')) {
      context.handle(
        _recoveredMeta,
        recovered.isAcceptableOrUnknown(data['recovered']!, _recoveredMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('terminal_at')) {
      context.handle(
        _terminalAtMeta,
        terminalAt.isAcceptableOrUnknown(data['terminal_at']!, _terminalAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {requestId},
  ];
  @override
  TagWriteJobRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TagWriteJobRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      trackId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}track_id'],
      )!,
      requestId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}request_id'],
      )!,
      requestFingerprint: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}request_fingerprint'],
      )!,
      state: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}state'],
      )!,
      baseVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}base_version'],
      )!,
      targetVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}target_version'],
      )!,
      fieldsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}fields_json'],
      )!,
      coverAction: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_action'],
      )!,
      coverStageId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_stage_id'],
      ),
      coverSha256: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_sha256'],
      ),
      rootId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}root_id'],
      )!,
      relativePath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}relative_path'],
      )!,
      tempName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}temp_name'],
      )!,
      backupName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}backup_name'],
      )!,
      originalSha256: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}original_sha256'],
      )!,
      writtenSha256: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}written_sha256'],
      ),
      originalVolumeSerialHex: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}original_volume_serial_hex'],
      ),
      originalFileIdHex: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}original_file_id_hex'],
      ),
      finalVolumeSerialHex: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}final_volume_serial_hex'],
      ),
      finalFileIdHex: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}final_file_id_hex'],
      ),
      errorCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error_code'],
      ),
      errorMessage: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error_message'],
      ),
      recovered: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}recovered'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      terminalAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}terminal_at'],
      ),
    );
  }

  @override
  $TagWriteJobsTable createAlias(String alias) {
    return $TagWriteJobsTable(attachedDatabase, alias);
  }
}

class TagWriteJobRow extends DataClass implements Insertable<TagWriteJobRow> {
  final String id;
  final String trackId;
  final String requestId;
  final String requestFingerprint;
  final String state;
  final int baseVersion;
  final int targetVersion;
  final String fieldsJson;
  final String coverAction;
  final String? coverStageId;
  final String? coverSha256;
  final String rootId;
  final String relativePath;
  final String tempName;
  final String backupName;
  final String originalSha256;
  final String? writtenSha256;
  final String? originalVolumeSerialHex;
  final String? originalFileIdHex;
  final String? finalVolumeSerialHex;
  final String? finalFileIdHex;
  final String? errorCode;
  final String? errorMessage;
  final int recovered;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? terminalAt;
  const TagWriteJobRow({
    required this.id,
    required this.trackId,
    required this.requestId,
    required this.requestFingerprint,
    required this.state,
    required this.baseVersion,
    required this.targetVersion,
    required this.fieldsJson,
    required this.coverAction,
    this.coverStageId,
    this.coverSha256,
    required this.rootId,
    required this.relativePath,
    required this.tempName,
    required this.backupName,
    required this.originalSha256,
    this.writtenSha256,
    this.originalVolumeSerialHex,
    this.originalFileIdHex,
    this.finalVolumeSerialHex,
    this.finalFileIdHex,
    this.errorCode,
    this.errorMessage,
    required this.recovered,
    required this.createdAt,
    required this.updatedAt,
    this.terminalAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['track_id'] = Variable<String>(trackId);
    map['request_id'] = Variable<String>(requestId);
    map['request_fingerprint'] = Variable<String>(requestFingerprint);
    map['state'] = Variable<String>(state);
    map['base_version'] = Variable<int>(baseVersion);
    map['target_version'] = Variable<int>(targetVersion);
    map['fields_json'] = Variable<String>(fieldsJson);
    map['cover_action'] = Variable<String>(coverAction);
    if (!nullToAbsent || coverStageId != null) {
      map['cover_stage_id'] = Variable<String>(coverStageId);
    }
    if (!nullToAbsent || coverSha256 != null) {
      map['cover_sha256'] = Variable<String>(coverSha256);
    }
    map['root_id'] = Variable<String>(rootId);
    map['relative_path'] = Variable<String>(relativePath);
    map['temp_name'] = Variable<String>(tempName);
    map['backup_name'] = Variable<String>(backupName);
    map['original_sha256'] = Variable<String>(originalSha256);
    if (!nullToAbsent || writtenSha256 != null) {
      map['written_sha256'] = Variable<String>(writtenSha256);
    }
    if (!nullToAbsent || originalVolumeSerialHex != null) {
      map['original_volume_serial_hex'] = Variable<String>(
        originalVolumeSerialHex,
      );
    }
    if (!nullToAbsent || originalFileIdHex != null) {
      map['original_file_id_hex'] = Variable<String>(originalFileIdHex);
    }
    if (!nullToAbsent || finalVolumeSerialHex != null) {
      map['final_volume_serial_hex'] = Variable<String>(finalVolumeSerialHex);
    }
    if (!nullToAbsent || finalFileIdHex != null) {
      map['final_file_id_hex'] = Variable<String>(finalFileIdHex);
    }
    if (!nullToAbsent || errorCode != null) {
      map['error_code'] = Variable<String>(errorCode);
    }
    if (!nullToAbsent || errorMessage != null) {
      map['error_message'] = Variable<String>(errorMessage);
    }
    map['recovered'] = Variable<int>(recovered);
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    if (!nullToAbsent || terminalAt != null) {
      map['terminal_at'] = Variable<DateTime>(terminalAt);
    }
    return map;
  }

  TagWriteJobsCompanion toCompanion(bool nullToAbsent) {
    return TagWriteJobsCompanion(
      id: Value(id),
      trackId: Value(trackId),
      requestId: Value(requestId),
      requestFingerprint: Value(requestFingerprint),
      state: Value(state),
      baseVersion: Value(baseVersion),
      targetVersion: Value(targetVersion),
      fieldsJson: Value(fieldsJson),
      coverAction: Value(coverAction),
      coverStageId: coverStageId == null && nullToAbsent
          ? const Value.absent()
          : Value(coverStageId),
      coverSha256: coverSha256 == null && nullToAbsent
          ? const Value.absent()
          : Value(coverSha256),
      rootId: Value(rootId),
      relativePath: Value(relativePath),
      tempName: Value(tempName),
      backupName: Value(backupName),
      originalSha256: Value(originalSha256),
      writtenSha256: writtenSha256 == null && nullToAbsent
          ? const Value.absent()
          : Value(writtenSha256),
      originalVolumeSerialHex: originalVolumeSerialHex == null && nullToAbsent
          ? const Value.absent()
          : Value(originalVolumeSerialHex),
      originalFileIdHex: originalFileIdHex == null && nullToAbsent
          ? const Value.absent()
          : Value(originalFileIdHex),
      finalVolumeSerialHex: finalVolumeSerialHex == null && nullToAbsent
          ? const Value.absent()
          : Value(finalVolumeSerialHex),
      finalFileIdHex: finalFileIdHex == null && nullToAbsent
          ? const Value.absent()
          : Value(finalFileIdHex),
      errorCode: errorCode == null && nullToAbsent
          ? const Value.absent()
          : Value(errorCode),
      errorMessage: errorMessage == null && nullToAbsent
          ? const Value.absent()
          : Value(errorMessage),
      recovered: Value(recovered),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      terminalAt: terminalAt == null && nullToAbsent
          ? const Value.absent()
          : Value(terminalAt),
    );
  }

  factory TagWriteJobRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TagWriteJobRow(
      id: serializer.fromJson<String>(json['id']),
      trackId: serializer.fromJson<String>(json['trackId']),
      requestId: serializer.fromJson<String>(json['requestId']),
      requestFingerprint: serializer.fromJson<String>(
        json['requestFingerprint'],
      ),
      state: serializer.fromJson<String>(json['state']),
      baseVersion: serializer.fromJson<int>(json['baseVersion']),
      targetVersion: serializer.fromJson<int>(json['targetVersion']),
      fieldsJson: serializer.fromJson<String>(json['fieldsJson']),
      coverAction: serializer.fromJson<String>(json['coverAction']),
      coverStageId: serializer.fromJson<String?>(json['coverStageId']),
      coverSha256: serializer.fromJson<String?>(json['coverSha256']),
      rootId: serializer.fromJson<String>(json['rootId']),
      relativePath: serializer.fromJson<String>(json['relativePath']),
      tempName: serializer.fromJson<String>(json['tempName']),
      backupName: serializer.fromJson<String>(json['backupName']),
      originalSha256: serializer.fromJson<String>(json['originalSha256']),
      writtenSha256: serializer.fromJson<String?>(json['writtenSha256']),
      originalVolumeSerialHex: serializer.fromJson<String?>(
        json['originalVolumeSerialHex'],
      ),
      originalFileIdHex: serializer.fromJson<String?>(
        json['originalFileIdHex'],
      ),
      finalVolumeSerialHex: serializer.fromJson<String?>(
        json['finalVolumeSerialHex'],
      ),
      finalFileIdHex: serializer.fromJson<String?>(json['finalFileIdHex']),
      errorCode: serializer.fromJson<String?>(json['errorCode']),
      errorMessage: serializer.fromJson<String?>(json['errorMessage']),
      recovered: serializer.fromJson<int>(json['recovered']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      terminalAt: serializer.fromJson<DateTime?>(json['terminalAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'trackId': serializer.toJson<String>(trackId),
      'requestId': serializer.toJson<String>(requestId),
      'requestFingerprint': serializer.toJson<String>(requestFingerprint),
      'state': serializer.toJson<String>(state),
      'baseVersion': serializer.toJson<int>(baseVersion),
      'targetVersion': serializer.toJson<int>(targetVersion),
      'fieldsJson': serializer.toJson<String>(fieldsJson),
      'coverAction': serializer.toJson<String>(coverAction),
      'coverStageId': serializer.toJson<String?>(coverStageId),
      'coverSha256': serializer.toJson<String?>(coverSha256),
      'rootId': serializer.toJson<String>(rootId),
      'relativePath': serializer.toJson<String>(relativePath),
      'tempName': serializer.toJson<String>(tempName),
      'backupName': serializer.toJson<String>(backupName),
      'originalSha256': serializer.toJson<String>(originalSha256),
      'writtenSha256': serializer.toJson<String?>(writtenSha256),
      'originalVolumeSerialHex': serializer.toJson<String?>(
        originalVolumeSerialHex,
      ),
      'originalFileIdHex': serializer.toJson<String?>(originalFileIdHex),
      'finalVolumeSerialHex': serializer.toJson<String?>(finalVolumeSerialHex),
      'finalFileIdHex': serializer.toJson<String?>(finalFileIdHex),
      'errorCode': serializer.toJson<String?>(errorCode),
      'errorMessage': serializer.toJson<String?>(errorMessage),
      'recovered': serializer.toJson<int>(recovered),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'terminalAt': serializer.toJson<DateTime?>(terminalAt),
    };
  }

  TagWriteJobRow copyWith({
    String? id,
    String? trackId,
    String? requestId,
    String? requestFingerprint,
    String? state,
    int? baseVersion,
    int? targetVersion,
    String? fieldsJson,
    String? coverAction,
    Value<String?> coverStageId = const Value.absent(),
    Value<String?> coverSha256 = const Value.absent(),
    String? rootId,
    String? relativePath,
    String? tempName,
    String? backupName,
    String? originalSha256,
    Value<String?> writtenSha256 = const Value.absent(),
    Value<String?> originalVolumeSerialHex = const Value.absent(),
    Value<String?> originalFileIdHex = const Value.absent(),
    Value<String?> finalVolumeSerialHex = const Value.absent(),
    Value<String?> finalFileIdHex = const Value.absent(),
    Value<String?> errorCode = const Value.absent(),
    Value<String?> errorMessage = const Value.absent(),
    int? recovered,
    DateTime? createdAt,
    DateTime? updatedAt,
    Value<DateTime?> terminalAt = const Value.absent(),
  }) => TagWriteJobRow(
    id: id ?? this.id,
    trackId: trackId ?? this.trackId,
    requestId: requestId ?? this.requestId,
    requestFingerprint: requestFingerprint ?? this.requestFingerprint,
    state: state ?? this.state,
    baseVersion: baseVersion ?? this.baseVersion,
    targetVersion: targetVersion ?? this.targetVersion,
    fieldsJson: fieldsJson ?? this.fieldsJson,
    coverAction: coverAction ?? this.coverAction,
    coverStageId: coverStageId.present ? coverStageId.value : this.coverStageId,
    coverSha256: coverSha256.present ? coverSha256.value : this.coverSha256,
    rootId: rootId ?? this.rootId,
    relativePath: relativePath ?? this.relativePath,
    tempName: tempName ?? this.tempName,
    backupName: backupName ?? this.backupName,
    originalSha256: originalSha256 ?? this.originalSha256,
    writtenSha256: writtenSha256.present
        ? writtenSha256.value
        : this.writtenSha256,
    originalVolumeSerialHex: originalVolumeSerialHex.present
        ? originalVolumeSerialHex.value
        : this.originalVolumeSerialHex,
    originalFileIdHex: originalFileIdHex.present
        ? originalFileIdHex.value
        : this.originalFileIdHex,
    finalVolumeSerialHex: finalVolumeSerialHex.present
        ? finalVolumeSerialHex.value
        : this.finalVolumeSerialHex,
    finalFileIdHex: finalFileIdHex.present
        ? finalFileIdHex.value
        : this.finalFileIdHex,
    errorCode: errorCode.present ? errorCode.value : this.errorCode,
    errorMessage: errorMessage.present ? errorMessage.value : this.errorMessage,
    recovered: recovered ?? this.recovered,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    terminalAt: terminalAt.present ? terminalAt.value : this.terminalAt,
  );
  TagWriteJobRow copyWithCompanion(TagWriteJobsCompanion data) {
    return TagWriteJobRow(
      id: data.id.present ? data.id.value : this.id,
      trackId: data.trackId.present ? data.trackId.value : this.trackId,
      requestId: data.requestId.present ? data.requestId.value : this.requestId,
      requestFingerprint: data.requestFingerprint.present
          ? data.requestFingerprint.value
          : this.requestFingerprint,
      state: data.state.present ? data.state.value : this.state,
      baseVersion: data.baseVersion.present
          ? data.baseVersion.value
          : this.baseVersion,
      targetVersion: data.targetVersion.present
          ? data.targetVersion.value
          : this.targetVersion,
      fieldsJson: data.fieldsJson.present
          ? data.fieldsJson.value
          : this.fieldsJson,
      coverAction: data.coverAction.present
          ? data.coverAction.value
          : this.coverAction,
      coverStageId: data.coverStageId.present
          ? data.coverStageId.value
          : this.coverStageId,
      coverSha256: data.coverSha256.present
          ? data.coverSha256.value
          : this.coverSha256,
      rootId: data.rootId.present ? data.rootId.value : this.rootId,
      relativePath: data.relativePath.present
          ? data.relativePath.value
          : this.relativePath,
      tempName: data.tempName.present ? data.tempName.value : this.tempName,
      backupName: data.backupName.present
          ? data.backupName.value
          : this.backupName,
      originalSha256: data.originalSha256.present
          ? data.originalSha256.value
          : this.originalSha256,
      writtenSha256: data.writtenSha256.present
          ? data.writtenSha256.value
          : this.writtenSha256,
      originalVolumeSerialHex: data.originalVolumeSerialHex.present
          ? data.originalVolumeSerialHex.value
          : this.originalVolumeSerialHex,
      originalFileIdHex: data.originalFileIdHex.present
          ? data.originalFileIdHex.value
          : this.originalFileIdHex,
      finalVolumeSerialHex: data.finalVolumeSerialHex.present
          ? data.finalVolumeSerialHex.value
          : this.finalVolumeSerialHex,
      finalFileIdHex: data.finalFileIdHex.present
          ? data.finalFileIdHex.value
          : this.finalFileIdHex,
      errorCode: data.errorCode.present ? data.errorCode.value : this.errorCode,
      errorMessage: data.errorMessage.present
          ? data.errorMessage.value
          : this.errorMessage,
      recovered: data.recovered.present ? data.recovered.value : this.recovered,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      terminalAt: data.terminalAt.present
          ? data.terminalAt.value
          : this.terminalAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TagWriteJobRow(')
          ..write('id: $id, ')
          ..write('trackId: $trackId, ')
          ..write('requestId: $requestId, ')
          ..write('requestFingerprint: $requestFingerprint, ')
          ..write('state: $state, ')
          ..write('baseVersion: $baseVersion, ')
          ..write('targetVersion: $targetVersion, ')
          ..write('fieldsJson: $fieldsJson, ')
          ..write('coverAction: $coverAction, ')
          ..write('coverStageId: $coverStageId, ')
          ..write('coverSha256: $coverSha256, ')
          ..write('rootId: $rootId, ')
          ..write('relativePath: $relativePath, ')
          ..write('tempName: $tempName, ')
          ..write('backupName: $backupName, ')
          ..write('originalSha256: $originalSha256, ')
          ..write('writtenSha256: $writtenSha256, ')
          ..write('originalVolumeSerialHex: $originalVolumeSerialHex, ')
          ..write('originalFileIdHex: $originalFileIdHex, ')
          ..write('finalVolumeSerialHex: $finalVolumeSerialHex, ')
          ..write('finalFileIdHex: $finalFileIdHex, ')
          ..write('errorCode: $errorCode, ')
          ..write('errorMessage: $errorMessage, ')
          ..write('recovered: $recovered, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('terminalAt: $terminalAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    trackId,
    requestId,
    requestFingerprint,
    state,
    baseVersion,
    targetVersion,
    fieldsJson,
    coverAction,
    coverStageId,
    coverSha256,
    rootId,
    relativePath,
    tempName,
    backupName,
    originalSha256,
    writtenSha256,
    originalVolumeSerialHex,
    originalFileIdHex,
    finalVolumeSerialHex,
    finalFileIdHex,
    errorCode,
    errorMessage,
    recovered,
    createdAt,
    updatedAt,
    terminalAt,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TagWriteJobRow &&
          other.id == this.id &&
          other.trackId == this.trackId &&
          other.requestId == this.requestId &&
          other.requestFingerprint == this.requestFingerprint &&
          other.state == this.state &&
          other.baseVersion == this.baseVersion &&
          other.targetVersion == this.targetVersion &&
          other.fieldsJson == this.fieldsJson &&
          other.coverAction == this.coverAction &&
          other.coverStageId == this.coverStageId &&
          other.coverSha256 == this.coverSha256 &&
          other.rootId == this.rootId &&
          other.relativePath == this.relativePath &&
          other.tempName == this.tempName &&
          other.backupName == this.backupName &&
          other.originalSha256 == this.originalSha256 &&
          other.writtenSha256 == this.writtenSha256 &&
          other.originalVolumeSerialHex == this.originalVolumeSerialHex &&
          other.originalFileIdHex == this.originalFileIdHex &&
          other.finalVolumeSerialHex == this.finalVolumeSerialHex &&
          other.finalFileIdHex == this.finalFileIdHex &&
          other.errorCode == this.errorCode &&
          other.errorMessage == this.errorMessage &&
          other.recovered == this.recovered &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.terminalAt == this.terminalAt);
}

class TagWriteJobsCompanion extends UpdateCompanion<TagWriteJobRow> {
  final Value<String> id;
  final Value<String> trackId;
  final Value<String> requestId;
  final Value<String> requestFingerprint;
  final Value<String> state;
  final Value<int> baseVersion;
  final Value<int> targetVersion;
  final Value<String> fieldsJson;
  final Value<String> coverAction;
  final Value<String?> coverStageId;
  final Value<String?> coverSha256;
  final Value<String> rootId;
  final Value<String> relativePath;
  final Value<String> tempName;
  final Value<String> backupName;
  final Value<String> originalSha256;
  final Value<String?> writtenSha256;
  final Value<String?> originalVolumeSerialHex;
  final Value<String?> originalFileIdHex;
  final Value<String?> finalVolumeSerialHex;
  final Value<String?> finalFileIdHex;
  final Value<String?> errorCode;
  final Value<String?> errorMessage;
  final Value<int> recovered;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  final Value<DateTime?> terminalAt;
  final Value<int> rowid;
  const TagWriteJobsCompanion({
    this.id = const Value.absent(),
    this.trackId = const Value.absent(),
    this.requestId = const Value.absent(),
    this.requestFingerprint = const Value.absent(),
    this.state = const Value.absent(),
    this.baseVersion = const Value.absent(),
    this.targetVersion = const Value.absent(),
    this.fieldsJson = const Value.absent(),
    this.coverAction = const Value.absent(),
    this.coverStageId = const Value.absent(),
    this.coverSha256 = const Value.absent(),
    this.rootId = const Value.absent(),
    this.relativePath = const Value.absent(),
    this.tempName = const Value.absent(),
    this.backupName = const Value.absent(),
    this.originalSha256 = const Value.absent(),
    this.writtenSha256 = const Value.absent(),
    this.originalVolumeSerialHex = const Value.absent(),
    this.originalFileIdHex = const Value.absent(),
    this.finalVolumeSerialHex = const Value.absent(),
    this.finalFileIdHex = const Value.absent(),
    this.errorCode = const Value.absent(),
    this.errorMessage = const Value.absent(),
    this.recovered = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.terminalAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TagWriteJobsCompanion.insert({
    required String id,
    required String trackId,
    required String requestId,
    required String requestFingerprint,
    required String state,
    required int baseVersion,
    required int targetVersion,
    required String fieldsJson,
    required String coverAction,
    this.coverStageId = const Value.absent(),
    this.coverSha256 = const Value.absent(),
    required String rootId,
    required String relativePath,
    required String tempName,
    required String backupName,
    required String originalSha256,
    this.writtenSha256 = const Value.absent(),
    this.originalVolumeSerialHex = const Value.absent(),
    this.originalFileIdHex = const Value.absent(),
    this.finalVolumeSerialHex = const Value.absent(),
    this.finalFileIdHex = const Value.absent(),
    this.errorCode = const Value.absent(),
    this.errorMessage = const Value.absent(),
    this.recovered = const Value.absent(),
    required DateTime createdAt,
    required DateTime updatedAt,
    this.terminalAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       trackId = Value(trackId),
       requestId = Value(requestId),
       requestFingerprint = Value(requestFingerprint),
       state = Value(state),
       baseVersion = Value(baseVersion),
       targetVersion = Value(targetVersion),
       fieldsJson = Value(fieldsJson),
       coverAction = Value(coverAction),
       rootId = Value(rootId),
       relativePath = Value(relativePath),
       tempName = Value(tempName),
       backupName = Value(backupName),
       originalSha256 = Value(originalSha256),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<TagWriteJobRow> custom({
    Expression<String>? id,
    Expression<String>? trackId,
    Expression<String>? requestId,
    Expression<String>? requestFingerprint,
    Expression<String>? state,
    Expression<int>? baseVersion,
    Expression<int>? targetVersion,
    Expression<String>? fieldsJson,
    Expression<String>? coverAction,
    Expression<String>? coverStageId,
    Expression<String>? coverSha256,
    Expression<String>? rootId,
    Expression<String>? relativePath,
    Expression<String>? tempName,
    Expression<String>? backupName,
    Expression<String>? originalSha256,
    Expression<String>? writtenSha256,
    Expression<String>? originalVolumeSerialHex,
    Expression<String>? originalFileIdHex,
    Expression<String>? finalVolumeSerialHex,
    Expression<String>? finalFileIdHex,
    Expression<String>? errorCode,
    Expression<String>? errorMessage,
    Expression<int>? recovered,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
    Expression<DateTime>? terminalAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (trackId != null) 'track_id': trackId,
      if (requestId != null) 'request_id': requestId,
      if (requestFingerprint != null) 'request_fingerprint': requestFingerprint,
      if (state != null) 'state': state,
      if (baseVersion != null) 'base_version': baseVersion,
      if (targetVersion != null) 'target_version': targetVersion,
      if (fieldsJson != null) 'fields_json': fieldsJson,
      if (coverAction != null) 'cover_action': coverAction,
      if (coverStageId != null) 'cover_stage_id': coverStageId,
      if (coverSha256 != null) 'cover_sha256': coverSha256,
      if (rootId != null) 'root_id': rootId,
      if (relativePath != null) 'relative_path': relativePath,
      if (tempName != null) 'temp_name': tempName,
      if (backupName != null) 'backup_name': backupName,
      if (originalSha256 != null) 'original_sha256': originalSha256,
      if (writtenSha256 != null) 'written_sha256': writtenSha256,
      if (originalVolumeSerialHex != null)
        'original_volume_serial_hex': originalVolumeSerialHex,
      if (originalFileIdHex != null) 'original_file_id_hex': originalFileIdHex,
      if (finalVolumeSerialHex != null)
        'final_volume_serial_hex': finalVolumeSerialHex,
      if (finalFileIdHex != null) 'final_file_id_hex': finalFileIdHex,
      if (errorCode != null) 'error_code': errorCode,
      if (errorMessage != null) 'error_message': errorMessage,
      if (recovered != null) 'recovered': recovered,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (terminalAt != null) 'terminal_at': terminalAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TagWriteJobsCompanion copyWith({
    Value<String>? id,
    Value<String>? trackId,
    Value<String>? requestId,
    Value<String>? requestFingerprint,
    Value<String>? state,
    Value<int>? baseVersion,
    Value<int>? targetVersion,
    Value<String>? fieldsJson,
    Value<String>? coverAction,
    Value<String?>? coverStageId,
    Value<String?>? coverSha256,
    Value<String>? rootId,
    Value<String>? relativePath,
    Value<String>? tempName,
    Value<String>? backupName,
    Value<String>? originalSha256,
    Value<String?>? writtenSha256,
    Value<String?>? originalVolumeSerialHex,
    Value<String?>? originalFileIdHex,
    Value<String?>? finalVolumeSerialHex,
    Value<String?>? finalFileIdHex,
    Value<String?>? errorCode,
    Value<String?>? errorMessage,
    Value<int>? recovered,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
    Value<DateTime?>? terminalAt,
    Value<int>? rowid,
  }) {
    return TagWriteJobsCompanion(
      id: id ?? this.id,
      trackId: trackId ?? this.trackId,
      requestId: requestId ?? this.requestId,
      requestFingerprint: requestFingerprint ?? this.requestFingerprint,
      state: state ?? this.state,
      baseVersion: baseVersion ?? this.baseVersion,
      targetVersion: targetVersion ?? this.targetVersion,
      fieldsJson: fieldsJson ?? this.fieldsJson,
      coverAction: coverAction ?? this.coverAction,
      coverStageId: coverStageId ?? this.coverStageId,
      coverSha256: coverSha256 ?? this.coverSha256,
      rootId: rootId ?? this.rootId,
      relativePath: relativePath ?? this.relativePath,
      tempName: tempName ?? this.tempName,
      backupName: backupName ?? this.backupName,
      originalSha256: originalSha256 ?? this.originalSha256,
      writtenSha256: writtenSha256 ?? this.writtenSha256,
      originalVolumeSerialHex:
          originalVolumeSerialHex ?? this.originalVolumeSerialHex,
      originalFileIdHex: originalFileIdHex ?? this.originalFileIdHex,
      finalVolumeSerialHex: finalVolumeSerialHex ?? this.finalVolumeSerialHex,
      finalFileIdHex: finalFileIdHex ?? this.finalFileIdHex,
      errorCode: errorCode ?? this.errorCode,
      errorMessage: errorMessage ?? this.errorMessage,
      recovered: recovered ?? this.recovered,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      terminalAt: terminalAt ?? this.terminalAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (trackId.present) {
      map['track_id'] = Variable<String>(trackId.value);
    }
    if (requestId.present) {
      map['request_id'] = Variable<String>(requestId.value);
    }
    if (requestFingerprint.present) {
      map['request_fingerprint'] = Variable<String>(requestFingerprint.value);
    }
    if (state.present) {
      map['state'] = Variable<String>(state.value);
    }
    if (baseVersion.present) {
      map['base_version'] = Variable<int>(baseVersion.value);
    }
    if (targetVersion.present) {
      map['target_version'] = Variable<int>(targetVersion.value);
    }
    if (fieldsJson.present) {
      map['fields_json'] = Variable<String>(fieldsJson.value);
    }
    if (coverAction.present) {
      map['cover_action'] = Variable<String>(coverAction.value);
    }
    if (coverStageId.present) {
      map['cover_stage_id'] = Variable<String>(coverStageId.value);
    }
    if (coverSha256.present) {
      map['cover_sha256'] = Variable<String>(coverSha256.value);
    }
    if (rootId.present) {
      map['root_id'] = Variable<String>(rootId.value);
    }
    if (relativePath.present) {
      map['relative_path'] = Variable<String>(relativePath.value);
    }
    if (tempName.present) {
      map['temp_name'] = Variable<String>(tempName.value);
    }
    if (backupName.present) {
      map['backup_name'] = Variable<String>(backupName.value);
    }
    if (originalSha256.present) {
      map['original_sha256'] = Variable<String>(originalSha256.value);
    }
    if (writtenSha256.present) {
      map['written_sha256'] = Variable<String>(writtenSha256.value);
    }
    if (originalVolumeSerialHex.present) {
      map['original_volume_serial_hex'] = Variable<String>(
        originalVolumeSerialHex.value,
      );
    }
    if (originalFileIdHex.present) {
      map['original_file_id_hex'] = Variable<String>(originalFileIdHex.value);
    }
    if (finalVolumeSerialHex.present) {
      map['final_volume_serial_hex'] = Variable<String>(
        finalVolumeSerialHex.value,
      );
    }
    if (finalFileIdHex.present) {
      map['final_file_id_hex'] = Variable<String>(finalFileIdHex.value);
    }
    if (errorCode.present) {
      map['error_code'] = Variable<String>(errorCode.value);
    }
    if (errorMessage.present) {
      map['error_message'] = Variable<String>(errorMessage.value);
    }
    if (recovered.present) {
      map['recovered'] = Variable<int>(recovered.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (terminalAt.present) {
      map['terminal_at'] = Variable<DateTime>(terminalAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TagWriteJobsCompanion(')
          ..write('id: $id, ')
          ..write('trackId: $trackId, ')
          ..write('requestId: $requestId, ')
          ..write('requestFingerprint: $requestFingerprint, ')
          ..write('state: $state, ')
          ..write('baseVersion: $baseVersion, ')
          ..write('targetVersion: $targetVersion, ')
          ..write('fieldsJson: $fieldsJson, ')
          ..write('coverAction: $coverAction, ')
          ..write('coverStageId: $coverStageId, ')
          ..write('coverSha256: $coverSha256, ')
          ..write('rootId: $rootId, ')
          ..write('relativePath: $relativePath, ')
          ..write('tempName: $tempName, ')
          ..write('backupName: $backupName, ')
          ..write('originalSha256: $originalSha256, ')
          ..write('writtenSha256: $writtenSha256, ')
          ..write('originalVolumeSerialHex: $originalVolumeSerialHex, ')
          ..write('originalFileIdHex: $originalFileIdHex, ')
          ..write('finalVolumeSerialHex: $finalVolumeSerialHex, ')
          ..write('finalFileIdHex: $finalFileIdHex, ')
          ..write('errorCode: $errorCode, ')
          ..write('errorMessage: $errorMessage, ')
          ..write('recovered: $recovered, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('terminalAt: $terminalAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $LibraryRootsTable libraryRoots = $LibraryRootsTable(this);
  late final $TracksTable tracks = $TracksTable(this);
  late final $ScanRunsTable scanRuns = $ScanRunsTable(this);
  late final $LibraryStateTable libraryState = $LibraryStateTable(this);
  late final $PlaybackStatesTable playbackStates = $PlaybackStatesTable(this);
  late final $PlaylistsTable playlists = $PlaylistsTable(this);
  late final $PlaylistItemsTable playlistItems = $PlaylistItemsTable(this);
  late final $FavoriteTracksTable favoriteTracks = $FavoriteTracksTable(this);
  late final $RecentPlaysTable recentPlays = $RecentPlaysTable(this);
  late final $UploadSettingsTable uploadSettings = $UploadSettingsTable(this);
  late final $UploadTasksTable uploadTasks = $UploadTasksTable(this);
  late final $CoverStagesTable coverStages = $CoverStagesTable(this);
  late final $TagWriteJobsTable tagWriteJobs = $TagWriteJobsTable(this);
  late final Index idxTracksManualOrder = Index(
    'idx_tracks_manual_order',
    'CREATE INDEX idx_tracks_manual_order ON tracks (manual_rank, id)',
  );
  late final Index idxTracksSortTitle = Index(
    'idx_tracks_sort_title',
    'CREATE INDEX idx_tracks_sort_title ON tracks (sort_title, id)',
  );
  late final Index idxTracksSortArtist = Index(
    'idx_tracks_sort_artist',
    'CREATE INDEX idx_tracks_sort_artist ON tracks (sort_artist, id)',
  );
  late final Index idxTracksSortAlbum = Index(
    'idx_tracks_sort_album',
    'CREATE INDEX idx_tracks_sort_album ON tracks (sort_album, id)',
  );
  late final Index idxTracksYear = Index(
    'idx_tracks_year',
    'CREATE INDEX idx_tracks_year ON tracks (year, id)',
  );
  late final Index idxTracksDuration = Index(
    'idx_tracks_duration',
    'CREATE INDEX idx_tracks_duration ON tracks (duration_ms, id)',
  );
  late final Index idxTracksAdded = Index(
    'idx_tracks_added',
    'CREATE INDEX idx_tracks_added ON tracks (added_at, id)',
  );
  late final Index idxTracksSizeContent = Index(
    'idx_tracks_size_content',
    'CREATE INDEX idx_tracks_size_content ON tracks (file_size, content_sha256)',
  );
  late final Index idxUploadTasksStateExpires = Index(
    'idx_upload_tasks_state_expires',
    'CREATE INDEX idx_upload_tasks_state_expires ON upload_tasks (state, expires_at)',
  );
  late final Index idxCoverStageExpires = Index(
    'idx_cover_stage_expires',
    'CREATE INDEX idx_cover_stage_expires ON cover_stage (expires_at)',
  );
  late final Index idxTagJobsStateUpdated = Index(
    'idx_tag_jobs_state_updated',
    'CREATE INDEX idx_tag_jobs_state_updated ON tag_write_jobs (state, updated_at)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    libraryRoots,
    tracks,
    scanRuns,
    libraryState,
    playbackStates,
    playlists,
    playlistItems,
    favoriteTracks,
    recentPlays,
    uploadSettings,
    uploadTasks,
    coverStages,
    tagWriteJobs,
    idxTracksManualOrder,
    idxTracksSortTitle,
    idxTracksSortArtist,
    idxTracksSortAlbum,
    idxTracksYear,
    idxTracksDuration,
    idxTracksAdded,
    idxTracksSizeContent,
    idxUploadTasksStateExpires,
    idxCoverStageExpires,
    idxTagJobsStateUpdated,
  ];
}

typedef $$LibraryRootsTableCreateCompanionBuilder =
    LibraryRootsCompanion Function({
      required String id,
      required String path,
      Value<String> kind,
      required DateTime createdAt,
      Value<DateTime?> lastScanAt,
      Value<int> rowid,
    });
typedef $$LibraryRootsTableUpdateCompanionBuilder =
    LibraryRootsCompanion Function({
      Value<String> id,
      Value<String> path,
      Value<String> kind,
      Value<DateTime> createdAt,
      Value<DateTime?> lastScanAt,
      Value<int> rowid,
    });

class $$LibraryRootsTableFilterComposer
    extends Composer<_$AppDatabase, $LibraryRootsTable> {
  $$LibraryRootsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get path => $composableBuilder(
    column: $table.path,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastScanAt => $composableBuilder(
    column: $table.lastScanAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LibraryRootsTableOrderingComposer
    extends Composer<_$AppDatabase, $LibraryRootsTable> {
  $$LibraryRootsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get path => $composableBuilder(
    column: $table.path,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastScanAt => $composableBuilder(
    column: $table.lastScanAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LibraryRootsTableAnnotationComposer
    extends Composer<_$AppDatabase, $LibraryRootsTable> {
  $$LibraryRootsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get path =>
      $composableBuilder(column: $table.path, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get lastScanAt => $composableBuilder(
    column: $table.lastScanAt,
    builder: (column) => column,
  );
}

class $$LibraryRootsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LibraryRootsTable,
          LibraryRootRow,
          $$LibraryRootsTableFilterComposer,
          $$LibraryRootsTableOrderingComposer,
          $$LibraryRootsTableAnnotationComposer,
          $$LibraryRootsTableCreateCompanionBuilder,
          $$LibraryRootsTableUpdateCompanionBuilder,
          (
            LibraryRootRow,
            BaseReferences<_$AppDatabase, $LibraryRootsTable, LibraryRootRow>,
          ),
          LibraryRootRow,
          PrefetchHooks Function()
        > {
  $$LibraryRootsTableTableManager(_$AppDatabase db, $LibraryRootsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LibraryRootsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LibraryRootsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LibraryRootsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> path = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime?> lastScanAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LibraryRootsCompanion(
                id: id,
                path: path,
                kind: kind,
                createdAt: createdAt,
                lastScanAt: lastScanAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String path,
                Value<String> kind = const Value.absent(),
                required DateTime createdAt,
                Value<DateTime?> lastScanAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LibraryRootsCompanion.insert(
                id: id,
                path: path,
                kind: kind,
                createdAt: createdAt,
                lastScanAt: lastScanAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LibraryRootsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LibraryRootsTable,
      LibraryRootRow,
      $$LibraryRootsTableFilterComposer,
      $$LibraryRootsTableOrderingComposer,
      $$LibraryRootsTableAnnotationComposer,
      $$LibraryRootsTableCreateCompanionBuilder,
      $$LibraryRootsTableUpdateCompanionBuilder,
      (
        LibraryRootRow,
        BaseReferences<_$AppDatabase, $LibraryRootsTable, LibraryRootRow>,
      ),
      LibraryRootRow,
      PrefetchHooks Function()
    >;
typedef $$TracksTableCreateCompanionBuilder =
    TracksCompanion Function({
      required String id,
      required String rootId,
      required String relativePath,
      required String fileName,
      required int fileSize,
      required int fileMtimeNs,
      required String title,
      Value<String?> artist,
      Value<String?> album,
      Value<String?> albumArtist,
      Value<String?> genre,
      Value<int?> year,
      Value<int?> trackNumber,
      Value<int?> discNumber,
      Value<int?> durationMs,
      Value<int?> sampleRate,
      Value<int?> channels,
      Value<int?> bitDepth,
      Value<String?> coverRelPath,
      Value<String?> coverMime,
      Value<String?> coverSha256,
      Value<bool> isMissing,
      Value<DateTime?> missingAt,
      required DateTime addedAt,
      required DateTime updatedAt,
      required DateTime lastSeenAt,
      Value<int> manualRank,
      Value<String> sortTitle,
      Value<String> sortArtist,
      Value<String> sortAlbum,
      Value<String> searchText,
      Value<String?> contentSha256,
      Value<int> metadataVersion,
      Value<String?> volumeSerialHex,
      Value<String?> fileIdHex,
      Value<int> rowid,
    });
typedef $$TracksTableUpdateCompanionBuilder =
    TracksCompanion Function({
      Value<String> id,
      Value<String> rootId,
      Value<String> relativePath,
      Value<String> fileName,
      Value<int> fileSize,
      Value<int> fileMtimeNs,
      Value<String> title,
      Value<String?> artist,
      Value<String?> album,
      Value<String?> albumArtist,
      Value<String?> genre,
      Value<int?> year,
      Value<int?> trackNumber,
      Value<int?> discNumber,
      Value<int?> durationMs,
      Value<int?> sampleRate,
      Value<int?> channels,
      Value<int?> bitDepth,
      Value<String?> coverRelPath,
      Value<String?> coverMime,
      Value<String?> coverSha256,
      Value<bool> isMissing,
      Value<DateTime?> missingAt,
      Value<DateTime> addedAt,
      Value<DateTime> updatedAt,
      Value<DateTime> lastSeenAt,
      Value<int> manualRank,
      Value<String> sortTitle,
      Value<String> sortArtist,
      Value<String> sortAlbum,
      Value<String> searchText,
      Value<String?> contentSha256,
      Value<int> metadataVersion,
      Value<String?> volumeSerialHex,
      Value<String?> fileIdHex,
      Value<int> rowid,
    });

class $$TracksTableFilterComposer
    extends Composer<_$AppDatabase, $TracksTable> {
  $$TracksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get rootId => $composableBuilder(
    column: $table.rootId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get relativePath => $composableBuilder(
    column: $table.relativePath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get fileSize => $composableBuilder(
    column: $table.fileSize,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get fileMtimeNs => $composableBuilder(
    column: $table.fileMtimeNs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get artist => $composableBuilder(
    column: $table.artist,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get album => $composableBuilder(
    column: $table.album,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get albumArtist => $composableBuilder(
    column: $table.albumArtist,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get genre => $composableBuilder(
    column: $table.genre,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get year => $composableBuilder(
    column: $table.year,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get trackNumber => $composableBuilder(
    column: $table.trackNumber,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get discNumber => $composableBuilder(
    column: $table.discNumber,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sampleRate => $composableBuilder(
    column: $table.sampleRate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get channels => $composableBuilder(
    column: $table.channels,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get bitDepth => $composableBuilder(
    column: $table.bitDepth,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get coverRelPath => $composableBuilder(
    column: $table.coverRelPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get coverMime => $composableBuilder(
    column: $table.coverMime,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get coverSha256 => $composableBuilder(
    column: $table.coverSha256,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isMissing => $composableBuilder(
    column: $table.isMissing,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get missingAt => $composableBuilder(
    column: $table.missingAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastSeenAt => $composableBuilder(
    column: $table.lastSeenAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get manualRank => $composableBuilder(
    column: $table.manualRank,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sortTitle => $composableBuilder(
    column: $table.sortTitle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sortArtist => $composableBuilder(
    column: $table.sortArtist,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sortAlbum => $composableBuilder(
    column: $table.sortAlbum,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get searchText => $composableBuilder(
    column: $table.searchText,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get contentSha256 => $composableBuilder(
    column: $table.contentSha256,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get metadataVersion => $composableBuilder(
    column: $table.metadataVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get volumeSerialHex => $composableBuilder(
    column: $table.volumeSerialHex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fileIdHex => $composableBuilder(
    column: $table.fileIdHex,
    builder: (column) => ColumnFilters(column),
  );
}

class $$TracksTableOrderingComposer
    extends Composer<_$AppDatabase, $TracksTable> {
  $$TracksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get rootId => $composableBuilder(
    column: $table.rootId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get relativePath => $composableBuilder(
    column: $table.relativePath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get fileSize => $composableBuilder(
    column: $table.fileSize,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get fileMtimeNs => $composableBuilder(
    column: $table.fileMtimeNs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get artist => $composableBuilder(
    column: $table.artist,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get album => $composableBuilder(
    column: $table.album,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get albumArtist => $composableBuilder(
    column: $table.albumArtist,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get genre => $composableBuilder(
    column: $table.genre,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get year => $composableBuilder(
    column: $table.year,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get trackNumber => $composableBuilder(
    column: $table.trackNumber,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get discNumber => $composableBuilder(
    column: $table.discNumber,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sampleRate => $composableBuilder(
    column: $table.sampleRate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get channels => $composableBuilder(
    column: $table.channels,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get bitDepth => $composableBuilder(
    column: $table.bitDepth,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get coverRelPath => $composableBuilder(
    column: $table.coverRelPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get coverMime => $composableBuilder(
    column: $table.coverMime,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get coverSha256 => $composableBuilder(
    column: $table.coverSha256,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isMissing => $composableBuilder(
    column: $table.isMissing,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get missingAt => $composableBuilder(
    column: $table.missingAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastSeenAt => $composableBuilder(
    column: $table.lastSeenAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get manualRank => $composableBuilder(
    column: $table.manualRank,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sortTitle => $composableBuilder(
    column: $table.sortTitle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sortArtist => $composableBuilder(
    column: $table.sortArtist,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sortAlbum => $composableBuilder(
    column: $table.sortAlbum,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get searchText => $composableBuilder(
    column: $table.searchText,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get contentSha256 => $composableBuilder(
    column: $table.contentSha256,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get metadataVersion => $composableBuilder(
    column: $table.metadataVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get volumeSerialHex => $composableBuilder(
    column: $table.volumeSerialHex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fileIdHex => $composableBuilder(
    column: $table.fileIdHex,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$TracksTableAnnotationComposer
    extends Composer<_$AppDatabase, $TracksTable> {
  $$TracksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get rootId =>
      $composableBuilder(column: $table.rootId, builder: (column) => column);

  GeneratedColumn<String> get relativePath => $composableBuilder(
    column: $table.relativePath,
    builder: (column) => column,
  );

  GeneratedColumn<String> get fileName =>
      $composableBuilder(column: $table.fileName, builder: (column) => column);

  GeneratedColumn<int> get fileSize =>
      $composableBuilder(column: $table.fileSize, builder: (column) => column);

  GeneratedColumn<int> get fileMtimeNs => $composableBuilder(
    column: $table.fileMtimeNs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get artist =>
      $composableBuilder(column: $table.artist, builder: (column) => column);

  GeneratedColumn<String> get album =>
      $composableBuilder(column: $table.album, builder: (column) => column);

  GeneratedColumn<String> get albumArtist => $composableBuilder(
    column: $table.albumArtist,
    builder: (column) => column,
  );

  GeneratedColumn<String> get genre =>
      $composableBuilder(column: $table.genre, builder: (column) => column);

  GeneratedColumn<int> get year =>
      $composableBuilder(column: $table.year, builder: (column) => column);

  GeneratedColumn<int> get trackNumber => $composableBuilder(
    column: $table.trackNumber,
    builder: (column) => column,
  );

  GeneratedColumn<int> get discNumber => $composableBuilder(
    column: $table.discNumber,
    builder: (column) => column,
  );

  GeneratedColumn<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get sampleRate => $composableBuilder(
    column: $table.sampleRate,
    builder: (column) => column,
  );

  GeneratedColumn<int> get channels =>
      $composableBuilder(column: $table.channels, builder: (column) => column);

  GeneratedColumn<int> get bitDepth =>
      $composableBuilder(column: $table.bitDepth, builder: (column) => column);

  GeneratedColumn<String> get coverRelPath => $composableBuilder(
    column: $table.coverRelPath,
    builder: (column) => column,
  );

  GeneratedColumn<String> get coverMime =>
      $composableBuilder(column: $table.coverMime, builder: (column) => column);

  GeneratedColumn<String> get coverSha256 => $composableBuilder(
    column: $table.coverSha256,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isMissing =>
      $composableBuilder(column: $table.isMissing, builder: (column) => column);

  GeneratedColumn<DateTime> get missingAt =>
      $composableBuilder(column: $table.missingAt, builder: (column) => column);

  GeneratedColumn<DateTime> get addedAt =>
      $composableBuilder(column: $table.addedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get lastSeenAt => $composableBuilder(
    column: $table.lastSeenAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get manualRank => $composableBuilder(
    column: $table.manualRank,
    builder: (column) => column,
  );

  GeneratedColumn<String> get sortTitle =>
      $composableBuilder(column: $table.sortTitle, builder: (column) => column);

  GeneratedColumn<String> get sortArtist => $composableBuilder(
    column: $table.sortArtist,
    builder: (column) => column,
  );

  GeneratedColumn<String> get sortAlbum =>
      $composableBuilder(column: $table.sortAlbum, builder: (column) => column);

  GeneratedColumn<String> get searchText => $composableBuilder(
    column: $table.searchText,
    builder: (column) => column,
  );

  GeneratedColumn<String> get contentSha256 => $composableBuilder(
    column: $table.contentSha256,
    builder: (column) => column,
  );

  GeneratedColumn<int> get metadataVersion => $composableBuilder(
    column: $table.metadataVersion,
    builder: (column) => column,
  );

  GeneratedColumn<String> get volumeSerialHex => $composableBuilder(
    column: $table.volumeSerialHex,
    builder: (column) => column,
  );

  GeneratedColumn<String> get fileIdHex =>
      $composableBuilder(column: $table.fileIdHex, builder: (column) => column);
}

class $$TracksTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $TracksTable,
          TrackRow,
          $$TracksTableFilterComposer,
          $$TracksTableOrderingComposer,
          $$TracksTableAnnotationComposer,
          $$TracksTableCreateCompanionBuilder,
          $$TracksTableUpdateCompanionBuilder,
          (TrackRow, BaseReferences<_$AppDatabase, $TracksTable, TrackRow>),
          TrackRow,
          PrefetchHooks Function()
        > {
  $$TracksTableTableManager(_$AppDatabase db, $TracksTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TracksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TracksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TracksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> rootId = const Value.absent(),
                Value<String> relativePath = const Value.absent(),
                Value<String> fileName = const Value.absent(),
                Value<int> fileSize = const Value.absent(),
                Value<int> fileMtimeNs = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String?> artist = const Value.absent(),
                Value<String?> album = const Value.absent(),
                Value<String?> albumArtist = const Value.absent(),
                Value<String?> genre = const Value.absent(),
                Value<int?> year = const Value.absent(),
                Value<int?> trackNumber = const Value.absent(),
                Value<int?> discNumber = const Value.absent(),
                Value<int?> durationMs = const Value.absent(),
                Value<int?> sampleRate = const Value.absent(),
                Value<int?> channels = const Value.absent(),
                Value<int?> bitDepth = const Value.absent(),
                Value<String?> coverRelPath = const Value.absent(),
                Value<String?> coverMime = const Value.absent(),
                Value<String?> coverSha256 = const Value.absent(),
                Value<bool> isMissing = const Value.absent(),
                Value<DateTime?> missingAt = const Value.absent(),
                Value<DateTime> addedAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<DateTime> lastSeenAt = const Value.absent(),
                Value<int> manualRank = const Value.absent(),
                Value<String> sortTitle = const Value.absent(),
                Value<String> sortArtist = const Value.absent(),
                Value<String> sortAlbum = const Value.absent(),
                Value<String> searchText = const Value.absent(),
                Value<String?> contentSha256 = const Value.absent(),
                Value<int> metadataVersion = const Value.absent(),
                Value<String?> volumeSerialHex = const Value.absent(),
                Value<String?> fileIdHex = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TracksCompanion(
                id: id,
                rootId: rootId,
                relativePath: relativePath,
                fileName: fileName,
                fileSize: fileSize,
                fileMtimeNs: fileMtimeNs,
                title: title,
                artist: artist,
                album: album,
                albumArtist: albumArtist,
                genre: genre,
                year: year,
                trackNumber: trackNumber,
                discNumber: discNumber,
                durationMs: durationMs,
                sampleRate: sampleRate,
                channels: channels,
                bitDepth: bitDepth,
                coverRelPath: coverRelPath,
                coverMime: coverMime,
                coverSha256: coverSha256,
                isMissing: isMissing,
                missingAt: missingAt,
                addedAt: addedAt,
                updatedAt: updatedAt,
                lastSeenAt: lastSeenAt,
                manualRank: manualRank,
                sortTitle: sortTitle,
                sortArtist: sortArtist,
                sortAlbum: sortAlbum,
                searchText: searchText,
                contentSha256: contentSha256,
                metadataVersion: metadataVersion,
                volumeSerialHex: volumeSerialHex,
                fileIdHex: fileIdHex,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String rootId,
                required String relativePath,
                required String fileName,
                required int fileSize,
                required int fileMtimeNs,
                required String title,
                Value<String?> artist = const Value.absent(),
                Value<String?> album = const Value.absent(),
                Value<String?> albumArtist = const Value.absent(),
                Value<String?> genre = const Value.absent(),
                Value<int?> year = const Value.absent(),
                Value<int?> trackNumber = const Value.absent(),
                Value<int?> discNumber = const Value.absent(),
                Value<int?> durationMs = const Value.absent(),
                Value<int?> sampleRate = const Value.absent(),
                Value<int?> channels = const Value.absent(),
                Value<int?> bitDepth = const Value.absent(),
                Value<String?> coverRelPath = const Value.absent(),
                Value<String?> coverMime = const Value.absent(),
                Value<String?> coverSha256 = const Value.absent(),
                Value<bool> isMissing = const Value.absent(),
                Value<DateTime?> missingAt = const Value.absent(),
                required DateTime addedAt,
                required DateTime updatedAt,
                required DateTime lastSeenAt,
                Value<int> manualRank = const Value.absent(),
                Value<String> sortTitle = const Value.absent(),
                Value<String> sortArtist = const Value.absent(),
                Value<String> sortAlbum = const Value.absent(),
                Value<String> searchText = const Value.absent(),
                Value<String?> contentSha256 = const Value.absent(),
                Value<int> metadataVersion = const Value.absent(),
                Value<String?> volumeSerialHex = const Value.absent(),
                Value<String?> fileIdHex = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TracksCompanion.insert(
                id: id,
                rootId: rootId,
                relativePath: relativePath,
                fileName: fileName,
                fileSize: fileSize,
                fileMtimeNs: fileMtimeNs,
                title: title,
                artist: artist,
                album: album,
                albumArtist: albumArtist,
                genre: genre,
                year: year,
                trackNumber: trackNumber,
                discNumber: discNumber,
                durationMs: durationMs,
                sampleRate: sampleRate,
                channels: channels,
                bitDepth: bitDepth,
                coverRelPath: coverRelPath,
                coverMime: coverMime,
                coverSha256: coverSha256,
                isMissing: isMissing,
                missingAt: missingAt,
                addedAt: addedAt,
                updatedAt: updatedAt,
                lastSeenAt: lastSeenAt,
                manualRank: manualRank,
                sortTitle: sortTitle,
                sortArtist: sortArtist,
                sortAlbum: sortAlbum,
                searchText: searchText,
                contentSha256: contentSha256,
                metadataVersion: metadataVersion,
                volumeSerialHex: volumeSerialHex,
                fileIdHex: fileIdHex,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$TracksTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $TracksTable,
      TrackRow,
      $$TracksTableFilterComposer,
      $$TracksTableOrderingComposer,
      $$TracksTableAnnotationComposer,
      $$TracksTableCreateCompanionBuilder,
      $$TracksTableUpdateCompanionBuilder,
      (TrackRow, BaseReferences<_$AppDatabase, $TracksTable, TrackRow>),
      TrackRow,
      PrefetchHooks Function()
    >;
typedef $$ScanRunsTableCreateCompanionBuilder =
    ScanRunsCompanion Function({
      required String id,
      required String rootId,
      required DateTime startedAt,
      required DateTime finishedAt,
      required int added,
      required int updated,
      required int unchanged,
      required int missing,
      required int errors,
      Value<String?> errorText,
      Value<int> rowid,
    });
typedef $$ScanRunsTableUpdateCompanionBuilder =
    ScanRunsCompanion Function({
      Value<String> id,
      Value<String> rootId,
      Value<DateTime> startedAt,
      Value<DateTime> finishedAt,
      Value<int> added,
      Value<int> updated,
      Value<int> unchanged,
      Value<int> missing,
      Value<int> errors,
      Value<String?> errorText,
      Value<int> rowid,
    });

class $$ScanRunsTableFilterComposer
    extends Composer<_$AppDatabase, $ScanRunsTable> {
  $$ScanRunsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get rootId => $composableBuilder(
    column: $table.rootId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get startedAt => $composableBuilder(
    column: $table.startedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get finishedAt => $composableBuilder(
    column: $table.finishedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get added => $composableBuilder(
    column: $table.added,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updated => $composableBuilder(
    column: $table.updated,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get unchanged => $composableBuilder(
    column: $table.unchanged,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get missing => $composableBuilder(
    column: $table.missing,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get errors => $composableBuilder(
    column: $table.errors,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get errorText => $composableBuilder(
    column: $table.errorText,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ScanRunsTableOrderingComposer
    extends Composer<_$AppDatabase, $ScanRunsTable> {
  $$ScanRunsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get rootId => $composableBuilder(
    column: $table.rootId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get startedAt => $composableBuilder(
    column: $table.startedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get finishedAt => $composableBuilder(
    column: $table.finishedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get added => $composableBuilder(
    column: $table.added,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updated => $composableBuilder(
    column: $table.updated,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get unchanged => $composableBuilder(
    column: $table.unchanged,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get missing => $composableBuilder(
    column: $table.missing,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get errors => $composableBuilder(
    column: $table.errors,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get errorText => $composableBuilder(
    column: $table.errorText,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ScanRunsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ScanRunsTable> {
  $$ScanRunsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get rootId =>
      $composableBuilder(column: $table.rootId, builder: (column) => column);

  GeneratedColumn<DateTime> get startedAt =>
      $composableBuilder(column: $table.startedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get finishedAt => $composableBuilder(
    column: $table.finishedAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get added =>
      $composableBuilder(column: $table.added, builder: (column) => column);

  GeneratedColumn<int> get updated =>
      $composableBuilder(column: $table.updated, builder: (column) => column);

  GeneratedColumn<int> get unchanged =>
      $composableBuilder(column: $table.unchanged, builder: (column) => column);

  GeneratedColumn<int> get missing =>
      $composableBuilder(column: $table.missing, builder: (column) => column);

  GeneratedColumn<int> get errors =>
      $composableBuilder(column: $table.errors, builder: (column) => column);

  GeneratedColumn<String> get errorText =>
      $composableBuilder(column: $table.errorText, builder: (column) => column);
}

class $$ScanRunsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ScanRunsTable,
          ScanRunRow,
          $$ScanRunsTableFilterComposer,
          $$ScanRunsTableOrderingComposer,
          $$ScanRunsTableAnnotationComposer,
          $$ScanRunsTableCreateCompanionBuilder,
          $$ScanRunsTableUpdateCompanionBuilder,
          (
            ScanRunRow,
            BaseReferences<_$AppDatabase, $ScanRunsTable, ScanRunRow>,
          ),
          ScanRunRow,
          PrefetchHooks Function()
        > {
  $$ScanRunsTableTableManager(_$AppDatabase db, $ScanRunsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ScanRunsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ScanRunsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ScanRunsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> rootId = const Value.absent(),
                Value<DateTime> startedAt = const Value.absent(),
                Value<DateTime> finishedAt = const Value.absent(),
                Value<int> added = const Value.absent(),
                Value<int> updated = const Value.absent(),
                Value<int> unchanged = const Value.absent(),
                Value<int> missing = const Value.absent(),
                Value<int> errors = const Value.absent(),
                Value<String?> errorText = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ScanRunsCompanion(
                id: id,
                rootId: rootId,
                startedAt: startedAt,
                finishedAt: finishedAt,
                added: added,
                updated: updated,
                unchanged: unchanged,
                missing: missing,
                errors: errors,
                errorText: errorText,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String rootId,
                required DateTime startedAt,
                required DateTime finishedAt,
                required int added,
                required int updated,
                required int unchanged,
                required int missing,
                required int errors,
                Value<String?> errorText = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ScanRunsCompanion.insert(
                id: id,
                rootId: rootId,
                startedAt: startedAt,
                finishedAt: finishedAt,
                added: added,
                updated: updated,
                unchanged: unchanged,
                missing: missing,
                errors: errors,
                errorText: errorText,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ScanRunsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ScanRunsTable,
      ScanRunRow,
      $$ScanRunsTableFilterComposer,
      $$ScanRunsTableOrderingComposer,
      $$ScanRunsTableAnnotationComposer,
      $$ScanRunsTableCreateCompanionBuilder,
      $$ScanRunsTableUpdateCompanionBuilder,
      (ScanRunRow, BaseReferences<_$AppDatabase, $ScanRunsTable, ScanRunRow>),
      ScanRunRow,
      PrefetchHooks Function()
    >;
typedef $$LibraryStateTableCreateCompanionBuilder =
    LibraryStateCompanion Function({
      Value<int> id,
      Value<int> orderRevision,
      required DateTime updatedAt,
    });
typedef $$LibraryStateTableUpdateCompanionBuilder =
    LibraryStateCompanion Function({
      Value<int> id,
      Value<int> orderRevision,
      Value<DateTime> updatedAt,
    });

class $$LibraryStateTableFilterComposer
    extends Composer<_$AppDatabase, $LibraryStateTable> {
  $$LibraryStateTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get orderRevision => $composableBuilder(
    column: $table.orderRevision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LibraryStateTableOrderingComposer
    extends Composer<_$AppDatabase, $LibraryStateTable> {
  $$LibraryStateTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get orderRevision => $composableBuilder(
    column: $table.orderRevision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LibraryStateTableAnnotationComposer
    extends Composer<_$AppDatabase, $LibraryStateTable> {
  $$LibraryStateTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get orderRevision => $composableBuilder(
    column: $table.orderRevision,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$LibraryStateTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LibraryStateTable,
          LibraryStateRow,
          $$LibraryStateTableFilterComposer,
          $$LibraryStateTableOrderingComposer,
          $$LibraryStateTableAnnotationComposer,
          $$LibraryStateTableCreateCompanionBuilder,
          $$LibraryStateTableUpdateCompanionBuilder,
          (
            LibraryStateRow,
            BaseReferences<_$AppDatabase, $LibraryStateTable, LibraryStateRow>,
          ),
          LibraryStateRow,
          PrefetchHooks Function()
        > {
  $$LibraryStateTableTableManager(_$AppDatabase db, $LibraryStateTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LibraryStateTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LibraryStateTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LibraryStateTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> orderRevision = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
              }) => LibraryStateCompanion(
                id: id,
                orderRevision: orderRevision,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> orderRevision = const Value.absent(),
                required DateTime updatedAt,
              }) => LibraryStateCompanion.insert(
                id: id,
                orderRevision: orderRevision,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LibraryStateTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LibraryStateTable,
      LibraryStateRow,
      $$LibraryStateTableFilterComposer,
      $$LibraryStateTableOrderingComposer,
      $$LibraryStateTableAnnotationComposer,
      $$LibraryStateTableCreateCompanionBuilder,
      $$LibraryStateTableUpdateCompanionBuilder,
      (
        LibraryStateRow,
        BaseReferences<_$AppDatabase, $LibraryStateTable, LibraryStateRow>,
      ),
      LibraryStateRow,
      PrefetchHooks Function()
    >;
typedef $$PlaybackStatesTableCreateCompanionBuilder =
    PlaybackStatesCompanion Function({
      Value<int> id,
      required String queueJson,
      required int currentIndex,
      required int positionMs,
      required String playMode,
      required double volume,
      required DateTime updatedAt,
    });
typedef $$PlaybackStatesTableUpdateCompanionBuilder =
    PlaybackStatesCompanion Function({
      Value<int> id,
      Value<String> queueJson,
      Value<int> currentIndex,
      Value<int> positionMs,
      Value<String> playMode,
      Value<double> volume,
      Value<DateTime> updatedAt,
    });

class $$PlaybackStatesTableFilterComposer
    extends Composer<_$AppDatabase, $PlaybackStatesTable> {
  $$PlaybackStatesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get queueJson => $composableBuilder(
    column: $table.queueJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get currentIndex => $composableBuilder(
    column: $table.currentIndex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get playMode => $composableBuilder(
    column: $table.playMode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get volume => $composableBuilder(
    column: $table.volume,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PlaybackStatesTableOrderingComposer
    extends Composer<_$AppDatabase, $PlaybackStatesTable> {
  $$PlaybackStatesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get queueJson => $composableBuilder(
    column: $table.queueJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get currentIndex => $composableBuilder(
    column: $table.currentIndex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get playMode => $composableBuilder(
    column: $table.playMode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get volume => $composableBuilder(
    column: $table.volume,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PlaybackStatesTableAnnotationComposer
    extends Composer<_$AppDatabase, $PlaybackStatesTable> {
  $$PlaybackStatesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get queueJson =>
      $composableBuilder(column: $table.queueJson, builder: (column) => column);

  GeneratedColumn<int> get currentIndex => $composableBuilder(
    column: $table.currentIndex,
    builder: (column) => column,
  );

  GeneratedColumn<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get playMode =>
      $composableBuilder(column: $table.playMode, builder: (column) => column);

  GeneratedColumn<double> get volume =>
      $composableBuilder(column: $table.volume, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$PlaybackStatesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PlaybackStatesTable,
          PlaybackStateRow,
          $$PlaybackStatesTableFilterComposer,
          $$PlaybackStatesTableOrderingComposer,
          $$PlaybackStatesTableAnnotationComposer,
          $$PlaybackStatesTableCreateCompanionBuilder,
          $$PlaybackStatesTableUpdateCompanionBuilder,
          (
            PlaybackStateRow,
            BaseReferences<
              _$AppDatabase,
              $PlaybackStatesTable,
              PlaybackStateRow
            >,
          ),
          PlaybackStateRow,
          PrefetchHooks Function()
        > {
  $$PlaybackStatesTableTableManager(
    _$AppDatabase db,
    $PlaybackStatesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PlaybackStatesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PlaybackStatesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PlaybackStatesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> queueJson = const Value.absent(),
                Value<int> currentIndex = const Value.absent(),
                Value<int> positionMs = const Value.absent(),
                Value<String> playMode = const Value.absent(),
                Value<double> volume = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
              }) => PlaybackStatesCompanion(
                id: id,
                queueJson: queueJson,
                currentIndex: currentIndex,
                positionMs: positionMs,
                playMode: playMode,
                volume: volume,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String queueJson,
                required int currentIndex,
                required int positionMs,
                required String playMode,
                required double volume,
                required DateTime updatedAt,
              }) => PlaybackStatesCompanion.insert(
                id: id,
                queueJson: queueJson,
                currentIndex: currentIndex,
                positionMs: positionMs,
                playMode: playMode,
                volume: volume,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PlaybackStatesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PlaybackStatesTable,
      PlaybackStateRow,
      $$PlaybackStatesTableFilterComposer,
      $$PlaybackStatesTableOrderingComposer,
      $$PlaybackStatesTableAnnotationComposer,
      $$PlaybackStatesTableCreateCompanionBuilder,
      $$PlaybackStatesTableUpdateCompanionBuilder,
      (
        PlaybackStateRow,
        BaseReferences<_$AppDatabase, $PlaybackStatesTable, PlaybackStateRow>,
      ),
      PlaybackStateRow,
      PrefetchHooks Function()
    >;
typedef $$PlaylistsTableCreateCompanionBuilder =
    PlaylistsCompanion Function({
      required String id,
      required String name,
      Value<String> description,
      Value<int> version,
      Value<String?> createRequestId,
      required DateTime createdAt,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$PlaylistsTableUpdateCompanionBuilder =
    PlaylistsCompanion Function({
      Value<String> id,
      Value<String> name,
      Value<String> description,
      Value<int> version,
      Value<String?> createRequestId,
      Value<DateTime> createdAt,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$PlaylistsTableFilterComposer
    extends Composer<_$AppDatabase, $PlaylistsTable> {
  $$PlaylistsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createRequestId => $composableBuilder(
    column: $table.createRequestId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PlaylistsTableOrderingComposer
    extends Composer<_$AppDatabase, $PlaylistsTable> {
  $$PlaylistsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createRequestId => $composableBuilder(
    column: $table.createRequestId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PlaylistsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PlaylistsTable> {
  $$PlaylistsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => column,
  );

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<String> get createRequestId => $composableBuilder(
    column: $table.createRequestId,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$PlaylistsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PlaylistsTable,
          PlaylistRow,
          $$PlaylistsTableFilterComposer,
          $$PlaylistsTableOrderingComposer,
          $$PlaylistsTableAnnotationComposer,
          $$PlaylistsTableCreateCompanionBuilder,
          $$PlaylistsTableUpdateCompanionBuilder,
          (
            PlaylistRow,
            BaseReferences<_$AppDatabase, $PlaylistsTable, PlaylistRow>,
          ),
          PlaylistRow,
          PrefetchHooks Function()
        > {
  $$PlaylistsTableTableManager(_$AppDatabase db, $PlaylistsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PlaylistsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PlaylistsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PlaylistsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> description = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<String?> createRequestId = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PlaylistsCompanion(
                id: id,
                name: name,
                description: description,
                version: version,
                createRequestId: createRequestId,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                Value<String> description = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<String?> createRequestId = const Value.absent(),
                required DateTime createdAt,
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => PlaylistsCompanion.insert(
                id: id,
                name: name,
                description: description,
                version: version,
                createRequestId: createRequestId,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PlaylistsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PlaylistsTable,
      PlaylistRow,
      $$PlaylistsTableFilterComposer,
      $$PlaylistsTableOrderingComposer,
      $$PlaylistsTableAnnotationComposer,
      $$PlaylistsTableCreateCompanionBuilder,
      $$PlaylistsTableUpdateCompanionBuilder,
      (
        PlaylistRow,
        BaseReferences<_$AppDatabase, $PlaylistsTable, PlaylistRow>,
      ),
      PlaylistRow,
      PrefetchHooks Function()
    >;
typedef $$PlaylistItemsTableCreateCompanionBuilder =
    PlaylistItemsCompanion Function({
      required String playlistId,
      required String trackId,
      required int position,
      Value<int> rowid,
    });
typedef $$PlaylistItemsTableUpdateCompanionBuilder =
    PlaylistItemsCompanion Function({
      Value<String> playlistId,
      Value<String> trackId,
      Value<int> position,
      Value<int> rowid,
    });

class $$PlaylistItemsTableFilterComposer
    extends Composer<_$AppDatabase, $PlaylistItemsTable> {
  $$PlaylistItemsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get playlistId => $composableBuilder(
    column: $table.playlistId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get trackId => $composableBuilder(
    column: $table.trackId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PlaylistItemsTableOrderingComposer
    extends Composer<_$AppDatabase, $PlaylistItemsTable> {
  $$PlaylistItemsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get playlistId => $composableBuilder(
    column: $table.playlistId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get trackId => $composableBuilder(
    column: $table.trackId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PlaylistItemsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PlaylistItemsTable> {
  $$PlaylistItemsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get playlistId => $composableBuilder(
    column: $table.playlistId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get trackId =>
      $composableBuilder(column: $table.trackId, builder: (column) => column);

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);
}

class $$PlaylistItemsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PlaylistItemsTable,
          PlaylistItemRow,
          $$PlaylistItemsTableFilterComposer,
          $$PlaylistItemsTableOrderingComposer,
          $$PlaylistItemsTableAnnotationComposer,
          $$PlaylistItemsTableCreateCompanionBuilder,
          $$PlaylistItemsTableUpdateCompanionBuilder,
          (
            PlaylistItemRow,
            BaseReferences<_$AppDatabase, $PlaylistItemsTable, PlaylistItemRow>,
          ),
          PlaylistItemRow,
          PrefetchHooks Function()
        > {
  $$PlaylistItemsTableTableManager(_$AppDatabase db, $PlaylistItemsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PlaylistItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PlaylistItemsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PlaylistItemsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> playlistId = const Value.absent(),
                Value<String> trackId = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PlaylistItemsCompanion(
                playlistId: playlistId,
                trackId: trackId,
                position: position,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String playlistId,
                required String trackId,
                required int position,
                Value<int> rowid = const Value.absent(),
              }) => PlaylistItemsCompanion.insert(
                playlistId: playlistId,
                trackId: trackId,
                position: position,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PlaylistItemsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PlaylistItemsTable,
      PlaylistItemRow,
      $$PlaylistItemsTableFilterComposer,
      $$PlaylistItemsTableOrderingComposer,
      $$PlaylistItemsTableAnnotationComposer,
      $$PlaylistItemsTableCreateCompanionBuilder,
      $$PlaylistItemsTableUpdateCompanionBuilder,
      (
        PlaylistItemRow,
        BaseReferences<_$AppDatabase, $PlaylistItemsTable, PlaylistItemRow>,
      ),
      PlaylistItemRow,
      PrefetchHooks Function()
    >;
typedef $$FavoriteTracksTableCreateCompanionBuilder =
    FavoriteTracksCompanion Function({
      required String trackId,
      required String createdAt,
      Value<int> rowid,
    });
typedef $$FavoriteTracksTableUpdateCompanionBuilder =
    FavoriteTracksCompanion Function({
      Value<String> trackId,
      Value<String> createdAt,
      Value<int> rowid,
    });

class $$FavoriteTracksTableFilterComposer
    extends Composer<_$AppDatabase, $FavoriteTracksTable> {
  $$FavoriteTracksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get trackId => $composableBuilder(
    column: $table.trackId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FavoriteTracksTableOrderingComposer
    extends Composer<_$AppDatabase, $FavoriteTracksTable> {
  $$FavoriteTracksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get trackId => $composableBuilder(
    column: $table.trackId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FavoriteTracksTableAnnotationComposer
    extends Composer<_$AppDatabase, $FavoriteTracksTable> {
  $$FavoriteTracksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get trackId =>
      $composableBuilder(column: $table.trackId, builder: (column) => column);

  GeneratedColumn<String> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$FavoriteTracksTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FavoriteTracksTable,
          FavoriteTrackRow,
          $$FavoriteTracksTableFilterComposer,
          $$FavoriteTracksTableOrderingComposer,
          $$FavoriteTracksTableAnnotationComposer,
          $$FavoriteTracksTableCreateCompanionBuilder,
          $$FavoriteTracksTableUpdateCompanionBuilder,
          (
            FavoriteTrackRow,
            BaseReferences<
              _$AppDatabase,
              $FavoriteTracksTable,
              FavoriteTrackRow
            >,
          ),
          FavoriteTrackRow,
          PrefetchHooks Function()
        > {
  $$FavoriteTracksTableTableManager(
    _$AppDatabase db,
    $FavoriteTracksTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FavoriteTracksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FavoriteTracksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FavoriteTracksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> trackId = const Value.absent(),
                Value<String> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FavoriteTracksCompanion(
                trackId: trackId,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String trackId,
                required String createdAt,
                Value<int> rowid = const Value.absent(),
              }) => FavoriteTracksCompanion.insert(
                trackId: trackId,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FavoriteTracksTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FavoriteTracksTable,
      FavoriteTrackRow,
      $$FavoriteTracksTableFilterComposer,
      $$FavoriteTracksTableOrderingComposer,
      $$FavoriteTracksTableAnnotationComposer,
      $$FavoriteTracksTableCreateCompanionBuilder,
      $$FavoriteTracksTableUpdateCompanionBuilder,
      (
        FavoriteTrackRow,
        BaseReferences<_$AppDatabase, $FavoriteTracksTable, FavoriteTrackRow>,
      ),
      FavoriteTrackRow,
      PrefetchHooks Function()
    >;
typedef $$RecentPlaysTableCreateCompanionBuilder =
    RecentPlaysCompanion Function({
      required String trackId,
      required String playedAt,
      Value<int> rowid,
    });
typedef $$RecentPlaysTableUpdateCompanionBuilder =
    RecentPlaysCompanion Function({
      Value<String> trackId,
      Value<String> playedAt,
      Value<int> rowid,
    });

class $$RecentPlaysTableFilterComposer
    extends Composer<_$AppDatabase, $RecentPlaysTable> {
  $$RecentPlaysTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get trackId => $composableBuilder(
    column: $table.trackId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get playedAt => $composableBuilder(
    column: $table.playedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$RecentPlaysTableOrderingComposer
    extends Composer<_$AppDatabase, $RecentPlaysTable> {
  $$RecentPlaysTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get trackId => $composableBuilder(
    column: $table.trackId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get playedAt => $composableBuilder(
    column: $table.playedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$RecentPlaysTableAnnotationComposer
    extends Composer<_$AppDatabase, $RecentPlaysTable> {
  $$RecentPlaysTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get trackId =>
      $composableBuilder(column: $table.trackId, builder: (column) => column);

  GeneratedColumn<String> get playedAt =>
      $composableBuilder(column: $table.playedAt, builder: (column) => column);
}

class $$RecentPlaysTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $RecentPlaysTable,
          RecentPlayRow,
          $$RecentPlaysTableFilterComposer,
          $$RecentPlaysTableOrderingComposer,
          $$RecentPlaysTableAnnotationComposer,
          $$RecentPlaysTableCreateCompanionBuilder,
          $$RecentPlaysTableUpdateCompanionBuilder,
          (
            RecentPlayRow,
            BaseReferences<_$AppDatabase, $RecentPlaysTable, RecentPlayRow>,
          ),
          RecentPlayRow,
          PrefetchHooks Function()
        > {
  $$RecentPlaysTableTableManager(_$AppDatabase db, $RecentPlaysTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RecentPlaysTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$RecentPlaysTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$RecentPlaysTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> trackId = const Value.absent(),
                Value<String> playedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RecentPlaysCompanion(
                trackId: trackId,
                playedAt: playedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String trackId,
                required String playedAt,
                Value<int> rowid = const Value.absent(),
              }) => RecentPlaysCompanion.insert(
                trackId: trackId,
                playedAt: playedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$RecentPlaysTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $RecentPlaysTable,
      RecentPlayRow,
      $$RecentPlaysTableFilterComposer,
      $$RecentPlaysTableOrderingComposer,
      $$RecentPlaysTableAnnotationComposer,
      $$RecentPlaysTableCreateCompanionBuilder,
      $$RecentPlaysTableUpdateCompanionBuilder,
      (
        RecentPlayRow,
        BaseReferences<_$AppDatabase, $RecentPlaysTable, RecentPlayRow>,
      ),
      RecentPlayRow,
      PrefetchHooks Function()
    >;
typedef $$UploadSettingsTableCreateCompanionBuilder =
    UploadSettingsCompanion Function({
      Value<int> id,
      required String rootId,
      required String relDir,
      required DateTime createdAt,
      required DateTime updatedAt,
    });
typedef $$UploadSettingsTableUpdateCompanionBuilder =
    UploadSettingsCompanion Function({
      Value<int> id,
      Value<String> rootId,
      Value<String> relDir,
      Value<DateTime> createdAt,
      Value<DateTime> updatedAt,
    });

class $$UploadSettingsTableFilterComposer
    extends Composer<_$AppDatabase, $UploadSettingsTable> {
  $$UploadSettingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get rootId => $composableBuilder(
    column: $table.rootId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get relDir => $composableBuilder(
    column: $table.relDir,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$UploadSettingsTableOrderingComposer
    extends Composer<_$AppDatabase, $UploadSettingsTable> {
  $$UploadSettingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get rootId => $composableBuilder(
    column: $table.rootId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get relDir => $composableBuilder(
    column: $table.relDir,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$UploadSettingsTableAnnotationComposer
    extends Composer<_$AppDatabase, $UploadSettingsTable> {
  $$UploadSettingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get rootId =>
      $composableBuilder(column: $table.rootId, builder: (column) => column);

  GeneratedColumn<String> get relDir =>
      $composableBuilder(column: $table.relDir, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$UploadSettingsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $UploadSettingsTable,
          UploadSettingRow,
          $$UploadSettingsTableFilterComposer,
          $$UploadSettingsTableOrderingComposer,
          $$UploadSettingsTableAnnotationComposer,
          $$UploadSettingsTableCreateCompanionBuilder,
          $$UploadSettingsTableUpdateCompanionBuilder,
          (
            UploadSettingRow,
            BaseReferences<
              _$AppDatabase,
              $UploadSettingsTable,
              UploadSettingRow
            >,
          ),
          UploadSettingRow,
          PrefetchHooks Function()
        > {
  $$UploadSettingsTableTableManager(
    _$AppDatabase db,
    $UploadSettingsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$UploadSettingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$UploadSettingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$UploadSettingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> rootId = const Value.absent(),
                Value<String> relDir = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
              }) => UploadSettingsCompanion(
                id: id,
                rootId: rootId,
                relDir: relDir,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String rootId,
                required String relDir,
                required DateTime createdAt,
                required DateTime updatedAt,
              }) => UploadSettingsCompanion.insert(
                id: id,
                rootId: rootId,
                relDir: relDir,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$UploadSettingsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $UploadSettingsTable,
      UploadSettingRow,
      $$UploadSettingsTableFilterComposer,
      $$UploadSettingsTableOrderingComposer,
      $$UploadSettingsTableAnnotationComposer,
      $$UploadSettingsTableCreateCompanionBuilder,
      $$UploadSettingsTableUpdateCompanionBuilder,
      (
        UploadSettingRow,
        BaseReferences<_$AppDatabase, $UploadSettingsTable, UploadSettingRow>,
      ),
      UploadSettingRow,
      PrefetchHooks Function()
    >;
typedef $$UploadTasksTableCreateCompanionBuilder =
    UploadTasksCompanion Function({
      required String id,
      required String requestId,
      required String state,
      required String fileName,
      required int sizeBytes,
      required String sha256,
      Value<int> offsetBytes,
      required String destinationRootId,
      required String destinationRelDir,
      required String tempRelPath,
      Value<String?> targetRelPath,
      Value<String?> resultTrackId,
      Value<String?> duplicateOfTrackId,
      Value<String?> deviceName,
      Value<String?> errorCode,
      Value<String?> errorMessage,
      Value<int> recovered,
      required DateTime createdAt,
      required DateTime updatedAt,
      required DateTime expiresAt,
      Value<DateTime?> completedAt,
      Value<int> rowid,
    });
typedef $$UploadTasksTableUpdateCompanionBuilder =
    UploadTasksCompanion Function({
      Value<String> id,
      Value<String> requestId,
      Value<String> state,
      Value<String> fileName,
      Value<int> sizeBytes,
      Value<String> sha256,
      Value<int> offsetBytes,
      Value<String> destinationRootId,
      Value<String> destinationRelDir,
      Value<String> tempRelPath,
      Value<String?> targetRelPath,
      Value<String?> resultTrackId,
      Value<String?> duplicateOfTrackId,
      Value<String?> deviceName,
      Value<String?> errorCode,
      Value<String?> errorMessage,
      Value<int> recovered,
      Value<DateTime> createdAt,
      Value<DateTime> updatedAt,
      Value<DateTime> expiresAt,
      Value<DateTime?> completedAt,
      Value<int> rowid,
    });

class $$UploadTasksTableFilterComposer
    extends Composer<_$AppDatabase, $UploadTasksTable> {
  $$UploadTasksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get requestId => $composableBuilder(
    column: $table.requestId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sizeBytes => $composableBuilder(
    column: $table.sizeBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sha256 => $composableBuilder(
    column: $table.sha256,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get offsetBytes => $composableBuilder(
    column: $table.offsetBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get destinationRootId => $composableBuilder(
    column: $table.destinationRootId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get destinationRelDir => $composableBuilder(
    column: $table.destinationRelDir,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get tempRelPath => $composableBuilder(
    column: $table.tempRelPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get targetRelPath => $composableBuilder(
    column: $table.targetRelPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get resultTrackId => $composableBuilder(
    column: $table.resultTrackId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get duplicateOfTrackId => $composableBuilder(
    column: $table.duplicateOfTrackId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deviceName => $composableBuilder(
    column: $table.deviceName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get errorCode => $composableBuilder(
    column: $table.errorCode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get recovered => $composableBuilder(
    column: $table.recovered,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get expiresAt => $composableBuilder(
    column: $table.expiresAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$UploadTasksTableOrderingComposer
    extends Composer<_$AppDatabase, $UploadTasksTable> {
  $$UploadTasksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get requestId => $composableBuilder(
    column: $table.requestId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sizeBytes => $composableBuilder(
    column: $table.sizeBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sha256 => $composableBuilder(
    column: $table.sha256,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get offsetBytes => $composableBuilder(
    column: $table.offsetBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get destinationRootId => $composableBuilder(
    column: $table.destinationRootId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get destinationRelDir => $composableBuilder(
    column: $table.destinationRelDir,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get tempRelPath => $composableBuilder(
    column: $table.tempRelPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get targetRelPath => $composableBuilder(
    column: $table.targetRelPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get resultTrackId => $composableBuilder(
    column: $table.resultTrackId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get duplicateOfTrackId => $composableBuilder(
    column: $table.duplicateOfTrackId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deviceName => $composableBuilder(
    column: $table.deviceName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get errorCode => $composableBuilder(
    column: $table.errorCode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get recovered => $composableBuilder(
    column: $table.recovered,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get expiresAt => $composableBuilder(
    column: $table.expiresAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$UploadTasksTableAnnotationComposer
    extends Composer<_$AppDatabase, $UploadTasksTable> {
  $$UploadTasksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get requestId =>
      $composableBuilder(column: $table.requestId, builder: (column) => column);

  GeneratedColumn<String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => column);

  GeneratedColumn<String> get fileName =>
      $composableBuilder(column: $table.fileName, builder: (column) => column);

  GeneratedColumn<int> get sizeBytes =>
      $composableBuilder(column: $table.sizeBytes, builder: (column) => column);

  GeneratedColumn<String> get sha256 =>
      $composableBuilder(column: $table.sha256, builder: (column) => column);

  GeneratedColumn<int> get offsetBytes => $composableBuilder(
    column: $table.offsetBytes,
    builder: (column) => column,
  );

  GeneratedColumn<String> get destinationRootId => $composableBuilder(
    column: $table.destinationRootId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get destinationRelDir => $composableBuilder(
    column: $table.destinationRelDir,
    builder: (column) => column,
  );

  GeneratedColumn<String> get tempRelPath => $composableBuilder(
    column: $table.tempRelPath,
    builder: (column) => column,
  );

  GeneratedColumn<String> get targetRelPath => $composableBuilder(
    column: $table.targetRelPath,
    builder: (column) => column,
  );

  GeneratedColumn<String> get resultTrackId => $composableBuilder(
    column: $table.resultTrackId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get duplicateOfTrackId => $composableBuilder(
    column: $table.duplicateOfTrackId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get deviceName => $composableBuilder(
    column: $table.deviceName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get errorCode =>
      $composableBuilder(column: $table.errorCode, builder: (column) => column);

  GeneratedColumn<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => column,
  );

  GeneratedColumn<int> get recovered =>
      $composableBuilder(column: $table.recovered, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get expiresAt =>
      $composableBuilder(column: $table.expiresAt, builder: (column) => column);

  GeneratedColumn<DateTime> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => column,
  );
}

class $$UploadTasksTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $UploadTasksTable,
          UploadTaskRow,
          $$UploadTasksTableFilterComposer,
          $$UploadTasksTableOrderingComposer,
          $$UploadTasksTableAnnotationComposer,
          $$UploadTasksTableCreateCompanionBuilder,
          $$UploadTasksTableUpdateCompanionBuilder,
          (
            UploadTaskRow,
            BaseReferences<_$AppDatabase, $UploadTasksTable, UploadTaskRow>,
          ),
          UploadTaskRow,
          PrefetchHooks Function()
        > {
  $$UploadTasksTableTableManager(_$AppDatabase db, $UploadTasksTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$UploadTasksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$UploadTasksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$UploadTasksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> requestId = const Value.absent(),
                Value<String> state = const Value.absent(),
                Value<String> fileName = const Value.absent(),
                Value<int> sizeBytes = const Value.absent(),
                Value<String> sha256 = const Value.absent(),
                Value<int> offsetBytes = const Value.absent(),
                Value<String> destinationRootId = const Value.absent(),
                Value<String> destinationRelDir = const Value.absent(),
                Value<String> tempRelPath = const Value.absent(),
                Value<String?> targetRelPath = const Value.absent(),
                Value<String?> resultTrackId = const Value.absent(),
                Value<String?> duplicateOfTrackId = const Value.absent(),
                Value<String?> deviceName = const Value.absent(),
                Value<String?> errorCode = const Value.absent(),
                Value<String?> errorMessage = const Value.absent(),
                Value<int> recovered = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<DateTime> expiresAt = const Value.absent(),
                Value<DateTime?> completedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => UploadTasksCompanion(
                id: id,
                requestId: requestId,
                state: state,
                fileName: fileName,
                sizeBytes: sizeBytes,
                sha256: sha256,
                offsetBytes: offsetBytes,
                destinationRootId: destinationRootId,
                destinationRelDir: destinationRelDir,
                tempRelPath: tempRelPath,
                targetRelPath: targetRelPath,
                resultTrackId: resultTrackId,
                duplicateOfTrackId: duplicateOfTrackId,
                deviceName: deviceName,
                errorCode: errorCode,
                errorMessage: errorMessage,
                recovered: recovered,
                createdAt: createdAt,
                updatedAt: updatedAt,
                expiresAt: expiresAt,
                completedAt: completedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String requestId,
                required String state,
                required String fileName,
                required int sizeBytes,
                required String sha256,
                Value<int> offsetBytes = const Value.absent(),
                required String destinationRootId,
                required String destinationRelDir,
                required String tempRelPath,
                Value<String?> targetRelPath = const Value.absent(),
                Value<String?> resultTrackId = const Value.absent(),
                Value<String?> duplicateOfTrackId = const Value.absent(),
                Value<String?> deviceName = const Value.absent(),
                Value<String?> errorCode = const Value.absent(),
                Value<String?> errorMessage = const Value.absent(),
                Value<int> recovered = const Value.absent(),
                required DateTime createdAt,
                required DateTime updatedAt,
                required DateTime expiresAt,
                Value<DateTime?> completedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => UploadTasksCompanion.insert(
                id: id,
                requestId: requestId,
                state: state,
                fileName: fileName,
                sizeBytes: sizeBytes,
                sha256: sha256,
                offsetBytes: offsetBytes,
                destinationRootId: destinationRootId,
                destinationRelDir: destinationRelDir,
                tempRelPath: tempRelPath,
                targetRelPath: targetRelPath,
                resultTrackId: resultTrackId,
                duplicateOfTrackId: duplicateOfTrackId,
                deviceName: deviceName,
                errorCode: errorCode,
                errorMessage: errorMessage,
                recovered: recovered,
                createdAt: createdAt,
                updatedAt: updatedAt,
                expiresAt: expiresAt,
                completedAt: completedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$UploadTasksTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $UploadTasksTable,
      UploadTaskRow,
      $$UploadTasksTableFilterComposer,
      $$UploadTasksTableOrderingComposer,
      $$UploadTasksTableAnnotationComposer,
      $$UploadTasksTableCreateCompanionBuilder,
      $$UploadTasksTableUpdateCompanionBuilder,
      (
        UploadTaskRow,
        BaseReferences<_$AppDatabase, $UploadTasksTable, UploadTaskRow>,
      ),
      UploadTaskRow,
      PrefetchHooks Function()
    >;
typedef $$CoverStagesTableCreateCompanionBuilder =
    CoverStagesCompanion Function({
      required String id,
      required String sha256,
      required String mime,
      required int sizeBytes,
      required String relPath,
      required DateTime createdAt,
      required DateTime expiresAt,
      Value<String?> claimedByJobId,
      Value<int> rowid,
    });
typedef $$CoverStagesTableUpdateCompanionBuilder =
    CoverStagesCompanion Function({
      Value<String> id,
      Value<String> sha256,
      Value<String> mime,
      Value<int> sizeBytes,
      Value<String> relPath,
      Value<DateTime> createdAt,
      Value<DateTime> expiresAt,
      Value<String?> claimedByJobId,
      Value<int> rowid,
    });

class $$CoverStagesTableFilterComposer
    extends Composer<_$AppDatabase, $CoverStagesTable> {
  $$CoverStagesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sha256 => $composableBuilder(
    column: $table.sha256,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mime => $composableBuilder(
    column: $table.mime,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sizeBytes => $composableBuilder(
    column: $table.sizeBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get relPath => $composableBuilder(
    column: $table.relPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get expiresAt => $composableBuilder(
    column: $table.expiresAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get claimedByJobId => $composableBuilder(
    column: $table.claimedByJobId,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CoverStagesTableOrderingComposer
    extends Composer<_$AppDatabase, $CoverStagesTable> {
  $$CoverStagesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sha256 => $composableBuilder(
    column: $table.sha256,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mime => $composableBuilder(
    column: $table.mime,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sizeBytes => $composableBuilder(
    column: $table.sizeBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get relPath => $composableBuilder(
    column: $table.relPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get expiresAt => $composableBuilder(
    column: $table.expiresAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get claimedByJobId => $composableBuilder(
    column: $table.claimedByJobId,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CoverStagesTableAnnotationComposer
    extends Composer<_$AppDatabase, $CoverStagesTable> {
  $$CoverStagesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get sha256 =>
      $composableBuilder(column: $table.sha256, builder: (column) => column);

  GeneratedColumn<String> get mime =>
      $composableBuilder(column: $table.mime, builder: (column) => column);

  GeneratedColumn<int> get sizeBytes =>
      $composableBuilder(column: $table.sizeBytes, builder: (column) => column);

  GeneratedColumn<String> get relPath =>
      $composableBuilder(column: $table.relPath, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get expiresAt =>
      $composableBuilder(column: $table.expiresAt, builder: (column) => column);

  GeneratedColumn<String> get claimedByJobId => $composableBuilder(
    column: $table.claimedByJobId,
    builder: (column) => column,
  );
}

class $$CoverStagesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CoverStagesTable,
          CoverStageRow,
          $$CoverStagesTableFilterComposer,
          $$CoverStagesTableOrderingComposer,
          $$CoverStagesTableAnnotationComposer,
          $$CoverStagesTableCreateCompanionBuilder,
          $$CoverStagesTableUpdateCompanionBuilder,
          (
            CoverStageRow,
            BaseReferences<_$AppDatabase, $CoverStagesTable, CoverStageRow>,
          ),
          CoverStageRow,
          PrefetchHooks Function()
        > {
  $$CoverStagesTableTableManager(_$AppDatabase db, $CoverStagesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CoverStagesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CoverStagesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CoverStagesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> sha256 = const Value.absent(),
                Value<String> mime = const Value.absent(),
                Value<int> sizeBytes = const Value.absent(),
                Value<String> relPath = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> expiresAt = const Value.absent(),
                Value<String?> claimedByJobId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CoverStagesCompanion(
                id: id,
                sha256: sha256,
                mime: mime,
                sizeBytes: sizeBytes,
                relPath: relPath,
                createdAt: createdAt,
                expiresAt: expiresAt,
                claimedByJobId: claimedByJobId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String sha256,
                required String mime,
                required int sizeBytes,
                required String relPath,
                required DateTime createdAt,
                required DateTime expiresAt,
                Value<String?> claimedByJobId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CoverStagesCompanion.insert(
                id: id,
                sha256: sha256,
                mime: mime,
                sizeBytes: sizeBytes,
                relPath: relPath,
                createdAt: createdAt,
                expiresAt: expiresAt,
                claimedByJobId: claimedByJobId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CoverStagesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CoverStagesTable,
      CoverStageRow,
      $$CoverStagesTableFilterComposer,
      $$CoverStagesTableOrderingComposer,
      $$CoverStagesTableAnnotationComposer,
      $$CoverStagesTableCreateCompanionBuilder,
      $$CoverStagesTableUpdateCompanionBuilder,
      (
        CoverStageRow,
        BaseReferences<_$AppDatabase, $CoverStagesTable, CoverStageRow>,
      ),
      CoverStageRow,
      PrefetchHooks Function()
    >;
typedef $$TagWriteJobsTableCreateCompanionBuilder =
    TagWriteJobsCompanion Function({
      required String id,
      required String trackId,
      required String requestId,
      required String requestFingerprint,
      required String state,
      required int baseVersion,
      required int targetVersion,
      required String fieldsJson,
      required String coverAction,
      Value<String?> coverStageId,
      Value<String?> coverSha256,
      required String rootId,
      required String relativePath,
      required String tempName,
      required String backupName,
      required String originalSha256,
      Value<String?> writtenSha256,
      Value<String?> originalVolumeSerialHex,
      Value<String?> originalFileIdHex,
      Value<String?> finalVolumeSerialHex,
      Value<String?> finalFileIdHex,
      Value<String?> errorCode,
      Value<String?> errorMessage,
      Value<int> recovered,
      required DateTime createdAt,
      required DateTime updatedAt,
      Value<DateTime?> terminalAt,
      Value<int> rowid,
    });
typedef $$TagWriteJobsTableUpdateCompanionBuilder =
    TagWriteJobsCompanion Function({
      Value<String> id,
      Value<String> trackId,
      Value<String> requestId,
      Value<String> requestFingerprint,
      Value<String> state,
      Value<int> baseVersion,
      Value<int> targetVersion,
      Value<String> fieldsJson,
      Value<String> coverAction,
      Value<String?> coverStageId,
      Value<String?> coverSha256,
      Value<String> rootId,
      Value<String> relativePath,
      Value<String> tempName,
      Value<String> backupName,
      Value<String> originalSha256,
      Value<String?> writtenSha256,
      Value<String?> originalVolumeSerialHex,
      Value<String?> originalFileIdHex,
      Value<String?> finalVolumeSerialHex,
      Value<String?> finalFileIdHex,
      Value<String?> errorCode,
      Value<String?> errorMessage,
      Value<int> recovered,
      Value<DateTime> createdAt,
      Value<DateTime> updatedAt,
      Value<DateTime?> terminalAt,
      Value<int> rowid,
    });

class $$TagWriteJobsTableFilterComposer
    extends Composer<_$AppDatabase, $TagWriteJobsTable> {
  $$TagWriteJobsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get trackId => $composableBuilder(
    column: $table.trackId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get requestId => $composableBuilder(
    column: $table.requestId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get requestFingerprint => $composableBuilder(
    column: $table.requestFingerprint,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get baseVersion => $composableBuilder(
    column: $table.baseVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get targetVersion => $composableBuilder(
    column: $table.targetVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fieldsJson => $composableBuilder(
    column: $table.fieldsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get coverAction => $composableBuilder(
    column: $table.coverAction,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get coverStageId => $composableBuilder(
    column: $table.coverStageId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get coverSha256 => $composableBuilder(
    column: $table.coverSha256,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get rootId => $composableBuilder(
    column: $table.rootId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get relativePath => $composableBuilder(
    column: $table.relativePath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get tempName => $composableBuilder(
    column: $table.tempName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get backupName => $composableBuilder(
    column: $table.backupName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originalSha256 => $composableBuilder(
    column: $table.originalSha256,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get writtenSha256 => $composableBuilder(
    column: $table.writtenSha256,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originalVolumeSerialHex => $composableBuilder(
    column: $table.originalVolumeSerialHex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originalFileIdHex => $composableBuilder(
    column: $table.originalFileIdHex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get finalVolumeSerialHex => $composableBuilder(
    column: $table.finalVolumeSerialHex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get finalFileIdHex => $composableBuilder(
    column: $table.finalFileIdHex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get errorCode => $composableBuilder(
    column: $table.errorCode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get recovered => $composableBuilder(
    column: $table.recovered,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get terminalAt => $composableBuilder(
    column: $table.terminalAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$TagWriteJobsTableOrderingComposer
    extends Composer<_$AppDatabase, $TagWriteJobsTable> {
  $$TagWriteJobsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get trackId => $composableBuilder(
    column: $table.trackId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get requestId => $composableBuilder(
    column: $table.requestId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get requestFingerprint => $composableBuilder(
    column: $table.requestFingerprint,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get baseVersion => $composableBuilder(
    column: $table.baseVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get targetVersion => $composableBuilder(
    column: $table.targetVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fieldsJson => $composableBuilder(
    column: $table.fieldsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get coverAction => $composableBuilder(
    column: $table.coverAction,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get coverStageId => $composableBuilder(
    column: $table.coverStageId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get coverSha256 => $composableBuilder(
    column: $table.coverSha256,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get rootId => $composableBuilder(
    column: $table.rootId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get relativePath => $composableBuilder(
    column: $table.relativePath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get tempName => $composableBuilder(
    column: $table.tempName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get backupName => $composableBuilder(
    column: $table.backupName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originalSha256 => $composableBuilder(
    column: $table.originalSha256,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get writtenSha256 => $composableBuilder(
    column: $table.writtenSha256,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originalVolumeSerialHex => $composableBuilder(
    column: $table.originalVolumeSerialHex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originalFileIdHex => $composableBuilder(
    column: $table.originalFileIdHex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get finalVolumeSerialHex => $composableBuilder(
    column: $table.finalVolumeSerialHex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get finalFileIdHex => $composableBuilder(
    column: $table.finalFileIdHex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get errorCode => $composableBuilder(
    column: $table.errorCode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get recovered => $composableBuilder(
    column: $table.recovered,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get terminalAt => $composableBuilder(
    column: $table.terminalAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$TagWriteJobsTableAnnotationComposer
    extends Composer<_$AppDatabase, $TagWriteJobsTable> {
  $$TagWriteJobsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get trackId =>
      $composableBuilder(column: $table.trackId, builder: (column) => column);

  GeneratedColumn<String> get requestId =>
      $composableBuilder(column: $table.requestId, builder: (column) => column);

  GeneratedColumn<String> get requestFingerprint => $composableBuilder(
    column: $table.requestFingerprint,
    builder: (column) => column,
  );

  GeneratedColumn<String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => column);

  GeneratedColumn<int> get baseVersion => $composableBuilder(
    column: $table.baseVersion,
    builder: (column) => column,
  );

  GeneratedColumn<int> get targetVersion => $composableBuilder(
    column: $table.targetVersion,
    builder: (column) => column,
  );

  GeneratedColumn<String> get fieldsJson => $composableBuilder(
    column: $table.fieldsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get coverAction => $composableBuilder(
    column: $table.coverAction,
    builder: (column) => column,
  );

  GeneratedColumn<String> get coverStageId => $composableBuilder(
    column: $table.coverStageId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get coverSha256 => $composableBuilder(
    column: $table.coverSha256,
    builder: (column) => column,
  );

  GeneratedColumn<String> get rootId =>
      $composableBuilder(column: $table.rootId, builder: (column) => column);

  GeneratedColumn<String> get relativePath => $composableBuilder(
    column: $table.relativePath,
    builder: (column) => column,
  );

  GeneratedColumn<String> get tempName =>
      $composableBuilder(column: $table.tempName, builder: (column) => column);

  GeneratedColumn<String> get backupName => $composableBuilder(
    column: $table.backupName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originalSha256 => $composableBuilder(
    column: $table.originalSha256,
    builder: (column) => column,
  );

  GeneratedColumn<String> get writtenSha256 => $composableBuilder(
    column: $table.writtenSha256,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originalVolumeSerialHex => $composableBuilder(
    column: $table.originalVolumeSerialHex,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originalFileIdHex => $composableBuilder(
    column: $table.originalFileIdHex,
    builder: (column) => column,
  );

  GeneratedColumn<String> get finalVolumeSerialHex => $composableBuilder(
    column: $table.finalVolumeSerialHex,
    builder: (column) => column,
  );

  GeneratedColumn<String> get finalFileIdHex => $composableBuilder(
    column: $table.finalFileIdHex,
    builder: (column) => column,
  );

  GeneratedColumn<String> get errorCode =>
      $composableBuilder(column: $table.errorCode, builder: (column) => column);

  GeneratedColumn<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => column,
  );

  GeneratedColumn<int> get recovered =>
      $composableBuilder(column: $table.recovered, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get terminalAt => $composableBuilder(
    column: $table.terminalAt,
    builder: (column) => column,
  );
}

class $$TagWriteJobsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $TagWriteJobsTable,
          TagWriteJobRow,
          $$TagWriteJobsTableFilterComposer,
          $$TagWriteJobsTableOrderingComposer,
          $$TagWriteJobsTableAnnotationComposer,
          $$TagWriteJobsTableCreateCompanionBuilder,
          $$TagWriteJobsTableUpdateCompanionBuilder,
          (
            TagWriteJobRow,
            BaseReferences<_$AppDatabase, $TagWriteJobsTable, TagWriteJobRow>,
          ),
          TagWriteJobRow,
          PrefetchHooks Function()
        > {
  $$TagWriteJobsTableTableManager(_$AppDatabase db, $TagWriteJobsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TagWriteJobsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TagWriteJobsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TagWriteJobsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> trackId = const Value.absent(),
                Value<String> requestId = const Value.absent(),
                Value<String> requestFingerprint = const Value.absent(),
                Value<String> state = const Value.absent(),
                Value<int> baseVersion = const Value.absent(),
                Value<int> targetVersion = const Value.absent(),
                Value<String> fieldsJson = const Value.absent(),
                Value<String> coverAction = const Value.absent(),
                Value<String?> coverStageId = const Value.absent(),
                Value<String?> coverSha256 = const Value.absent(),
                Value<String> rootId = const Value.absent(),
                Value<String> relativePath = const Value.absent(),
                Value<String> tempName = const Value.absent(),
                Value<String> backupName = const Value.absent(),
                Value<String> originalSha256 = const Value.absent(),
                Value<String?> writtenSha256 = const Value.absent(),
                Value<String?> originalVolumeSerialHex = const Value.absent(),
                Value<String?> originalFileIdHex = const Value.absent(),
                Value<String?> finalVolumeSerialHex = const Value.absent(),
                Value<String?> finalFileIdHex = const Value.absent(),
                Value<String?> errorCode = const Value.absent(),
                Value<String?> errorMessage = const Value.absent(),
                Value<int> recovered = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<DateTime?> terminalAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TagWriteJobsCompanion(
                id: id,
                trackId: trackId,
                requestId: requestId,
                requestFingerprint: requestFingerprint,
                state: state,
                baseVersion: baseVersion,
                targetVersion: targetVersion,
                fieldsJson: fieldsJson,
                coverAction: coverAction,
                coverStageId: coverStageId,
                coverSha256: coverSha256,
                rootId: rootId,
                relativePath: relativePath,
                tempName: tempName,
                backupName: backupName,
                originalSha256: originalSha256,
                writtenSha256: writtenSha256,
                originalVolumeSerialHex: originalVolumeSerialHex,
                originalFileIdHex: originalFileIdHex,
                finalVolumeSerialHex: finalVolumeSerialHex,
                finalFileIdHex: finalFileIdHex,
                errorCode: errorCode,
                errorMessage: errorMessage,
                recovered: recovered,
                createdAt: createdAt,
                updatedAt: updatedAt,
                terminalAt: terminalAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String trackId,
                required String requestId,
                required String requestFingerprint,
                required String state,
                required int baseVersion,
                required int targetVersion,
                required String fieldsJson,
                required String coverAction,
                Value<String?> coverStageId = const Value.absent(),
                Value<String?> coverSha256 = const Value.absent(),
                required String rootId,
                required String relativePath,
                required String tempName,
                required String backupName,
                required String originalSha256,
                Value<String?> writtenSha256 = const Value.absent(),
                Value<String?> originalVolumeSerialHex = const Value.absent(),
                Value<String?> originalFileIdHex = const Value.absent(),
                Value<String?> finalVolumeSerialHex = const Value.absent(),
                Value<String?> finalFileIdHex = const Value.absent(),
                Value<String?> errorCode = const Value.absent(),
                Value<String?> errorMessage = const Value.absent(),
                Value<int> recovered = const Value.absent(),
                required DateTime createdAt,
                required DateTime updatedAt,
                Value<DateTime?> terminalAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TagWriteJobsCompanion.insert(
                id: id,
                trackId: trackId,
                requestId: requestId,
                requestFingerprint: requestFingerprint,
                state: state,
                baseVersion: baseVersion,
                targetVersion: targetVersion,
                fieldsJson: fieldsJson,
                coverAction: coverAction,
                coverStageId: coverStageId,
                coverSha256: coverSha256,
                rootId: rootId,
                relativePath: relativePath,
                tempName: tempName,
                backupName: backupName,
                originalSha256: originalSha256,
                writtenSha256: writtenSha256,
                originalVolumeSerialHex: originalVolumeSerialHex,
                originalFileIdHex: originalFileIdHex,
                finalVolumeSerialHex: finalVolumeSerialHex,
                finalFileIdHex: finalFileIdHex,
                errorCode: errorCode,
                errorMessage: errorMessage,
                recovered: recovered,
                createdAt: createdAt,
                updatedAt: updatedAt,
                terminalAt: terminalAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$TagWriteJobsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $TagWriteJobsTable,
      TagWriteJobRow,
      $$TagWriteJobsTableFilterComposer,
      $$TagWriteJobsTableOrderingComposer,
      $$TagWriteJobsTableAnnotationComposer,
      $$TagWriteJobsTableCreateCompanionBuilder,
      $$TagWriteJobsTableUpdateCompanionBuilder,
      (
        TagWriteJobRow,
        BaseReferences<_$AppDatabase, $TagWriteJobsTable, TagWriteJobRow>,
      ),
      TagWriteJobRow,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$LibraryRootsTableTableManager get libraryRoots =>
      $$LibraryRootsTableTableManager(_db, _db.libraryRoots);
  $$TracksTableTableManager get tracks =>
      $$TracksTableTableManager(_db, _db.tracks);
  $$ScanRunsTableTableManager get scanRuns =>
      $$ScanRunsTableTableManager(_db, _db.scanRuns);
  $$LibraryStateTableTableManager get libraryState =>
      $$LibraryStateTableTableManager(_db, _db.libraryState);
  $$PlaybackStatesTableTableManager get playbackStates =>
      $$PlaybackStatesTableTableManager(_db, _db.playbackStates);
  $$PlaylistsTableTableManager get playlists =>
      $$PlaylistsTableTableManager(_db, _db.playlists);
  $$PlaylistItemsTableTableManager get playlistItems =>
      $$PlaylistItemsTableTableManager(_db, _db.playlistItems);
  $$FavoriteTracksTableTableManager get favoriteTracks =>
      $$FavoriteTracksTableTableManager(_db, _db.favoriteTracks);
  $$RecentPlaysTableTableManager get recentPlays =>
      $$RecentPlaysTableTableManager(_db, _db.recentPlays);
  $$UploadSettingsTableTableManager get uploadSettings =>
      $$UploadSettingsTableTableManager(_db, _db.uploadSettings);
  $$UploadTasksTableTableManager get uploadTasks =>
      $$UploadTasksTableTableManager(_db, _db.uploadTasks);
  $$CoverStagesTableTableManager get coverStages =>
      $$CoverStagesTableTableManager(_db, _db.coverStages);
  $$TagWriteJobsTableTableManager get tagWriteJobs =>
      $$TagWriteJobsTableTableManager(_db, _db.tagWriteJobs);
}
