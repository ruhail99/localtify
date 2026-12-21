class UserPlaylist {
  final int id;
  final String name;
  final String description;
  final int createdAtMs;
  final int updatedAtMs;
  final List<String> trackPaths;

  const UserPlaylist({
    required this.id,
    required this.name,
    this.description = '',
    required this.createdAtMs,
    required this.updatedAtMs,
    this.trackPaths = const [],
  });

  UserPlaylist copyWith({
    String? name,
    String? description,
    int? updatedAtMs,
    List<String>? trackPaths,
  }) {
    return UserPlaylist(
      id: id,
      name: name ?? this.name,
      description: description ?? this.description,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      trackPaths: trackPaths ?? this.trackPaths,
    );
  }

  Map<String, Object?> toBackupJson() => {
        'name': name,
        'description': description,
        'createdAtMs': createdAtMs,
        'updatedAtMs': updatedAtMs,
        'trackPaths': trackPaths,
      };
}
