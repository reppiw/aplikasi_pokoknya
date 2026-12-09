class AppUser {
  final String id;
  final String displayName;
  final String username;
  final String avatarUrl;
  final String bio;
  final String email;
  final List<String> friendIds;

  const AppUser({
    required this.id,
    required this.displayName,
    this.username = '',
    this.avatarUrl = '',
    this.bio = '',
    this.email = '',
    this.friendIds = const [],
  });

  factory AppUser.fromFirestore(String uid, Map<String, dynamic> data) {
    final rawPhoto = (data['photoUrl'] as String? ?? '').trim();
    final rawAvatar = (data['avatarUrl'] as String? ?? '').trim();
    return AppUser(
      id: uid,
      displayName: (data['name'] as String? ?? '').trim(),
      username: (data['username'] as String? ?? '').trim(),
      avatarUrl: rawPhoto.isNotEmpty ? rawPhoto : rawAvatar,
      bio: (data['bio'] as String? ?? '').trim(),
      email: (data['email'] as String? ?? '').trim(),
      friendIds: List<String>.from(data['friendIds'] ?? []),
    );
  }

  Map<String, dynamic> toMap() => {
        'name': displayName,
        'username': username,
        'photoUrl': avatarUrl,
        'bio': bio,
        'email': email,
        'friendIds': friendIds,
      };

  AppUser copyWith({
    String? displayName,
    String? username,
    String? avatarUrl,
    String? bio,
    String? email,
    List<String>? friendIds,
  }) {
    return AppUser(
      id: id,
      displayName: displayName ?? this.displayName,
      username: username ?? this.username,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      bio: bio ?? this.bio,
      email: email ?? this.email,
      friendIds: friendIds ?? this.friendIds,
    );
  }
}
