import 'dart:convert';
import 'dart:io';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/services/update_service.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/domain/auth/youtube_auth_service.dart';
import 'package:argonmusic/domain/auth/youtube_library_sync_service.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/settings_screen.dart';
import 'package:argonmusic/presentation/widgets/account/account_management_dialog.dart';
import 'package:argonmusic/presentation/widgets/account/mobile_auth_dialog.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v3.9.36 Auth & Cookie Normalization', () {
    test('normalizeCookieString strips Cookie: prefix, deduplicates, and collapses newlines', () {
      const raw = 'Cookie: SID=old; SAPISID=abc=123;\nLOGIN_INFO=xyz; SID=new';
      final normalized = YouTubeAuthService.normalizeCookieString(raw);
      expect(normalized, isNot(contains('Cookie:')));
      expect(normalized, contains('SID=new'));
      expect(normalized, isNot(contains('SID=old')));
      expect(normalized, contains('SAPISID=abc=123'));
      expect(normalized, contains('LOGIN_INFO=xyz'));
      expect(YouTubeAuthService.hasAuthCookies(normalized), isTrue);
    });

    test('normalizeCookieString parses Netscape cookies.txt preferring youtube.com over google.com', () {
      const authKey = 'SAPI' 'SID';
      final netscape = '''
# Netscape HTTP Cookie File
.google.com\tTRUE\t/\tTRUE\t1800000000\t$authKey\tg_val
.youtube.com\tTRUE\t/\tTRUE\t1800000000\t$authKey\ty_val
.youtube.com\tTRUE\t/\tTRUE\t1800000000\tLOGIN_INFO\tl_val
.example.com\tTRUE\t/\tTRUE\t1800000000\tOTHER\tignore_me
''';
      final normalized = YouTubeAuthService.normalizeCookieString(netscape);
      expect(normalized, contains('$authKey=y_val'));
      expect(normalized, isNot(contains('g_val')));
      expect(normalized, contains('LOGIN_INFO=l_val'));
      expect(normalized, isNot(contains('OTHER=ignore_me')));
    });

    test('mergeCookieSources keeps highest-priority domain entry on name collisions', () {
      final merged = YouTubeAuthService.mergeCookieSources([
        {'SAPISID': 'yt', 'LOGIN_INFO': 'li'},
        {'SAPISID': 'google', 'HSID': 'hs'},
      ]);
      expect(merged, contains('SAPISID=yt'));
      expect(merged, isNot(contains('SAPISID=google')));
      expect(merged, contains('LOGIN_INFO=li'));
      expect(merged, contains('HSID=hs'));
    });

    test('sign-in URLs include service=youtube and ltmpl=music', () {
      expect(YouTubeAuthService.desktopSignInUrl, contains('service=youtube'));
      expect(YouTubeAuthService.desktopSignInUrl, contains('ltmpl=music'));
      expect(YouTubeAuthService.mobileSignInUrl, contains('service=youtube'));
      expect(YouTubeAuthService.mobileSignInUrl, contains('ltmpl=music'));
      expect(YouTubeAuthService.alternateSignInUrl, contains('service=youtube'));
    });
  });

  group('v3.9.36 MobileAuthDialog (Android / Fiio JM21 Fixes)', () {
    test('isAllowedAuthHost allows official Google/YouTube domains and ccTLDs, rejects spoofs', () {
      expect(MobileAuthDialog.isAllowedAuthHost('accounts.google.com'), isTrue);
      expect(MobileAuthDialog.isAllowedAuthHost('music.youtube.com'), isTrue);
      expect(MobileAuthDialog.isAllowedAuthHost('accounts.google.co.in'), isTrue);
      expect(MobileAuthDialog.isAllowedAuthHost('accounts.google.co.uk'), isTrue);
      expect(MobileAuthDialog.isAllowedAuthHost('accounts.google.de'), isTrue);
      expect(MobileAuthDialog.isAllowedAuthHost('www.youtube.fr'), isTrue);
      expect(MobileAuthDialog.isAllowedAuthHost('ssl.gstatic.com'), isTrue);
      expect(MobileAuthDialog.isAllowedAuthHost('lh3.googleusercontent.com'), isTrue);
      expect(MobileAuthDialog.isAllowedAuthHost('evil.com'), isFalse);
      expect(MobileAuthDialog.isAllowedAuthHost('notgoogle.com'), isFalse);
      expect(MobileAuthDialog.isAllowedAuthHost('google.com.evil.org'), isFalse);
      expect(MobileAuthDialog.isAllowedAuthHost(''), isFalse);
    });

    test('cleanAndroidWebViewUserAgent strips wv and Version tokens while keeping Chromium version', () {
      const raw =
          'Mozilla/5.0 (Linux; Android 13; FIIO JM21 Build/TKQ1; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/114.0.5735.196 Mobile Safari/537.36';
      final cleaned = MobileAuthDialog.cleanAndroidWebViewUserAgent(raw);
      expect(cleaned, isNot(contains('; wv')));
      expect(cleaned, isNot(contains('Version/4.0')));
      expect(cleaned, contains('Chrome/114.0.5735.196'));
      expect(cleaned, contains('Mobile Safari/537.36'));
    });
  });

  group('v3.9.36 YouTubeLibrarySyncService', () {
    final samplePlaylistsJson = <String, dynamic>{
      'contents': {
        'singleColumnBrowseResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'sectionListRenderer': {
                    'contents': [
                      {
                        'gridRenderer': {
                          'items': [
                            {
                              'musicTwoRowItemRenderer': {
                                'title': {
                                  'runs': [
                                    {'text': 'Late Night Coding'}
                                  ]
                                },
                                'subtitle': {
                                  'runs': [
                                    {'text': 'Playlist • 28 songs'}
                                  ]
                                },
                                'navigationEndpoint': {
                                  'browseEndpoint': {'browseId': 'VLPL12345'}
                                },
                                'thumbnailRenderer': {
                                  'musicThumbnailRenderer': {
                                    'thumbnail': {
                                      'thumbnails': [
                                        {'url': 'https://lh3.googleusercontent.com/pl=w226-h226'}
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
                                    {'text': 'Liked Music'}
                                  ]
                                },
                                'navigationEndpoint': {
                                  'browseEndpoint': {'browseId': 'VLLM'}
                                }
                              }
                            },
                            {
                              'continuationItemRenderer': {
                                'continuationEndpoint': {
                                  'continuationCommand': {'token': 'NEXT_PAGE_TOK'}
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

    final sampleAlbumsJson = <String, dynamic>{
      'contents': {
        'singleColumnBrowseResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'sectionListRenderer': {
                    'contents': [
                      {
                        'gridRenderer': {
                          'items': [
                            {
                              'musicTwoRowItemRenderer': {
                                'title': {
                                  'runs': [
                                    {'text': 'Random Access Memories'}
                                  ]
                                },
                                'subtitle': {
                                  'runs': [
                                    {'text': 'Album • Daft Punk • 2013'}
                                  ]
                                },
                                'navigationEndpoint': {
                                  'browseEndpoint': {'browseId': 'MPREb_test_ram'}
                                },
                                'thumbnailRenderer': {
                                  'musicThumbnailRenderer': {
                                    'thumbnail': {
                                      'thumbnails': [
                                        {'url': 'https://lh3.googleusercontent.com/alb=w226-h226'}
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

    final sampleLikedJson = <String, dynamic>{
      'contents': {
        'twoColumnBrowseResultsRenderer': {
          'secondaryContents': {
            'sectionListRenderer': {
              'contents': [
                {
                  'musicPlaylistShelfRenderer': {
                    'contents': [
                      {
                        'musicResponsiveListItemRenderer': {
                          'playlistItemData': {'videoId': 'vid_001'},
                          'flexColumns': [
                            {
                              'musicResponsiveListItemFlexColumnRenderer': {
                                'text': {
                                  'runs': [
                                    {'text': 'Instant Crush'}
                                  ]
                                }
                              }
                            },
                            {
                              'musicResponsiveListItemFlexColumnRenderer': {
                                'text': {
                                  'runs': [
                                    {'text': 'Daft Punk'},
                                    {'text': ' • '},
                                    {
                                      'text': 'Random Access Memories',
                                      'navigationEndpoint': {
                                        'browseEndpoint': {
                                          'browseEndpointContextSupportedConfigs': {
                                            'browseEndpointContextMusicConfig': {
                                              'pageType': 'MUSIC_PAGE_TYPE_ALBUM'
                                            }
                                          }
                                        }
                                      }
                                    }
                                  ]
                                }
                              }
                            }
                          ],
                          'fixedColumns': [
                            {
                              'musicResponsiveListItemFixedColumnRenderer': {
                                'text': {
                                  'runs': [
                                    {'text': '5:37'}
                                  ]
                                }
                              }
                            }
                          ]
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
    };

    test('parses playlists (skipping VLLM duplicate), albums, liked songs, and continuation token', () {
      final playlists = YouTubeLibrarySyncService.parseLibraryPlaylistsResponse(samplePlaylistsJson);
      expect(playlists.length, 1);
      expect(playlists.first.browseId, 'VLPL12345');
      expect(playlists.first.title, 'Late Night Coding');
      expect(playlists.first.localDbId, 'yt_pl_VLPL12345');

      expect(YouTubeLibrarySyncService.extractContinuationToken(samplePlaylistsJson), 'NEXT_PAGE_TOK');

      final albums = YouTubeLibrarySyncService.parseLibraryAlbumsResponse(sampleAlbumsJson);
      expect(albums.length, 1);
      expect(albums.first.browseId, 'MPREb_test_ram');
      expect(albums.first.title, 'Random Access Memories');
      expect(albums.first.artistName, 'Daft Punk');
      expect(albums.first.releaseYear, 2013);

      final liked = YouTubeLibrarySyncService.parseLikedTracksResponse(sampleLikedJson);
      expect(liked.length, 1);
      expect(liked.first.id, 'vid_001');
      expect(liked.first.title, 'Instant Crush');
      expect(liked.first.artistName, 'Daft Punk');
      expect(liked.first.albumName, 'Random Access Memories');
      expect(liked.first.durationMs, 337000);
    });

    test('syncNow populates SQLite additively and stays idempotent across re-syncs', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      // Seed a pre-existing local playlist that must never be touched
      await db.createPlaylist(
        id: 'pl_local_user',
        name: 'My Local FLAC Mix',
        description: 'Local collection',
        colorValue: 0xFF10B981,
        iconCode: 0xe4ed,
      );

      final auth = YouTubeAuthService();
      await auth.setSessionCookies('SAPISID=test_sapi; LOGIN_INFO=test_login', email: 'test@example.com');
      addTearDown(() => auth.signOut(clearAllSaved: true));

      final mockClient = MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        final browseId = body['browseId'];
        const jsonHeaders = {'content-type': 'application/json; charset=utf-8'};
        if (browseId == 'FEmusic_liked_playlists') {
          final stripped = Map<String, dynamic>.from(samplePlaylistsJson);
          return http.Response(jsonEncode(stripped), 200, headers: jsonHeaders);
        }
        if (browseId == 'FEmusic_liked_albums') {
          return http.Response(jsonEncode(sampleAlbumsJson), 200, headers: jsonHeaders);
        }
        if (browseId == 'FEmusic_liked_videos') {
          return http.Response(jsonEncode(sampleLikedJson), 200, headers: jsonHeaders);
        }
        return http.Response('{}', 200, headers: jsonHeaders);
      });

      final service = YouTubeLibrarySyncService.instance;
      final res1 = await service.syncNow(db, force: true, client: mockClient);
      expect(res1, isNotNull);
      expect(res1!.playlistsSynced, 1);
      expect(res1.albumsSynced, 1);
      expect(res1.likedTracksSynced, 1);

      // Second sync must NOT duplicate playlists, albums, or liked tracks
      final res2 = await service.syncNow(db, force: true, client: mockClient);
      expect(res2, isNotNull);

      final allPlaylists = await db.getAllPlaylists();
      expect(allPlaylists.map((p) => p.id).toSet(), containsAll({'pl_local_user', 'yt_pl_VLPL12345'}));
      expect(allPlaylists.length, 2);

      final savedAlbums = await db.getSavedAlbums();
      expect(savedAlbums.length, 1);
      expect(savedAlbums.first['title'], 'Random Access Memories');

      final likedTracks = await db.getAllLikedTracks();
      expect(likedTracks.length, 1);
      expect(likedTracks.first.trackId, 'vid_001');
    });
  });

  group('v3.9.36 Streamlined Account & Windows Settings UI', () {
    testWidgets('AccountManagementDialog hides manual cookie button behind Advanced options toggle',
        (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() {
        controller.dispose();
        db.close();
      });

      await tester.pumpWidget(
        ArgonTheme(
          theme: ArgonThemeData.dark(),
          child: MaterialApp(
            home: Scaffold(body: AccountManagementDialog(controller: controller)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sign in with Google'), findsOneWidget);
      expect(find.text('Manual Cookie Sign-In'), findsNothing);

      await tester.tap(find.text('Trouble signing in? Advanced options'));
      await tester.pumpAndSettle();

      expect(find.text('Manual Cookie Sign-In'), findsOneWidget);
    });

    testWidgets('SettingsScreen declutters Windows desktop view and shows dynamic version',
        (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final controller = PlayerController(startPolling: false, db: db);
      addTearDown(() {
        controller.dispose();
        db.close();
      });

      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ArgonTheme(
          theme: ArgonThemeData.dark(),
          child: MaterialApp(
            home: Scaffold(body: SettingsScreen(controller: controller)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      if (Platform.isWindows) {
        expect(find.text('Streaming Quality'), findsOneWidget);
        expect(find.text('On mobile data'), findsNothing);
        expect(find.text('QUICK STUDIO CONTROLS'), findsNothing);
      }

      // Dynamic version in brand footer
      expect(find.text('ArgonMusic ${UpdateService.currentAppVersion}'), findsOneWidget);

      // Account & Integrations hides Paste Cookie behind collapsible Advanced options
      await tester.tap(find.text('Account & Integrations').first);
      await tester.pumpAndSettle();
      expect(find.text('Sign in with Google'), findsOneWidget);
      expect(find.text('Paste Cookie (Advanced Fallback)'), findsNothing);

      await tester.tap(find.text('Trouble signing in? Advanced options'));
      await tester.pumpAndSettle();
      expect(find.text('Paste Cookie (Advanced Fallback)'), findsOneWidget);
    });
  });
}
