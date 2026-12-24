// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'scan_page.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_ScanPage _$ScanPageFromJson(Map<String, dynamic> json) => _ScanPage(
  id: json['id'] as String,
  documentId: json['documentId'] as String,
  originalPath: json['originalPath'] as String,
  edits: PageEdits.fromJson(json['edits'] as Map<String, dynamic>),
  order: (json['order'] as num).toInt(),
  side: $enumDecodeNullable(_$CardSideEnumMap, json['side']),
  processedPath: json['processedPath'] as String?,
  thumbPath: json['thumbPath'] as String?,
  ocrText: json['ocrText'] as String?,
  detectSrc: json['detectSrc'] as String?,
  needsCheck: json['needsCheck'] as bool? ?? false,
);

Map<String, dynamic> _$ScanPageToJson(_ScanPage instance) => <String, dynamic>{
  'id': instance.id,
  'documentId': instance.documentId,
  'originalPath': instance.originalPath,
  'edits': instance.edits.toJson(),
  'order': instance.order,
  'side': _$CardSideEnumMap[instance.side],
  'processedPath': instance.processedPath,
  'thumbPath': instance.thumbPath,
  'ocrText': instance.ocrText,
  'detectSrc': instance.detectSrc,
  'needsCheck': instance.needsCheck,
};

const _$CardSideEnumMap = {CardSide.front: 'front', CardSide.back: 'back'};
