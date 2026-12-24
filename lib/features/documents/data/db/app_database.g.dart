// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $DocumentsTable extends Documents
    with TableInfo<$DocumentsTable, DocumentRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DocumentsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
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
  @override
  late final GeneratedColumnWithTypeConverter<ScanMode, int> mode =
      GeneratedColumn<int>(
        'mode',
        aliasedName,
        false,
        type: DriftSqlType.int,
        requiredDuringInsert: true,
      ).withConverter<ScanMode>($DocumentsTable.$convertermode);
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
  late final GeneratedColumnWithTypeConverter<DocFolder, int> folder =
      GeneratedColumn<int>(
        'folder',
        aliasedName,
        false,
        type: DriftSqlType.int,
        requiredDuringInsert: false,
        defaultValue: const Constant(0),
      ).withConverter<DocFolder>($DocumentsTable.$converterfolder);
  static const VerificationMeta _suggestionMeta = const VerificationMeta(
    'suggestion',
  );
  @override
  late final GeneratedColumn<String> suggestion = GeneratedColumn<String>(
    'suggestion',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _pdfJsonMeta = const VerificationMeta(
    'pdfJson',
  );
  @override
  late final GeneratedColumn<String> pdfJson = GeneratedColumn<String>(
    'pdf_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _magicMeta = const VerificationMeta('magic');
  @override
  late final GeneratedColumn<bool> magic = GeneratedColumn<bool>(
    'magic',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("magic" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    title,
    mode,
    createdAt,
    updatedAt,
    folder,
    suggestion,
    pdfJson,
    magic,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'documents';
  @override
  VerificationContext validateIntegrity(
    Insertable<DocumentRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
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
    if (data.containsKey('suggestion')) {
      context.handle(
        _suggestionMeta,
        suggestion.isAcceptableOrUnknown(data['suggestion']!, _suggestionMeta),
      );
    }
    if (data.containsKey('pdf_json')) {
      context.handle(
        _pdfJsonMeta,
        pdfJson.isAcceptableOrUnknown(data['pdf_json']!, _pdfJsonMeta),
      );
    }
    if (data.containsKey('magic')) {
      context.handle(
        _magicMeta,
        magic.isAcceptableOrUnknown(data['magic']!, _magicMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  DocumentRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DocumentRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      mode: $DocumentsTable.$convertermode.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.int,
          data['${effectivePrefix}mode'],
        )!,
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      folder: $DocumentsTable.$converterfolder.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.int,
          data['${effectivePrefix}folder'],
        )!,
      ),
      suggestion: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}suggestion'],
      ),
      pdfJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}pdf_json'],
      ),
      magic: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}magic'],
      )!,
    );
  }

  @override
  $DocumentsTable createAlias(String alias) {
    return $DocumentsTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<ScanMode, int, int> $convertermode =
      const EnumIndexConverter<ScanMode>(ScanMode.values);
  static JsonTypeConverter2<DocFolder, int, int> $converterfolder =
      const EnumIndexConverter<DocFolder>(DocFolder.values);
}

class DocumentRow extends DataClass implements Insertable<DocumentRow> {
  final String id;
  final String title;
  final ScanMode mode;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// v3: Home folder, and the smart-name suggestion as JSON.
  final DocFolder folder;
  final String? suggestion;

  /// Update 2, U2-02: a PDF file in the library (PdfFileInfo as JSON).
  final String? pdfJson;

