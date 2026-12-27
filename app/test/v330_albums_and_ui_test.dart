import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/services/update_service.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/core/theme/collection_palette.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/artist_screen.dart';
import 'package:argonmusic/presentation/screens/detail_screen.dart';
import 'package:argonmusic/presentation/screens/library_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v3.3.0 Albums, Editorial UI & Per-Collection Palettes', () {
    test('UpdateService reports v3.9.x release version', () {
      expect(UpdateService.currentAppVersion, startsWith('3.9.'));
      expect(UpdateService.currentBuildNumber, greaterThanOrEqualTo(81));
    });

    test('parseAlbumSearchResponse extracts real MPREb_ albums, artist IDs, year, and explicit flag', () {
      final mockSearchJson = {
        'contents': {
          'tabbedSearchResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'musicShelfRenderer': {
                            'contents': [
                              {
                                'musicResponsiveListItemRenderer': {
                                  'navigationEndpoint': {
                                    'browseEndpoint': {
                                      'browseId': 'MPREb_HeavenKnows123',
                                      'browseEndpointContextSupportedConfigs': {
                                        'browseEndpointContextMusicConfig': {
                                          'pageType': 'MUSIC_PAGE_TYPE_ALBUM'
                                        }
                                      }
                                    }
                                  },
                                  'badges': [
                                    {
                                      'musicInlineBadgeRenderer': {
                                        'icon': {'iconType': 'MUSIC_EXPLICIT_BADGE'}
                                      }
                                    }
                                  ],
                                  'flexColumns': [
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer': {
                                        'text': {
                                          'runs': [
                                            {'text': 'Heaven knows'}
                                          ]
                                        }
                                      }
                                    },
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer': {
                                        'text': {
                                          'runs': [
                                            {'text': 'Album'},
                                            {'text': ' • '},
                                            {
                                              'text': 'PinkPantheress',
                                              'navigationEndpoint': {
                                                'browseEndpoint': {
                                                  'browseId': 'UC_PinkPantheress',
                                                  'browseEndpointContextSupportedConfigs': {
                                                    'browseEndpointContextMusicConfig': {
                                                      'pageType': 'MUSIC_PAGE_TYPE_ARTIST'
                                                    }
                                                  }
                                                }
                                              }
                                            },
                                            {'text': ' • '},
                                            {'text': '2023'}
                                          ]
                                        }
                                      }
                                    }
                                  ],
                                  'thumbnail': {
                                    'musicThumbnailRenderer': {
                                      'thumbnail': {
                                        'thumbnails': [
                                          {
                                            'url': 'https://lh3.googleusercontent.com/hk=w120-h120-l90-rj',
                                            'width': 120,
                                            'height': 120,
                                          }
                                        ]
                                      }
                                    }
                                  }
                                }
                              }
                            ]
                          }
                        }
                      ]
                    }
                  }
                }
              }
            ]
          }
        }
      };

      final albums = YouTubeMusicProvider.parseAlbumSearchResponse(mockSearchJson);
      expect(albums.length, 1);
      final alb = albums.first;
      expect(alb.id, 'MPREb_HeavenKnows123');
      expect(alb.title, 'Heaven knows');
      expect(alb.artistName, 'PinkPantheress');
      expect(alb.artistId, 'UC_PinkPantheress');
      expect(alb.releaseYear, 2023);
      expect(alb.albumType, 'Album');
      expect(alb.isExplicit, isTrue);
      expect(alb.coverUrl, contains('w1200-h1200-l90-rj'));
    });

    test('parseAlbumBrowseData extracts complete metadata and tracks from album_page.json fixture', () async {
      final file = File('test/fixtures/album_page.json');
      expect(file.existsSync(), isTrue);
      final data = jsonDecode(await file.readAsString()) as Map<String, dynamic>;

      final page = YouTubeMusicProvider.parseAlbumBrowseData(data);
      expect(page, isNotNull);
      expect(page!.album.id, 'MPREb_H647khRwcJr');
      expect(page.album.title, 'Arijit Singh (All Time Hits)');
      expect(page.album.artistName, 'Arijit Singh');
      expect(page.album.artistId, 'UCDxKh1gFWeYsqePvgVzmPoQ');
      expect(page.album.releaseYear, 2023);
      expect(page.tracks, isNotEmpty);
      expect(page.tracks.first.albumName, 'Arijit Singh (All Time Hits)');
    });

    test('parseTwoRowAlbumShelves extracts Home/Explore album shelves cleanly', () {
      final mockExplore = {
        'contents': {
          'singleColumnBrowseResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'musicCarouselShelfRenderer': {
                            'header': {
                              'musicCarouselShelfBasicHeaderRenderer': {
                                'title': {
                                  'runs': [
                                    {'text': 'New albums & singles'}
                                  ]
                                }
                              }
                            },
                            'contents': [
                              {
                                'musicTwoRowItemRenderer': {
                                  'title': {
                                    'runs': [
                                      {'text': 'Heaven knows'}
                                    ]
                                  },
                                  'subtitle': {
                                    'runs': [
                                      {'text': 'Album'},
                                      {'text': ' • '},
                                      {'text': 'PinkPantheress'},
                                      {'text': ' • '},
                                      {'text': '2023'}
                                    ]
                                  },
                                  'navigationEndpoint': {
                                    'browseEndpoint': {
                                      'browseId': 'MPREb_111',
                                      'browseEndpointContextSupportedConfigs': {
                                        'browseEndpointContextMusicConfig': {
                                          'pageType': 'MUSIC_PAGE_TYPE_ALBUM'
                                        }
                                      }
                                    }
                                  },
                                  'thumbnailRenderer': {
                                    'musicThumbnailRenderer': {
                                      'thumbnail': {
                                        'thumbnails': [
                                          {'url': 'https://lh3.googleusercontent.com/a=w226-h226-l90-rj'}
                                        ]
                                      }
                                    }
                                  }
                                }
                              },
                              {
                                'musicTwoRowItemRenderer': {
                                  'title': {
                                    'runs': [
                                      {'text': 'After Hours'}
                                    ]
                                  },
                                  'subtitle': {
                                    'runs': [
                                      {'text': 'The Weeknd'},
                                      {'text': ' • '},
                                      {'text': '2020'}
                                    ]
                                  },
                                  'navigationEndpoint': {
                                    'browseEndpoint': {
                                      'browseId': 'MPREb_222',
                                      'browseEndpointContextSupportedConfigs': {
                                        'browseEndpointContextMusicConfig': {
                                          'pageType': 'MUSIC_PAGE_TYPE_ALBUM'
                                        }
                                      }
                                    }
                                  },
                                  'thumbnailRenderer': {
                                    'musicThumbnailRenderer': {
                                      'thumbnail': {
                                        'thumbnails': [
                                          {'url': 'https://lh3.googleusercontent.com/b=w226-h226-l90-rj'}
                                        ]
                                      }
                                    }
                                  }
                                }
                              }
                            ]
                          }
                        }
                      ]
                    }
                  }
                }
              }
            ]
          }
        }
      };

      final shelves = YouTubeMusicProvider.parseTwoRowAlbumShelves(mockExplore);
      expect(shelves.length, 1);
      expect(shelves.first.title, 'Albums for you');
      expect(shelves.first.items.length, 2);
      expect((shelves.first.items[0] as Album).id, 'MPREb_111');
      expect((shelves.first.items[1] as Album).artistName, 'The Weeknd');
    });

    test('CollectionPalette assigns varied curated colors and adapts to Dark & Light themes', () {
      final darkTheme = ArgonThemeData.dark();
      final lightTheme = ArgonThemeData.light();

      final keys = [
        'Heaven knows|PinkPantheress',
        'After Hours|The Weeknd',
        'Random Access Memories|Daft Punk',
        'Discovery|Daft Punk',
        'Arijit Singh',
        'Taylor Swift',
        'Fred again..',
        'Tame Impala',
        'SZA',
        'Kendrick Lamar',
        'Billie Eilish',
        'Frank Ocean',
        'Radiohead',
        'Flume',
      ];

      final resolvedNames = keys
          .map((k) => CollectionPalette.resolve(key: k, theme: darkTheme).name)
          .toSet();
      // Should span multiple distinct moods (Black, Light Blue, etc.)
      expect(resolvedNames.length, greaterThanOrEqualTo(5));

      final sampleDark = CollectionPalette.resolve(key: 'Heaven knows|PinkPantheress', theme: darkTheme);
      final sampleLight = CollectionPalette.resolve(key: 'Heaven knows|PinkPantheress', theme: lightTheme);
      expect(sampleDark.background, isNot(equals(sampleLight.background)));
      expect(sampleDark.textPrimary, Colors.white);
      expect(sampleLight.textPrimary, const Color(0xFF141418));
    });

    test('AppDatabase saves, queries, and removes saved albums', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.saveAlbum(
        albumId: 'MPREb_hk',
        title: 'Heaven knows',
        artistName: 'PinkPantheress',
        releaseYear: 2023,
        genre: 'Pop',
      );
      expect(await db.isAlbumSaved('MPREb_hk'), isTrue);
      final saved = await db.getSavedAlbums();
      expect(saved.length, 1);
      expect(saved.first['title'], 'Heaven knows');

      await db.unsaveAlbum('MPREb_hk');
      expect(await db.isAlbumSaved('MPREb_hk'), isFalse);
    });

    testWidgets('DetailScreen renders SS editorial layout and saves album on + tap', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      AppSettings().setReduceMotion(true);
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        AppSettings().setReduceMotion(false);
        YouTubeMusicProvider.clearAlbumCacheForTesting();
        controller.dispose();
        await db.close();
      });

      const album = Album(
        id: 'MPREb_hk_ui',
        title: 'Heaven knows',
        artistName: 'PinkPantheress',
        releaseYear: 2023,
        genre: 'Pop',
        description: "PinkPantheress' debut album opens with the sound of a scaling church organ.",
        isExplicit: true,
        sourceProviderId: 'youtube',
      );

      YouTubeMusicProvider.seedAlbumCacheForTesting(
        'MPREb_hk_ui|heaven knows|pinkpantheress',
        const AlbumPageData(
          album: album,
          tracks: [
            Track(
              id: 'vid_1',
              title: 'Another life (feat. Rema)',
              artistName: 'PinkPantheress',
              albumName: 'Heaven knows',
              durationMs: 172000,
              sourceProviderId: 'youtube',
              trackNumber: 1,
            ),
            Track(
              id: 'vid_2',
              title: 'True romance',
              artistName: 'PinkPantheress',
              albumName: 'Heaven knows',
              durationMs: 136000,
              sourceProviderId: 'youtube',
              trackNumber: 2,
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: ArgonThemeData.dark(),
            child: DetailScreen(
              item: album,
              onBack: () {},
              controller: controller,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Heaven knows'), findsWidgets);
      expect(find.text('PinkPantheress'), findsOneWidget);
      expect(find.text('Pop'), findsOneWidget);
      expect(find.text('2023'), findsOneWidget);
      expect(find.text('E'), findsOneWidget);
      expect(find.text('Play'), findsOneWidget);
      expect(find.text('Shuffle'), findsOneWidget);
      expect(find.text('Another life (feat. Rema)'), findsOneWidget);
      expect(find.text('True romance'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Tap + button to save album to library
      await tester.tap(find.byTooltip('Save Album to Library'));
      await tester.pumpAndSettle();
      expect(await db.isAlbumSaved('MPREb_hk_ui'), isTrue);
    });

    testWidgets('ArtistScreen renders SS editorial layout on mobile without overflow', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      AppSettings().setReduceMotion(true);
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        AppSettings().setReduceMotion(false);
        ArtistScreen.clearCacheForTesting();
        controller.dispose();
        await db.close();
      });

      const artist = Artist(
        id: 'UC_pp_test',
        name: 'PinkPantheress',
        sourceProviderId: 'youtube',
      );
      ArtistScreen.seedCacheForTesting(
        'UC_pp_test',
        const ArtistPageData(
          name: 'PinkPantheress',
          audienceSize: '18.2M monthly audience',
          bio: 'British singer-songwriter and producer blending UK garage and pop.',
          popularSongs: [
            Track(
              id: 't_pp_1',
              title: "Boy's a liar Pt. 2",
              artistName: 'PinkPantheress',
              albumName: 'Heaven knows',
              durationMs: 131000,
              sourceProviderId: 'youtube',
            ),
          ],
          albums: [
            Album(
              id: 'MPREb_hk',
              title: 'Heaven knows',
              artistName: 'PinkPantheress',
              releaseYear: 2023,
              sourceProviderId: 'youtube',
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ArgonTheme(
            theme: ArgonThemeData.dark(),
            child: ArtistScreen(
              artist: artist,
              onBack: () {},
              controller: controller,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('PinkPantheress'), findsWidgets);
      expect(find.text('18.2M monthly audience'), findsOneWidget);
      expect(find.text('Play'), findsOneWidget);
      expect(find.text('Shuffle'), findsOneWidget);
      expect(find.text('Follow'), findsOneWidget);
      expect(find.text('Artist Radio'), findsOneWidget);
      expect(find.text("Boy's a liar Pt. 2"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('LibraryScreen displays Albums tab with saved albums', (tester) async {
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1.0;
      AppSettings().setReduceMotion(true);
      addTearDown(() {
        AppSettings().setReduceMotion(false);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final db = AppDatabase(NativeDatabase.memory());
      await db.saveAlbum(
        albumId: 'MPREb_lib_test',
        title: 'Heaven knows',
        artistName: 'PinkPantheress',
        releaseYear: 2023,
      );
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() async {
        controller.dispose();
        await db.close();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LibraryScreen(controller: controller),
          ),
        ),
      );
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('Albums'), findsOneWidget);
      await tester.tap(find.text('Albums'));
      for (int i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('Heaven knows'), findsOneWidget);
      expect(find.text('PinkPantheress • 2023'), findsOneWidget);
    });
  });
}
