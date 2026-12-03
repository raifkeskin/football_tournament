/// Maç yayın linki (YouTube); skorun altında gösterilir.
const kMediaLiveLink = 'Maç Yayın Linki';

/// YouTube yayın başlığına yazılan maç kodu (#LM + kimliğin ilk 6 hanesi).
/// Turnuva kanalındaki yayın bu kodla maça otomatik bağlanır
/// (edge function youtube-autolink).
String broadcastCode(String matchId) =>
    '#LM${matchId.replaceAll('-', '').substring(0, 6).toUpperCase()}';

/// Turnuvanın kendi albümü (Drive / Google Fotoğraflar); dışarıda açılır.
const kMediaAlbumLink = 'Fotoğraf Albümü';

/// Gol / pozisyon / röportaj videosu: herhangi bir platformun linki
/// (YouTube uygulamada oynar, diğerleri uygulama içi tarayıcıda açılır).
const kMediaVideoLink = 'Video Linki';

/// Ekranda görünen tür adı; kayıtlı değer aynı kalır (eski sürümler).
String mediaTypeLabel(String type) => switch (type) {
  'Önemli An' => 'Maçtan Fotoğraflar',
  _ => type,
};

class MatchMediaModel {
  final String id;
  final String matchId;
  final String? teamId;
  final String mediaType;
  final String url;
  final String? description;
  final DateTime? createdAt;

  /// Fotoğraf Drive'dan geldiyse dosya kimliği: orijinal (yüksek
  /// çözünürlük) indirilebilir (not 26).
  final String? driveFileId;

  /// Fotoğraf mı (link türleri hariç)? Maç başı fotoğraf sınırına sayılır.
  bool get isPhoto =>
      mediaType != kMediaLiveLink && mediaType != kMediaAlbumLink;

  MatchMediaModel({
    required this.id,
    required this.matchId,
    this.teamId,
    required this.mediaType,
    required this.url,
    this.description,
    this.createdAt,
    this.driveFileId,
  });

  factory MatchMediaModel.fromMap(Map<String, dynamic> map, String id) {
    dynamic v(String camel, String snake) => map[camel] ?? map[snake];

    DateTime? readDate(dynamic value) {
      if (value is DateTime) return value;
      if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
      if (value is String) return DateTime.tryParse(value);
      return null;
    }

    return MatchMediaModel(
      id: id,
      matchId: (v('matchId', 'match_id') ?? '').toString(),
      teamId: (v('teamId', 'team_id') ?? '').toString().trim().isEmpty
          ? null
          : (v('teamId', 'team_id') ?? '').toString().trim(),
      mediaType: (v('mediaType', 'media_type') ?? '').toString(),
      url: (v('url', 'url') ?? '').toString(),
      description:
          (v('description', 'description') ?? '').toString().trim().isEmpty
          ? null
          : (v('description', 'description') ?? '').toString().trim(),
      createdAt: readDate(v('createdAt', 'created_at')),
      driveFileId: (v('driveFileId', 'drive_file_id') ?? '').toString().isEmpty
          ? null
          : v('driveFileId', 'drive_file_id').toString(),
    );
  }

  Map<String, dynamic> toMap({bool snakeCase = false}) {
    if (!snakeCase) {
      return {
        'matchId': matchId,
        'teamId': teamId,
        'mediaType': mediaType,
        'url': url,
        'description': description,
        'createdAt': createdAt?.toIso8601String(),
      };
    }
    return {
      if (id.trim().isNotEmpty) 'id': id.trim(),
      'match_id': matchId,
      'team_id': teamId,
      'media_type': mediaType,
      'url': url,
      'description': description,
      'created_at': createdAt?.toIso8601String(),
    };
  }
}