  /// v7 (v1.4 B2-2): made with Flash Magic, not edited since.
  final bool magic;
  const DocumentRow({
    required this.id,
    required this.title,
    required this.mode,
    required this.createdAt,
    required this.updatedAt,
    required this.folder,
    this.suggestion,
    this.pdfJson,
    required this.magic,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['title'] = Variable<String>(title);
    {
      map['mode'] = Variable<int>($DocumentsTable.$convertermode.toSql(mode));
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    {
      map['folder'] = Variable<int>(
        $DocumentsTable.$converterfolder.toSql(folder),
      );
    }
    if (!nullToAbsent || suggestion != null) {
      map['suggestion'] = Variable<String>(suggestion);
    }
    if (!nullToAbsent || pdfJson != null) {
      map['pdf_json'] = Variable<String>(pdfJson);
    }
    map['magic'] = Variable<bool>(magic);
    return map;
  }

  DocumentsCompanion toCompanion(bool nullToAbsent) {
    return DocumentsCompanion(
      id: Value(id),
      title: Value(title),
      mode: Value(mode),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      folder: Value(folder),
      suggestion: suggestion == null && nullToAbsent
          ? const Value.absent()
          : Value(suggestion),
      pdfJson: pdfJson == null && nullToAbsent
          ? const Value.absent()
          : Value(pdfJson),
      magic: Value(magic),
    );
  }

  factory DocumentRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DocumentRow(
      id: serializer.fromJson<String>(json['id']),
      title: serializer.fromJson<String>(json['title']),
      mode: $DocumentsTable.$convertermode.fromJson(
        serializer.fromJson<int>(json['mode']),
      ),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      folder: $DocumentsTable.$converterfolder.fromJson(
        serializer.fromJson<int>(json['folder']),
      ),
      suggestion: serializer.fromJson<String?>(json['suggestion']),
      pdfJson: serializer.fromJson<String?>(json['pdfJson']),
      magic: serializer.fromJson<bool>(json['magic']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'title': serializer.toJson<String>(title),
      'mode': serializer.toJson<int>(
        $DocumentsTable.$convertermode.toJson(mode),
      ),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'folder': serializer.toJson<int>(
        $DocumentsTable.$converterfolder.toJson(folder),
      ),
      'suggestion': serializer.toJson<String?>(suggestion),
      'pdfJson': serializer.toJson<String?>(pdfJson),
      'magic': serializer.toJson<bool>(magic),
    };
  }

  DocumentRow copyWith({
    String? id,
    String? title,
    ScanMode? mode,
    DateTime? createdAt,
    DateTime? updatedAt,
    DocFolder? folder,
    Value<String?> suggestion = const Value.absent(),
    Value<String?> pdfJson = const Value.absent(),
    bool? magic,
  }) => DocumentRow(
    id: id ?? this.id,
    title: title ?? this.title,
    mode: mode ?? this.mode,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    folder: folder ?? this.folder,
    suggestion: suggestion.present ? suggestion.value : this.suggestion,
    pdfJson: pdfJson.present ? pdfJson.value : this.pdfJson,
    magic: magic ?? this.magic,
  );
  DocumentRow copyWithCompanion(DocumentsCompanion data) {
    return DocumentRow(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      mode: data.mode.present ? data.mode.value : this.mode,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      folder: data.folder.present ? data.folder.value : this.folder,
      suggestion: data.suggestion.present
          ? data.suggestion.value
          : this.suggestion,
      pdfJson: data.pdfJson.present ? data.pdfJson.value : this.pdfJson,
      magic: data.magic.present ? data.magic.value : this.magic,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DocumentRow(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('mode: $mode, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('folder: $folder, ')
          ..write('suggestion: $suggestion, ')
          ..write('pdfJson: $pdfJson, ')
          ..write('magic: $magic')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    mode,
    createdAt,
    updatedAt,
    folder,
    suggestion,
    pdfJson,
    magic,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DocumentRow &&
          other.id == this.id &&
          other.title == this.title &&
          other.mode == this.mode &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.folder == this.folder &&
          other.suggestion == this.suggestion &&
          other.pdfJson == this.pdfJson &&
          other.magic == this.magic);
}

class DocumentsCompanion extends UpdateCompanion<DocumentRow> {
  final Value<String> id;
  final Value<String> title;
  final Value<ScanMode> mode;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  final Value<DocFolder> folder;
  final Value<String?> suggestion;
  final Value<String?> pdfJson;
  final Value<bool> magic;
  final Value<int> rowid;
  const DocumentsCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.mode = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.folder = const Value.absent(),
    this.suggestion = const Value.absent(),
    this.pdfJson = const Value.absent(),
    this.magic = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DocumentsCompanion.insert({
    required String id,
    required String title,
    required ScanMode mode,
    required DateTime createdAt,
    required DateTime updatedAt,
    this.folder = const Value.absent(),
    this.suggestion = const Value.absent(),
    this.pdfJson = const Value.absent(),
    this.magic = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       title = Value(title),
       mode = Value(mode),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<DocumentRow> custom({
    Expression<String>? id,
    Expression<String>? title,
    Expression<int>? mode,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
    Expression<int>? folder,
    Expression<String>? suggestion,
    Expression<String>? pdfJson,
    Expression<bool>? magic,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (mode != null) 'mode': mode,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (folder != null) 'folder': folder,
      if (suggestion != null) 'suggestion': suggestion,
      if (pdfJson != null) 'pdf_json': pdfJson,
      if (magic != null) 'magic': magic,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DocumentsCompanion copyWith({
    Value<String>? id,
    Value<String>? title,
    Value<ScanMode>? mode,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
    Value<DocFolder>? folder,
    Value<String?>? suggestion,
    Value<String?>? pdfJson,
    Value<bool>? magic,
    Value<int>? rowid,
  }) {
    return DocumentsCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      mode: mode ?? this.mode,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      folder: folder ?? this.folder,
      suggestion: suggestion ?? this.suggestion,
      pdfJson: pdfJson ?? this.pdfJson,
      magic: magic ?? this.magic,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (mode.present) {
      map['mode'] = Variable<int>(
        $DocumentsTable.$convertermode.toSql(mode.value),
      );
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (folder.present) {
      map['folder'] = Variable<int>(
        $DocumentsTable.$converterfolder.toSql(folder.value),
      );
    }
    if (suggestion.present) {
      map['suggestion'] = Variable<String>(suggestion.value);
    }
    if (pdfJson.present) {
      map['pdf_json'] = Variable<String>(pdfJson.value);
    }
    if (magic.present) {
      map['magic'] = Variable<bool>(magic.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DocumentsCompanion(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('mode: $mode, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('folder: $folder, ')
          ..write('suggestion: $suggestion, ')
          ..write('pdfJson: $pdfJson, ')
          ..write('magic: $magic, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PagesTable extends Pages with TableInfo<$PagesTable, PageRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PagesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _documentIdMeta = const VerificationMeta(
    'documentId',
  );
  @override
  late final GeneratedColumn<String> documentId = GeneratedColumn<String>(
    'document_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES documents (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _originalPathMeta = const VerificationMeta(
    'originalPath',
  );
  @override
  late final GeneratedColumn<String> originalPath = GeneratedColumn<String>(
    'original_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _editsJsonMeta = const VerificationMeta(
    'editsJson',
  );
  @override
  late final GeneratedColumn<String> editsJson = GeneratedColumn<String>(
    'edits_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pageOrderMeta = const VerificationMeta(
    'pageOrder',
  );
  @override
  late final GeneratedColumn<int> pageOrder = GeneratedColumn<int>(
    'page_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<CardSide?, int> side =
      GeneratedColumn<int>(
        'side',
        aliasedName,
        true,
        type: DriftSqlType.int,
        requiredDuringInsert: false,
      ).withConverter<CardSide?>($PagesTable.$convertersiden);
  static const VerificationMeta _processedPathMeta = const VerificationMeta(
    'processedPath',
  );
  @override
  late final GeneratedColumn<String> processedPath = GeneratedColumn<String>(
    'processed_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _thumbPathMeta = const VerificationMeta(
    'thumbPath',
  );
  @override
  late final GeneratedColumn<String> thumbPath = GeneratedColumn<String>(
    'thumb_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _ocrTextMeta = const VerificationMeta(
    'ocrText',
  );
  @override
  late final GeneratedColumn<String> ocrText = GeneratedColumn<String>(
    'ocr_text',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _detectSrcMeta = const VerificationMeta(
    'detectSrc',
  );
  @override
  late final GeneratedColumn<String> detectSrc = GeneratedColumn<String>(
    'detect_src',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _needsCheckMeta = const VerificationMeta(
    'needsCheck',
  );
  @override
  late final GeneratedColumn<bool> needsCheck = GeneratedColumn<bool>(
    'needs_check',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("needs_check" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    documentId,
    originalPath,
    editsJson,
    pageOrder,
    side,
    processedPath,
    thumbPath,
    ocrText,
    detectSrc,
    needsCheck,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'pages';
  @override
  VerificationContext validateIntegrity(
    Insertable<PageRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('document_id')) {
      context.handle(
        _documentIdMeta,
        documentId.isAcceptableOrUnknown(data['document_id']!, _documentIdMeta),
      );
    } else if (isInserting) {
      context.missing(_documentIdMeta);
    }
    if (data.containsKey('original_path')) {
      context.handle(
        _originalPathMeta,
        originalPath.isAcceptableOrUnknown(
          data['original_path']!,
          _originalPathMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originalPathMeta);
    }
    if (data.containsKey('edits_json')) {
      context.handle(
        _editsJsonMeta,
        editsJson.isAcceptableOrUnknown(data['edits_json']!, _editsJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_editsJsonMeta);
    }
    if (data.containsKey('page_order')) {
      context.handle(
        _pageOrderMeta,
        pageOrder.isAcceptableOrUnknown(data['page_order']!, _pageOrderMeta),
      );
    } else if (isInserting) {
      context.missing(_pageOrderMeta);
    }
    if (data.containsKey('processed_path')) {
      context.handle(
        _processedPathMeta,
        processedPath.isAcceptableOrUnknown(
          data['processed_path']!,
          _processedPathMeta,
        ),
      );
    }
    if (data.containsKey('thumb_path')) {
      context.handle(
        _thumbPathMeta,
        thumbPath.isAcceptableOrUnknown(data['thumb_path']!, _thumbPathMeta),
      );
    }
    if (data.containsKey('ocr_text')) {
      context.handle(
        _ocrTextMeta,
        ocrText.isAcceptableOrUnknown(data['ocr_text']!, _ocrTextMeta),
      );
    }
    if (data.containsKey('detect_src')) {
      context.handle(
        _detectSrcMeta,
        detectSrc.isAcceptableOrUnknown(data['detect_src']!, _detectSrcMeta),
      );
    }
    if (data.containsKey('needs_check')) {
      context.handle(
        _needsCheckMeta,
        needsCheck.isAcceptableOrUnknown(data['needs_check']!, _needsCheckMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PageRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PageRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      documentId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}document_id'],
      )!,
      originalPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}original_path'],
      )!,
      editsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}edits_json'],
      )!,
      pageOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page_order'],
      )!,
      side: $PagesTable.$convertersiden.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.int,
          data['${effectivePrefix}side'],
        ),
      ),
      processedPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}processed_path'],
      ),
      thumbPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thumb_path'],
      ),
      ocrText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ocr_text'],
      ),
      detectSrc: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}detect_src'],
      ),
      needsCheck: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}needs_check'],
      )!,
    );
  }

  @override
  $PagesTable createAlias(String alias) {
    return $PagesTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<CardSide, int, int> $converterside =
      const EnumIndexConverter<CardSide>(CardSide.values);
  static JsonTypeConverter2<CardSide?, int?, int?> $convertersiden =
      JsonTypeConverter2.asNullable($converterside);
}

class PageRow extends DataClass implements Insertable<PageRow> {
  final String id;
  final String documentId;
  final String originalPath;
  final String editsJson;
  final int pageOrder;
  final CardSide? side;
  final String? processedPath;
  final String? thumbPath;
  final String? ocrText;

  /// v7 (v1.4 B2-1 / B2-2): how the corner models decided, and Flash
  /// Magic's "check this page" dot.
  final String? detectSrc;
  final bool needsCheck;
  const PageRow({
    required this.id,
    required this.documentId,
    required this.originalPath,
    required this.editsJson,
    required this.pageOrder,
    this.side,
    this.processedPath,
    this.thumbPath,
    this.ocrText,
    this.detectSrc,
    required this.needsCheck,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['document_id'] = Variable<String>(documentId);
    map['original_path'] = Variable<String>(originalPath);
    map['edits_json'] = Variable<String>(editsJson);
    map['page_order'] = Variable<int>(pageOrder);
    if (!nullToAbsent || side != null) {
      map['side'] = Variable<int>($PagesTable.$convertersiden.toSql(side));
    }
    if (!nullToAbsent || processedPath != null) {
      map['processed_path'] = Variable<String>(processedPath);
    }
    if (!nullToAbsent || thumbPath != null) {
      map['thumb_path'] = Variable<String>(thumbPath);
    }
    if (!nullToAbsent || ocrText != null) {
      map['ocr_text'] = Variable<String>(ocrText);
    }
    if (!nullToAbsent || detectSrc != null) {
      map['detect_src'] = Variable<String>(detectSrc);
    }
    map['needs_check'] = Variable<bool>(needsCheck);
    return map;
  }

  PagesCompanion toCompanion(bool nullToAbsent) {
    return PagesCompanion(
      id: Value(id),
      documentId: Value(documentId),
      originalPath: Value(originalPath),
      editsJson: Value(editsJson),
      pageOrder: Value(pageOrder),
      side: side == null && nullToAbsent ? const Value.absent() : Value(side),
      processedPath: processedPath == null && nullToAbsent
          ? const Value.absent()
          : Value(processedPath),
      thumbPath: thumbPath == null && nullToAbsent
          ? const Value.absent()
          : Value(thumbPath),
      ocrText: ocrText == null && nullToAbsent
          ? const Value.absent()
          : Value(ocrText),
      detectSrc: detectSrc == null && nullToAbsent
          ? const Value.absent()
          : Value(detectSrc),
      needsCheck: Value(needsCheck),
    );
  }

  factory PageRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PageRow(
      id: serializer.fromJson<String>(json['id']),
      documentId: serializer.fromJson<String>(json['documentId']),
      originalPath: serializer.fromJson<String>(json['originalPath']),
      editsJson: serializer.fromJson<String>(json['editsJson']),
      pageOrder: serializer.fromJson<int>(json['pageOrder']),
      side: $PagesTable.$convertersiden.fromJson(
        serializer.fromJson<int?>(json['side']),
      ),
      processedPath: serializer.fromJson<String?>(json['processedPath']),
      thumbPath: serializer.fromJson<String?>(json['thumbPath']),
      ocrText: serializer.fromJson<String?>(json['ocrText']),
      detectSrc: serializer.fromJson<String?>(json['detectSrc']),
      needsCheck: serializer.fromJson<bool>(json['needsCheck']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'documentId': serializer.toJson<String>(documentId),
      'originalPath': serializer.toJson<String>(originalPath),
      'editsJson': serializer.toJson<String>(editsJson),
      'pageOrder': serializer.toJson<int>(pageOrder),
      'side': serializer.toJson<int?>($PagesTable.$convertersiden.toJson(side)),
      'processedPath': serializer.toJson<String?>(processedPath),
      'thumbPath': serializer.toJson<String?>(thumbPath),
      'ocrText': serializer.toJson<String?>(ocrText),
      'detectSrc': serializer.toJson<String?>(detectSrc),
      'needsCheck': serializer.toJson<bool>(needsCheck),
    };
  }

  PageRow copyWith({
    String? id,
    String? documentId,
    String? originalPath,
    String? editsJson,
    int? pageOrder,
    Value<CardSide?> side = const Value.absent(),
    Value<String?> processedPath = const Value.absent(),
    Value<String?> thumbPath = const Value.absent(),
    Value<String?> ocrText = const Value.absent(),
    Value<String?> detectSrc = const Value.absent(),
    bool? needsCheck,
  }) => PageRow(
    id: id ?? this.id,
    documentId: documentId ?? this.documentId,
    originalPath: originalPath ?? this.originalPath,
    editsJson: editsJson ?? this.editsJson,
    pageOrder: pageOrder ?? this.pageOrder,
    side: side.present ? side.value : this.side,
    processedPath: processedPath.present
        ? processedPath.value
        : this.processedPath,
    thumbPath: thumbPath.present ? thumbPath.value : this.thumbPath,
    ocrText: ocrText.present ? ocrText.value : this.ocrText,
    detectSrc: detectSrc.present ? detectSrc.value : this.detectSrc,
    needsCheck: needsCheck ?? this.needsCheck,
  );
  PageRow copyWithCompanion(PagesCompanion data) {
    return PageRow(
      id: data.id.present ? data.id.value : this.id,
      documentId: data.documentId.present
          ? data.documentId.value
          : this.documentId,
      originalPath: data.originalPath.present
          ? data.originalPath.value
          : this.originalPath,
      editsJson: data.editsJson.present ? data.editsJson.value : this.editsJson,
      pageOrder: data.pageOrder.present ? data.pageOrder.value : this.pageOrder,
      side: data.side.present ? data.side.value : this.side,
      processedPath: data.processedPath.present
          ? data.processedPath.value
          : this.processedPath,
      thumbPath: data.thumbPath.present ? data.thumbPath.value : this.thumbPath,
      ocrText: data.ocrText.present ? data.ocrText.value : this.ocrText,
      detectSrc: data.detectSrc.present ? data.detectSrc.value : this.detectSrc,
      needsCheck: data.needsCheck.present
          ? data.needsCheck.value
          : this.needsCheck,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PageRow(')
          ..write('id: $id, ')
          ..write('documentId: $documentId, ')
          ..write('originalPath: $originalPath, ')
          ..write('editsJson: $editsJson, ')
          ..write('pageOrder: $pageOrder, ')
          ..write('side: $side, ')
          ..write('processedPath: $processedPath, ')
          ..write('thumbPath: $thumbPath, ')
          ..write('ocrText: $ocrText, ')
          ..write('detectSrc: $detectSrc, ')
          ..write('needsCheck: $needsCheck')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    documentId,
    originalPath,
    editsJson,
    pageOrder,
    side,
    processedPath,
    thumbPath,
    ocrText,
    detectSrc,
    needsCheck,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PageRow &&
          other.id == this.id &&
          other.documentId == this.documentId &&
          other.originalPath == this.originalPath &&
          other.editsJson == this.editsJson &&
          other.pageOrder == this.pageOrder &&
          other.side == this.side &&
          other.processedPath == this.processedPath &&
          other.thumbPath == this.thumbPath &&
          other.ocrText == this.ocrText &&
          other.detectSrc == this.detectSrc &&
          other.needsCheck == this.needsCheck);
}

class PagesCompanion extends UpdateCompanion<PageRow> {
  final Value<String> id;
  final Value<String> documentId;
  final Value<String> originalPath;
  final Value<String> editsJson;
  final Value<int> pageOrder;
  final Value<CardSide?> side;
  final Value<String?> processedPath;
  final Value<String?> thumbPath;
  final Value<String?> ocrText;
  final Value<String?> detectSrc;
  final Value<bool> needsCheck;
  final Value<int> rowid;
  const PagesCompanion({
    this.id = const Value.absent(),
    this.documentId = const Value.absent(),
    this.originalPath = const Value.absent(),
    this.editsJson = const Value.absent(),
    this.pageOrder = const Value.absent(),
    this.side = const Value.absent(),
    this.processedPath = const Value.absent(),
    this.thumbPath = const Value.absent(),
    this.ocrText = const Value.absent(),
    this.detectSrc = const Value.absent(),
    this.needsCheck = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PagesCompanion.insert({
    required String id,
    required String documentId,
    required String originalPath,
    required String editsJson,
    required int pageOrder,
    this.side = const Value.absent(),
    this.processedPath = const Value.absent(),
    this.thumbPath = const Value.absent(),
    this.ocrText = const Value.absent(),
    this.detectSrc = const Value.absent(),
    this.needsCheck = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       documentId = Value(documentId),
       originalPath = Value(originalPath),
       editsJson = Value(editsJson),
       pageOrder = Value(pageOrder);
  static Insertable<PageRow> custom({
    Expression<String>? id,
    Expression<String>? documentId,
    Expression<String>? originalPath,
    Expression<String>? editsJson,
    Expression<int>? pageOrder,
    Expression<int>? side,
    Expression<String>? processedPath,
    Expression<String>? thumbPath,
    Expression<String>? ocrText,
    Expression<String>? detectSrc,
    Expression<bool>? needsCheck,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (documentId != null) 'document_id': documentId,
      if (originalPath != null) 'original_path': originalPath,
      if (editsJson != null) 'edits_json': editsJson,
      if (pageOrder != null) 'page_order': pageOrder,
      if (side != null) 'side': side,
      if (processedPath != null) 'processed_path': processedPath,
      if (thumbPath != null) 'thumb_path': thumbPath,
      if (ocrText != null) 'ocr_text': ocrText,
      if (detectSrc != null) 'detect_src': detectSrc,
      if (needsCheck != null) 'needs_check': needsCheck,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PagesCompanion copyWith({
    Value<String>? id,
    Value<String>? documentId,
    Value<String>? originalPath,
    Value<String>? editsJson,
    Value<int>? pageOrder,
    Value<CardSide?>? side,
    Value<String?>? processedPath,
    Value<String?>? thumbPath,
    Value<String?>? ocrText,
    Value<String?>? detectSrc,
    Value<bool>? needsCheck,
    Value<int>? rowid,
  }) {
    return PagesCompanion(
      id: id ?? this.id,
      documentId: documentId ?? this.documentId,
      originalPath: originalPath ?? this.originalPath,
      editsJson: editsJson ?? this.editsJson,
      pageOrder: pageOrder ?? this.pageOrder,
      side: side ?? this.side,
      processedPath: processedPath ?? this.processedPath,
      thumbPath: thumbPath ?? this.thumbPath,
      ocrText: ocrText ?? this.ocrText,
      detectSrc: detectSrc ?? this.detectSrc,
      needsCheck: needsCheck ?? this.needsCheck,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (documentId.present) {
      map['document_id'] = Variable<String>(documentId.value);
    }
    if (originalPath.present) {
      map['original_path'] = Variable<String>(originalPath.value);
    }
    if (editsJson.present) {
      map['edits_json'] = Variable<String>(editsJson.value);
    }
    if (pageOrder.present) {
      map['page_order'] = Variable<int>(pageOrder.value);
    }
    if (side.present) {
      map['side'] = Variable<int>(
        $PagesTable.$convertersiden.toSql(side.value),
      );
    }
    if (processedPath.present) {
      map['processed_path'] = Variable<String>(processedPath.value);
    }
    if (thumbPath.present) {
      map['thumb_path'] = Variable<String>(thumbPath.value);
    }
    if (ocrText.present) {
      map['ocr_text'] = Variable<String>(ocrText.value);
    }
    if (detectSrc.present) {
      map['detect_src'] = Variable<String>(detectSrc.value);
    }
    if (needsCheck.present) {
      map['needs_check'] = Variable<bool>(needsCheck.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PagesCompanion(')
          ..write('id: $id, ')
          ..write('documentId: $documentId, ')
          ..write('originalPath: $originalPath, ')
          ..write('editsJson: $editsJson, ')
          ..write('pageOrder: $pageOrder, ')
          ..write('side: $side, ')
          ..write('processedPath: $processedPath, ')
          ..write('thumbPath: $thumbPath, ')
          ..write('ocrText: $ocrText, ')
          ..write('detectSrc: $detectSrc, ')
          ..write('needsCheck: $needsCheck, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ActivitiesTable extends Activities
    with TableInfo<$ActivitiesTable, ActivityRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ActivitiesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _documentIdMeta = const VerificationMeta(
    'documentId',
  );
  @override
  late final GeneratedColumn<String> documentId = GeneratedColumn<String>(
    'document_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES documents (id) ON DELETE CASCADE',
    ),
  );
  @override
  late final GeneratedColumnWithTypeConverter<ActivityType, int> type =
      GeneratedColumn<int>(
        'type',
        aliasedName,
        false,
        type: DriftSqlType.int,
        requiredDuringInsert: true,
      ).withConverter<ActivityType>($ActivitiesTable.$convertertype);
  static const VerificationMeta _atMeta = const VerificationMeta('at');
  @override
  late final GeneratedColumn<DateTime> at = GeneratedColumn<DateTime>(
    'at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, documentId, type, at];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'activities';
  @override
  VerificationContext validateIntegrity(
    Insertable<ActivityRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('document_id')) {
      context.handle(
        _documentIdMeta,
        documentId.isAcceptableOrUnknown(data['document_id']!, _documentIdMeta),
      );
    } else if (isInserting) {
      context.missing(_documentIdMeta);
    }
    if (data.containsKey('at')) {
      context.handle(_atMeta, at.isAcceptableOrUnknown(data['at']!, _atMeta));
    } else if (isInserting) {
      context.missing(_atMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ActivityRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ActivityRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      documentId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}document_id'],
      )!,
      type: $ActivitiesTable.$convertertype.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.int,
          data['${effectivePrefix}type'],
        )!,
      ),
      at: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}at'],
      )!,
    );
  }

  @override
  $ActivitiesTable createAlias(String alias) {
    return $ActivitiesTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<ActivityType, int, int> $convertertype =
      const EnumIndexConverter<ActivityType>(ActivityType.values);
}

class ActivityRow extends DataClass implements Insertable<ActivityRow> {
  final String id;
  final String documentId;
  final ActivityType type;
  final DateTime at;
  const ActivityRow({
    required this.id,
    required this.documentId,
    required this.type,
    required this.at,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['document_id'] = Variable<String>(documentId);
    {
      map['type'] = Variable<int>($ActivitiesTable.$convertertype.toSql(type));
    }
    map['at'] = Variable<DateTime>(at);
    return map;
  }

  ActivitiesCompanion toCompanion(bool nullToAbsent) {
    return ActivitiesCompanion(
      id: Value(id),
      documentId: Value(documentId),
      type: Value(type),
      at: Value(at),
    );
  }

  factory ActivityRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ActivityRow(
      id: serializer.fromJson<String>(json['id']),
      documentId: serializer.fromJson<String>(json['documentId']),
      type: $ActivitiesTable.$convertertype.fromJson(
        serializer.fromJson<int>(json['type']),
      ),
      at: serializer.fromJson<DateTime>(json['at']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'documentId': serializer.toJson<String>(documentId),
      'type': serializer.toJson<int>(
        $ActivitiesTable.$convertertype.toJson(type),
      ),
      'at': serializer.toJson<DateTime>(at),
    };
  }

  ActivityRow copyWith({
    String? id,
    String? documentId,
    ActivityType? type,
    DateTime? at,
  }) => ActivityRow(
    id: id ?? this.id,
    documentId: documentId ?? this.documentId,
    type: type ?? this.type,
    at: at ?? this.at,
  );
  ActivityRow copyWithCompanion(ActivitiesCompanion data) {
    return ActivityRow(
      id: data.id.present ? data.id.value : this.id,
      documentId: data.documentId.present
          ? data.documentId.value
          : this.documentId,
      type: data.type.present ? data.type.value : this.type,
      at: data.at.present ? data.at.value : this.at,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ActivityRow(')
          ..write('id: $id, ')
          ..write('documentId: $documentId, ')
          ..write('type: $type, ')
          ..write('at: $at')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, documentId, type, at);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ActivityRow &&
          other.id == this.id &&
          other.documentId == this.documentId &&
          other.type == this.type &&
          other.at == this.at);
}

class ActivitiesCompanion extends UpdateCompanion<ActivityRow> {
  final Value<String> id;
  final Value<String> documentId;
  final Value<ActivityType> type;
  final Value<DateTime> at;
  final Value<int> rowid;
  const ActivitiesCompanion({
    this.id = const Value.absent(),
    this.documentId = const Value.absent(),
    this.type = const Value.absent(),
    this.at = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ActivitiesCompanion.insert({
    required String id,
    required String documentId,
    required ActivityType type,
    required DateTime at,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       documentId = Value(documentId),
       type = Value(type),
       at = Value(at);
  static Insertable<ActivityRow> custom({
    Expression<String>? id,
    Expression<String>? documentId,
    Expression<int>? type,
    Expression<DateTime>? at,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (documentId != null) 'document_id': documentId,
      if (type != null) 'type': type,
      if (at != null) 'at': at,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ActivitiesCompanion copyWith({
    Value<String>? id,
    Value<String>? documentId,
    Value<ActivityType>? type,
    Value<DateTime>? at,
    Value<int>? rowid,
  }) {
    return ActivitiesCompanion(
      id: id ?? this.id,
      documentId: documentId ?? this.documentId,
      type: type ?? this.type,
      at: at ?? this.at,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (documentId.present) {
      map['document_id'] = Variable<String>(documentId.value);
    }
    if (type.present) {
      map['type'] = Variable<int>(
        $ActivitiesTable.$convertertype.toSql(type.value),
      );
    }
    if (at.present) {
      map['at'] = Variable<DateTime>(at.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ActivitiesCompanion(')
          ..write('id: $id, ')
          ..write('documentId: $documentId, ')
          ..write('type: $type, ')
          ..write('at: $at, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DraftPagesTable extends DraftPages
    with TableInfo<$DraftPagesTable, DraftPageRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DraftPagesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<ScanMode, int> mode =
      GeneratedColumn<int>(
        'mode',
        aliasedName,
        false,
        type: DriftSqlType.int,
        requiredDuringInsert: true,
      ).withConverter<ScanMode>($DraftPagesTable.$convertermode);
  static const VerificationMeta _originalPathMeta = const VerificationMeta(
    'originalPath',
  );
  @override
  late final GeneratedColumn<String> originalPath = GeneratedColumn<String>(
    'original_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _editsJsonMeta = const VerificationMeta(
    'editsJson',
  );
  @override
  late final GeneratedColumn<String> editsJson = GeneratedColumn<String>(
    'edits_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pageOrderMeta = const VerificationMeta(
    'pageOrder',
  );
  @override
  late final GeneratedColumn<int> pageOrder = GeneratedColumn<int>(
    'page_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<CardSide?, int> side =
      GeneratedColumn<int>(
        'side',
        aliasedName,
        true,
        type: DriftSqlType.int,
        requiredDuringInsert: false,
      ).withConverter<CardSide?>($DraftPagesTable.$convertersiden);
  static const VerificationMeta _edgesDetectedMeta = const VerificationMeta(
    'edgesDetected',
  );
  @override
  late final GeneratedColumn<bool> edgesDetected = GeneratedColumn<bool>(
    'edges_detected',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("edges_detected" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _savedAtMeta = const VerificationMeta(
    'savedAt',
  );
  @override
  late final GeneratedColumn<DateTime> savedAt = GeneratedColumn<DateTime>(
    'saved_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    mode,
    originalPath,
    editsJson,
    pageOrder,
    side,
    edgesDetected,
    savedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'draft_pages';
  @override
  VerificationContext validateIntegrity(
    Insertable<DraftPageRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('original_path')) {
      context.handle(
        _originalPathMeta,
        originalPath.isAcceptableOrUnknown(
          data['original_path']!,
          _originalPathMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originalPathMeta);
    }
    if (data.containsKey('edits_json')) {
      context.handle(
        _editsJsonMeta,
        editsJson.isAcceptableOrUnknown(data['edits_json']!, _editsJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_editsJsonMeta);
    }
    if (data.containsKey('page_order')) {
      context.handle(
        _pageOrderMeta,
        pageOrder.isAcceptableOrUnknown(data['page_order']!, _pageOrderMeta),
      );
    } else if (isInserting) {
      context.missing(_pageOrderMeta);
    }
    if (data.containsKey('edges_detected')) {
      context.handle(
        _edgesDetectedMeta,
        edgesDetected.isAcceptableOrUnknown(
          data['edges_detected']!,
          _edgesDetectedMeta,
        ),
      );
    }
    if (data.containsKey('saved_at')) {
      context.handle(
        _savedAtMeta,
        savedAt.isAcceptableOrUnknown(data['saved_at']!, _savedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_savedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  DraftPageRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DraftPageRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      mode: $DraftPagesTable.$convertermode.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.int,
          data['${effectivePrefix}mode'],
        )!,
      ),
      originalPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}original_path'],
      )!,
      editsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}edits_json'],
      )!,
      pageOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page_order'],
      )!,
      side: $DraftPagesTable.$convertersiden.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.int,
          data['${effectivePrefix}side'],
        ),
      ),
      edgesDetected: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}edges_detected'],
      )!,
      savedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}saved_at'],
      )!,
    );
  }

  @override
  $DraftPagesTable createAlias(String alias) {
    return $DraftPagesTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<ScanMode, int, int> $convertermode =
      const EnumIndexConverter<ScanMode>(ScanMode.values);
  static JsonTypeConverter2<CardSide, int, int> $converterside =
      const EnumIndexConverter<CardSide>(CardSide.values);
  static JsonTypeConverter2<CardSide?, int?, int?> $convertersiden =
      JsonTypeConverter2.asNullable($converterside);
}

class DraftPageRow extends DataClass implements Insertable<DraftPageRow> {
  final String id;
  final ScanMode mode;
  final String originalPath;
  final String editsJson;
  final int pageOrder;
  final CardSide? side;
  final bool edgesDetected;
  final DateTime savedAt;
  const DraftPageRow({
    required this.id,
    required this.mode,
    required this.originalPath,
    required this.editsJson,
    required this.pageOrder,
    this.side,
    required this.edgesDetected,
    required this.savedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    {
      map['mode'] = Variable<int>($DraftPagesTable.$convertermode.toSql(mode));
    }
    map['original_path'] = Variable<String>(originalPath);
    map['edits_json'] = Variable<String>(editsJson);
    map['page_order'] = Variable<int>(pageOrder);
    if (!nullToAbsent || side != null) {
      map['side'] = Variable<int>($DraftPagesTable.$convertersiden.toSql(side));
    }
    map['edges_detected'] = Variable<bool>(edgesDetected);
    map['saved_at'] = Variable<DateTime>(savedAt);
    return map;
  }

  DraftPagesCompanion toCompanion(bool nullToAbsent) {
    return DraftPagesCompanion(
      id: Value(id),
      mode: Value(mode),
      originalPath: Value(originalPath),
      editsJson: Value(editsJson),
      pageOrder: Value(pageOrder),
      side: side == null && nullToAbsent ? const Value.absent() : Value(side),
      edgesDetected: Value(edgesDetected),
      savedAt: Value(savedAt),
    );
  }

  factory DraftPageRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DraftPageRow(
      id: serializer.fromJson<String>(json['id']),
      mode: $DraftPagesTable.$convertermode.fromJson(
        serializer.fromJson<int>(json['mode']),
      ),
      originalPath: serializer.fromJson<String>(json['originalPath']),
      editsJson: serializer.fromJson<String>(json['editsJson']),
      pageOrder: serializer.fromJson<int>(json['pageOrder']),
      side: $DraftPagesTable.$convertersiden.fromJson(
        serializer.fromJson<int?>(json['side']),
      ),
      edgesDetected: serializer.fromJson<bool>(json['edgesDetected']),
      savedAt: serializer.fromJson<DateTime>(json['savedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'mode': serializer.toJson<int>(
        $DraftPagesTable.$convertermode.toJson(mode),
      ),
      'originalPath': serializer.toJson<String>(originalPath),
      'editsJson': serializer.toJson<String>(editsJson),
      'pageOrder': serializer.toJson<int>(pageOrder),
      'side': serializer.toJson<int?>(
        $DraftPagesTable.$convertersiden.toJson(side),
      ),
      'edgesDetected': serializer.toJson<bool>(edgesDetected),
      'savedAt': serializer.toJson<DateTime>(savedAt),
    };
  }

  DraftPageRow copyWith({
    String? id,
    ScanMode? mode,
    String? originalPath,
    String? editsJson,
    int? pageOrder,
    Value<CardSide?> side = const Value.absent(),
    bool? edgesDetected,
    DateTime? savedAt,
  }) => DraftPageRow(
    id: id ?? this.id,
    mode: mode ?? this.mode,
    originalPath: originalPath ?? this.originalPath,
    editsJson: editsJson ?? this.editsJson,
    pageOrder: pageOrder ?? this.pageOrder,
    side: side.present ? side.value : this.side,
    edgesDetected: edgesDetected ?? this.edgesDetected,
    savedAt: savedAt ?? this.savedAt,
  );
  DraftPageRow copyWithCompanion(DraftPagesCompanion data) {
    return DraftPageRow(
      id: data.id.present ? data.id.value : this.id,
      mode: data.mode.present ? data.mode.value : this.mode,
      originalPath: data.originalPath.present
          ? data.originalPath.value
          : this.originalPath,
      editsJson: data.editsJson.present ? data.editsJson.value : this.editsJson,
      pageOrder: data.pageOrder.present ? data.pageOrder.value : this.pageOrder,
      side: data.side.present ? data.side.value : this.side,
      edgesDetected: data.edgesDetected.present
          ? data.edgesDetected.value
          : this.edgesDetected,
      savedAt: data.savedAt.present ? data.savedAt.value : this.savedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DraftPageRow(')
          ..write('id: $id, ')
          ..write('mode: $mode, ')
          ..write('originalPath: $originalPath, ')
          ..write('editsJson: $editsJson, ')
          ..write('pageOrder: $pageOrder, ')
          ..write('side: $side, ')
          ..write('edgesDetected: $edgesDetected, ')
          ..write('savedAt: $savedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    mode,
    originalPath,
    editsJson,
    pageOrder,
    side,
    edgesDetected,
    savedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DraftPageRow &&
          other.id == this.id &&
          other.mode == this.mode &&
          other.originalPath == this.originalPath &&
          other.editsJson == this.editsJson &&
          other.pageOrder == this.pageOrder &&
          other.side == this.side &&
          other.edgesDetected == this.edgesDetected &&
          other.savedAt == this.savedAt);
}

class DraftPagesCompanion extends UpdateCompanion<DraftPageRow> {
  final Value<String> id;
  final Value<ScanMode> mode;
  final Value<String> originalPath;
  final Value<String> editsJson;
  final Value<int> pageOrder;
  final Value<CardSide?> side;
  final Value<bool> edgesDetected;
  final Value<DateTime> savedAt;
  final Value<int> rowid;
  const DraftPagesCompanion({
    this.id = const Value.absent(),
    this.mode = const Value.absent(),
    this.originalPath = const Value.absent(),
    this.editsJson = const Value.absent(),
    this.pageOrder = const Value.absent(),
    this.side = const Value.absent(),
    this.edgesDetected = const Value.absent(),
    this.savedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DraftPagesCompanion.insert({
    required String id,
    required ScanMode mode,
    required String originalPath,
    required String editsJson,
    required int pageOrder,
    this.side = const Value.absent(),
    this.edgesDetected = const Value.absent(),
    required DateTime savedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       mode = Value(mode),
       originalPath = Value(originalPath),
       editsJson = Value(editsJson),
       pageOrder = Value(pageOrder),
       savedAt = Value(savedAt);
  static Insertable<DraftPageRow> custom({
    Expression<String>? id,
    Expression<int>? mode,
    Expression<String>? originalPath,
    Expression<String>? editsJson,
    Expression<int>? pageOrder,
    Expression<int>? side,
    Expression<bool>? edgesDetected,
    Expression<DateTime>? savedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (mode != null) 'mode': mode,
      if (originalPath != null) 'original_path': originalPath,
      if (editsJson != null) 'edits_json': editsJson,
      if (pageOrder != null) 'page_order': pageOrder,
      if (side != null) 'side': side,
      if (edgesDetected != null) 'edges_detected': edgesDetected,
      if (savedAt != null) 'saved_at': savedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DraftPagesCompanion copyWith({
    Value<String>? id,
    Value<ScanMode>? mode,
    Value<String>? originalPath,
    Value<String>? editsJson,
    Value<int>? pageOrder,
    Value<CardSide?>? side,
    Value<bool>? edgesDetected,
    Value<DateTime>? savedAt,
    Value<int>? rowid,
  }) {
    return DraftPagesCompanion(
      id: id ?? this.id,
      mode: mode ?? this.mode,
      originalPath: originalPath ?? this.originalPath,
      editsJson: editsJson ?? this.editsJson,
      pageOrder: pageOrder ?? this.pageOrder,
      side: side ?? this.side,
      edgesDetected: edgesDetected ?? this.edgesDetected,
      savedAt: savedAt ?? this.savedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (mode.present) {
      map['mode'] = Variable<int>(
        $DraftPagesTable.$convertermode.toSql(mode.value),
      );
    }
    if (originalPath.present) {
      map['original_path'] = Variable<String>(originalPath.value);
    }
    if (editsJson.present) {
      map['edits_json'] = Variable<String>(editsJson.value);
    }
    if (pageOrder.present) {
      map['page_order'] = Variable<int>(pageOrder.value);
    }
    if (side.present) {
      map['side'] = Variable<int>(
        $DraftPagesTable.$convertersiden.toSql(side.value),
      );
    }
    if (edgesDetected.present) {
      map['edges_detected'] = Variable<bool>(edgesDetected.value);
    }
    if (savedAt.present) {
      map['saved_at'] = Variable<DateTime>(savedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DraftPagesCompanion(')
          ..write('id: $id, ')
          ..write('mode: $mode, ')
          ..write('originalPath: $originalPath, ')
          ..write('editsJson: $editsJson, ')
          ..write('pageOrder: $pageOrder, ')
          ..write('side: $side, ')
          ..write('edgesDetected: $edgesDetected, ')
          ..write('savedAt: $savedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $DocumentsTable documents = $DocumentsTable(this);
  late final $PagesTable pages = $PagesTable(this);
  late final $ActivitiesTable activities = $ActivitiesTable(this);
  late final $DraftPagesTable draftPages = $DraftPagesTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    documents,
    pages,
    activities,
    draftPages,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'documents',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('pages', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'documents',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('activities', kind: UpdateKind.delete)],
    ),
  ]);
  @override
  DriftDatabaseOptions get options =>
      const DriftDatabaseOptions(storeDateTimeAsText: true);
}

typedef $$DocumentsTableCreateCompanionBuilder =
    DocumentsCompanion Function({
      required String id,
      required String title,
      required ScanMode mode,
      required DateTime createdAt,
      required DateTime updatedAt,
      Value<DocFolder> folder,
      Value<String?> suggestion,
      Value<String?> pdfJson,
      Value<bool> magic,
      Value<int> rowid,
    });
typedef $$DocumentsTableUpdateCompanionBuilder =
    DocumentsCompanion Function({
      Value<String> id,
      Value<String> title,
      Value<ScanMode> mode,
      Value<DateTime> createdAt,
      Value<DateTime> updatedAt,
      Value<DocFolder> folder,
      Value<String?> suggestion,
      Value<String?> pdfJson,
      Value<bool> magic,
      Value<int> rowid,
    });

final class $$DocumentsTableReferences
    extends BaseReferences<_$AppDatabase, $DocumentsTable, DocumentRow> {
  $$DocumentsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$PagesTable, List<PageRow>> _pagesRefsTable(
    _$AppDatabase db,
  ) => MultiTypedResultKey.fromTable(
    db.pages,
    aliasName: 'documents__id__pages__document_id',
  );

  $$PagesTableProcessedTableManager get pagesRefs {
    final manager = $$PagesTableTableManager(
      $_db,
      $_db.pages,
    ).filter((f) => f.documentId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_pagesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$ActivitiesTable, List<ActivityRow>>
  _activitiesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.activities,
    aliasName: 'documents__id__activities__document_id',
  );

  $$ActivitiesTableProcessedTableManager get activitiesRefs {
    final manager = $$ActivitiesTableTableManager(
      $_db,
      $_db.activities,
    ).filter((f) => f.documentId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_activitiesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$DocumentsTableFilterComposer
    extends Composer<_$AppDatabase, $DocumentsTable> {
  $$DocumentsTableFilterComposer({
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

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<ScanMode, ScanMode, int> get mode =>
      $composableBuilder(
        column: $table.mode,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DocFolder, DocFolder, int> get folder =>
      $composableBuilder(
        column: $table.folder,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<String> get suggestion => $composableBuilder(
    column: $table.suggestion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pdfJson => $composableBuilder(
    column: $table.pdfJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get magic => $composableBuilder(
    column: $table.magic,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> pagesRefs(
    Expression<bool> Function($$PagesTableFilterComposer f) f,
  ) {
    final $$PagesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.pages,
      getReferencedColumn: (t) => t.documentId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PagesTableFilterComposer(
            $db: $db,
            $table: $db.pages,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> activitiesRefs(
    Expression<bool> Function($$ActivitiesTableFilterComposer f) f,
  ) {
    final $$ActivitiesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.activities,
      getReferencedColumn: (t) => t.documentId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ActivitiesTableFilterComposer(
            $db: $db,
            $table: $db.activities,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$DocumentsTableOrderingComposer
    extends Composer<_$AppDatabase, $DocumentsTable> {
  $$DocumentsTableOrderingComposer({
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

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get mode => $composableBuilder(
    column: $table.mode,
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

  ColumnOrderings<int> get folder => $composableBuilder(
    column: $table.folder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get suggestion => $composableBuilder(
    column: $table.suggestion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pdfJson => $composableBuilder(
    column: $table.pdfJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get magic => $composableBuilder(
    column: $table.magic,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$DocumentsTableAnnotationComposer
    extends Composer<_$AppDatabase, $DocumentsTable> {
  $$DocumentsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumnWithTypeConverter<ScanMode, int> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DocFolder, int> get folder =>
      $composableBuilder(column: $table.folder, builder: (column) => column);

  GeneratedColumn<String> get suggestion => $composableBuilder(
    column: $table.suggestion,
    builder: (column) => column,
  );

  GeneratedColumn<String> get pdfJson =>
      $composableBuilder(column: $table.pdfJson, builder: (column) => column);

  GeneratedColumn<bool> get magic =>
      $composableBuilder(column: $table.magic, builder: (column) => column);

  Expression<T> pagesRefs<T extends Object>(
    Expression<T> Function($$PagesTableAnnotationComposer a) f,
  ) {
    final $$PagesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.pages,
      getReferencedColumn: (t) => t.documentId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PagesTableAnnotationComposer(
            $db: $db,
            $table: $db.pages,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> activitiesRefs<T extends Object>(
    Expression<T> Function($$ActivitiesTableAnnotationComposer a) f,
  ) {
    final $$ActivitiesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.activities,
      getReferencedColumn: (t) => t.documentId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ActivitiesTableAnnotationComposer(
            $db: $db,
            $table: $db.activities,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$DocumentsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $DocumentsTable,
          DocumentRow,
          $$DocumentsTableFilterComposer,
          $$DocumentsTableOrderingComposer,
          $$DocumentsTableAnnotationComposer,
          $$DocumentsTableCreateCompanionBuilder,
          $$DocumentsTableUpdateCompanionBuilder,
          (DocumentRow, $$DocumentsTableReferences),
          DocumentRow,
          PrefetchHooks Function({bool pagesRefs, bool activitiesRefs})
        > {
  $$DocumentsTableTableManager(_$AppDatabase db, $DocumentsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DocumentsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DocumentsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DocumentsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<ScanMode> mode = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<DocFolder> folder = const Value.absent(),
                Value<String?> suggestion = const Value.absent(),
                Value<String?> pdfJson = const Value.absent(),
                Value<bool> magic = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DocumentsCompanion(
                id: id,
                title: title,
                mode: mode,
                createdAt: createdAt,
                updatedAt: updatedAt,
                folder: folder,
                suggestion: suggestion,
                pdfJson: pdfJson,
                magic: magic,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String title,
                required ScanMode mode,
                required DateTime createdAt,
                required DateTime updatedAt,
                Value<DocFolder> folder = const Value.absent(),
                Value<String?> suggestion = const Value.absent(),
                Value<String?> pdfJson = const Value.absent(),
                Value<bool> magic = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DocumentsCompanion.insert(
                id: id,
                title: title,
                mode: mode,
                createdAt: createdAt,
                updatedAt: updatedAt,
                folder: folder,
                suggestion: suggestion,
                pdfJson: pdfJson,
                magic: magic,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable(table),
                  $$DocumentsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({pagesRefs = false, activitiesRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (pagesRefs) db.pages,
                if (activitiesRefs) db.activities,
              ],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (pagesRefs)
                    await $_getPrefetchedData<
                      DocumentRow,
                      $DocumentsTable,
                      PageRow
                    >(
                      currentTable: table,
                      referencedTable: $$DocumentsTableReferences
                          ._pagesRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$DocumentsTableReferences(db, table, p0).pagesRefs,
                      referencedItemsForCurrentItem: (item, referencedItems) =>
                          referencedItems.where((e) => e.documentId == item.id),
                      typedResults: items,
                    ),
                  if (activitiesRefs)
                    await $_getPrefetchedData<
                      DocumentRow,
                      $DocumentsTable,
                      ActivityRow
                    >(
                      currentTable: table,
                      referencedTable: $$DocumentsTableReferences
                          ._activitiesRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$DocumentsTableReferences(
                            db,
                            table,
                            p0,
                          ).activitiesRefs,
                      referencedItemsForCurrentItem: (item, referencedItems) =>
                          referencedItems.where((e) => e.documentId == item.id),
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$DocumentsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $DocumentsTable,
      DocumentRow,
      $$DocumentsTableFilterComposer,
      $$DocumentsTableOrderingComposer,
      $$DocumentsTableAnnotationComposer,
      $$DocumentsTableCreateCompanionBuilder,
      $$DocumentsTableUpdateCompanionBuilder,
      (DocumentRow, $$DocumentsTableReferences),
      DocumentRow,
      PrefetchHooks Function({bool pagesRefs, bool activitiesRefs})
    >;
typedef $$PagesTableCreateCompanionBuilder =
    PagesCompanion Function({
      required String id,
      required String documentId,
      required String originalPath,
      required String editsJson,
      required int pageOrder,
      Value<CardSide?> side,
      Value<String?> processedPath,
      Value<String?> thumbPath,
      Value<String?> ocrText,
      Value<String?> detectSrc,
      Value<bool> needsCheck,
      Value<int> rowid,
    });
typedef $$PagesTableUpdateCompanionBuilder =
    PagesCompanion Function({
      Value<String> id,
      Value<String> documentId,
      Value<String> originalPath,
      Value<String> editsJson,
      Value<int> pageOrder,
      Value<CardSide?> side,
      Value<String?> processedPath,
      Value<String?> thumbPath,
      Value<String?> ocrText,
      Value<String?> detectSrc,
      Value<bool> needsCheck,
      Value<int> rowid,
    });

final class $$PagesTableReferences
    extends BaseReferences<_$AppDatabase, $PagesTable, PageRow> {
  $$PagesTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $DocumentsTable _documentIdTable(_$AppDatabase db) =>
      db.documents.createAlias('pages__document_id__documents__id');

  $$DocumentsTableProcessedTableManager get documentId {
    final $_column = $_itemColumn<String>('document_id')!;

    final manager = $$DocumentsTableTableManager(
      $_db,
      $_db.documents,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_documentIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$PagesTableFilterComposer extends Composer<_$AppDatabase, $PagesTable> {
  $$PagesTableFilterComposer({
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

  ColumnFilters<String> get originalPath => $composableBuilder(
    column: $table.originalPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get editsJson => $composableBuilder(
    column: $table.editsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get pageOrder => $composableBuilder(
    column: $table.pageOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<CardSide?, CardSide, int> get side =>
      $composableBuilder(
        column: $table.side,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<String> get processedPath => $composableBuilder(
    column: $table.processedPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get thumbPath => $composableBuilder(
    column: $table.thumbPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ocrText => $composableBuilder(
    column: $table.ocrText,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get detectSrc => $composableBuilder(
    column: $table.detectSrc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get needsCheck => $composableBuilder(
    column: $table.needsCheck,
    builder: (column) => ColumnFilters(column),
  );

  $$DocumentsTableFilterComposer get documentId {
    final $$DocumentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.documentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableFilterComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PagesTableOrderingComposer
    extends Composer<_$AppDatabase, $PagesTable> {
  $$PagesTableOrderingComposer({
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

  ColumnOrderings<String> get originalPath => $composableBuilder(
    column: $table.originalPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get editsJson => $composableBuilder(
    column: $table.editsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get pageOrder => $composableBuilder(
    column: $table.pageOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get side => $composableBuilder(
    column: $table.side,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get processedPath => $composableBuilder(
    column: $table.processedPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get thumbPath => $composableBuilder(
    column: $table.thumbPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ocrText => $composableBuilder(
    column: $table.ocrText,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get detectSrc => $composableBuilder(
    column: $table.detectSrc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get needsCheck => $composableBuilder(
    column: $table.needsCheck,
    builder: (column) => ColumnOrderings(column),
  );

  $$DocumentsTableOrderingComposer get documentId {
    final $$DocumentsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.documentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableOrderingComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PagesTableAnnotationComposer
    extends Composer<_$AppDatabase, $PagesTable> {
  $$PagesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get originalPath => $composableBuilder(
    column: $table.originalPath,
    builder: (column) => column,
  );

  GeneratedColumn<String> get editsJson =>
      $composableBuilder(column: $table.editsJson, builder: (column) => column);

  GeneratedColumn<int> get pageOrder =>
      $composableBuilder(column: $table.pageOrder, builder: (column) => column);

  GeneratedColumnWithTypeConverter<CardSide?, int> get side =>
      $composableBuilder(column: $table.side, builder: (column) => column);

  GeneratedColumn<String> get processedPath => $composableBuilder(
    column: $table.processedPath,
    builder: (column) => column,
  );

  GeneratedColumn<String> get thumbPath =>
      $composableBuilder(column: $table.thumbPath, builder: (column) => column);

  GeneratedColumn<String> get ocrText =>
      $composableBuilder(column: $table.ocrText, builder: (column) => column);

  GeneratedColumn<String> get detectSrc =>
      $composableBuilder(column: $table.detectSrc, builder: (column) => column);

  GeneratedColumn<bool> get needsCheck => $composableBuilder(
    column: $table.needsCheck,
    builder: (column) => column,
  );

  $$DocumentsTableAnnotationComposer get documentId {
    final $$DocumentsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.documentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableAnnotationComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PagesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PagesTable,
          PageRow,
          $$PagesTableFilterComposer,
          $$PagesTableOrderingComposer,
          $$PagesTableAnnotationComposer,
          $$PagesTableCreateCompanionBuilder,
          $$PagesTableUpdateCompanionBuilder,
          (PageRow, $$PagesTableReferences),
          PageRow,
          PrefetchHooks Function({bool documentId})
        > {
  $$PagesTableTableManager(_$AppDatabase db, $PagesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PagesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PagesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PagesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> documentId = const Value.absent(),
                Value<String> originalPath = const Value.absent(),
                Value<String> editsJson = const Value.absent(),
                Value<int> pageOrder = const Value.absent(),
                Value<CardSide?> side = const Value.absent(),
                Value<String?> processedPath = const Value.absent(),
                Value<String?> thumbPath = const Value.absent(),
                Value<String?> ocrText = const Value.absent(),
                Value<String?> detectSrc = const Value.absent(),
                Value<bool> needsCheck = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PagesCompanion(
                id: id,
                documentId: documentId,
                originalPath: originalPath,
                editsJson: editsJson,
                pageOrder: pageOrder,
                side: side,
                processedPath: processedPath,
                thumbPath: thumbPath,
                ocrText: ocrText,
                detectSrc: detectSrc,
                needsCheck: needsCheck,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String documentId,
                required String originalPath,
                required String editsJson,
                required int pageOrder,
                Value<CardSide?> side = const Value.absent(),
                Value<String?> processedPath = const Value.absent(),
                Value<String?> thumbPath = const Value.absent(),
                Value<String?> ocrText = const Value.absent(),
                Value<String?> detectSrc = const Value.absent(),
                Value<bool> needsCheck = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PagesCompanion.insert(
                id: id,
                documentId: documentId,
                originalPath: originalPath,
                editsJson: editsJson,
                pageOrder: pageOrder,
                side: side,
                processedPath: processedPath,
                thumbPath: thumbPath,
                ocrText: ocrText,
                detectSrc: detectSrc,
                needsCheck: needsCheck,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) =>
                    (e.readTable(table), $$PagesTableReferences(db, table, e)),
              )
              .toList(),
          prefetchHooksCallback: ({documentId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (documentId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.documentId,
                                referencedTable: $$PagesTableReferences
                                    ._documentIdTable(db),
                                referencedColumn: $$PagesTableReferences
                                    ._documentIdTable(db)
                                    .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$PagesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PagesTable,
      PageRow,
      $$PagesTableFilterComposer,
      $$PagesTableOrderingComposer,
      $$PagesTableAnnotationComposer,
      $$PagesTableCreateCompanionBuilder,
      $$PagesTableUpdateCompanionBuilder,
      (PageRow, $$PagesTableReferences),
      PageRow,
      PrefetchHooks Function({bool documentId})
    >;
typedef $$ActivitiesTableCreateCompanionBuilder =
    ActivitiesCompanion Function({
      required String id,
      required String documentId,
      required ActivityType type,
      required DateTime at,
      Value<int> rowid,
    });
typedef $$ActivitiesTableUpdateCompanionBuilder =
    ActivitiesCompanion Function({
      Value<String> id,
      Value<String> documentId,
      Value<ActivityType> type,
      Value<DateTime> at,
      Value<int> rowid,
    });

final class $$ActivitiesTableReferences
    extends BaseReferences<_$AppDatabase, $ActivitiesTable, ActivityRow> {
  $$ActivitiesTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $DocumentsTable _documentIdTable(_$AppDatabase db) =>
      db.documents.createAlias('activities__document_id__documents__id');

  $$DocumentsTableProcessedTableManager get documentId {
    final $_column = $_itemColumn<String>('document_id')!;

    final manager = $$DocumentsTableTableManager(
      $_db,
      $_db.documents,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_documentIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$ActivitiesTableFilterComposer
    extends Composer<_$AppDatabase, $ActivitiesTable> {
  $$ActivitiesTableFilterComposer({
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

  ColumnWithTypeConverterFilters<ActivityType, ActivityType, int> get type =>
      $composableBuilder(
        column: $table.type,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<DateTime> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnFilters(column),
  );

  $$DocumentsTableFilterComposer get documentId {
    final $$DocumentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.documentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableFilterComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ActivitiesTableOrderingComposer
    extends Composer<_$AppDatabase, $ActivitiesTable> {
  $$ActivitiesTableOrderingComposer({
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

  ColumnOrderings<int> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnOrderings(column),
  );

  $$DocumentsTableOrderingComposer get documentId {
    final $$DocumentsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.documentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableOrderingComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ActivitiesTableAnnotationComposer
    extends Composer<_$AppDatabase, $ActivitiesTable> {
  $$ActivitiesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumnWithTypeConverter<ActivityType, int> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<DateTime> get at =>
      $composableBuilder(column: $table.at, builder: (column) => column);

  $$DocumentsTableAnnotationComposer get documentId {
    final $$DocumentsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.documentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableAnnotationComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ActivitiesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ActivitiesTable,
          ActivityRow,
          $$ActivitiesTableFilterComposer,
          $$ActivitiesTableOrderingComposer,
          $$ActivitiesTableAnnotationComposer,
          $$ActivitiesTableCreateCompanionBuilder,
          $$ActivitiesTableUpdateCompanionBuilder,
          (ActivityRow, $$ActivitiesTableReferences),
          ActivityRow,
          PrefetchHooks Function({bool documentId})
        > {
  $$ActivitiesTableTableManager(_$AppDatabase db, $ActivitiesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ActivitiesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ActivitiesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ActivitiesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> documentId = const Value.absent(),
                Value<ActivityType> type = const Value.absent(),
                Value<DateTime> at = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ActivitiesCompanion(
                id: id,
                documentId: documentId,
                type: type,
                at: at,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String documentId,
                required ActivityType type,
                required DateTime at,
                Value<int> rowid = const Value.absent(),
              }) => ActivitiesCompanion.insert(
                id: id,
                documentId: documentId,
                type: type,
                at: at,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable(table),
                  $$ActivitiesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({documentId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (documentId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.documentId,
                                referencedTable: $$ActivitiesTableReferences
                                    ._documentIdTable(db),
                                referencedColumn: $$ActivitiesTableReferences
                                    ._documentIdTable(db)
                                    .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$ActivitiesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ActivitiesTable,
      ActivityRow,
      $$ActivitiesTableFilterComposer,
      $$ActivitiesTableOrderingComposer,
      $$ActivitiesTableAnnotationComposer,
      $$ActivitiesTableCreateCompanionBuilder,
      $$ActivitiesTableUpdateCompanionBuilder,
      (ActivityRow, $$ActivitiesTableReferences),
      ActivityRow,
      PrefetchHooks Function({bool documentId})
    >;
typedef $$DraftPagesTableCreateCompanionBuilder =
    DraftPagesCompanion Function({
      required String id,
      required ScanMode mode,
      required String originalPath,
      required String editsJson,
      required int pageOrder,
      Value<CardSide?> side,
      Value<bool> edgesDetected,
      required DateTime savedAt,
      Value<int> rowid,
    });
typedef $$DraftPagesTableUpdateCompanionBuilder =
    DraftPagesCompanion Function({
      Value<String> id,
      Value<ScanMode> mode,
      Value<String> originalPath,
      Value<String> editsJson,
      Value<int> pageOrder,
      Value<CardSide?> side,
      Value<bool> edgesDetected,
      Value<DateTime> savedAt,
      Value<int> rowid,
    });

class $$DraftPagesTableFilterComposer
    extends Composer<_$AppDatabase, $DraftPagesTable> {
  $$DraftPagesTableFilterComposer({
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

  ColumnWithTypeConverterFilters<ScanMode, ScanMode, int> get mode =>
      $composableBuilder(
        column: $table.mode,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<String> get originalPath => $composableBuilder(
    column: $table.originalPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get editsJson => $composableBuilder(
    column: $table.editsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get pageOrder => $composableBuilder(
    column: $table.pageOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<CardSide?, CardSide, int> get side =>
      $composableBuilder(
        column: $table.side,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<bool> get edgesDetected => $composableBuilder(
    column: $table.edgesDetected,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get savedAt => $composableBuilder(
    column: $table.savedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$DraftPagesTableOrderingComposer
    extends Composer<_$AppDatabase, $DraftPagesTable> {
  $$DraftPagesTableOrderingComposer({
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

  ColumnOrderings<int> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originalPath => $composableBuilder(
    column: $table.originalPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get editsJson => $composableBuilder(
    column: $table.editsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get pageOrder => $composableBuilder(
    column: $table.pageOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get side => $composableBuilder(
    column: $table.side,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get edgesDetected => $composableBuilder(
    column: $table.edgesDetected,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get savedAt => $composableBuilder(
    column: $table.savedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$DraftPagesTableAnnotationComposer
    extends Composer<_$AppDatabase, $DraftPagesTable> {
  $$DraftPagesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumnWithTypeConverter<ScanMode, int> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<String> get originalPath => $composableBuilder(
    column: $table.originalPath,
    builder: (column) => column,
  );

  GeneratedColumn<String> get editsJson =>
      $composableBuilder(column: $table.editsJson, builder: (column) => column);

  GeneratedColumn<int> get pageOrder =>
      $composableBuilder(column: $table.pageOrder, builder: (column) => column);

  GeneratedColumnWithTypeConverter<CardSide?, int> get side =>
      $composableBuilder(column: $table.side, builder: (column) => column);

  GeneratedColumn<bool> get edgesDetected => $composableBuilder(
    column: $table.edgesDetected,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get savedAt =>
      $composableBuilder(column: $table.savedAt, builder: (column) => column);
}

class $$DraftPagesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $DraftPagesTable,
          DraftPageRow,
          $$DraftPagesTableFilterComposer,
          $$DraftPagesTableOrderingComposer,
          $$DraftPagesTableAnnotationComposer,
          $$DraftPagesTableCreateCompanionBuilder,
          $$DraftPagesTableUpdateCompanionBuilder,
          (
            DraftPageRow,
            BaseReferences<_$AppDatabase, $DraftPagesTable, DraftPageRow>,
          ),
          DraftPageRow,
          PrefetchHooks Function()
        > {
  $$DraftPagesTableTableManager(_$AppDatabase db, $DraftPagesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DraftPagesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DraftPagesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DraftPagesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<ScanMode> mode = const Value.absent(),
                Value<String> originalPath = const Value.absent(),
                Value<String> editsJson = const Value.absent(),
                Value<int> pageOrder = const Value.absent(),
                Value<CardSide?> side = const Value.absent(),
                Value<bool> edgesDetected = const Value.absent(),
                Value<DateTime> savedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DraftPagesCompanion(
                id: id,
                mode: mode,
                originalPath: originalPath,
                editsJson: editsJson,
                pageOrder: pageOrder,
                side: side,
                edgesDetected: edgesDetected,
                savedAt: savedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required ScanMode mode,
                required String originalPath,
                required String editsJson,
                required int pageOrder,
                Value<CardSide?> side = const Value.absent(),
                Value<bool> edgesDetected = const Value.absent(),
                required DateTime savedAt,
                Value<int> rowid = const Value.absent(),
              }) => DraftPagesCompanion.insert(
                id: id,
                mode: mode,
                originalPath: originalPath,
                editsJson: editsJson,
                pageOrder: pageOrder,
                side: side,
                edgesDetected: edgesDetected,
                savedAt: savedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DraftPagesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $DraftPagesTable,
      DraftPageRow,
      $$DraftPagesTableFilterComposer,
      $$DraftPagesTableOrderingComposer,
      $$DraftPagesTableAnnotationComposer,
      $$DraftPagesTableCreateCompanionBuilder,
      $$DraftPagesTableUpdateCompanionBuilder,
      (
        DraftPageRow,
        BaseReferences<_$AppDatabase, $DraftPagesTable, DraftPageRow>,
      ),
      DraftPageRow,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$DocumentsTableTableManager get documents =>
      $$DocumentsTableTableManager(_db, _db.documents);
  $$PagesTableTableManager get pages =>
      $$PagesTableTableManager(_db, _db.pages);
  $$ActivitiesTableTableManager get activities =>
      $$ActivitiesTableTableManager(_db, _db.activities);
  $$DraftPagesTableTableManager get draftPages =>
      $$DraftPagesTableTableManager(_db, _db.draftPages);
}
