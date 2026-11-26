import 'package:flutter_test/flutter_test.dart';
import 'package:peoples_app/services/ai_api.dart';

void main() {
  test('debug builds accept http and https', () {
    expect(backendUrlProblem('http://10.0.2.2:5000', release: false), isNull);
    expect(backendUrlProblem('https://api.example.com', release: false), isNull);
  });

  test('release builds require https', () {
    expect(backendUrlProblem('https://api.example.com/', release: true), isNull);
    expect(backendUrlProblem('http://api.example.com', release: true), contains('https://'));
    expect(backendUrlProblem('http://10.0.2.2:5000', release: true), contains('https://'));
  });

  test('rejects malformed URLs', () {
    for (final bad in ['', 'example.com', 'ftp://x.com', 'https://', 'not a url']) {
      expect(backendUrlProblem(bad, release: false), 'Enter a valid http(s) URL.', reason: bad);
    }
  });
}
