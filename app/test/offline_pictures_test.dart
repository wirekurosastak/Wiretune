// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:wiretune/src/offline_pictures.dart';
import 'package:wiretune/src/view_models/main_view_model.dart';
import 'package:wiretune/src/widgets/cover_image.dart';
import 'package:wiretune_core/wiretune_core.dart';

import 'support.dart';

/// The covers of cached and downloaded music, and its artists' pictures from online, are on the device before they were
/// ever shown.
void main() {
  setUpAll(useTempDataDirectory);
  setUp(() => Localizer.instance.setLanguage('en'));

  late Directory folder;
  late MainViewModel vm;
  final asked = <String>[];
  final cached = TestSupport.makeServerTrack('s1', 'Naima', artist: 'Coltrane', album: 'Giant Steps')
    ..hasCoverArt = true;
  final other = TestSupport.makeServerTrack('s2', 'So What', artist: 'Davis', album: 'Kind of Blue')
    ..fileSizeBytes = 4
    ..hasCoverArt = true;

  setUp(() async {
    folder = Directory.systemTemp.createTempSync('wiretune_offline_pictures_');
    addTearDown(() => folder.deleteSync(recursive: true));
    asked.clear();
    CoverArt.cacheDirectory = p.join(folder.path, 'covers');
    CoverArt.client = MockClient((request) async {
      asked.add(request.url.pathSegments.last);
      return http.Response.bytes([1], 200, headers: {'content-type': 'image/jpeg'});
    });
    addTearDown(() {
      CoverArt.cacheDirectory = null;
      CoverArt.client = http.Client();
    });
    File(p.join(folder.path, '${WiretuneAudioEngine.cacheKey(cached, null)}.flac')).writeAsBytesSync([1]);

    final library = createLibrary()..initialize();
    final session = await signedInSession(library, tracks: [cached, other]);
    // Every artist has a picture online, named after them.
    final pictures = ArtistPictureService(
      spacing: Duration.zero,
      client: MockClient((request) async {
        final name = ['Coltrane', 'Davis'].firstWhere((name) => '${request.url}'.contains(name));
        final artist = {'id': 1, 'name': name, 'picture_medium': 'https://pictures.example/$name.jpg'};
        return http.Response(
          jsonEncode({
            'data': [
              {...artist, 'artist': artist},
            ],
          }),
          200,
        );
      }),
    );
    vm = MainViewModel(
      TestSupport.createEngine()..setStreamCache(StreamCache(folder.path)),
      library,
      session,
      artistPictures: pictures,
      downloadService: DownloadService(
        library,
        session,
        directory: p.join(folder.path, 'Downloads'),
        workDirectory: p.join(folder.path, 'work'),
        client: MockClient((request) async => http.Response.bytes([1, 2, 3, 4], 200)),
      ),
    );
    addTearDown(vm.dispose);
    await vm.downloadService.initialize();
    keepOfflinePictures(vm, pictures);
  });

  String coverOf(Track track) => Uri.parse(vm.library.getTrack(track.id)!.coverArtPath!).pathSegments.last;
  Future<void> connect() async {
    await vm.session.connect();
    await until(() => vm.library.artists.every((artist) => artist.picturePath!.startsWith('https://pictures')));
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }

  test('once connected, those of the cached music are kept, and of nothing else', () async {
    await connect();
    expect(asked, unorderedEquals([coverOf(cached), 'Coltrane.jpg']));
  });

  test("a track that downloads has its artist's picture", () async {
    await connect();
    asked.clear();
    vm.downloads.toggleTrack(vm.library.getTrack('s2')!);
    await until(() => asked.contains('Davis.jpg'));
  });

  test('on mobile data none are fetched', () async {
    vm.downloadService.isOnMobileData = true;
    await connect();
    expect(asked, isEmpty);
  });
}
