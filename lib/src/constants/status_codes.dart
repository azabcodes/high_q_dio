class StatusCode {
  static const int noInternetConnection = -6;
  static const int status100Continue = 100;
  static const int status101SwitchingProtocols = 101;
  static const int status102Processing = 102;

  static const int status200OK = 200;
  static const int status201Created = 201;
  static const int status202Accepted = 202;
  static const int status203NonAuthoritative = 203;
  static const int status204NoContent = 204;
  static const int status205ResetContent = 205;
  static const int status206PartialContent = 206;
  static const int status207Multistatus = 207;
  static const int status208AlreadyReported = 208;
  static const int status226IMUsed = 226;

  static const int status300MultipleChoices = 300;
  static const int status301MovedPermanently = 301;
  static const int status302Found = 302;
  static const int status303SeeOther = 303;
  static const int status304NotModified = 304;
  static const int status305UseProxy = 305;
  static const int status306SwitchProxy = 306; // RFC 2616, removed
  static const int status307TemporaryRedirect = 307;
  static const int status308PermanentRedirect = 308;

  static const int status400BadRequest = 400;
  static const int status401Unauthorized = 401;
  static const int status402PaymentRequired = 402;
  static const int status403Forbidden = 403;
  static const int status404NotFound = 404;
  static const int status405MethodNotAllowed = 405;
  static const int status406NotAcceptable = 406;
  static const int status407ProxyAuthenticationRequired = 407;
  static const int status408RequestTimeout = 408;
  static const int status409Conflict = 409;
  static const int status410Gone = 410;
  static const int status411LengthRequired = 411;
  static const int status412PreconditionFailed = 412;
  static const int status413RequestEntityTooLarge = 413; // RFC 2616, renamed
  static const int status413PayloadTooLarge = 413; // RFC 7231
  static const int status414RequestUriTooLong = 414; // RFC 2616, renamed
  static const int status414UriTooLong = 414; // RFC 7231
  static const int status415UnsupportedMediaType = 415;
  static const int status416RequestedRangeNotSatisfiable = 416; // RFC 2616, renamed
  static const int status416RangeNotSatisfiable = 416; // RFC 7233
  static const int status417ExpectationFailed = 417;
  static const int status418ImATeapot = 418;
  static const int status419AuthenticationTimeout = 419; // Not defined in any RFC
  static const int status421MisdirectedRequest = 421;
  static const int status422UnprocessableEntity = 422;
  static const int status423Locked = 423;
  static const int status424FailedDependency = 424;
  static const int status426UpgradeRequired = 426;
  static const int status428PreconditionRequired = 428;
  static const int status429TooManyRequests = 429;
  static const int status431RequestHeaderFieldsTooLarge = 431;
  static const int status451UnavailableForLegalReasons = 451;

  static const int status500InternalServerError = 500;
  static const int status501NotImplemented = 501;
  static const int status502BadGateway = 502;
  static const int status503ServiceUnavailable = 503;
  static const int status504GatewayTimeout = 504;
  static const int status505HttpVersionNotSupported = 505;
  static const int status506VariantAlsoNegotiates = 506;
  static const int status507InsufficientStorage = 507;
  static const int status508LoopDetected = 508;
  static const int status510NotExtended = 510;
  static const int status511NetworkAuthenticationRequired = 511;

  // Cloudflare Statuses
  static const int status520WebServerReturnedUnknownError = 520;
  static const int status521WebServerIsDown = 521;
  static const int status522ConnectionTimedOut = 522;
  static const int status523OriginIsUnreachable = 523;
  static const int status524TimeoutOccurred = 524;
  static const int status525SSLHandshakeFailed = 525;
  static const int status526InvalidSSLCertificate = 526;
  static const int status527RailgunError = 527;

  // Not in RFC:
  static const int status598NetworkReadTimeoutError = 598;
  static const int status599NetworkConnectTimeoutError = 599;

  /// From IIS
  static const int status440LoginTimeout = 440;

  /// From ngnix
  static const int status499ClientClosedRequest = 499;

  /// From AWS Elastic Load Balancer
  static const int status460ClientClosedRequest = 460;

  static const Set<int> defaultRetryableStatuses = <int>{
    status408RequestTimeout,
    status429TooManyRequests,
    status500InternalServerError,
    status502BadGateway,
    status503ServiceUnavailable,
    status504GatewayTimeout,
    status440LoginTimeout,
    status499ClientClosedRequest,
    status460ClientClosedRequest,
    status598NetworkReadTimeoutError,
    status599NetworkConnectTimeoutError,
    status520WebServerReturnedUnknownError,
    status521WebServerIsDown,
    status522ConnectionTimedOut,
    status523OriginIsUnreachable,
    status524TimeoutOccurred,
    status525SSLHandshakeFailed,
    status527RailgunError,
  };
}
