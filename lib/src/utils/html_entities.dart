/// Turns the few HTML entities the server used to write into chat messages
/// back into the characters they stand for.
///
/// The server once escaped message text before saving it, so older messages
/// read "it&#039;s" instead of "it's". New messages arrive as typed; this
/// only repairs the old ones. `&amp;` goes last, so a message that really
/// said "&lt;" (saved as `&amp;lt;`) comes back as "&lt;", not "<".
String decodeHtmlEntities(String text) {
  if (!text.contains('&')) return text;
  return text
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#039;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&#x27;', "'")
      .replaceAll('&amp;', '&');
}
