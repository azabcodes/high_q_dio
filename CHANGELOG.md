## 0.0.1

- Initial release of `high_q_dio`.
- Implemented production-ready client wrapper around `Dio` HTTP client.
- Added support for TanStack Query caching strategies (`cacheFirst`, `networkOnly`, `staleWhileRevalidate`).
- Integrated lock-secured background refresh token interceptor with circuit-breaker pattern.
- Added pluggable retry interceptor with exponential backoff & randomized jitter.
- Implemented request deduplication sharing active concurrent queries.
- Included Cancellation Manager for request cancellation support.
- Added Resumable chunked file uploader.
