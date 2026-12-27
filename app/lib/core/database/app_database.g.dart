// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $LocalPlaylistsTable extends LocalPlaylists
    with TableInfo<$LocalPlaylistsTable, LocalPlaylist> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalPlaylistsTable(this.attachedDatabase, [this._alias]);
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
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _colorValueMeta = const VerificationMeta(
    'colorValue',
  );
  @override
  late final GeneratedColumn<int> colorValue = GeneratedColumn<int>(
    'color_value',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0xFF00F5D4),
  );
  static const VerificationMeta _iconCodeMeta = const VerificationMeta(
    'iconCode',
  );
  @override
  late final GeneratedColumn<int> iconCode = GeneratedColumn<int>(
    'icon_code',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0xe415),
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
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    description,
    colorValue,
    iconCode,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_playlists';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalPlaylist> instance, {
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
    if (data.containsKey('color_value')) {
      context.handle(
        _colorValueMeta,
        colorValue.isAcceptableOrUnknown(data['color_value']!, _colorValueMeta),
      );
    }
    if (data.containsKey('icon_code')) {
      context.handle(
        _iconCodeMeta,
        iconCode.isAcceptableOrUnknown(data['icon_code']!, _iconCodeMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LocalPlaylist map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalPlaylist(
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
      ),
      colorValue: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}color_value'],
      )!,
      iconCode: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}icon_code'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $LocalPlaylistsTable createAlias(String alias) {
    return $LocalPlaylistsTable(attachedDatabase, alias);
  }
}

class LocalPlaylist extends DataClass implements Insertable<LocalPlaylist> {
  final String id;
  final String name;
  final String? description;
  final int colorValue;
  final int iconCode;
  final DateTime createdAt;
  const LocalPlaylist({
    required this.id,
    required this.name,
    this.description,
    required this.colorValue,
    required this.iconCode,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || description != null) {
      map['description'] = Variable<String>(description);
    }
    map['color_value'] = Variable<int>(colorValue);
    map['icon_code'] = Variable<int>(iconCode);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  LocalPlaylistsCompanion toCompanion(bool nullToAbsent) {
    return LocalPlaylistsCompanion(
      id: Value(id),
      name: Value(name),
      description: description == null && nullToAbsent
          ? const Value.absent()
          : Value(description),
      colorValue: Value(colorValue),
      iconCode: Value(iconCode),
      createdAt: Value(createdAt),
    );
  }

  factory LocalPlaylist.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalPlaylist(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      description: serializer.fromJson<String?>(json['description']),
      colorValue: serializer.fromJson<int>(json['colorValue']),
      iconCode: serializer.fromJson<int>(json['iconCode']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'description': serializer.toJson<String?>(description),
      'colorValue': serializer.toJson<int>(colorValue),
      'iconCode': serializer.toJson<int>(iconCode),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  LocalPlaylist copyWith({
    String? id,
    String? name,
    Value<String?> description = const Value.absent(),
    int? colorValue,
    int? iconCode,
    DateTime? createdAt,
  }) => LocalPlaylist(
    id: id ?? this.id,
    name: name ?? this.name,
    description: description.present ? description.value : this.description,
    colorValue: colorValue ?? this.colorValue,
    iconCode: iconCode ?? this.iconCode,
    createdAt: createdAt ?? this.createdAt,
  );
  LocalPlaylist copyWithCompanion(LocalPlaylistsCompanion data) {
    return LocalPlaylist(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      description: data.description.present
          ? data.description.value
          : this.description,
      colorValue: data.colorValue.present
          ? data.colorValue.value
          : this.colorValue,
      iconCode: data.iconCode.present ? data.iconCode.value : this.iconCode,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalPlaylist(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('description: $description, ')
          ..write('colorValue: $colorValue, ')
          ..write('iconCode: $iconCode, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, name, description, colorValue, iconCode, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalPlaylist &&
          other.id == this.id &&
          other.name == this.name &&
          other.description == this.description &&
          other.colorValue == this.colorValue &&
          other.iconCode == this.iconCode &&
          other.createdAt == this.createdAt);
}

class LocalPlaylistsCompanion extends UpdateCompanion<LocalPlaylist> {
  final Value<String> id;
  final Value<String> name;
  final Value<String?> description;
  final Value<int> colorValue;
  final Value<int> iconCode;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const LocalPlaylistsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.description = const Value.absent(),
    this.colorValue = const Value.absent(),
    this.iconCode = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalPlaylistsCompanion.insert({
    required String id,
    required String name,
    this.description = const Value.absent(),
    this.colorValue = const Value.absent(),
    this.iconCode = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name);
  static Insertable<LocalPlaylist> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? description,
    Expression<int>? colorValue,
    Expression<int>? iconCode,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (description != null) 'description': description,
      if (colorValue != null) 'color_value': colorValue,
      if (iconCode != null) 'icon_code': iconCode,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalPlaylistsCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String?>? description,
    Value<int>? colorValue,
    Value<int>? iconCode,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return LocalPlaylistsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      colorValue: colorValue ?? this.colorValue,
      iconCode: iconCode ?? this.iconCode,
      createdAt: createdAt ?? this.createdAt,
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
    if (colorValue.present) {
      map['color_value'] = Variable<int>(colorValue.value);
    }
    if (iconCode.present) {
      map['icon_code'] = Variable<int>(iconCode.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalPlaylistsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('description: $description, ')
          ..write('colorValue: $colorValue, ')
          ..write('iconCode: $iconCode, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalPlaylistTracksTable extends LocalPlaylistTracks
    with TableInfo<$LocalPlaylistTracksTable, LocalPlaylistTrack> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalPlaylistTracksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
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
  static const VerificationMeta _trackTitleMeta = const VerificationMeta(
    'trackTitle',
  );
  @override
  late final GeneratedColumn<String> trackTitle = GeneratedColumn<String>(
    'track_title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _artistNameMeta = const VerificationMeta(
    'artistName',
  );
  @override
  late final GeneratedColumn<String> artistName = GeneratedColumn<String>(
    'artist_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _albumNameMeta = const VerificationMeta(
    'albumName',
  );
  @override
  late final GeneratedColumn<String> albumName = GeneratedColumn<String>(
    'album_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _durationMsMeta = const VerificationMeta(
    'durationMs',
  );
  @override
  late final GeneratedColumn<int> durationMs = GeneratedColumn<int>(
    'duration_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _coverUrlMeta = const VerificationMeta(
    'coverUrl',
  );
  @override
  late final GeneratedColumn<String> coverUrl = GeneratedColumn<String>(
    'cover_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sourceProviderIdMeta = const VerificationMeta(
    'sourceProviderId',
  );
  @override
  late final GeneratedColumn<String> sourceProviderId = GeneratedColumn<String>(
    'source_provider_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isLosslessMeta = const VerificationMeta(
    'isLossless',
  );
  @override
  late final GeneratedColumn<bool> isLossless = GeneratedColumn<bool>(
    'is_lossless',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_lossless" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _localPathMeta = const VerificationMeta(
    'localPath',
  );
  @override
  late final GeneratedColumn<String> localPath = GeneratedColumn<String>(
    'local_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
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
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    playlistId,
    trackId,
    trackTitle,
    artistName,
    albumName,
    durationMs,
    coverUrl,
    sourceProviderId,
    isLossless,
    localPath,
    sortOrder,
    addedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_playlist_tracks';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalPlaylistTrack> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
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
    if (data.containsKey('track_title')) {
      context.handle(
        _trackTitleMeta,
        trackTitle.isAcceptableOrUnknown(data['track_title']!, _trackTitleMeta),
      );
    } else if (isInserting) {
      context.missing(_trackTitleMeta);
    }
    if (data.containsKey('artist_name')) {
      context.handle(
        _artistNameMeta,
        artistName.isAcceptableOrUnknown(data['artist_name']!, _artistNameMeta),
      );
    } else if (isInserting) {
      context.missing(_artistNameMeta);
    }
    if (data.containsKey('album_name')) {
      context.handle(
        _albumNameMeta,
        albumName.isAcceptableOrUnknown(data['album_name']!, _albumNameMeta),
      );
    } else if (isInserting) {
      context.missing(_albumNameMeta);
    }
    if (data.containsKey('duration_ms')) {
      context.handle(
        _durationMsMeta,
        durationMs.isAcceptableOrUnknown(data['duration_ms']!, _durationMsMeta),
      );
    } else if (isInserting) {
      context.missing(_durationMsMeta);
    }
    if (data.containsKey('cover_url')) {
      context.handle(
        _coverUrlMeta,
        coverUrl.isAcceptableOrUnknown(data['cover_url']!, _coverUrlMeta),
      );
    }
    if (data.containsKey('source_provider_id')) {
      context.handle(
        _sourceProviderIdMeta,
        sourceProviderId.isAcceptableOrUnknown(
          data['source_provider_id']!,
          _sourceProviderIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_sourceProviderIdMeta);
    }
    if (data.containsKey('is_lossless')) {
      context.handle(
        _isLosslessMeta,
        isLossless.isAcceptableOrUnknown(data['is_lossless']!, _isLosslessMeta),
      );
    }
    if (data.containsKey('local_path')) {
      context.handle(
        _localPathMeta,
        localPath.isAcceptableOrUnknown(data['local_path']!, _localPathMeta),
      );
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    if (data.containsKey('added_at')) {
      context.handle(
        _addedAtMeta,
        addedAt.isAcceptableOrUnknown(data['added_at']!, _addedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LocalPlaylistTrack map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalPlaylistTrack(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      playlistId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}playlist_id'],
      )!,
      trackId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}track_id'],
      )!,
      trackTitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}track_title'],
      )!,
      artistName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}artist_name'],
      )!,
      albumName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}album_name'],
      )!,
      durationMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_ms'],
      )!,
      coverUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_url'],
      ),
      sourceProviderId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_provider_id'],
      )!,
      isLossless: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_lossless'],
      )!,
      localPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}local_path'],
      ),
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
      addedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}added_at'],
      )!,
    );
  }

  @override
  $LocalPlaylistTracksTable createAlias(String alias) {
    return $LocalPlaylistTracksTable(attachedDatabase, alias);
  }
}

