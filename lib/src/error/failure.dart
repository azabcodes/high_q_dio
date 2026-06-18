import 'package:dartz/dartz.dart';
import 'package:equatable/equatable.dart';

typedef Result<T> = Either<Failure, T>;
typedef FutureResult<T> = Future<Result<T>>;

abstract class Failure extends Equatable {
  final String message;

  const Failure({required this.message});

  @override
  List<Object?> get props => [message];
}

class InvalidDataFailure extends Failure {
  const InvalidDataFailure({super.message = 'Invalid data format'});
}

class ApiFailure extends Failure {
  const ApiFailure({required super.message});
}

class RepositoryFailure extends Failure {
  const RepositoryFailure({required super.message});
}

class RequestSourceFailure extends Failure {
  const RequestSourceFailure({required super.message});
}

class ServerFailure extends Failure {
  const ServerFailure({required super.message});
}

class ConnectivityFailure extends Failure {
  const ConnectivityFailure({super.message = 'No Internet Connection'});
}

class TimeoutFailure extends Failure {
  const TimeoutFailure({super.message = 'Request Timeout'});
}

class UnauthorizedFailure extends Failure {
  const UnauthorizedFailure({required super.message});
}

class ParsingFailure extends Failure {
  const ParsingFailure({super.message = 'Error during data parsing'});
}
