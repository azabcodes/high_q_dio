import 'dart:async';
import 'dart:convert';
import 'package:equatable/equatable.dart';
import '../../high_q_dio_exports.dart';

typedef QueryPrimitive = Object;

class QueryKey extends Equatable {
  final List<QueryPrimitive> parts;

  const QueryKey(this.parts);

  @override
  List<Object?> get props => [parts];

  @override
  String toString() => jsonEncode(parts);
}

enum QueryStatus { idle, loading, success, error }

/// Semantic State of a Query.
///
/// Contains only domain data and versioning information.
/// Equality is based strictly on these semantic properties to prevent
/// phantom rebuilds from runtime metadata changes.
class QueryState<T> extends Equatable {
  final T? data;
  final Failure? error;
  final QueryStatus status;
  final bool isStale;
  final bool isFetching;
  final DateTime? lastUpdatedAt;
  final int version;
  final int generation;

  const QueryState({
    this.data,
    this.error,
    this.status = QueryStatus.idle,
    this.isStale = false,
    this.isFetching = false,
    this.lastUpdatedAt,
    this.version = 0,
    this.generation = 0,
  });

  bool get isLoading => status == QueryStatus.loading;
  bool get isSuccess => status == QueryStatus.success;
  bool get isError => status == QueryStatus.error;

  static const Object _sentinel = Object();

  QueryState<T> copyWith({
    dynamic data = _sentinel,
    dynamic error = _sentinel,
    QueryStatus? status,
    bool? isStale,
    bool? isFetching,
    DateTime? lastUpdatedAt,
    int? version,
    int? generation,
  }) {
    return QueryState<T>(
      data: data == _sentinel ? this.data : data as T?,
      error: error == _sentinel ? this.error : error as Failure?,
      status: status ?? this.status,
      isStale: isStale ?? this.isStale,
      isFetching: isFetching ?? this.isFetching,
      lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
      version: version ?? this.version,
      generation: generation ?? this.generation,
    );
  }

  @override
  List<Object?> get props => [
    data,
    error,
    status,
    isStale,
    isFetching,
    version,
    generation,
  ];
}

/// Runtime Delivery Envelope for a State Propagation.
///
/// Separates the 'Domain State' (What) from the 'Runtime Metadata' (When/How).
/// This structure prevents state identity corruption while enabling
/// sophisticated transactional and concurrent features.
class PropagationFrame<T> extends Equatable {
  final QueryState<T> state;
  final int epoch;
  final int? transactionId;

  const PropagationFrame({
    required this.state,
    required this.epoch,
    this.transactionId,
  });

  @override
  List<Object?> get props => [state, epoch, transactionId];
}

class InfiniteQueryState<T, P> extends Equatable {
  final QueryState<List<List<T>?>> base;
  final List<P> pageParams;
  final bool hasNextPage;
  final bool isFetchingNextPage;

  const InfiniteQueryState({
    this.base = const QueryState(data: []),
    this.pageParams = const [],
    this.hasNextPage = false,
    this.isFetchingNextPage = false,
  });

  List<T> get flattenedData =>
      base.data?.whereType<List<T>>().expand((page) => page).toList() ?? [];

  InfiniteQueryState<T, P> copyWith({
    QueryState<List<List<T>?>>? base,
    List<P>? pageParams,
    bool? hasNextPage,
    bool? isFetchingNextPage,
  }) {
    return InfiniteQueryState<T, P>(
      base: base ?? this.base,
      pageParams: pageParams ?? this.pageParams,
      hasNextPage: hasNextPage ?? this.hasNextPage,
      isFetchingNextPage: isFetchingNextPage ?? this.isFetchingNextPage,
    );
  }

  @override
  List<Object?> get props => [
    base,
    pageParams,
    hasNextPage,
    isFetchingNextPage,
  ];
}

class QueryOptions {
  final bool refetchOnMount;
  final bool refetchOnReconnect;
  final bool refetchOnFocus;
  final Duration staleTime;
  final Duration cacheTime;
  final Duration gcTime;
  final Duration? refetchInterval;

  const QueryOptions({
    this.refetchOnMount = true,
    this.refetchOnReconnect = true,
    this.refetchOnFocus = false,
    this.staleTime = Duration.zero,
    this.cacheTime = const Duration(minutes: 5),
    this.gcTime = const Duration(minutes: 5),
    this.refetchInterval,
  });
}

class QueryDescriptor<T> {
  final String endPoint;
  final Parser<T> parser;
  final RequestConfig<T>? config;

  const QueryDescriptor({
    required this.endPoint,
    required this.parser,
    this.config,
  });
}

class MutationOptions<T, V, S> {
  final FutureOr<S?> Function(V variables)? onMutate;
  final void Function(T data, V variables)? onSuccess;
  final void Function(Failure error, V variables, S? snapshot)? onError;
  final void Function(V variables)? onSettled;

  const MutationOptions({
    this.onMutate,
    this.onSuccess,
    this.onError,
    this.onSettled,
  });
}