class LocalPlaylistTrack extends DataClass
    implements Insertable<LocalPlaylistTrack> {
  final String id;
  final String playlistId;
  final String trackId;
  final String trackTitle;
  final String artistName;
  final String albumName;
  final int durationMs;
  final String? coverUrl;
  final String sourceProviderId;
  final bool isLossless;
  final String? localPath;
  final int sortOrder;
  final DateTime addedAt;
  const LocalPlaylistTrack({
    required this.id,
    required this.playlistId,
    required this.trackId,
    required this.trackTitle,
    required this.artistName,
    required this.albumName,
    required this.durationMs,
    this.coverUrl,
    required this.sourceProviderId,
    required this.isLossless,
    this.localPath,
    required this.sortOrder,
    required this.addedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['playlist_id'] = Variable<String>(playlistId);
    map['track_id'] = Variable<String>(trackId);
    map['track_title'] = Variable<String>(trackTitle);
    map['artist_name'] = Variable<String>(artistName);
    map['album_name'] = Variable<String>(albumName);
    map['duration_ms'] = Variable<int>(durationMs);
    if (!nullToAbsent || coverUrl != null) {
      map['cover_url'] = Variable<String>(coverUrl);
    }
    map['source_provider_id'] = Variable<String>(sourceProviderId);
    map['is_lossless'] = Variable<bool>(isLossless);
    if (!nullToAbsent || localPath != null) {
      map['local_path'] = Variable<String>(localPath);
    }
    map['sort_order'] = Variable<int>(sortOrder);
    map['added_at'] = Variable<DateTime>(addedAt);
    return map;
  }

  LocalPlaylistTracksCompanion toCompanion(bool nullToAbsent) {
    return LocalPlaylistTracksCompanion(
      id: Value(id),
      playlistId: Value(playlistId),
      trackId: Value(trackId),
      trackTitle: Value(trackTitle),
      artistName: Value(artistName),
      albumName: Value(albumName),
      durationMs: Value(durationMs),
      coverUrl: coverUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(coverUrl),
      sourceProviderId: Value(sourceProviderId),
      isLossless: Value(isLossless),
      localPath: localPath == null && nullToAbsent
          ? const Value.absent()
          : Value(localPath),
      sortOrder: Value(sortOrder),
      addedAt: Value(addedAt),
    );
  }

  factory LocalPlaylistTrack.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalPlaylistTrack(
      id: serializer.fromJson<String>(json['id']),
      playlistId: serializer.fromJson<String>(json['playlistId']),
      trackId: serializer.fromJson<String>(json['trackId']),
      trackTitle: serializer.fromJson<String>(json['trackTitle']),
      artistName: serializer.fromJson<String>(json['artistName']),
      albumName: serializer.fromJson<String>(json['albumName']),
      durationMs: serializer.fromJson<int>(json['durationMs']),
      coverUrl: serializer.fromJson<String?>(json['coverUrl']),
      sourceProviderId: serializer.fromJson<String>(json['sourceProviderId']),
      isLossless: serializer.fromJson<bool>(json['isLossless']),
      localPath: serializer.fromJson<String?>(json['localPath']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      addedAt: serializer.fromJson<DateTime>(json['addedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'playlistId': serializer.toJson<String>(playlistId),
      'trackId': serializer.toJson<String>(trackId),
      'trackTitle': serializer.toJson<String>(trackTitle),
      'artistName': serializer.toJson<String>(artistName),
      'albumName': serializer.toJson<String>(albumName),
      'durationMs': serializer.toJson<int>(durationMs),
      'coverUrl': serializer.toJson<String?>(coverUrl),
      'sourceProviderId': serializer.toJson<String>(sourceProviderId),
      'isLossless': serializer.toJson<bool>(isLossless),
      'localPath': serializer.toJson<String?>(localPath),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'addedAt': serializer.toJson<DateTime>(addedAt),
    };
  }

  LocalPlaylistTrack copyWith({
    String? id,
    String? playlistId,
    String? trackId,
    String? trackTitle,
    String? artistName,
    String? albumName,
    int? durationMs,
    Value<String?> coverUrl = const Value.absent(),
    String? sourceProviderId,
    bool? isLossless,
    Value<String?> localPath = const Value.absent(),
    int? sortOrder,
    DateTime? addedAt,
  }) => LocalPlaylistTrack(
    id: id ?? this.id,
    playlistId: playlistId ?? this.playlistId,
    trackId: trackId ?? this.trackId,
    trackTitle: trackTitle ?? this.trackTitle,
    artistName: artistName ?? this.artistName,
    albumName: albumName ?? this.albumName,
    durationMs: durationMs ?? this.durationMs,
    coverUrl: coverUrl.present ? coverUrl.value : this.coverUrl,
    sourceProviderId: sourceProviderId ?? this.sourceProviderId,
    isLossless: isLossless ?? this.isLossless,
    localPath: localPath.present ? localPath.value : this.localPath,
    sortOrder: sortOrder ?? this.sortOrder,
    addedAt: addedAt ?? this.addedAt,
  );
  LocalPlaylistTrack copyWithCompanion(LocalPlaylistTracksCompanion data) {
    return LocalPlaylistTrack(
      id: data.id.present ? data.id.value : this.id,
      playlistId: data.playlistId.present
          ? data.playlistId.value
          : this.playlistId,
      trackId: data.trackId.present ? data.trackId.value : this.trackId,
      trackTitle: data.trackTitle.present
          ? data.trackTitle.value
          : this.trackTitle,
      artistName: data.artistName.present
          ? data.artistName.value
          : this.artistName,
      albumName: data.albumName.present ? data.albumName.value : this.albumName,
      durationMs: data.durationMs.present
          ? data.durationMs.value
          : this.durationMs,
      coverUrl: data.coverUrl.present ? data.coverUrl.value : this.coverUrl,
      sourceProviderId: data.sourceProviderId.present
          ? data.sourceProviderId.value
          : this.sourceProviderId,
      isLossless: data.isLossless.present
          ? data.isLossless.value
          : this.isLossless,
      localPath: data.localPath.present ? data.localPath.value : this.localPath,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      addedAt: data.addedAt.present ? data.addedAt.value : this.addedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalPlaylistTrack(')
          ..write('id: $id, ')
          ..write('playlistId: $playlistId, ')
          ..write('trackId: $trackId, ')
          ..write('trackTitle: $trackTitle, ')
          ..write('artistName: $artistName, ')
          ..write('albumName: $albumName, ')
          ..write('durationMs: $durationMs, ')
          ..write('coverUrl: $coverUrl, ')
          ..write('sourceProviderId: $sourceProviderId, ')
          ..write('isLossless: $isLossless, ')
          ..write('localPath: $localPath, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('addedAt: $addedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    playlistId,
    trackId,
    trackTitle,
    artistName,
    albumName,
    durationMs,
    coverUrl,
    sourceProviderId,
    isLossless,
    localPath,
    sortOrder,
    addedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalPlaylistTrack &&
          other.id == this.id &&
          other.playlistId == this.playlistId &&
          other.trackId == this.trackId &&
          other.trackTitle == this.trackTitle &&
          other.artistName == this.artistName &&
          other.albumName == this.albumName &&
          other.durationMs == this.durationMs &&
          other.coverUrl == this.coverUrl &&
          other.sourceProviderId == this.sourceProviderId &&
          other.isLossless == this.isLossless &&
          other.localPath == this.localPath &&
          other.sortOrder == this.sortOrder &&
          other.addedAt == this.addedAt);
}

class LocalPlaylistTracksCompanion extends UpdateCompanion<LocalPlaylistTrack> {
  final Value<String> id;
  final Value<String> playlistId;
  final Value<String> trackId;
  final Value<String> trackTitle;
  final Value<String> artistName;
  final Value<String> albumName;
  final Value<int> durationMs;
  final Value<String?> coverUrl;
  final Value<String> sourceProviderId;
  final Value<bool> isLossless;
  final Value<String?> localPath;
  final Value<int> sortOrder;
  final Value<DateTime> addedAt;
  final Value<int> rowid;
  const LocalPlaylistTracksCompanion({
    this.id = const Value.absent(),
    this.playlistId = const Value.absent(),
    this.trackId = const Value.absent(),
    this.trackTitle = const Value.absent(),
    this.artistName = const Value.absent(),
    this.albumName = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.coverUrl = const Value.absent(),
    this.sourceProviderId = const Value.absent(),
    this.isLossless = const Value.absent(),
    this.localPath = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.addedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalPlaylistTracksCompanion.insert({
    required String id,
    required String playlistId,
    required String trackId,
    required String trackTitle,
    required String artistName,
    required String albumName,
    required int durationMs,
    this.coverUrl = const Value.absent(),
    required String sourceProviderId,
    this.isLossless = const Value.absent(),
    this.localPath = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.addedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       playlistId = Value(playlistId),
       trackId = Value(trackId),
       trackTitle = Value(trackTitle),
       artistName = Value(artistName),
       albumName = Value(albumName),
       durationMs = Value(durationMs),
       sourceProviderId = Value(sourceProviderId);
  static Insertable<LocalPlaylistTrack> custom({
    Expression<String>? id,
    Expression<String>? playlistId,
    Expression<String>? trackId,
    Expression<String>? trackTitle,
    Expression<String>? artistName,
    Expression<String>? albumName,
    Expression<int>? durationMs,
    Expression<String>? coverUrl,
    Expression<String>? sourceProviderId,
    Expression<bool>? isLossless,
    Expression<String>? localPath,
    Expression<int>? sortOrder,
    Expression<DateTime>? addedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (playlistId != null) 'playlist_id': playlistId,
      if (trackId != null) 'track_id': trackId,
      if (trackTitle != null) 'track_title': trackTitle,
      if (artistName != null) 'artist_name': artistName,
      if (albumName != null) 'album_name': albumName,
      if (durationMs != null) 'duration_ms': durationMs,
      if (coverUrl != null) 'cover_url': coverUrl,
      if (sourceProviderId != null) 'source_provider_id': sourceProviderId,
      if (isLossless != null) 'is_lossless': isLossless,
      if (localPath != null) 'local_path': localPath,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (addedAt != null) 'added_at': addedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalPlaylistTracksCompanion copyWith({
    Value<String>? id,
    Value<String>? playlistId,
    Value<String>? trackId,
    Value<String>? trackTitle,
    Value<String>? artistName,
    Value<String>? albumName,
    Value<int>? durationMs,
    Value<String?>? coverUrl,
    Value<String>? sourceProviderId,
    Value<bool>? isLossless,
    Value<String?>? localPath,
    Value<int>? sortOrder,
    Value<DateTime>? addedAt,
    Value<int>? rowid,
  }) {
    return LocalPlaylistTracksCompanion(
      id: id ?? this.id,
      playlistId: playlistId ?? this.playlistId,
      trackId: trackId ?? this.trackId,
      trackTitle: trackTitle ?? this.trackTitle,
      artistName: artistName ?? this.artistName,
      albumName: albumName ?? this.albumName,
      durationMs: durationMs ?? this.durationMs,
      coverUrl: coverUrl ?? this.coverUrl,
      sourceProviderId: sourceProviderId ?? this.sourceProviderId,
      isLossless: isLossless ?? this.isLossless,
      localPath: localPath ?? this.localPath,
      sortOrder: sortOrder ?? this.sortOrder,
      addedAt: addedAt ?? this.addedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (playlistId.present) {
      map['playlist_id'] = Variable<String>(playlistId.value);
    }
    if (trackId.present) {
      map['track_id'] = Variable<String>(trackId.value);
    }
    if (trackTitle.present) {
      map['track_title'] = Variable<String>(trackTitle.value);
    }
    if (artistName.present) {
      map['artist_name'] = Variable<String>(artistName.value);
    }
    if (albumName.present) {
      map['album_name'] = Variable<String>(albumName.value);
    }
    if (durationMs.present) {
      map['duration_ms'] = Variable<int>(durationMs.value);
    }
    if (coverUrl.present) {
      map['cover_url'] = Variable<String>(coverUrl.value);
    }
    if (sourceProviderId.present) {
      map['source_provider_id'] = Variable<String>(sourceProviderId.value);
    }
    if (isLossless.present) {
      map['is_lossless'] = Variable<bool>(isLossless.value);
    }
    if (localPath.present) {
      map['local_path'] = Variable<String>(localPath.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (addedAt.present) {
      map['added_at'] = Variable<DateTime>(addedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalPlaylistTracksCompanion(')
          ..write('id: $id, ')
          ..write('playlistId: $playlistId, ')
          ..write('trackId: $trackId, ')
          ..write('trackTitle: $trackTitle, ')
          ..write('artistName: $artistName, ')
          ..write('albumName: $albumName, ')
          ..write('durationMs: $durationMs, ')
          ..write('coverUrl: $coverUrl, ')
          ..write('sourceProviderId: $sourceProviderId, ')
          ..write('isLossless: $isLossless, ')
          ..write('localPath: $localPath, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('addedAt: $addedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalLikedTracksTable extends LocalLikedTracks
    with TableInfo<$LocalLikedTracksTable, LocalLikedTrack> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalLikedTracksTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _artistNameMeta = const VerificationMeta(
    'artistName',
  );
  @override
  late final GeneratedColumn<String> artistName = GeneratedColumn<String>(
    'artist_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _albumNameMeta = const VerificationMeta(
    'albumName',
  );
  @override
  late final GeneratedColumn<String> albumName = GeneratedColumn<String>(
    'album_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _durationMsMeta = const VerificationMeta(
    'durationMs',
  );
  @override
  late final GeneratedColumn<int> durationMs = GeneratedColumn<int>(
    'duration_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _coverUrlMeta = const VerificationMeta(
    'coverUrl',
  );
  @override
  late final GeneratedColumn<String> coverUrl = GeneratedColumn<String>(
    'cover_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sourceProviderIdMeta = const VerificationMeta(
    'sourceProviderId',
  );
  @override
  late final GeneratedColumn<String> sourceProviderId = GeneratedColumn<String>(
    'source_provider_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isLosslessMeta = const VerificationMeta(
    'isLossless',
  );
  @override
  late final GeneratedColumn<bool> isLossless = GeneratedColumn<bool>(
    'is_lossless',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_lossless" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _localPathMeta = const VerificationMeta(
    'localPath',
  );
  @override
  late final GeneratedColumn<String> localPath = GeneratedColumn<String>(
    'local_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _likedAtMeta = const VerificationMeta(
    'likedAt',
  );
  @override
  late final GeneratedColumn<DateTime> likedAt = GeneratedColumn<DateTime>(
    'liked_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    trackId,
    title,
    artistName,
    albumName,
    durationMs,
    coverUrl,
    sourceProviderId,
    isLossless,
    localPath,
    likedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_liked_tracks';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalLikedTrack> instance, {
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
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('artist_name')) {
      context.handle(
        _artistNameMeta,
        artistName.isAcceptableOrUnknown(data['artist_name']!, _artistNameMeta),
      );
    } else if (isInserting) {
      context.missing(_artistNameMeta);
    }
    if (data.containsKey('album_name')) {
      context.handle(
        _albumNameMeta,
        albumName.isAcceptableOrUnknown(data['album_name']!, _albumNameMeta),
      );
    } else if (isInserting) {
      context.missing(_albumNameMeta);
    }
    if (data.containsKey('duration_ms')) {
      context.handle(
        _durationMsMeta,
        durationMs.isAcceptableOrUnknown(data['duration_ms']!, _durationMsMeta),
      );
    } else if (isInserting) {
      context.missing(_durationMsMeta);
    }
    if (data.containsKey('cover_url')) {
      context.handle(
        _coverUrlMeta,
        coverUrl.isAcceptableOrUnknown(data['cover_url']!, _coverUrlMeta),
      );
    }
    if (data.containsKey('source_provider_id')) {
      context.handle(
        _sourceProviderIdMeta,
        sourceProviderId.isAcceptableOrUnknown(
          data['source_provider_id']!,
          _sourceProviderIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_sourceProviderIdMeta);
    }
    if (data.containsKey('is_lossless')) {
      context.handle(
        _isLosslessMeta,
        isLossless.isAcceptableOrUnknown(data['is_lossless']!, _isLosslessMeta),
      );
    }
    if (data.containsKey('local_path')) {
      context.handle(
        _localPathMeta,
        localPath.isAcceptableOrUnknown(data['local_path']!, _localPathMeta),
      );
    }
    if (data.containsKey('liked_at')) {
      context.handle(
        _likedAtMeta,
        likedAt.isAcceptableOrUnknown(data['liked_at']!, _likedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {trackId};
  @override
  LocalLikedTrack map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalLikedTrack(
      trackId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}track_id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      artistName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}artist_name'],
      )!,
      albumName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}album_name'],
      )!,
      durationMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_ms'],
      )!,
      coverUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_url'],
      ),
      sourceProviderId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_provider_id'],
      )!,
      isLossless: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_lossless'],
      )!,
      localPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}local_path'],
      ),
      likedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}liked_at'],
      )!,
    );
  }

  @override
  $LocalLikedTracksTable createAlias(String alias) {
    return $LocalLikedTracksTable(attachedDatabase, alias);
  }
}

class LocalLikedTrack extends DataClass implements Insertable<LocalLikedTrack> {
  final String trackId;
  final String title;
  final String artistName;
  final String albumName;
  final int durationMs;
  final String? coverUrl;
  final String sourceProviderId;
  final bool isLossless;
  final String? localPath;
  final DateTime likedAt;
  const LocalLikedTrack({
    required this.trackId,
    required this.title,
    required this.artistName,
    required this.albumName,
    required this.durationMs,
    this.coverUrl,
    required this.sourceProviderId,
    required this.isLossless,
    this.localPath,
    required this.likedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['track_id'] = Variable<String>(trackId);
    map['title'] = Variable<String>(title);
    map['artist_name'] = Variable<String>(artistName);
    map['album_name'] = Variable<String>(albumName);
    map['duration_ms'] = Variable<int>(durationMs);
    if (!nullToAbsent || coverUrl != null) {
      map['cover_url'] = Variable<String>(coverUrl);
    }
    map['source_provider_id'] = Variable<String>(sourceProviderId);
    map['is_lossless'] = Variable<bool>(isLossless);
    if (!nullToAbsent || localPath != null) {
      map['local_path'] = Variable<String>(localPath);
    }
    map['liked_at'] = Variable<DateTime>(likedAt);
    return map;
  }

  LocalLikedTracksCompanion toCompanion(bool nullToAbsent) {
    return LocalLikedTracksCompanion(
      trackId: Value(trackId),
      title: Value(title),
      artistName: Value(artistName),
      albumName: Value(albumName),
      durationMs: Value(durationMs),
      coverUrl: coverUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(coverUrl),
      sourceProviderId: Value(sourceProviderId),
      isLossless: Value(isLossless),
      localPath: localPath == null && nullToAbsent
          ? const Value.absent()
          : Value(localPath),
      likedAt: Value(likedAt),
    );
  }

  factory LocalLikedTrack.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalLikedTrack(
      trackId: serializer.fromJson<String>(json['trackId']),
      title: serializer.fromJson<String>(json['title']),
      artistName: serializer.fromJson<String>(json['artistName']),
      albumName: serializer.fromJson<String>(json['albumName']),
      durationMs: serializer.fromJson<int>(json['durationMs']),
      coverUrl: serializer.fromJson<String?>(json['coverUrl']),
      sourceProviderId: serializer.fromJson<String>(json['sourceProviderId']),
      isLossless: serializer.fromJson<bool>(json['isLossless']),
      localPath: serializer.fromJson<String?>(json['localPath']),
      likedAt: serializer.fromJson<DateTime>(json['likedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'trackId': serializer.toJson<String>(trackId),
      'title': serializer.toJson<String>(title),
      'artistName': serializer.toJson<String>(artistName),
      'albumName': serializer.toJson<String>(albumName),
      'durationMs': serializer.toJson<int>(durationMs),
      'coverUrl': serializer.toJson<String?>(coverUrl),
      'sourceProviderId': serializer.toJson<String>(sourceProviderId),
      'isLossless': serializer.toJson<bool>(isLossless),
      'localPath': serializer.toJson<String?>(localPath),
      'likedAt': serializer.toJson<DateTime>(likedAt),
    };
  }

  LocalLikedTrack copyWith({
    String? trackId,
    String? title,
    String? artistName,
    String? albumName,
    int? durationMs,
    Value<String?> coverUrl = const Value.absent(),
    String? sourceProviderId,
    bool? isLossless,
    Value<String?> localPath = const Value.absent(),
    DateTime? likedAt,
  }) => LocalLikedTrack(
    trackId: trackId ?? this.trackId,
    title: title ?? this.title,
    artistName: artistName ?? this.artistName,
    albumName: albumName ?? this.albumName,
    durationMs: durationMs ?? this.durationMs,
    coverUrl: coverUrl.present ? coverUrl.value : this.coverUrl,
    sourceProviderId: sourceProviderId ?? this.sourceProviderId,
    isLossless: isLossless ?? this.isLossless,
    localPath: localPath.present ? localPath.value : this.localPath,
    likedAt: likedAt ?? this.likedAt,
  );
  LocalLikedTrack copyWithCompanion(LocalLikedTracksCompanion data) {
    return LocalLikedTrack(
      trackId: data.trackId.present ? data.trackId.value : this.trackId,
      title: data.title.present ? data.title.value : this.title,
      artistName: data.artistName.present
          ? data.artistName.value
          : this.artistName,
      albumName: data.albumName.present ? data.albumName.value : this.albumName,
      durationMs: data.durationMs.present
          ? data.durationMs.value
          : this.durationMs,
      coverUrl: data.coverUrl.present ? data.coverUrl.value : this.coverUrl,
      sourceProviderId: data.sourceProviderId.present
          ? data.sourceProviderId.value
          : this.sourceProviderId,
      isLossless: data.isLossless.present
          ? data.isLossless.value
          : this.isLossless,
      localPath: data.localPath.present ? data.localPath.value : this.localPath,
      likedAt: data.likedAt.present ? data.likedAt.value : this.likedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalLikedTrack(')
          ..write('trackId: $trackId, ')
          ..write('title: $title, ')
          ..write('artistName: $artistName, ')
          ..write('albumName: $albumName, ')
          ..write('durationMs: $durationMs, ')
          ..write('coverUrl: $coverUrl, ')
          ..write('sourceProviderId: $sourceProviderId, ')
          ..write('isLossless: $isLossless, ')
          ..write('localPath: $localPath, ')
          ..write('likedAt: $likedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    trackId,
    title,
    artistName,
    albumName,
    durationMs,
    coverUrl,
    sourceProviderId,
    isLossless,
    localPath,
    likedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalLikedTrack &&
          other.trackId == this.trackId &&
          other.title == this.title &&
          other.artistName == this.artistName &&
          other.albumName == this.albumName &&
          other.durationMs == this.durationMs &&
          other.coverUrl == this.coverUrl &&
          other.sourceProviderId == this.sourceProviderId &&
          other.isLossless == this.isLossless &&
          other.localPath == this.localPath &&
          other.likedAt == this.likedAt);
}

class LocalLikedTracksCompanion extends UpdateCompanion<LocalLikedTrack> {
  final Value<String> trackId;
  final Value<String> title;
  final Value<String> artistName;
  final Value<String> albumName;
  final Value<int> durationMs;
  final Value<String?> coverUrl;
  final Value<String> sourceProviderId;
  final Value<bool> isLossless;
  final Value<String?> localPath;
  final Value<DateTime> likedAt;
  final Value<int> rowid;
  const LocalLikedTracksCompanion({
    this.trackId = const Value.absent(),
    this.title = const Value.absent(),
    this.artistName = const Value.absent(),
    this.albumName = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.coverUrl = const Value.absent(),
    this.sourceProviderId = const Value.absent(),
    this.isLossless = const Value.absent(),
    this.localPath = const Value.absent(),
    this.likedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalLikedTracksCompanion.insert({
    required String trackId,
    required String title,
    required String artistName,
    required String albumName,
    required int durationMs,
    this.coverUrl = const Value.absent(),
    required String sourceProviderId,
    this.isLossless = const Value.absent(),
    this.localPath = const Value.absent(),
    this.likedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : trackId = Value(trackId),
       title = Value(title),
       artistName = Value(artistName),
       albumName = Value(albumName),
       durationMs = Value(durationMs),
       sourceProviderId = Value(sourceProviderId);
  static Insertable<LocalLikedTrack> custom({
    Expression<String>? trackId,
    Expression<String>? title,
    Expression<String>? artistName,
    Expression<String>? albumName,
    Expression<int>? durationMs,
    Expression<String>? coverUrl,
    Expression<String>? sourceProviderId,
    Expression<bool>? isLossless,
    Expression<String>? localPath,
    Expression<DateTime>? likedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (trackId != null) 'track_id': trackId,
      if (title != null) 'title': title,
      if (artistName != null) 'artist_name': artistName,
      if (albumName != null) 'album_name': albumName,
      if (durationMs != null) 'duration_ms': durationMs,
      if (coverUrl != null) 'cover_url': coverUrl,
      if (sourceProviderId != null) 'source_provider_id': sourceProviderId,
      if (isLossless != null) 'is_lossless': isLossless,
      if (localPath != null) 'local_path': localPath,
      if (likedAt != null) 'liked_at': likedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalLikedTracksCompanion copyWith({
    Value<String>? trackId,
    Value<String>? title,
    Value<String>? artistName,
    Value<String>? albumName,
    Value<int>? durationMs,
    Value<String?>? coverUrl,
    Value<String>? sourceProviderId,
    Value<bool>? isLossless,
    Value<String?>? localPath,
    Value<DateTime>? likedAt,
    Value<int>? rowid,
  }) {
    return LocalLikedTracksCompanion(
      trackId: trackId ?? this.trackId,
      title: title ?? this.title,
      artistName: artistName ?? this.artistName,
      albumName: albumName ?? this.albumName,
      durationMs: durationMs ?? this.durationMs,
      coverUrl: coverUrl ?? this.coverUrl,
      sourceProviderId: sourceProviderId ?? this.sourceProviderId,
      isLossless: isLossless ?? this.isLossless,
      localPath: localPath ?? this.localPath,
      likedAt: likedAt ?? this.likedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (trackId.present) {
      map['track_id'] = Variable<String>(trackId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (artistName.present) {
      map['artist_name'] = Variable<String>(artistName.value);
    }
    if (albumName.present) {
      map['album_name'] = Variable<String>(albumName.value);
    }
    if (durationMs.present) {
      map['duration_ms'] = Variable<int>(durationMs.value);
    }
    if (coverUrl.present) {
      map['cover_url'] = Variable<String>(coverUrl.value);
    }
    if (sourceProviderId.present) {
      map['source_provider_id'] = Variable<String>(sourceProviderId.value);
    }
    if (isLossless.present) {
      map['is_lossless'] = Variable<bool>(isLossless.value);
    }
    if (localPath.present) {
      map['local_path'] = Variable<String>(localPath.value);
    }
    if (likedAt.present) {
      map['liked_at'] = Variable<DateTime>(likedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalLikedTracksCompanion(')
          ..write('trackId: $trackId, ')
          ..write('title: $title, ')
          ..write('artistName: $artistName, ')
          ..write('albumName: $albumName, ')
          ..write('durationMs: $durationMs, ')
          ..write('coverUrl: $coverUrl, ')
          ..write('sourceProviderId: $sourceProviderId, ')
          ..write('isLossless: $isLossless, ')
          ..write('localPath: $localPath, ')
          ..write('likedAt: $likedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ListeningEventsTable extends ListeningEvents
    with TableInfo<$ListeningEventsTable, ListeningEvent> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ListeningEventsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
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
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _artistNameMeta = const VerificationMeta(
    'artistName',
  );
  @override
  late final GeneratedColumn<String> artistName = GeneratedColumn<String>(
    'artist_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _albumNameMeta = const VerificationMeta(
    'albumName',
  );
  @override
  late final GeneratedColumn<String> albumName = GeneratedColumn<String>(
    'album_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _coverUrlMeta = const VerificationMeta(
    'coverUrl',
  );
  @override
  late final GeneratedColumn<String> coverUrl = GeneratedColumn<String>(
    'cover_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _durationMsMeta = const VerificationMeta(
    'durationMs',
  );
  @override
  late final GeneratedColumn<int> durationMs = GeneratedColumn<int>(
    'duration_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _sourceProviderIdMeta = const VerificationMeta(
    'sourceProviderId',
  );
  @override
  late final GeneratedColumn<String> sourceProviderId = GeneratedColumn<String>(
    'source_provider_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _eventTypeMeta = const VerificationMeta(
    'eventType',
  );
  @override
  late final GeneratedColumn<String> eventType = GeneratedColumn<String>(
    'event_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _playbackFractionMeta = const VerificationMeta(
    'playbackFraction',
  );
  @override
  late final GeneratedColumn<double> playbackFraction = GeneratedColumn<double>(
    'playback_fraction',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0.0),
  );
  static const VerificationMeta _dwellSecondsMeta = const VerificationMeta(
    'dwellSeconds',
  );
  @override
  late final GeneratedColumn<int> dwellSeconds = GeneratedColumn<int>(
    'dwell_seconds',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _timestampMeta = const VerificationMeta(
    'timestamp',
  );
  @override
  late final GeneratedColumn<DateTime> timestamp = GeneratedColumn<DateTime>(
    'timestamp',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  static const VerificationMeta _contextMeta = const VerificationMeta(
    'context',
  );
  @override
  late final GeneratedColumn<String> context = GeneratedColumn<String>(
    'context',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    trackId,
    title,
    artistName,
    albumName,
    coverUrl,
    durationMs,
    sourceProviderId,
    eventType,
    playbackFraction,
    dwellSeconds,
    timestamp,
    context,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'listening_events';
  @override
  VerificationContext validateIntegrity(
    Insertable<ListeningEvent> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('track_id')) {
      context.handle(
        _trackIdMeta,
        trackId.isAcceptableOrUnknown(data['track_id']!, _trackIdMeta),
      );
    } else if (isInserting) {
      context.missing(_trackIdMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('artist_name')) {
      context.handle(
        _artistNameMeta,
        artistName.isAcceptableOrUnknown(data['artist_name']!, _artistNameMeta),
      );
    } else if (isInserting) {
      context.missing(_artistNameMeta);
    }
    if (data.containsKey('album_name')) {
      context.handle(
        _albumNameMeta,
        albumName.isAcceptableOrUnknown(data['album_name']!, _albumNameMeta),
      );
    }
    if (data.containsKey('cover_url')) {
      context.handle(
        _coverUrlMeta,
        coverUrl.isAcceptableOrUnknown(data['cover_url']!, _coverUrlMeta),
      );
    }
    if (data.containsKey('duration_ms')) {
      context.handle(
        _durationMsMeta,
        durationMs.isAcceptableOrUnknown(data['duration_ms']!, _durationMsMeta),
      );
    }
    if (data.containsKey('source_provider_id')) {
      context.handle(
        _sourceProviderIdMeta,
        sourceProviderId.isAcceptableOrUnknown(
          data['source_provider_id']!,
          _sourceProviderIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_sourceProviderIdMeta);
    }
    if (data.containsKey('event_type')) {
      context.handle(
        _eventTypeMeta,
        eventType.isAcceptableOrUnknown(data['event_type']!, _eventTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_eventTypeMeta);
    }
    if (data.containsKey('playback_fraction')) {
      context.handle(
        _playbackFractionMeta,
        playbackFraction.isAcceptableOrUnknown(
          data['playback_fraction']!,
          _playbackFractionMeta,
        ),
      );
    }
    if (data.containsKey('dwell_seconds')) {
      context.handle(
        _dwellSecondsMeta,
        dwellSeconds.isAcceptableOrUnknown(
          data['dwell_seconds']!,
          _dwellSecondsMeta,
        ),
      );
    }
    if (data.containsKey('timestamp')) {
      context.handle(
        _timestampMeta,
        timestamp.isAcceptableOrUnknown(data['timestamp']!, _timestampMeta),
      );
    }
    if (data.containsKey('context')) {
      context.handle(
        _contextMeta,
        this.context.isAcceptableOrUnknown(data['context']!, _contextMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ListeningEvent map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ListeningEvent(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      trackId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}track_id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      artistName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}artist_name'],
      )!,
      albumName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}album_name'],
      ),
      coverUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_url'],
      ),
      durationMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_ms'],
      )!,
      sourceProviderId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_provider_id'],
      )!,
      eventType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}event_type'],
      )!,
      playbackFraction: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}playback_fraction'],
      )!,
      dwellSeconds: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}dwell_seconds'],
      )!,
      timestamp: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}timestamp'],
      )!,
      context: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}context'],
      ),
    );
  }

  @override
  $ListeningEventsTable createAlias(String alias) {
    return $ListeningEventsTable(attachedDatabase, alias);
  }
}

class ListeningEvent extends DataClass implements Insertable<ListeningEvent> {
  final int id;
  final String trackId;
  final String title;
  final String artistName;
  final String? albumName;
  final String? coverUrl;
  final int durationMs;
  final String sourceProviderId;
  final String eventType;
  final double playbackFraction;
  final int dwellSeconds;
  final DateTime timestamp;
  final String? context;
  const ListeningEvent({
    required this.id,
    required this.trackId,
    required this.title,
    required this.artistName,
    this.albumName,
    this.coverUrl,
    required this.durationMs,
    required this.sourceProviderId,
    required this.eventType,
    required this.playbackFraction,
    required this.dwellSeconds,
    required this.timestamp,
    this.context,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['track_id'] = Variable<String>(trackId);
    map['title'] = Variable<String>(title);
    map['artist_name'] = Variable<String>(artistName);
    if (!nullToAbsent || albumName != null) {
      map['album_name'] = Variable<String>(albumName);
    }
    if (!nullToAbsent || coverUrl != null) {
      map['cover_url'] = Variable<String>(coverUrl);
    }
    map['duration_ms'] = Variable<int>(durationMs);
    map['source_provider_id'] = Variable<String>(sourceProviderId);
    map['event_type'] = Variable<String>(eventType);
    map['playback_fraction'] = Variable<double>(playbackFraction);
    map['dwell_seconds'] = Variable<int>(dwellSeconds);
    map['timestamp'] = Variable<DateTime>(timestamp);
    if (!nullToAbsent || context != null) {
      map['context'] = Variable<String>(context);
    }
    return map;
  }

  ListeningEventsCompanion toCompanion(bool nullToAbsent) {
    return ListeningEventsCompanion(
      id: Value(id),
      trackId: Value(trackId),
      title: Value(title),
      artistName: Value(artistName),
      albumName: albumName == null && nullToAbsent
          ? const Value.absent()
          : Value(albumName),
      coverUrl: coverUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(coverUrl),
      durationMs: Value(durationMs),
      sourceProviderId: Value(sourceProviderId),
      eventType: Value(eventType),
      playbackFraction: Value(playbackFraction),
      dwellSeconds: Value(dwellSeconds),
      timestamp: Value(timestamp),
      context: context == null && nullToAbsent
          ? const Value.absent()
          : Value(context),
    );
  }

  factory ListeningEvent.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ListeningEvent(
      id: serializer.fromJson<int>(json['id']),
      trackId: serializer.fromJson<String>(json['trackId']),
      title: serializer.fromJson<String>(json['title']),
      artistName: serializer.fromJson<String>(json['artistName']),
      albumName: serializer.fromJson<String?>(json['albumName']),
      coverUrl: serializer.fromJson<String?>(json['coverUrl']),
      durationMs: serializer.fromJson<int>(json['durationMs']),
      sourceProviderId: serializer.fromJson<String>(json['sourceProviderId']),
      eventType: serializer.fromJson<String>(json['eventType']),
      playbackFraction: serializer.fromJson<double>(json['playbackFraction']),
      dwellSeconds: serializer.fromJson<int>(json['dwellSeconds']),
      timestamp: serializer.fromJson<DateTime>(json['timestamp']),
      context: serializer.fromJson<String?>(json['context']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'trackId': serializer.toJson<String>(trackId),
      'title': serializer.toJson<String>(title),
      'artistName': serializer.toJson<String>(artistName),
      'albumName': serializer.toJson<String?>(albumName),
      'coverUrl': serializer.toJson<String?>(coverUrl),
      'durationMs': serializer.toJson<int>(durationMs),
      'sourceProviderId': serializer.toJson<String>(sourceProviderId),
      'eventType': serializer.toJson<String>(eventType),
      'playbackFraction': serializer.toJson<double>(playbackFraction),
      'dwellSeconds': serializer.toJson<int>(dwellSeconds),
      'timestamp': serializer.toJson<DateTime>(timestamp),
      'context': serializer.toJson<String?>(context),
    };
  }

  ListeningEvent copyWith({
    int? id,
    String? trackId,
    String? title,
    String? artistName,
    Value<String?> albumName = const Value.absent(),
    Value<String?> coverUrl = const Value.absent(),
    int? durationMs,
    String? sourceProviderId,
    String? eventType,
    double? playbackFraction,
    int? dwellSeconds,
    DateTime? timestamp,
    Value<String?> context = const Value.absent(),
  }) => ListeningEvent(
    id: id ?? this.id,
    trackId: trackId ?? this.trackId,
    title: title ?? this.title,
    artistName: artistName ?? this.artistName,
    albumName: albumName.present ? albumName.value : this.albumName,
    coverUrl: coverUrl.present ? coverUrl.value : this.coverUrl,
    durationMs: durationMs ?? this.durationMs,
    sourceProviderId: sourceProviderId ?? this.sourceProviderId,
    eventType: eventType ?? this.eventType,
    playbackFraction: playbackFraction ?? this.playbackFraction,
    dwellSeconds: dwellSeconds ?? this.dwellSeconds,
    timestamp: timestamp ?? this.timestamp,
    context: context.present ? context.value : this.context,
  );
  ListeningEvent copyWithCompanion(ListeningEventsCompanion data) {
    return ListeningEvent(
      id: data.id.present ? data.id.value : this.id,
      trackId: data.trackId.present ? data.trackId.value : this.trackId,
      title: data.title.present ? data.title.value : this.title,
      artistName: data.artistName.present
          ? data.artistName.value
          : this.artistName,
      albumName: data.albumName.present ? data.albumName.value : this.albumName,
      coverUrl: data.coverUrl.present ? data.coverUrl.value : this.coverUrl,
      durationMs: data.durationMs.present
          ? data.durationMs.value
          : this.durationMs,
      sourceProviderId: data.sourceProviderId.present
          ? data.sourceProviderId.value
          : this.sourceProviderId,
      eventType: data.eventType.present ? data.eventType.value : this.eventType,
      playbackFraction: data.playbackFraction.present
          ? data.playbackFraction.value
          : this.playbackFraction,
      dwellSeconds: data.dwellSeconds.present
          ? data.dwellSeconds.value
          : this.dwellSeconds,
      timestamp: data.timestamp.present ? data.timestamp.value : this.timestamp,
      context: data.context.present ? data.context.value : this.context,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ListeningEvent(')
          ..write('id: $id, ')
          ..write('trackId: $trackId, ')
          ..write('title: $title, ')
          ..write('artistName: $artistName, ')
          ..write('albumName: $albumName, ')
          ..write('coverUrl: $coverUrl, ')
          ..write('durationMs: $durationMs, ')
          ..write('sourceProviderId: $sourceProviderId, ')
          ..write('eventType: $eventType, ')
          ..write('playbackFraction: $playbackFraction, ')
          ..write('dwellSeconds: $dwellSeconds, ')
          ..write('timestamp: $timestamp, ')
          ..write('context: $context')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    trackId,
    title,
    artistName,
    albumName,
    coverUrl,
    durationMs,
    sourceProviderId,
    eventType,
    playbackFraction,
    dwellSeconds,
    timestamp,
    context,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ListeningEvent &&
          other.id == this.id &&
          other.trackId == this.trackId &&
          other.title == this.title &&
          other.artistName == this.artistName &&
          other.albumName == this.albumName &&
          other.coverUrl == this.coverUrl &&
          other.durationMs == this.durationMs &&
          other.sourceProviderId == this.sourceProviderId &&
          other.eventType == this.eventType &&
          other.playbackFraction == this.playbackFraction &&
          other.dwellSeconds == this.dwellSeconds &&
          other.timestamp == this.timestamp &&
          other.context == this.context);
}

class ListeningEventsCompanion extends UpdateCompanion<ListeningEvent> {
  final Value<int> id;
  final Value<String> trackId;
  final Value<String> title;
  final Value<String> artistName;
  final Value<String?> albumName;
  final Value<String?> coverUrl;
  final Value<int> durationMs;
  final Value<String> sourceProviderId;
  final Value<String> eventType;
  final Value<double> playbackFraction;
  final Value<int> dwellSeconds;
  final Value<DateTime> timestamp;
  final Value<String?> context;
  const ListeningEventsCompanion({
    this.id = const Value.absent(),
    this.trackId = const Value.absent(),
    this.title = const Value.absent(),
    this.artistName = const Value.absent(),
    this.albumName = const Value.absent(),
    this.coverUrl = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.sourceProviderId = const Value.absent(),
    this.eventType = const Value.absent(),
    this.playbackFraction = const Value.absent(),
    this.dwellSeconds = const Value.absent(),
    this.timestamp = const Value.absent(),
    this.context = const Value.absent(),
  });
  ListeningEventsCompanion.insert({
    this.id = const Value.absent(),
    required String trackId,
    required String title,
    required String artistName,
    this.albumName = const Value.absent(),
    this.coverUrl = const Value.absent(),
    this.durationMs = const Value.absent(),
    required String sourceProviderId,
    required String eventType,
    this.playbackFraction = const Value.absent(),
    this.dwellSeconds = const Value.absent(),
    this.timestamp = const Value.absent(),
    this.context = const Value.absent(),
  }) : trackId = Value(trackId),
       title = Value(title),
       artistName = Value(artistName),
       sourceProviderId = Value(sourceProviderId),
       eventType = Value(eventType);
  static Insertable<ListeningEvent> custom({
    Expression<int>? id,
    Expression<String>? trackId,
    Expression<String>? title,
    Expression<String>? artistName,
    Expression<String>? albumName,
    Expression<String>? coverUrl,
    Expression<int>? durationMs,
    Expression<String>? sourceProviderId,
    Expression<String>? eventType,
    Expression<double>? playbackFraction,
    Expression<int>? dwellSeconds,
    Expression<DateTime>? timestamp,
    Expression<String>? context,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (trackId != null) 'track_id': trackId,
      if (title != null) 'title': title,
      if (artistName != null) 'artist_name': artistName,
      if (albumName != null) 'album_name': albumName,
      if (coverUrl != null) 'cover_url': coverUrl,
      if (durationMs != null) 'duration_ms': durationMs,
      if (sourceProviderId != null) 'source_provider_id': sourceProviderId,
      if (eventType != null) 'event_type': eventType,
      if (playbackFraction != null) 'playback_fraction': playbackFraction,
      if (dwellSeconds != null) 'dwell_seconds': dwellSeconds,
      if (timestamp != null) 'timestamp': timestamp,
      if (context != null) 'context': context,
    });
  }

  ListeningEventsCompanion copyWith({
    Value<int>? id,
    Value<String>? trackId,
    Value<String>? title,
    Value<String>? artistName,
    Value<String?>? albumName,
    Value<String?>? coverUrl,
    Value<int>? durationMs,
    Value<String>? sourceProviderId,
    Value<String>? eventType,
    Value<double>? playbackFraction,
    Value<int>? dwellSeconds,
    Value<DateTime>? timestamp,
    Value<String?>? context,
  }) {
    return ListeningEventsCompanion(
      id: id ?? this.id,
      trackId: trackId ?? this.trackId,
      title: title ?? this.title,
      artistName: artistName ?? this.artistName,
      albumName: albumName ?? this.albumName,
      coverUrl: coverUrl ?? this.coverUrl,
      durationMs: durationMs ?? this.durationMs,
      sourceProviderId: sourceProviderId ?? this.sourceProviderId,
      eventType: eventType ?? this.eventType,
      playbackFraction: playbackFraction ?? this.playbackFraction,
      dwellSeconds: dwellSeconds ?? this.dwellSeconds,
      timestamp: timestamp ?? this.timestamp,
      context: context ?? this.context,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (trackId.present) {
      map['track_id'] = Variable<String>(trackId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (artistName.present) {
      map['artist_name'] = Variable<String>(artistName.value);
    }
    if (albumName.present) {
      map['album_name'] = Variable<String>(albumName.value);
    }
    if (coverUrl.present) {
      map['cover_url'] = Variable<String>(coverUrl.value);
    }
    if (durationMs.present) {
      map['duration_ms'] = Variable<int>(durationMs.value);
    }
    if (sourceProviderId.present) {
      map['source_provider_id'] = Variable<String>(sourceProviderId.value);
    }
    if (eventType.present) {
      map['event_type'] = Variable<String>(eventType.value);
    }
    if (playbackFraction.present) {
      map['playback_fraction'] = Variable<double>(playbackFraction.value);
    }
    if (dwellSeconds.present) {
      map['dwell_seconds'] = Variable<int>(dwellSeconds.value);
    }
    if (timestamp.present) {
      map['timestamp'] = Variable<DateTime>(timestamp.value);
    }
    if (context.present) {
      map['context'] = Variable<String>(context.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ListeningEventsCompanion(')
          ..write('id: $id, ')
          ..write('trackId: $trackId, ')
          ..write('title: $title, ')
          ..write('artistName: $artistName, ')
          ..write('albumName: $albumName, ')
          ..write('coverUrl: $coverUrl, ')
          ..write('durationMs: $durationMs, ')
          ..write('sourceProviderId: $sourceProviderId, ')
          ..write('eventType: $eventType, ')
          ..write('playbackFraction: $playbackFraction, ')
          ..write('dwellSeconds: $dwellSeconds, ')
          ..write('timestamp: $timestamp, ')
          ..write('context: $context')
          ..write(')'))
        .toString();
  }
}

class $DislikedItemsTable extends DislikedItems
    with TableInfo<$DislikedItemsTable, DislikedItem> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DislikedItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _itemTypeMeta = const VerificationMeta(
    'itemType',
  );
  @override
  late final GeneratedColumn<String> itemType = GeneratedColumn<String>(
    'item_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _targetIdMeta = const VerificationMeta(
    'targetId',
  );
  @override
  late final GeneratedColumn<String> targetId = GeneratedColumn<String>(
    'target_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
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
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    itemType,
    targetId,
    title,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'disliked_items';
  @override
  VerificationContext validateIntegrity(
    Insertable<DislikedItem> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('item_type')) {
      context.handle(
        _itemTypeMeta,
        itemType.isAcceptableOrUnknown(data['item_type']!, _itemTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_itemTypeMeta);
    }
    if (data.containsKey('target_id')) {
      context.handle(
        _targetIdMeta,
        targetId.isAcceptableOrUnknown(data['target_id']!, _targetIdMeta),
      );
    } else if (isInserting) {
      context.missing(_targetIdMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  DislikedItem map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DislikedItem(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      itemType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}item_type'],
      )!,
      targetId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target_id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $DislikedItemsTable createAlias(String alias) {
    return $DislikedItemsTable(attachedDatabase, alias);
  }
}

class DislikedItem extends DataClass implements Insertable<DislikedItem> {
  final String id;
  final String itemType;
  final String targetId;
  final String? title;
  final DateTime createdAt;
  const DislikedItem({
    required this.id,
    required this.itemType,
    required this.targetId,
    this.title,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['item_type'] = Variable<String>(itemType);
    map['target_id'] = Variable<String>(targetId);
    if (!nullToAbsent || title != null) {
      map['title'] = Variable<String>(title);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  DislikedItemsCompanion toCompanion(bool nullToAbsent) {
    return DislikedItemsCompanion(
      id: Value(id),
      itemType: Value(itemType),
      targetId: Value(targetId),
      title: title == null && nullToAbsent
          ? const Value.absent()
          : Value(title),
      createdAt: Value(createdAt),
    );
  }

  factory DislikedItem.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DislikedItem(
      id: serializer.fromJson<String>(json['id']),
      itemType: serializer.fromJson<String>(json['itemType']),
      targetId: serializer.fromJson<String>(json['targetId']),
      title: serializer.fromJson<String?>(json['title']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'itemType': serializer.toJson<String>(itemType),
      'targetId': serializer.toJson<String>(targetId),
      'title': serializer.toJson<String?>(title),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  DislikedItem copyWith({
    String? id,
    String? itemType,
    String? targetId,
    Value<String?> title = const Value.absent(),
    DateTime? createdAt,
  }) => DislikedItem(
    id: id ?? this.id,
    itemType: itemType ?? this.itemType,
    targetId: targetId ?? this.targetId,
    title: title.present ? title.value : this.title,
    createdAt: createdAt ?? this.createdAt,
  );
  DislikedItem copyWithCompanion(DislikedItemsCompanion data) {
    return DislikedItem(
      id: data.id.present ? data.id.value : this.id,
      itemType: data.itemType.present ? data.itemType.value : this.itemType,
      targetId: data.targetId.present ? data.targetId.value : this.targetId,
      title: data.title.present ? data.title.value : this.title,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DislikedItem(')
          ..write('id: $id, ')
          ..write('itemType: $itemType, ')
          ..write('targetId: $targetId, ')
          ..write('title: $title, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, itemType, targetId, title, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DislikedItem &&
          other.id == this.id &&
          other.itemType == this.itemType &&
          other.targetId == this.targetId &&
          other.title == this.title &&
          other.createdAt == this.createdAt);
}

class DislikedItemsCompanion extends UpdateCompanion<DislikedItem> {
  final Value<String> id;
  final Value<String> itemType;
  final Value<String> targetId;
  final Value<String?> title;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const DislikedItemsCompanion({
    this.id = const Value.absent(),
    this.itemType = const Value.absent(),
    this.targetId = const Value.absent(),
    this.title = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DislikedItemsCompanion.insert({
    required String id,
    required String itemType,
    required String targetId,
    this.title = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       itemType = Value(itemType),
       targetId = Value(targetId);
  static Insertable<DislikedItem> custom({
    Expression<String>? id,
    Expression<String>? itemType,
    Expression<String>? targetId,
    Expression<String>? title,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (itemType != null) 'item_type': itemType,
      if (targetId != null) 'target_id': targetId,
      if (title != null) 'title': title,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DislikedItemsCompanion copyWith({
    Value<String>? id,
    Value<String>? itemType,
    Value<String>? targetId,
    Value<String?>? title,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return DislikedItemsCompanion(
      id: id ?? this.id,
      itemType: itemType ?? this.itemType,
      targetId: targetId ?? this.targetId,
      title: title ?? this.title,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (itemType.present) {
      map['item_type'] = Variable<String>(itemType.value);
    }
    if (targetId.present) {
      map['target_id'] = Variable<String>(targetId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DislikedItemsCompanion(')
          ..write('id: $id, ')
          ..write('itemType: $itemType, ')
          ..write('targetId: $targetId, ')
          ..write('title: $title, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $UserTasteSeedsTable extends UserTasteSeeds
    with TableInfo<$UserTasteSeedsTable, UserTasteSeed> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $UserTasteSeedsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _seedTypeMeta = const VerificationMeta(
    'seedType',
  );
  @override
  late final GeneratedColumn<String> seedType = GeneratedColumn<String>(
    'seed_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _seedValueMeta = const VerificationMeta(
    'seedValue',
  );
  @override
  late final GeneratedColumn<String> seedValue = GeneratedColumn<String>(
    'seed_value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _weightMeta = const VerificationMeta('weight');
  @override
  late final GeneratedColumn<double> weight = GeneratedColumn<double>(
    'weight',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(1.0),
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
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    seedType,
    seedValue,
    weight,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'user_taste_seeds';
  @override
  VerificationContext validateIntegrity(
    Insertable<UserTasteSeed> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('seed_type')) {
      context.handle(
        _seedTypeMeta,
        seedType.isAcceptableOrUnknown(data['seed_type']!, _seedTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_seedTypeMeta);
    }
    if (data.containsKey('seed_value')) {
      context.handle(
        _seedValueMeta,
        seedValue.isAcceptableOrUnknown(data['seed_value']!, _seedValueMeta),
      );
    } else if (isInserting) {
      context.missing(_seedValueMeta);
    }
    if (data.containsKey('weight')) {
      context.handle(
        _weightMeta,
        weight.isAcceptableOrUnknown(data['weight']!, _weightMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  UserTasteSeed map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return UserTasteSeed(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      seedType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}seed_type'],
      )!,
      seedValue: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}seed_value'],
      )!,
      weight: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}weight'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $UserTasteSeedsTable createAlias(String alias) {
    return $UserTasteSeedsTable(attachedDatabase, alias);
  }
}

class UserTasteSeed extends DataClass implements Insertable<UserTasteSeed> {
  final String id;
  final String seedType;
  final String seedValue;
  final double weight;
  final DateTime createdAt;
  const UserTasteSeed({
    required this.id,
    required this.seedType,
    required this.seedValue,
    required this.weight,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['seed_type'] = Variable<String>(seedType);
    map['seed_value'] = Variable<String>(seedValue);
    map['weight'] = Variable<double>(weight);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  UserTasteSeedsCompanion toCompanion(bool nullToAbsent) {
    return UserTasteSeedsCompanion(
      id: Value(id),
      seedType: Value(seedType),
      seedValue: Value(seedValue),
      weight: Value(weight),
      createdAt: Value(createdAt),
    );
  }

  factory UserTasteSeed.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return UserTasteSeed(
      id: serializer.fromJson<String>(json['id']),
      seedType: serializer.fromJson<String>(json['seedType']),
      seedValue: serializer.fromJson<String>(json['seedValue']),
      weight: serializer.fromJson<double>(json['weight']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'seedType': serializer.toJson<String>(seedType),
      'seedValue': serializer.toJson<String>(seedValue),
      'weight': serializer.toJson<double>(weight),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  UserTasteSeed copyWith({
    String? id,
    String? seedType,
    String? seedValue,
    double? weight,
    DateTime? createdAt,
  }) => UserTasteSeed(
    id: id ?? this.id,
    seedType: seedType ?? this.seedType,
    seedValue: seedValue ?? this.seedValue,
    weight: weight ?? this.weight,
    createdAt: createdAt ?? this.createdAt,
  );
  UserTasteSeed copyWithCompanion(UserTasteSeedsCompanion data) {
    return UserTasteSeed(
      id: data.id.present ? data.id.value : this.id,
      seedType: data.seedType.present ? data.seedType.value : this.seedType,
      seedValue: data.seedValue.present ? data.seedValue.value : this.seedValue,
      weight: data.weight.present ? data.weight.value : this.weight,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('UserTasteSeed(')
          ..write('id: $id, ')
          ..write('seedType: $seedType, ')
          ..write('seedValue: $seedValue, ')
          ..write('weight: $weight, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, seedType, seedValue, weight, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is UserTasteSeed &&
          other.id == this.id &&
          other.seedType == this.seedType &&
          other.seedValue == this.seedValue &&
          other.weight == this.weight &&
          other.createdAt == this.createdAt);
}

class UserTasteSeedsCompanion extends UpdateCompanion<UserTasteSeed> {
  final Value<String> id;
  final Value<String> seedType;
  final Value<String> seedValue;
  final Value<double> weight;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const UserTasteSeedsCompanion({
    this.id = const Value.absent(),
    this.seedType = const Value.absent(),
    this.seedValue = const Value.absent(),
    this.weight = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  UserTasteSeedsCompanion.insert({
    required String id,
    required String seedType,
    required String seedValue,
    this.weight = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       seedType = Value(seedType),
       seedValue = Value(seedValue);
  static Insertable<UserTasteSeed> custom({
    Expression<String>? id,
    Expression<String>? seedType,
    Expression<String>? seedValue,
    Expression<double>? weight,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (seedType != null) 'seed_type': seedType,
      if (seedValue != null) 'seed_value': seedValue,
      if (weight != null) 'weight': weight,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  UserTasteSeedsCompanion copyWith({
    Value<String>? id,
    Value<String>? seedType,
    Value<String>? seedValue,
    Value<double>? weight,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return UserTasteSeedsCompanion(
      id: id ?? this.id,
      seedType: seedType ?? this.seedType,
      seedValue: seedValue ?? this.seedValue,
      weight: weight ?? this.weight,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (seedType.present) {
      map['seed_type'] = Variable<String>(seedType.value);
    }
    if (seedValue.present) {
      map['seed_value'] = Variable<String>(seedValue.value);
    }
    if (weight.present) {
      map['weight'] = Variable<double>(weight.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('UserTasteSeedsCompanion(')
          ..write('id: $id, ')
          ..write('seedType: $seedType, ')
          ..write('seedValue: $seedValue, ')
          ..write('weight: $weight, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FollowedArtistsTable extends FollowedArtists
    with TableInfo<$FollowedArtistsTable, FollowedArtist> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FollowedArtistsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _artistNameMeta = const VerificationMeta(
    'artistName',
  );
  @override
  late final GeneratedColumn<String> artistName = GeneratedColumn<String>(
    'artist_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _artistIdMeta = const VerificationMeta(
    'artistId',
  );
  @override
  late final GeneratedColumn<String> artistId = GeneratedColumn<String>(
    'artist_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _avatarUrlMeta = const VerificationMeta(
    'avatarUrl',
  );
  @override
  late final GeneratedColumn<String> avatarUrl = GeneratedColumn<String>(
    'avatar_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _followedAtMeta = const VerificationMeta(
    'followedAt',
  );
  @override
  late final GeneratedColumn<DateTime> followedAt = GeneratedColumn<DateTime>(
    'followed_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    artistName,
    artistId,
    avatarUrl,
    followedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'followed_artists';
  @override
  VerificationContext validateIntegrity(
    Insertable<FollowedArtist> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('artist_name')) {
      context.handle(
        _artistNameMeta,
        artistName.isAcceptableOrUnknown(data['artist_name']!, _artistNameMeta),
      );
    } else if (isInserting) {
      context.missing(_artistNameMeta);
    }
    if (data.containsKey('artist_id')) {
      context.handle(
        _artistIdMeta,
        artistId.isAcceptableOrUnknown(data['artist_id']!, _artistIdMeta),
      );
    }
    if (data.containsKey('avatar_url')) {
      context.handle(
        _avatarUrlMeta,
        avatarUrl.isAcceptableOrUnknown(data['avatar_url']!, _avatarUrlMeta),
      );
    }
    if (data.containsKey('followed_at')) {
      context.handle(
        _followedAtMeta,
        followedAt.isAcceptableOrUnknown(data['followed_at']!, _followedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {artistName};
  @override
  FollowedArtist map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FollowedArtist(
      artistName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}artist_name'],
      )!,
      artistId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}artist_id'],
      ),
      avatarUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}avatar_url'],
      ),
      followedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}followed_at'],
      )!,
    );
  }

  @override
  $FollowedArtistsTable createAlias(String alias) {
    return $FollowedArtistsTable(attachedDatabase, alias);
  }
}

class FollowedArtist extends DataClass implements Insertable<FollowedArtist> {
  final String artistName;
  final String? artistId;
  final String? avatarUrl;
  final DateTime followedAt;
  const FollowedArtist({
    required this.artistName,
    this.artistId,
    this.avatarUrl,
    required this.followedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['artist_name'] = Variable<String>(artistName);
    if (!nullToAbsent || artistId != null) {
      map['artist_id'] = Variable<String>(artistId);
    }
    if (!nullToAbsent || avatarUrl != null) {
      map['avatar_url'] = Variable<String>(avatarUrl);
    }
    map['followed_at'] = Variable<DateTime>(followedAt);
    return map;
  }

  FollowedArtistsCompanion toCompanion(bool nullToAbsent) {
    return FollowedArtistsCompanion(
      artistName: Value(artistName),
      artistId: artistId == null && nullToAbsent
          ? const Value.absent()
          : Value(artistId),
      avatarUrl: avatarUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(avatarUrl),
      followedAt: Value(followedAt),
    );
  }

  factory FollowedArtist.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FollowedArtist(
      artistName: serializer.fromJson<String>(json['artistName']),
      artistId: serializer.fromJson<String?>(json['artistId']),
      avatarUrl: serializer.fromJson<String?>(json['avatarUrl']),
      followedAt: serializer.fromJson<DateTime>(json['followedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'artistName': serializer.toJson<String>(artistName),
      'artistId': serializer.toJson<String?>(artistId),
      'avatarUrl': serializer.toJson<String?>(avatarUrl),
      'followedAt': serializer.toJson<DateTime>(followedAt),
    };
  }

  FollowedArtist copyWith({
    String? artistName,
    Value<String?> artistId = const Value.absent(),
    Value<String?> avatarUrl = const Value.absent(),
    DateTime? followedAt,
  }) => FollowedArtist(
    artistName: artistName ?? this.artistName,
    artistId: artistId.present ? artistId.value : this.artistId,
    avatarUrl: avatarUrl.present ? avatarUrl.value : this.avatarUrl,
    followedAt: followedAt ?? this.followedAt,
  );
  FollowedArtist copyWithCompanion(FollowedArtistsCompanion data) {
    return FollowedArtist(
      artistName: data.artistName.present
          ? data.artistName.value
          : this.artistName,
      artistId: data.artistId.present ? data.artistId.value : this.artistId,
      avatarUrl: data.avatarUrl.present ? data.avatarUrl.value : this.avatarUrl,
      followedAt: data.followedAt.present
          ? data.followedAt.value
          : this.followedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FollowedArtist(')
          ..write('artistName: $artistName, ')
          ..write('artistId: $artistId, ')
          ..write('avatarUrl: $avatarUrl, ')
          ..write('followedAt: $followedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(artistName, artistId, avatarUrl, followedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FollowedArtist &&
          other.artistName == this.artistName &&
          other.artistId == this.artistId &&
          other.avatarUrl == this.avatarUrl &&
          other.followedAt == this.followedAt);
}

class FollowedArtistsCompanion extends UpdateCompanion<FollowedArtist> {
  final Value<String> artistName;
  final Value<String?> artistId;
  final Value<String?> avatarUrl;
  final Value<DateTime> followedAt;
  final Value<int> rowid;
  const FollowedArtistsCompanion({
    this.artistName = const Value.absent(),
    this.artistId = const Value.absent(),
    this.avatarUrl = const Value.absent(),
    this.followedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FollowedArtistsCompanion.insert({
    required String artistName,
    this.artistId = const Value.absent(),
    this.avatarUrl = const Value.absent(),
    this.followedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : artistName = Value(artistName);
  static Insertable<FollowedArtist> custom({
    Expression<String>? artistName,
    Expression<String>? artistId,
    Expression<String>? avatarUrl,
    Expression<DateTime>? followedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (artistName != null) 'artist_name': artistName,
      if (artistId != null) 'artist_id': artistId,
      if (avatarUrl != null) 'avatar_url': avatarUrl,
      if (followedAt != null) 'followed_at': followedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FollowedArtistsCompanion copyWith({
    Value<String>? artistName,
    Value<String?>? artistId,
    Value<String?>? avatarUrl,
    Value<DateTime>? followedAt,
    Value<int>? rowid,
  }) {
    return FollowedArtistsCompanion(
      artistName: artistName ?? this.artistName,
      artistId: artistId ?? this.artistId,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      followedAt: followedAt ?? this.followedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (artistName.present) {
      map['artist_name'] = Variable<String>(artistName.value);
    }
    if (artistId.present) {
      map['artist_id'] = Variable<String>(artistId.value);
    }
    if (avatarUrl.present) {
      map['avatar_url'] = Variable<String>(avatarUrl.value);
    }
    if (followedAt.present) {
      map['followed_at'] = Variable<DateTime>(followedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FollowedArtistsCompanion(')
          ..write('artistName: $artistName, ')
          ..write('artistId: $artistId, ')
          ..write('avatarUrl: $avatarUrl, ')
          ..write('followedAt: $followedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $LocalPlaylistsTable localPlaylists = $LocalPlaylistsTable(this);
  late final $LocalPlaylistTracksTable localPlaylistTracks =
      $LocalPlaylistTracksTable(this);
  late final $LocalLikedTracksTable localLikedTracks = $LocalLikedTracksTable(
    this,
  );
  late final $ListeningEventsTable listeningEvents = $ListeningEventsTable(
    this,
  );
  late final $DislikedItemsTable dislikedItems = $DislikedItemsTable(this);
  late final $UserTasteSeedsTable userTasteSeeds = $UserTasteSeedsTable(this);
  late final $FollowedArtistsTable followedArtists = $FollowedArtistsTable(
    this,
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    localPlaylists,
    localPlaylistTracks,
    localLikedTracks,
    listeningEvents,
    dislikedItems,
    userTasteSeeds,
    followedArtists,
  ];
}

typedef $$LocalPlaylistsTableCreateCompanionBuilder =
    LocalPlaylistsCompanion Function({
      required String id,
      required String name,
      Value<String?> description,
      Value<int> colorValue,
      Value<int> iconCode,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });
typedef $$LocalPlaylistsTableUpdateCompanionBuilder =
    LocalPlaylistsCompanion Function({
      Value<String> id,
      Value<String> name,
      Value<String?> description,
      Value<int> colorValue,
      Value<int> iconCode,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$LocalPlaylistsTableFilterComposer
    extends Composer<_$AppDatabase, $LocalPlaylistsTable> {
  $$LocalPlaylistsTableFilterComposer({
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

  ColumnFilters<int> get colorValue => $composableBuilder(
    column: $table.colorValue,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get iconCode => $composableBuilder(
    column: $table.iconCode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalPlaylistsTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalPlaylistsTable> {
  $$LocalPlaylistsTableOrderingComposer({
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

  ColumnOrderings<int> get colorValue => $composableBuilder(
    column: $table.colorValue,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get iconCode => $composableBuilder(
    column: $table.iconCode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalPlaylistsTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalPlaylistsTable> {
  $$LocalPlaylistsTableAnnotationComposer({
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

  GeneratedColumn<int> get colorValue => $composableBuilder(
    column: $table.colorValue,
    builder: (column) => column,
  );

  GeneratedColumn<int> get iconCode =>
      $composableBuilder(column: $table.iconCode, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$LocalPlaylistsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LocalPlaylistsTable,
          LocalPlaylist,
          $$LocalPlaylistsTableFilterComposer,
          $$LocalPlaylistsTableOrderingComposer,
          $$LocalPlaylistsTableAnnotationComposer,
          $$LocalPlaylistsTableCreateCompanionBuilder,
          $$LocalPlaylistsTableUpdateCompanionBuilder,
          (
            LocalPlaylist,
            BaseReferences<_$AppDatabase, $LocalPlaylistsTable, LocalPlaylist>,
          ),
          LocalPlaylist,
          PrefetchHooks Function()
        > {
  $$LocalPlaylistsTableTableManager(
    _$AppDatabase db,
    $LocalPlaylistsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalPlaylistsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalPlaylistsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalPlaylistsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String?> description = const Value.absent(),
                Value<int> colorValue = const Value.absent(),
                Value<int> iconCode = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalPlaylistsCompanion(
                id: id,
                name: name,
                description: description,
                colorValue: colorValue,
                iconCode: iconCode,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                Value<String?> description = const Value.absent(),
                Value<int> colorValue = const Value.absent(),
                Value<int> iconCode = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalPlaylistsCompanion.insert(
                id: id,
                name: name,
                description: description,
                colorValue: colorValue,
                iconCode: iconCode,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalPlaylistsTable, LocalPlaylist>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $LocalPlaylistsTable,
                    LocalPlaylist
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalPlaylistsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LocalPlaylistsTable,
      LocalPlaylist,
      $$LocalPlaylistsTableFilterComposer,
      $$LocalPlaylistsTableOrderingComposer,
      $$LocalPlaylistsTableAnnotationComposer,
      $$LocalPlaylistsTableCreateCompanionBuilder,
      $$LocalPlaylistsTableUpdateCompanionBuilder,
      (
        LocalPlaylist,
        BaseReferences<_$AppDatabase, $LocalPlaylistsTable, LocalPlaylist>,
      ),
      LocalPlaylist,
      PrefetchHooks Function()
    >;
typedef $$LocalPlaylistTracksTableCreateCompanionBuilder =
    LocalPlaylistTracksCompanion Function({
      required String id,
      required String playlistId,
      required String trackId,
      required String trackTitle,
      required String artistName,
      required String albumName,
      required int durationMs,
      Value<String?> coverUrl,
      required String sourceProviderId,
      Value<bool> isLossless,
      Value<String?> localPath,
      Value<int> sortOrder,
      Value<DateTime> addedAt,
      Value<int> rowid,
    });
typedef $$LocalPlaylistTracksTableUpdateCompanionBuilder =
    LocalPlaylistTracksCompanion Function({
      Value<String> id,
      Value<String> playlistId,
      Value<String> trackId,
      Value<String> trackTitle,
      Value<String> artistName,
      Value<String> albumName,
      Value<int> durationMs,
      Value<String?> coverUrl,
      Value<String> sourceProviderId,
      Value<bool> isLossless,
      Value<String?> localPath,
      Value<int> sortOrder,
      Value<DateTime> addedAt,
      Value<int> rowid,
    });

class $$LocalPlaylistTracksTableFilterComposer
    extends Composer<_$AppDatabase, $LocalPlaylistTracksTable> {
  $$LocalPlaylistTracksTableFilterComposer({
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

  ColumnFilters<String> get playlistId => $composableBuilder(
    column: $table.playlistId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get trackId => $composableBuilder(
    column: $table.trackId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get trackTitle => $composableBuilder(
    column: $table.trackTitle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get artistName => $composableBuilder(
    column: $table.artistName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get albumName => $composableBuilder(
    column: $table.albumName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get coverUrl => $composableBuilder(
    column: $table.coverUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceProviderId => $composableBuilder(
    column: $table.sourceProviderId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isLossless => $composableBuilder(
    column: $table.isLossless,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get localPath => $composableBuilder(
    column: $table.localPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalPlaylistTracksTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalPlaylistTracksTable> {
  $$LocalPlaylistTracksTableOrderingComposer({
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

  ColumnOrderings<String> get playlistId => $composableBuilder(
    column: $table.playlistId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get trackId => $composableBuilder(
    column: $table.trackId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get trackTitle => $composableBuilder(
    column: $table.trackTitle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get artistName => $composableBuilder(
    column: $table.artistName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get albumName => $composableBuilder(
    column: $table.albumName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get coverUrl => $composableBuilder(
    column: $table.coverUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceProviderId => $composableBuilder(
    column: $table.sourceProviderId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isLossless => $composableBuilder(
    column: $table.isLossless,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get localPath => $composableBuilder(
    column: $table.localPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalPlaylistTracksTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalPlaylistTracksTable> {
  $$LocalPlaylistTracksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get playlistId => $composableBuilder(
    column: $table.playlistId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get trackId =>
      $composableBuilder(column: $table.trackId, builder: (column) => column);

  GeneratedColumn<String> get trackTitle => $composableBuilder(
    column: $table.trackTitle,
    builder: (column) => column,
  );

  GeneratedColumn<String> get artistName => $composableBuilder(
    column: $table.artistName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get albumName =>
      $composableBuilder(column: $table.albumName, builder: (column) => column);

  GeneratedColumn<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get coverUrl =>
      $composableBuilder(column: $table.coverUrl, builder: (column) => column);

  GeneratedColumn<String> get sourceProviderId => $composableBuilder(
    column: $table.sourceProviderId,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isLossless => $composableBuilder(
    column: $table.isLossless,
    builder: (column) => column,
  );

  GeneratedColumn<String> get localPath =>
      $composableBuilder(column: $table.localPath, builder: (column) => column);

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<DateTime> get addedAt =>
      $composableBuilder(column: $table.addedAt, builder: (column) => column);
}

class $$LocalPlaylistTracksTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LocalPlaylistTracksTable,
          LocalPlaylistTrack,
          $$LocalPlaylistTracksTableFilterComposer,
          $$LocalPlaylistTracksTableOrderingComposer,
          $$LocalPlaylistTracksTableAnnotationComposer,
          $$LocalPlaylistTracksTableCreateCompanionBuilder,
          $$LocalPlaylistTracksTableUpdateCompanionBuilder,
          (
            LocalPlaylistTrack,
            BaseReferences<
              _$AppDatabase,
              $LocalPlaylistTracksTable,
              LocalPlaylistTrack
            >,
          ),
          LocalPlaylistTrack,
          PrefetchHooks Function()
        > {
  $$LocalPlaylistTracksTableTableManager(
    _$AppDatabase db,
    $LocalPlaylistTracksTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalPlaylistTracksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalPlaylistTracksTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$LocalPlaylistTracksTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> playlistId = const Value.absent(),
                Value<String> trackId = const Value.absent(),
                Value<String> trackTitle = const Value.absent(),
                Value<String> artistName = const Value.absent(),
                Value<String> albumName = const Value.absent(),
                Value<int> durationMs = const Value.absent(),
                Value<String?> coverUrl = const Value.absent(),
                Value<String> sourceProviderId = const Value.absent(),
                Value<bool> isLossless = const Value.absent(),
                Value<String?> localPath = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<DateTime> addedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalPlaylistTracksCompanion(
                id: id,
                playlistId: playlistId,
                trackId: trackId,
                trackTitle: trackTitle,
                artistName: artistName,
                albumName: albumName,
                durationMs: durationMs,
                coverUrl: coverUrl,
                sourceProviderId: sourceProviderId,
                isLossless: isLossless,
                localPath: localPath,
                sortOrder: sortOrder,
                addedAt: addedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String playlistId,
                required String trackId,
                required String trackTitle,
                required String artistName,
                required String albumName,
                required int durationMs,
                Value<String?> coverUrl = const Value.absent(),
                required String sourceProviderId,
                Value<bool> isLossless = const Value.absent(),
                Value<String?> localPath = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<DateTime> addedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalPlaylistTracksCompanion.insert(
                id: id,
                playlistId: playlistId,
                trackId: trackId,
                trackTitle: trackTitle,
                artistName: artistName,
                albumName: albumName,
                durationMs: durationMs,
                coverUrl: coverUrl,
                sourceProviderId: sourceProviderId,
                isLossless: isLossless,
                localPath: localPath,
                sortOrder: sortOrder,
                addedAt: addedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalPlaylistTracksTable, LocalPlaylistTrack>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $LocalPlaylistTracksTable,
                    LocalPlaylistTrack
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalPlaylistTracksTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LocalPlaylistTracksTable,
      LocalPlaylistTrack,
      $$LocalPlaylistTracksTableFilterComposer,
      $$LocalPlaylistTracksTableOrderingComposer,
      $$LocalPlaylistTracksTableAnnotationComposer,
      $$LocalPlaylistTracksTableCreateCompanionBuilder,
      $$LocalPlaylistTracksTableUpdateCompanionBuilder,
      (
        LocalPlaylistTrack,
        BaseReferences<
          _$AppDatabase,
          $LocalPlaylistTracksTable,
          LocalPlaylistTrack
        >,
      ),
      LocalPlaylistTrack,
      PrefetchHooks Function()
    >;
typedef $$LocalLikedTracksTableCreateCompanionBuilder =
    LocalLikedTracksCompanion Function({
      required String trackId,
      required String title,
      required String artistName,
      required String albumName,
      required int durationMs,
      Value<String?> coverUrl,
      required String sourceProviderId,
      Value<bool> isLossless,
      Value<String?> localPath,
      Value<DateTime> likedAt,
      Value<int> rowid,
    });
typedef $$LocalLikedTracksTableUpdateCompanionBuilder =
    LocalLikedTracksCompanion Function({
      Value<String> trackId,
      Value<String> title,
      Value<String> artistName,
      Value<String> albumName,
      Value<int> durationMs,
      Value<String?> coverUrl,
      Value<String> sourceProviderId,
      Value<bool> isLossless,
      Value<String?> localPath,
      Value<DateTime> likedAt,
      Value<int> rowid,
    });

class $$LocalLikedTracksTableFilterComposer
    extends Composer<_$AppDatabase, $LocalLikedTracksTable> {
  $$LocalLikedTracksTableFilterComposer({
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

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get artistName => $composableBuilder(
    column: $table.artistName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get albumName => $composableBuilder(
    column: $table.albumName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get coverUrl => $composableBuilder(
    column: $table.coverUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceProviderId => $composableBuilder(
    column: $table.sourceProviderId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isLossless => $composableBuilder(
    column: $table.isLossless,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get localPath => $composableBuilder(
    column: $table.localPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get likedAt => $composableBuilder(
    column: $table.likedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalLikedTracksTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalLikedTracksTable> {
  $$LocalLikedTracksTableOrderingComposer({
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

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get artistName => $composableBuilder(
    column: $table.artistName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get albumName => $composableBuilder(
    column: $table.albumName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get coverUrl => $composableBuilder(
    column: $table.coverUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceProviderId => $composableBuilder(
    column: $table.sourceProviderId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isLossless => $composableBuilder(
    column: $table.isLossless,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get localPath => $composableBuilder(
    column: $table.localPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get likedAt => $composableBuilder(
    column: $table.likedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalLikedTracksTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalLikedTracksTable> {
  $$LocalLikedTracksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get trackId =>
      $composableBuilder(column: $table.trackId, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get artistName => $composableBuilder(
    column: $table.artistName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get albumName =>
      $composableBuilder(column: $table.albumName, builder: (column) => column);

  GeneratedColumn<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get coverUrl =>
      $composableBuilder(column: $table.coverUrl, builder: (column) => column);

  GeneratedColumn<String> get sourceProviderId => $composableBuilder(
    column: $table.sourceProviderId,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isLossless => $composableBuilder(
    column: $table.isLossless,
    builder: (column) => column,
  );

  GeneratedColumn<String> get localPath =>
      $composableBuilder(column: $table.localPath, builder: (column) => column);

  GeneratedColumn<DateTime> get likedAt =>
      $composableBuilder(column: $table.likedAt, builder: (column) => column);
}

class $$LocalLikedTracksTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LocalLikedTracksTable,
          LocalLikedTrack,
          $$LocalLikedTracksTableFilterComposer,
          $$LocalLikedTracksTableOrderingComposer,
          $$LocalLikedTracksTableAnnotationComposer,
          $$LocalLikedTracksTableCreateCompanionBuilder,
          $$LocalLikedTracksTableUpdateCompanionBuilder,
          (
            LocalLikedTrack,
            BaseReferences<
              _$AppDatabase,
              $LocalLikedTracksTable,
              LocalLikedTrack
            >,
          ),
          LocalLikedTrack,
          PrefetchHooks Function()
        > {
  $$LocalLikedTracksTableTableManager(
    _$AppDatabase db,
    $LocalLikedTracksTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalLikedTracksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalLikedTracksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalLikedTracksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> trackId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> artistName = const Value.absent(),
                Value<String> albumName = const Value.absent(),
                Value<int> durationMs = const Value.absent(),
                Value<String?> coverUrl = const Value.absent(),
                Value<String> sourceProviderId = const Value.absent(),
                Value<bool> isLossless = const Value.absent(),
                Value<String?> localPath = const Value.absent(),
                Value<DateTime> likedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalLikedTracksCompanion(
                trackId: trackId,
                title: title,
                artistName: artistName,
                albumName: albumName,
                durationMs: durationMs,
                coverUrl: coverUrl,
                sourceProviderId: sourceProviderId,
                isLossless: isLossless,
                localPath: localPath,
                likedAt: likedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String trackId,
                required String title,
                required String artistName,
                required String albumName,
                required int durationMs,
                Value<String?> coverUrl = const Value.absent(),
                required String sourceProviderId,
                Value<bool> isLossless = const Value.absent(),
                Value<String?> localPath = const Value.absent(),
                Value<DateTime> likedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalLikedTracksCompanion.insert(
                trackId: trackId,
                title: title,
                artistName: artistName,
                albumName: albumName,
                durationMs: durationMs,
                coverUrl: coverUrl,
                sourceProviderId: sourceProviderId,
                isLossless: isLossless,
                localPath: localPath,
                likedAt: likedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalLikedTracksTable, LocalLikedTrack>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $LocalLikedTracksTable,
                    LocalLikedTrack
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalLikedTracksTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LocalLikedTracksTable,
      LocalLikedTrack,
      $$LocalLikedTracksTableFilterComposer,
      $$LocalLikedTracksTableOrderingComposer,
      $$LocalLikedTracksTableAnnotationComposer,
      $$LocalLikedTracksTableCreateCompanionBuilder,
      $$LocalLikedTracksTableUpdateCompanionBuilder,
      (
        LocalLikedTrack,
        BaseReferences<_$AppDatabase, $LocalLikedTracksTable, LocalLikedTrack>,
      ),
      LocalLikedTrack,
      PrefetchHooks Function()
    >;
typedef $$ListeningEventsTableCreateCompanionBuilder =
    ListeningEventsCompanion Function({
      Value<int> id,
      required String trackId,
      required String title,
      required String artistName,
      Value<String?> albumName,
      Value<String?> coverUrl,
      Value<int> durationMs,
      required String sourceProviderId,
      required String eventType,
      Value<double> playbackFraction,
      Value<int> dwellSeconds,
      Value<DateTime> timestamp,
      Value<String?> context,
    });
typedef $$ListeningEventsTableUpdateCompanionBuilder =
    ListeningEventsCompanion Function({
      Value<int> id,
      Value<String> trackId,
      Value<String> title,
      Value<String> artistName,
      Value<String?> albumName,
      Value<String?> coverUrl,
      Value<int> durationMs,
      Value<String> sourceProviderId,
      Value<String> eventType,
      Value<double> playbackFraction,
      Value<int> dwellSeconds,
      Value<DateTime> timestamp,
      Value<String?> context,
    });

class $$ListeningEventsTableFilterComposer
    extends Composer<_$AppDatabase, $ListeningEventsTable> {
  $$ListeningEventsTableFilterComposer({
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

  ColumnFilters<String> get trackId => $composableBuilder(
    column: $table.trackId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get artistName => $composableBuilder(
    column: $table.artistName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get albumName => $composableBuilder(
    column: $table.albumName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get coverUrl => $composableBuilder(
    column: $table.coverUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceProviderId => $composableBuilder(
    column: $table.sourceProviderId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get eventType => $composableBuilder(
    column: $table.eventType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get playbackFraction => $composableBuilder(
    column: $table.playbackFraction,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get dwellSeconds => $composableBuilder(
    column: $table.dwellSeconds,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get timestamp => $composableBuilder(
    column: $table.timestamp,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get context => $composableBuilder(
    column: $table.context,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ListeningEventsTableOrderingComposer
    extends Composer<_$AppDatabase, $ListeningEventsTable> {
  $$ListeningEventsTableOrderingComposer({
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

  ColumnOrderings<String> get trackId => $composableBuilder(
    column: $table.trackId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get artistName => $composableBuilder(
    column: $table.artistName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get albumName => $composableBuilder(
    column: $table.albumName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get coverUrl => $composableBuilder(
    column: $table.coverUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceProviderId => $composableBuilder(
    column: $table.sourceProviderId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get eventType => $composableBuilder(
    column: $table.eventType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get playbackFraction => $composableBuilder(
    column: $table.playbackFraction,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get dwellSeconds => $composableBuilder(
    column: $table.dwellSeconds,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get timestamp => $composableBuilder(
    column: $table.timestamp,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get context => $composableBuilder(
    column: $table.context,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ListeningEventsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ListeningEventsTable> {
  $$ListeningEventsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get trackId =>
      $composableBuilder(column: $table.trackId, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get artistName => $composableBuilder(
    column: $table.artistName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get albumName =>
      $composableBuilder(column: $table.albumName, builder: (column) => column);

  GeneratedColumn<String> get coverUrl =>
      $composableBuilder(column: $table.coverUrl, builder: (column) => column);

  GeneratedColumn<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get sourceProviderId => $composableBuilder(
    column: $table.sourceProviderId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get eventType =>
      $composableBuilder(column: $table.eventType, builder: (column) => column);

  GeneratedColumn<double> get playbackFraction => $composableBuilder(
    column: $table.playbackFraction,
    builder: (column) => column,
  );

  GeneratedColumn<int> get dwellSeconds => $composableBuilder(
    column: $table.dwellSeconds,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get timestamp =>
      $composableBuilder(column: $table.timestamp, builder: (column) => column);

  GeneratedColumn<String> get context =>
      $composableBuilder(column: $table.context, builder: (column) => column);
}

class $$ListeningEventsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ListeningEventsTable,
          ListeningEvent,
          $$ListeningEventsTableFilterComposer,
          $$ListeningEventsTableOrderingComposer,
          $$ListeningEventsTableAnnotationComposer,
          $$ListeningEventsTableCreateCompanionBuilder,
          $$ListeningEventsTableUpdateCompanionBuilder,
          (
            ListeningEvent,
            BaseReferences<
              _$AppDatabase,
              $ListeningEventsTable,
              ListeningEvent
            >,
          ),
          ListeningEvent,
          PrefetchHooks Function()
        > {
  $$ListeningEventsTableTableManager(
    _$AppDatabase db,
    $ListeningEventsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ListeningEventsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ListeningEventsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ListeningEventsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> trackId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> artistName = const Value.absent(),
                Value<String?> albumName = const Value.absent(),
                Value<String?> coverUrl = const Value.absent(),
                Value<int> durationMs = const Value.absent(),
                Value<String> sourceProviderId = const Value.absent(),
                Value<String> eventType = const Value.absent(),
                Value<double> playbackFraction = const Value.absent(),
                Value<int> dwellSeconds = const Value.absent(),
                Value<DateTime> timestamp = const Value.absent(),
                Value<String?> context = const Value.absent(),
              }) => ListeningEventsCompanion(
                id: id,
                trackId: trackId,
                title: title,
                artistName: artistName,
                albumName: albumName,
                coverUrl: coverUrl,
                durationMs: durationMs,
                sourceProviderId: sourceProviderId,
                eventType: eventType,
                playbackFraction: playbackFraction,
                dwellSeconds: dwellSeconds,
                timestamp: timestamp,
                context: context,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String trackId,
                required String title,
                required String artistName,
                Value<String?> albumName = const Value.absent(),
                Value<String?> coverUrl = const Value.absent(),
                Value<int> durationMs = const Value.absent(),
                required String sourceProviderId,
                required String eventType,
                Value<double> playbackFraction = const Value.absent(),
                Value<int> dwellSeconds = const Value.absent(),
                Value<DateTime> timestamp = const Value.absent(),
                Value<String?> context = const Value.absent(),
              }) => ListeningEventsCompanion.insert(
                id: id,
                trackId: trackId,
                title: title,
                artistName: artistName,
                albumName: albumName,
                coverUrl: coverUrl,
                durationMs: durationMs,
                sourceProviderId: sourceProviderId,
                eventType: eventType,
                playbackFraction: playbackFraction,
                dwellSeconds: dwellSeconds,
                timestamp: timestamp,
                context: context,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ListeningEventsTable, ListeningEvent>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $ListeningEventsTable,
                    ListeningEvent
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ListeningEventsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ListeningEventsTable,
      ListeningEvent,
      $$ListeningEventsTableFilterComposer,
      $$ListeningEventsTableOrderingComposer,
      $$ListeningEventsTableAnnotationComposer,
      $$ListeningEventsTableCreateCompanionBuilder,
      $$ListeningEventsTableUpdateCompanionBuilder,
      (
        ListeningEvent,
        BaseReferences<_$AppDatabase, $ListeningEventsTable, ListeningEvent>,
      ),
      ListeningEvent,
      PrefetchHooks Function()
    >;
typedef $$DislikedItemsTableCreateCompanionBuilder =
    DislikedItemsCompanion Function({
      required String id,
      required String itemType,
      required String targetId,
      Value<String?> title,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });
typedef $$DislikedItemsTableUpdateCompanionBuilder =
    DislikedItemsCompanion Function({
      Value<String> id,
      Value<String> itemType,
      Value<String> targetId,
      Value<String?> title,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$DislikedItemsTableFilterComposer
    extends Composer<_$AppDatabase, $DislikedItemsTable> {
  $$DislikedItemsTableFilterComposer({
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

  ColumnFilters<String> get itemType => $composableBuilder(
    column: $table.itemType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get targetId => $composableBuilder(
    column: $table.targetId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$DislikedItemsTableOrderingComposer
    extends Composer<_$AppDatabase, $DislikedItemsTable> {
  $$DislikedItemsTableOrderingComposer({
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

  ColumnOrderings<String> get itemType => $composableBuilder(
    column: $table.itemType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get targetId => $composableBuilder(
    column: $table.targetId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$DislikedItemsTableAnnotationComposer
    extends Composer<_$AppDatabase, $DislikedItemsTable> {
  $$DislikedItemsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get itemType =>
      $composableBuilder(column: $table.itemType, builder: (column) => column);

  GeneratedColumn<String> get targetId =>
      $composableBuilder(column: $table.targetId, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$DislikedItemsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $DislikedItemsTable,
          DislikedItem,
          $$DislikedItemsTableFilterComposer,
          $$DislikedItemsTableOrderingComposer,
          $$DislikedItemsTableAnnotationComposer,
          $$DislikedItemsTableCreateCompanionBuilder,
          $$DislikedItemsTableUpdateCompanionBuilder,
          (
            DislikedItem,
            BaseReferences<_$AppDatabase, $DislikedItemsTable, DislikedItem>,
          ),
          DislikedItem,
          PrefetchHooks Function()
        > {
  $$DislikedItemsTableTableManager(_$AppDatabase db, $DislikedItemsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DislikedItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DislikedItemsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DislikedItemsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> itemType = const Value.absent(),
                Value<String> targetId = const Value.absent(),
                Value<String?> title = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DislikedItemsCompanion(
                id: id,
                itemType: itemType,
                targetId: targetId,
                title: title,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String itemType,
                required String targetId,
                Value<String?> title = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DislikedItemsCompanion.insert(
                id: id,
                itemType: itemType,
                targetId: targetId,
                title: title,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DislikedItemsTable, DislikedItem>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $DislikedItemsTable,
                    DislikedItem
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DislikedItemsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $DislikedItemsTable,
      DislikedItem,
      $$DislikedItemsTableFilterComposer,
      $$DislikedItemsTableOrderingComposer,
      $$DislikedItemsTableAnnotationComposer,
      $$DislikedItemsTableCreateCompanionBuilder,
      $$DislikedItemsTableUpdateCompanionBuilder,
      (
        DislikedItem,
        BaseReferences<_$AppDatabase, $DislikedItemsTable, DislikedItem>,
      ),
      DislikedItem,
      PrefetchHooks Function()
    >;
typedef $$UserTasteSeedsTableCreateCompanionBuilder =
    UserTasteSeedsCompanion Function({
      required String id,
      required String seedType,
      required String seedValue,
      Value<double> weight,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });
typedef $$UserTasteSeedsTableUpdateCompanionBuilder =
    UserTasteSeedsCompanion Function({
      Value<String> id,
      Value<String> seedType,
      Value<String> seedValue,
      Value<double> weight,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$UserTasteSeedsTableFilterComposer
    extends Composer<_$AppDatabase, $UserTasteSeedsTable> {
  $$UserTasteSeedsTableFilterComposer({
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

  ColumnFilters<String> get seedType => $composableBuilder(
    column: $table.seedType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get seedValue => $composableBuilder(
    column: $table.seedValue,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get weight => $composableBuilder(
    column: $table.weight,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$UserTasteSeedsTableOrderingComposer
    extends Composer<_$AppDatabase, $UserTasteSeedsTable> {
  $$UserTasteSeedsTableOrderingComposer({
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

  ColumnOrderings<String> get seedType => $composableBuilder(
    column: $table.seedType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get seedValue => $composableBuilder(
    column: $table.seedValue,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get weight => $composableBuilder(
    column: $table.weight,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$UserTasteSeedsTableAnnotationComposer
    extends Composer<_$AppDatabase, $UserTasteSeedsTable> {
  $$UserTasteSeedsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get seedType =>
      $composableBuilder(column: $table.seedType, builder: (column) => column);

  GeneratedColumn<String> get seedValue =>
      $composableBuilder(column: $table.seedValue, builder: (column) => column);

  GeneratedColumn<double> get weight =>
      $composableBuilder(column: $table.weight, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$UserTasteSeedsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $UserTasteSeedsTable,
          UserTasteSeed,
          $$UserTasteSeedsTableFilterComposer,
          $$UserTasteSeedsTableOrderingComposer,
          $$UserTasteSeedsTableAnnotationComposer,
          $$UserTasteSeedsTableCreateCompanionBuilder,
          $$UserTasteSeedsTableUpdateCompanionBuilder,
          (
            UserTasteSeed,
            BaseReferences<_$AppDatabase, $UserTasteSeedsTable, UserTasteSeed>,
          ),
          UserTasteSeed,
          PrefetchHooks Function()
        > {
  $$UserTasteSeedsTableTableManager(
    _$AppDatabase db,
    $UserTasteSeedsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$UserTasteSeedsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$UserTasteSeedsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$UserTasteSeedsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> seedType = const Value.absent(),
                Value<String> seedValue = const Value.absent(),
                Value<double> weight = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => UserTasteSeedsCompanion(
                id: id,
                seedType: seedType,
                seedValue: seedValue,
                weight: weight,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String seedType,
                required String seedValue,
                Value<double> weight = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => UserTasteSeedsCompanion.insert(
                id: id,
                seedType: seedType,
                seedValue: seedValue,
                weight: weight,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$UserTasteSeedsTable, UserTasteSeed>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $UserTasteSeedsTable,
                    UserTasteSeed
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$UserTasteSeedsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $UserTasteSeedsTable,
      UserTasteSeed,
      $$UserTasteSeedsTableFilterComposer,
      $$UserTasteSeedsTableOrderingComposer,
      $$UserTasteSeedsTableAnnotationComposer,
      $$UserTasteSeedsTableCreateCompanionBuilder,
      $$UserTasteSeedsTableUpdateCompanionBuilder,
      (
        UserTasteSeed,
        BaseReferences<_$AppDatabase, $UserTasteSeedsTable, UserTasteSeed>,
      ),
      UserTasteSeed,
      PrefetchHooks Function()
    >;
typedef $$FollowedArtistsTableCreateCompanionBuilder =
    FollowedArtistsCompanion Function({
      required String artistName,
      Value<String?> artistId,
      Value<String?> avatarUrl,
      Value<DateTime> followedAt,
      Value<int> rowid,
    });
typedef $$FollowedArtistsTableUpdateCompanionBuilder =
    FollowedArtistsCompanion Function({
      Value<String> artistName,
      Value<String?> artistId,
      Value<String?> avatarUrl,
      Value<DateTime> followedAt,
      Value<int> rowid,
    });

class $$FollowedArtistsTableFilterComposer
    extends Composer<_$AppDatabase, $FollowedArtistsTable> {
  $$FollowedArtistsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get artistName => $composableBuilder(
    column: $table.artistName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get artistId => $composableBuilder(
    column: $table.artistId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get avatarUrl => $composableBuilder(
    column: $table.avatarUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get followedAt => $composableBuilder(
    column: $table.followedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FollowedArtistsTableOrderingComposer
    extends Composer<_$AppDatabase, $FollowedArtistsTable> {
  $$FollowedArtistsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get artistName => $composableBuilder(
    column: $table.artistName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get artistId => $composableBuilder(
    column: $table.artistId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get avatarUrl => $composableBuilder(
    column: $table.avatarUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get followedAt => $composableBuilder(
    column: $table.followedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FollowedArtistsTableAnnotationComposer
    extends Composer<_$AppDatabase, $FollowedArtistsTable> {
  $$FollowedArtistsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get artistName => $composableBuilder(
    column: $table.artistName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get artistId =>
      $composableBuilder(column: $table.artistId, builder: (column) => column);

  GeneratedColumn<String> get avatarUrl =>
      $composableBuilder(column: $table.avatarUrl, builder: (column) => column);

  GeneratedColumn<DateTime> get followedAt => $composableBuilder(
    column: $table.followedAt,
    builder: (column) => column,
  );
}

class $$FollowedArtistsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FollowedArtistsTable,
          FollowedArtist,
          $$FollowedArtistsTableFilterComposer,
          $$FollowedArtistsTableOrderingComposer,
          $$FollowedArtistsTableAnnotationComposer,
          $$FollowedArtistsTableCreateCompanionBuilder,
          $$FollowedArtistsTableUpdateCompanionBuilder,
          (
            FollowedArtist,
            BaseReferences<
              _$AppDatabase,
              $FollowedArtistsTable,
              FollowedArtist
            >,
          ),
          FollowedArtist,
          PrefetchHooks Function()
        > {
  $$FollowedArtistsTableTableManager(
    _$AppDatabase db,
    $FollowedArtistsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FollowedArtistsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FollowedArtistsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FollowedArtistsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> artistName = const Value.absent(),
                Value<String?> artistId = const Value.absent(),
                Value<String?> avatarUrl = const Value.absent(),
                Value<DateTime> followedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FollowedArtistsCompanion(
                artistName: artistName,
                artistId: artistId,
                avatarUrl: avatarUrl,
                followedAt: followedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String artistName,
                Value<String?> artistId = const Value.absent(),
                Value<String?> avatarUrl = const Value.absent(),
                Value<DateTime> followedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FollowedArtistsCompanion.insert(
                artistName: artistName,
                artistId: artistId,
                avatarUrl: avatarUrl,
                followedAt: followedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FollowedArtistsTable, FollowedArtist>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $FollowedArtistsTable,
                    FollowedArtist
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FollowedArtistsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FollowedArtistsTable,
      FollowedArtist,
      $$FollowedArtistsTableFilterComposer,
      $$FollowedArtistsTableOrderingComposer,
      $$FollowedArtistsTableAnnotationComposer,
      $$FollowedArtistsTableCreateCompanionBuilder,
      $$FollowedArtistsTableUpdateCompanionBuilder,
      (
        FollowedArtist,
        BaseReferences<_$AppDatabase, $FollowedArtistsTable, FollowedArtist>,
      ),
      FollowedArtist,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$LocalPlaylistsTableTableManager get localPlaylists =>
      $$LocalPlaylistsTableTableManager(_db, _db.localPlaylists);
  $$LocalPlaylistTracksTableTableManager get localPlaylistTracks =>
      $$LocalPlaylistTracksTableTableManager(_db, _db.localPlaylistTracks);
  $$LocalLikedTracksTableTableManager get localLikedTracks =>
      $$LocalLikedTracksTableTableManager(_db, _db.localLikedTracks);
  $$ListeningEventsTableTableManager get listeningEvents =>
      $$ListeningEventsTableTableManager(_db, _db.listeningEvents);
  $$DislikedItemsTableTableManager get dislikedItems =>
      $$DislikedItemsTableTableManager(_db, _db.dislikedItems);
  $$UserTasteSeedsTableTableManager get userTasteSeeds =>
      $$UserTasteSeedsTableTableManager(_db, _db.userTasteSeeds);
  $$FollowedArtistsTableTableManager get followedArtists =>
      $$FollowedArtistsTableTableManager(_db, _db.followedArtists);
}
