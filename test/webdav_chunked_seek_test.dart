import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/network_storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  for (final protocol in [NetworkProtocol.webdav, NetworkProtocol.http]) {
    test('chunked ${protocol.name} GET can seek using the HEAD size', () async {
      final data = List<int>.generate(32, (i) => i);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var headCount = 0;
      var mismatchHeadEtag = false;
      final ranges = <String?>[];
      server.listen((request) async {
        final response = request.response;
        response.headers.contentType = ContentType('audio', 'mpeg');
        if (request.method == 'HEAD') {
          headCount++;
          response.headers.set(
            HttpHeaders.etagHeader,
            mismatchHeadEtag ? '"v2"' : '"v1"',
          );
          response.contentLength = data.length;
        } else {
          response.headers.set(HttpHeaders.etagHeader, '"v1"');
          ranges.add(request.headers.value(HttpHeaders.rangeHeader));
          // Deliberately ignore Range and do not advertise Content-Length.
          response.bufferOutput = false;
          response.headers.chunkedTransferEncoding = true;
          response.add(data.sublist(0, 8));
          await response.flush();
          response.add(data.sublist(8));
        }
        await response.close();
      });

      final storage = NetworkStorageService(
        read: () async => null,
        write: (_) async {},
        ensureAccess: (_) async {},
      );
      addTearDown(storage.dispose);
      final connection = NetworkConnection(
        id: 'chunked-${protocol.name}',
        name: 'Chunked ${protocol.name}',
        protocol: protocol,
        address: 'http://127.0.0.1:${server.port}/music/',
      );
      await storage.save(connection);
      final url = Uri.parse(
        await storage.resolve(
          NetworkStorageService.source(connection.id, 'song.mp3'),
        ),
      );
      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      final first = await (await client.getUrl(url)).close();
      expect(first.statusCode, HttpStatus.ok);
      expect(first.contentLength, data.length);
      expect(first.headers.value(HttpHeaders.acceptRangesHeader), 'bytes');
      expect(await first.expand((chunk) => chunk).toList(), data);

      for (final (range, start, end) in [
        ('bytes=10-15', 10, 15),
        ('bytes=20-', 20, 31),
        ('bytes=-4', 28, 31),
      ]) {
        final request = await client.getUrl(url);
        request.headers.set(HttpHeaders.rangeHeader, range);
        final response = await request.close();
        expect(response.statusCode, HttpStatus.partialContent);
        expect(
          response.headers.value(HttpHeaders.contentRangeHeader),
          'bytes $start-$end/${data.length}',
        );
        expect(response.contentLength, end - start + 1);
        expect(
          await response.expand((chunk) => chunk).toList(),
          data.sublist(start, end + 1),
        );
      }

      final invalid = await client.getUrl(url);
      invalid.headers.set(HttpHeaders.rangeHeader, 'bytes=32-');
      final rejected = await invalid.close();
      expect(rejected.statusCode, HttpStatus.requestedRangeNotSatisfiable);
      expect(
        rejected.headers.value(HttpHeaders.contentRangeHeader),
        'bytes */${data.length}',
      );
      await rejected.drain<void>();

      expect(headCount, 5);
      expect(ranges, [
        null,
        'bytes=10-15',
        'bytes=20-',
        'bytes=-4',
        'bytes=32-',
      ]);

      // The file may change between GET and HEAD. Never advertise a partial
      // response using a size from a different representation.
      mismatchHeadEtag = true;
      final changed = await client.getUrl(url);
      changed.headers.set(HttpHeaders.rangeHeader, 'bytes=10-15');
      final changedResponse = await changed.close();
      expect(changedResponse.statusCode, HttpStatus.ok);
      expect(
        changedResponse.headers.value(HttpHeaders.contentRangeHeader),
        isNull,
      );
      expect(
        changedResponse.headers.value(HttpHeaders.acceptRangesHeader),
        isNull,
      );
      expect(changedResponse.contentLength, -1);
      expect(await changedResponse.expand((chunk) => chunk).toList(), data);
      expect(headCount, 6);
      });
  }
}
