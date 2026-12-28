import 'package:dio/dio.dart';

/// What to tell someone when the server could not be reached.
///
/// It used to read "Cannot reach server: https://api.flettra.com", which names
/// a host the person has never heard of and suggests the fault is theirs.
const String serverUnreachableMessage =
    "We couldn't connect just now. Please try again in a moment.";

/// True when a request failed because the server did not answer, as opposed
/// to answering with a refusal.
///
/// The API host stops when nobody has used it for a while and takes half a
/// minute or more to start again. Until it is up a request may time out, drop,
/// or get a gateway error from the proxy in front of it; all of those mean
/// "not reachable yet", and none of them say anything about the request.
bool isServerUnreachable(Object error) {
  if (error is! DioException) return false;
  switch (error.type) {
    case DioExceptionType.connectionError:
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.receiveTimeout:
      return true;
    default:
      final status = error.response?.statusCode;
      return status == 502 || status == 503 || status == 504;
  }
}

/// What to tell someone the server has asked to slow down.
const String tooManyTriesMessage =
    'Too many tries. Please wait a few minutes and try again.';

/// True when the server turned a request down for coming too often.
bool isTooManyTries(Object error) =>
    error is DioException && error.response?.statusCode == 429;

/// The reason the server gave for turning a request down, or [fallback] when
/// it gave none (or never answered).
String serverMessage(Object error, {required String fallback}) {
  if (error is! DioException || isServerUnreachable(error)) return fallback;
  final data = error.response?.data;
  if (data is! Map) return fallback;
  final m = data['message'];
  final text = m is List ? m.join(', ') : m?.toString();
  return (text == null || text.trim().isEmpty) ? fallback : text.trim();
}

/// Whether an unreachable-server failure may be sent again without the risk of
/// doing something twice.
///
/// A read can always be repeated. So can a sign-in. A connection that was never
/// made carried nothing to the server, so that request is safe whatever it
/// was. Anything else — a new ride, an expense, a message — may already have
/// been carried out by the time the answer was lost, so it is left to the
/// person to send again. An upload body can only be streamed once.
bool isSafeToRepeat(DioException error) {
  final request = error.requestOptions;
  if (request.data is FormData) return false;
  if (error.type == DioExceptionType.connectionTimeout) return true;
  return request.method.toUpperCase() == 'GET' || request.path == '/auth/login';
}
