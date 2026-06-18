import 'package:equatable/equatable.dart';

class TokenStore extends Equatable {
  final String? accessToken;
  final String? refreshToken;

  const TokenStore({
    required this.accessToken,
    required this.refreshToken,
  });

  @override
  List<Object?> get props => [
    accessToken,
    refreshToken,
  ];
}
