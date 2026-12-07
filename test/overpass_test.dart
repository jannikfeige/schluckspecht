import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:schluckspecht/src/models/category.dart';
import 'package:schluckspecht/src/models/place.dart';
import 'package:schluckspecht/src/services/overpass.dart';

Map<String, dynamic> _response(List<Map<String, dynamic>> elements) => {
  'version': 0.6,
  'elements': elements,
};

void main() {
  final kiosk = categoryById('kiosk');

  group('buildQuery', () {
    test('enthält alle Selektoren mit Umkreis und JSON-Ausgabe', () {
      final q = OverpassClient.buildQuery(kiosk, 52.52, 13.405, 1500);
      expect(q, startsWith('[out:json]'));
      expect(q, contains('nwr["shop"="kiosk"](around:1500,52.520000,13.405000);'));
      expect(q, contains('nwr["shop"="convenience"](around:1500,52.520000,13.405000);'));
      expect(q, contains('out center tags;'));
    });

    test('jede Kategorie hat mindestens einen gültigen Selektor', () {
      final ids = <String>{};
      for (final c in kCategories) {
        expect(ids.add(c.id), isTrue, reason: 'doppelte ID ${c.id}');
        expect(c.selectors, isNotEmpty);
        for (final s in c.selectors) {
          expect(s, matches(RegExp(r'^\["[a-z_:]+"="[a-z_]+"\]$')));
        }
      }
    });
  });

  group('parseResponse', () {
    test('liest Punkte und Gebäude (center)', () {
      final places = OverpassClient.parseResponse(
        _response([
          {
            'type': 'node',
            'id': 1,
            'lat': 52.5,
            'lon': 13.4,
            'tags': {'name': 'Späti Eck', 'shop': 'convenience'},
          },
          {
            'type': 'way',
            'id': 2,
            'center': {'lat': 52.6, 'lon': 13.5},
            'tags': {'shop': 'beverages'},
          },
          {'type': 'relation', 'id': 3},
        ]),
      );
      expect(places, hasLength(2));
      expect(places[0].id, 'node/1');
      expect(places[0].name, 'Späti Eck');
      expect(places[0].kindLabel, 'Späti');
      expect(places[1].id, 'way/2');
      expect(places[1].lat, 52.6);
      expect(places[1].hasName, isFalse);
      expect(places[1].name, 'Getränkemarkt ohne Namen');
    });

    test('Overpass-Laufzeitfehler gilt als Fehler', () {
      expect(
        () => OverpassClient.parseResponse({
          'elements': <Object>[],
          'remark': 'runtime error: Query timed out',
        }),
        throwsFormatException,
      );
    });

    test('Müll gilt als Fehler', () {
      expect(() => OverpassClient.parseResponse('<html>'), throwsFormatException);
      expect(() => OverpassClient.parseResponse({'foo': 1}), throwsFormatException);
    });
  });

  group('fetch', () {
    test('fällt bei Fehler auf den nächsten Server zurück', () async {
      final hits = <String>[];
      final client = MockClient((request) async {
        hits.add(request.url.host);
        expect(request.method, 'POST');
        expect(request.bodyFields['data'], contains('nwr["shop"="kiosk"]'));
        if (request.url.host == 'a.test') return http.Response('busy', 429);
        if (request.url.host == 'b.test') throw http.ClientException('offline');
        return http.Response.bytes(
          utf8.encode(
            jsonEncode(
              _response([
                {
                  'type': 'node',
                  'id': 7,
                  'lat': 1,
                  'lon': 2,
                  'tags': {'name': 'Trinkhalle Ü', 'shop': 'kiosk'},
                },
              ]),
            ),
          ),
          200,
        );
      });
      final overpass = OverpassClient(
        client: client,
        endpoints: [
          Uri.parse('https://a.test/api'),
          Uri.parse('https://b.test/api'),
          Uri.parse('https://c.test/api'),
        ],
      );
      final places = await overpass.fetch(kiosk, 1, 2, 1500);
      expect(hits, ['a.test', 'b.test', 'c.test']);
      expect(places.single.name, 'Trinkhalle Ü');
    });

    test('alle Server tot → OverpassException', () async {
      final overpass = OverpassClient(
        client: MockClient((_) async => http.Response('nope', 503)),
        endpoints: [Uri.parse('https://a.test/api')],
      );
      await expectLater(overpass.fetch(kiosk, 1, 2, 1500), throwsA(isA<OverpassException>()));
    });

    test('Zeitüberschreitung → nächster Server', () async {
      var calls = 0;
      final overpass = OverpassClient(
        timeout: const Duration(milliseconds: 20),
        client: MockClient((request) async {
          calls++;
          if (request.url.host == 'slow.test') {
            await Future<void>.delayed(const Duration(milliseconds: 200));
          }
          return http.Response(jsonEncode(_response([])), 200);
        }),
        endpoints: [Uri.parse('https://slow.test/api'), Uri.parse('https://fast.test/api')],
      );
      expect(await overpass.fetch(kiosk, 1, 2, 1500), isEmpty);
      expect(calls, 2);
    });
  });

  group('searchNearest', () {
    test('vergrößert den Radius, bis etwas gefunden wird', () async {
      final radii = <int>[];
      final overpass = OverpassClient(
        radii: const [100, 1000, 10000],
        endpoints: [Uri.parse('https://a.test/api')],
        client: MockClient((request) async {
          final q = request.bodyFields['data']!;
          final radius = int.parse(RegExp(r'around:(\d+)').firstMatch(q)!.group(1)!);
          radii.add(radius);
          final elements = radius < 1000
              ? <Map<String, dynamic>>[]
              : [
                  {
                    'type': 'node',
                    'id': 1,
                    'lat': 0.005,
                    'lon': 0,
                    'tags': {'shop': 'kiosk'},
                  },
                ];
          return http.Response(jsonEncode(_response(elements)), 200);
        }),
      );
      final result = await overpass.searchNearest(kiosk, 0, 0);
      expect(radii, [100, 1000]);
      expect(result.radius, 1000);
      expect(result.places.single, isA<Place>());
    });

    test('nichts gefunden → leeres Ergebnis mit größtem Radius', () async {
      final overpass = OverpassClient(
        radii: const [100, 200],
        endpoints: [Uri.parse('https://a.test/api')],
        client: MockClient((_) async => http.Response(jsonEncode(_response([])), 200)),
      );
      final result = await overpass.searchNearest(kiosk, 0, 0);
      expect(result.places, isEmpty);
      expect(result.radius, 200);
    });
  });

  group('Place', () {
    test('Adresse und Öffnungszeiten', () {
      const place = Place(
        id: 'node/1',
        lat: 0,
        lon: 0,
        tags: {
          'shop': 'alcohol',
          'addr:street': 'Hauptstraße',
          'addr:housenumber': '5',
          'addr:postcode': '10115',
          'addr:city': 'Berlin',
          'opening_hours': ' Mo-Sa 10:00-22:00 ',
        },
      );
      expect(place.address, 'Hauptstraße 5, 10115 Berlin');
      expect(place.openingHours, 'Mo-Sa 10:00-22:00');
      expect(place.kindLabel, 'Spirituosen');
      expect(place.name, 'Spirituosen ohne Namen');
    });

    test('ohne Adresse → null', () {
      const place = Place(id: 'node/1', lat: 0, lon: 0, tags: {'amenity': 'pub'});
      expect(place.address, isNull);
      expect(place.openingHours, isNull);
      expect(place.kindLabel, 'Kneipe');
    });

    test('Marke statt Name', () {
      const place = Place(id: 'n/1', lat: 0, lon: 0, tags: {'brand': 'Kette', 'amenity': 'fuel'});
      expect(place.name, 'Kette');
      expect(place.hasName, isTrue);
    });
  });
}
