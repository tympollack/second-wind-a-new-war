import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;
import 'package:war_second_wind/engine/game_engine.dart';
import 'package:war_second_wind/models/game_state.dart';
import 'package:war_second_wind/models/playing_card.dart';
import 'package:war_second_wind/providers/auth_provider.dart';
import 'package:war_second_wind/providers/game_provider.dart';
import 'package:war_second_wind/screens/game/game_screen.dart';
import 'package:war_second_wind/services/asset_registry_service.dart';
import 'package:war_second_wind/widgets/playing_card_widget.dart';

class _TestGameNotifier extends GameNotifier {
  _TestGameNotifier(super.ref, GameNotifierState initialState) {
    state = initialState;
  }
}

class _TestAuthNotifier extends StateNotifier<AuthState> implements AuthNotifier {
  _TestAuthNotifier() : super(const AuthState());

  @override
  Future<void> signInAnonymously() async {}

  @override
  Future<void> signOut() async {}

  @override
  Future<void> updateDisplayName(String name) async {}

  @override
  Future<void> upgradeAnonymousAccount(
    String email,
    String password,
    String displayName,
  ) async {}
}

SupabaseClient _createMockSupabaseClient(
  Future<http.Response> Function(http.Request request) handler,
) {
  return SupabaseClient(
    'https://example.supabase.co',
    'test-anon-key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: MockClient(handler),
    accessToken: () async => null,
  );
}

void main() {
  group('TASK-PKG-APP-WSW: @digitalcanopy/assets 52-Card Deck & Hand Rig Adapter', () {
    test('generates all 58 playingCardsAtlas frames (52 faces + 6 backs)', () {
      expect(AssetRegistryService.playingCardAtlasFrames.length, equals(58));

      final registry = AssetRegistryService.create();
      final aceSpades = registry.resolveCardFlameSpriteData('card-spades-a');
      expect(aceSpades, isNotNull);
      expect(aceSpades!.srcPosition, [0.0, 0.0]);
      expect(aceSpades.srcSize, [140.0, 190.0]);
      expect(aceSpades.anchor, [0.5, 0.5]);

      final cardBackDefault = registry.resolveCardFlameSpriteData('cardback-default');
      expect(cardBackDefault, isNotNull);
      expect(cardBackDefault!.srcSize, [140.0, 190.0]);
    });

    test('hydrates wsw and shared catalog assets and resolves cards, backs, and hand rigs', () async {
      final registry = AssetRegistryService.create();
      final assets = await registry.hydrateCatalog();

      expect(assets.any((a) => a.assetKey == 'card-back-cyan'), isTrue);
      expect(assets.any((a) => a.assetKey == 'card-back-crimson'), isTrue);
      expect(assets.any((a) => a.assetKey == 'fx-particle-starburst'), isTrue);

      const ace = PlayingCard(id: 1, suit: Suit.spades, rank: 14, isJoker: false);
      const twoHearts = PlayingCard(id: 2, suit: Suit.hearts, rank: 2, isJoker: false);
      expect(
        registry.resolveCardUrl(ace),
        '${AssetRegistryService.cdnBaseUrl}/cards/card-spades-a.png',
      );
      expect(
        registry.resolveCardUrl(twoHearts),
        '${AssetRegistryService.cdnBaseUrl}/cards/card-hearts-02.png',
      );
      expect(
        registry.resolveCardBackUrl(CardBackTheme.canyonCyan),
        '${AssetRegistryService.cdnBaseUrl}/cards/backs/card_back_cyan.png',
      );
      expect(
        registry.resolveHandRigUrl(isOpponent: false),
        '${AssetRegistryService.cdnBaseUrl}/modular-characters/shirts/shirt-blue-0.png',
      );
      expect(
        registry.resolveHandRigUrl(isOpponent: true),
        '${AssetRegistryService.cdnBaseUrl}/modular-characters/shirts/shirt-red-0.png',
      );
    });

    test('supports custom IP pack and key hot-swapping for decks and hand rigs', () async {
      final registry = AssetRegistryService.create();
      await registry.hydrateCatalog();

      registry.registerPackOverride('cards', 'https://custom-ip.sunshade.icu/cyberpunk-cards');
      const kingClubs = PlayingCard(id: 13, suit: Suit.clubs, rank: 13, isJoker: false);
      expect(
        registry.resolveCardUrl(kingClubs),
        'https://custom-ip.sunshade.icu/cyberpunk-cards/card-clubs-k.png',
      );

      registry.registerOverride(
        'card-back-crimson',
        const WswAssetOverride(url: 'https://custom-ip.sunshade.icu/crimson-holo.png'),
      );
      expect(
        registry.resolveCardBackUrl(CardBackTheme.subterraneanCrimson),
        'https://custom-ip.sunshade.icu/crimson-holo.png',
      );
    });

    test('evicts removed catalog entries on forced refresh and respects pack swaps for backs', () async {
      final registry = AssetRegistryService.create();
      registry.loadCatalog([
        const WswCatalogAsset(
          appScope: 'wsw',
          category: 'card_face',
          assetKey: 'card-hearts-07',
          cdnUrl: 'https://custom.sunshade.icu/removed-7h.png',
        ),
      ], scope: 'wsw');
      expect(registry.hasOverride('card-hearts-07'), isTrue);

      await registry.hydrateCatalog(force: true);
      expect(registry.hasOverride('card-hearts-07'), isFalse);

      registry.registerPackOverride('cards', 'https://custom.sunshade.icu/custom-cards');
      expect(
        registry.resolveCardBackUrl(CardBackTheme.canyonCyan),
        'https://custom.sunshade.icu/custom-cards/cardback-cyan.png',
      );
    });

    testWidgets('PlayingCardWidget renders Image.network bound to CDN and updates on hot-swap', (tester) async {
      final registry = AssetRegistryService.instance;
      registry.reset();
      await registry.hydrateCatalog();

      const aceSpades = PlayingCard(id: 1, suit: Suit.spades, rank: 14, isJoker: false);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlayingCardWidget(
              card: aceSpades,
              gameState: createInitialGameState(),
            ),
          ),
        ),
      );
      await tester.pump();

      final img = tester.widget<Image>(find.byType(Image).first);
      expect((img.image as NetworkImage).url, '${AssetRegistryService.cdnBaseUrl}/cards/card-spades-a.png');

      registry.registerPackOverride('cards', 'https://custom-ip.sunshade.icu/live-deck');
      await tester.pump();

      final swappedImg = tester.widget<Image>(find.byType(Image).first);
      expect((swappedImg.image as NetworkImage).url, 'https://custom-ip.sunshade.icu/live-deck/card-spades-a.png');
      registry.reset();
    });

    test('revalidates remote catalog across calls, keeps previous snapshot while pending, and handles updates/deletions', () async {
      final registry = AssetRegistryService.create();
      registry.reset();

      var callCount = 0;
      final secondResponseGate = Completer<void>();

      final client = _createMockSupabaseClient((request) async {
        callCount++;
        if (callCount == 1) {
          return http.Response(
            jsonEncode([
              {
                'app_scope': 'wsw',
                'category': 'card_face',
                'asset_key': 'card-spades-a',
                'cdn_url': 'https://cdn.example.com/v1/card-spades-a.png',
                'metadata': {'version': 1},
              },
              {
                'app_scope': 'wsw',
                'category': 'card_face',
                'asset_key': 'card-hearts-k',
                'cdn_url': 'https://cdn.example.com/v1/card-hearts-k.png',
                'metadata': {'version': 1},
              },
              {
                'app_scope': 'wsw',
                'category': 'card_back',
                'asset_key': 'card-back-cyan',
                'cdn_url': 'https://cdn.example.com/v1/card-back-cyan.png',
                'metadata': {'version': 1},
              },
            ]),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }

        await secondResponseGate.future;
        return http.Response(
          jsonEncode([
            {
              'app_scope': 'wsw',
              'category': 'card_face',
              'asset_key': 'card-spades-a',
              'cdn_url': 'https://cdn.example.com/v2/card-spades-a.png',
              'metadata': {'version': 2},
            },
            {
              'app_scope': 'wsw',
              'category': 'card_face',
              'asset_key': 'card-clubs-q',
              'cdn_url': 'https://cdn.example.com/v2/card-clubs-q.png',
              'metadata': {'version': 2},
            },
            {
              'app_scope': 'wsw',
              'category': 'card_back',
              'asset_key': 'card-back-cyan',
              'cdn_url': 'https://cdn.example.com/v2/card-back-cyan.png',
              'metadata': {'version': 2},
            },
          ]),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      });
      addTearDown(client.dispose);

      const aceSpades = PlayingCard(id: 1, suit: Suit.spades, rank: 14, isJoker: false);
      const kingHearts = PlayingCard(id: 2, suit: Suit.hearts, rank: 13, isJoker: false);
      const queenClubs = PlayingCard(id: 3, suit: Suit.clubs, rank: 12, isJoker: false);

      final firstSnapshot = await registry.hydrateCatalog(supabaseClient: client);
      expect(firstSnapshot.length, 3);
      expect(registry.resolveCardUrl(aceSpades), 'https://cdn.example.com/v1/card-spades-a.png');
      expect(registry.resolveCardUrl(kingHearts), 'https://cdn.example.com/v1/card-hearts-k.png');
      expect(registry.resolveCardBackUrl(CardBackTheme.canyonCyan), 'https://cdn.example.com/v1/card-back-cyan.png');

      final revisionAfterFirst = registry.swapRevision.value;

      // Second hydration without force should still revalidate remote, while keeping v1 visible until v2 arrives.
      final pendingSecond = registry.hydrateCatalog(supabaseClient: client);
      await Future<void>.delayed(Duration.zero);

      expect(registry.resolveCardUrl(aceSpades), 'https://cdn.example.com/v1/card-spades-a.png');
      expect(registry.resolveCardUrl(kingHearts), 'https://cdn.example.com/v1/card-hearts-k.png');
      expect(registry.swapRevision.value, revisionAfterFirst);

      secondResponseGate.complete();
      final secondSnapshot = await pendingSecond;

      expect(callCount, 2);
      expect(secondSnapshot.length, 3);
      expect(registry.swapRevision.value, greaterThan(revisionAfterFirst));
      expect(registry.resolveCardUrl(aceSpades), 'https://cdn.example.com/v2/card-spades-a.png');
      expect(registry.resolveCardUrl(queenClubs), 'https://cdn.example.com/v2/card-clubs-q.png');
      expect(registry.resolveCardBackUrl(CardBackTheme.canyonCyan), 'https://cdn.example.com/v2/card-back-cyan.png');

      // Deleted remote entry should be evicted cleanly.
      expect(registry.hasOverride('card-hearts-k'), isFalse);
      expect(
        registry.resolveCardUrl(kingHearts),
        '${AssetRegistryService.cdnBaseUrl}/cards/card-hearts-k.png',
      );
      registry.reset();
    });

    test('preserves previous snapshot on transient failure and bounded timeout, and evicts on empty catalog', () async {
      final registry = AssetRegistryService.create();
      registry.reset();

      var mode = 'v1';
      final hangGate = Completer<void>();
      addTearDown(() {
        if (!hangGate.isCompleted) {
          hangGate.complete();
        }
      });
      final client = _createMockSupabaseClient((request) async {
        switch (mode) {
          case 'v1':
            return http.Response(
              jsonEncode([
                {
                  'app_scope': 'wsw',
                  'category': 'card_face',
                  'asset_key': 'card-spades-a',
                  'cdn_url': 'https://cdn.example.com/v1/card-spades-a.png',
                },
              ]),
              200,
              request: request,
              headers: {'content-type': 'application/json'},
            );
          case 'error':
            return http.Response('Internal Server Error', 500, request: request);
          case 'hang':
            await hangGate.future;
            return http.Response('[]', 200, request: request);
          case 'empty':
            return http.Response(
              '[]',
              200,
              request: request,
              headers: {'content-type': 'application/json'},
            );
          default:
            throw StateError('Unexpected mode: $mode');
        }
      });
      addTearDown(client.dispose);

      const aceSpades = PlayingCard(id: 1, suit: Suit.spades, rank: 14, isJoker: false);

      await registry.hydrateCatalog(supabaseClient: client);
      expect(registry.resolveCardUrl(aceSpades), 'https://cdn.example.com/v1/card-spades-a.png');
      final revisionAfterV1 = registry.swapRevision.value;

      // Transient HTTP 500 must not clear previous snapshot.
      mode = 'error';
      final afterError = await registry.hydrateCatalog(supabaseClient: client, force: true);
      expect(afterError.length, 1);
      expect(registry.resolveCardUrl(aceSpades), 'https://cdn.example.com/v1/card-spades-a.png');
      expect(registry.swapRevision.value, revisionAfterV1);

      // Bounded timeout must fail fast without clearing previous snapshot.
      mode = 'hang';
      final sw = Stopwatch()..start();
      final afterTimeout = await registry.hydrateCatalog(
        supabaseClient: client,
        force: true,
        remoteTimeout: const Duration(milliseconds: 50),
      );
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(1000));
      expect(afterTimeout.length, 1);
      expect(registry.resolveCardUrl(aceSpades), 'https://cdn.example.com/v1/card-spades-a.png');
      expect(registry.swapRevision.value, revisionAfterV1);

      // Authoritative empty response evicts remote overrides and restores seed catalog.
      mode = 'empty';
      final afterEmpty = await registry.hydrateCatalog(supabaseClient: client, force: true);
      expect(registry.hasOverride('card-spades-a'), isFalse);
      expect(afterEmpty.any((a) => a.assetKey == 'card-back-cyan'), isTrue);
      expect(
        registry.resolveCardUrl(aceSpades),
        '${AssetRegistryService.cdnBaseUrl}/cards/card-spades-a.png',
      );
      registry.reset();
    });

    testWidgets('GameScreen revalidates catalog across two successive match entries', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final registry = AssetRegistryService.instance;
      registry.reset();
      addTearDown(registry.reset);

      var requestCount = 0;
      final match2Gate = Completer<void>();
      addTearDown(() {
        if (!match2Gate.isCompleted) {
          match2Gate.complete();
        }
      });
      final client = await tester.runAsync(() async {
        return _createMockSupabaseClient((request) async {
          requestCount++;
          if (requestCount == 1) {
            return http.Response(
              jsonEncode([
                {
                  'app_scope': 'wsw',
                  'category': 'card_face',
                  'asset_key': 'card-spades-a',
                  'cdn_url': 'https://cdn.example.com/match1/card-spades-a.png',
                },
              ]),
              200,
              request: request,
              headers: {'content-type': 'application/json'},
            );
          }

          await match2Gate.future;
          return http.Response(
            jsonEncode([
              {
                'app_scope': 'wsw',
                'category': 'card_face',
                'asset_key': 'card-spades-a',
                'cdn_url': 'https://cdn.example.com/match2/card-spades-a.png',
              },
            ]),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        });
      });
      addTearDown(() => tester.runAsync(() => client!.dispose()));

      const aceSpades = PlayingCard(id: 1, suit: Suit.spades, rank: 14, isJoker: false);
      const twoHearts = PlayingCard(id: 2, suit: Suit.hearts, rank: 2, isJoker: false);
      final baseState = createInitialGameState();
      final battleState = GameState(
        p1Deck: baseState.p1Deck,
        p2Deck: baseState.p2Deck,
        secondWindDeck: baseState.secondWindDeck,
        p1BattleCard: aceSpades,
        p2BattleCard: twoHearts,
        phase: GamePhase.result,
        lastResult: RoundResult.p1Wins,
      );

      Widget buildMatchScreen(String matchId) {
        return ProviderScope(
          overrides: [
            authProvider.overrideWith((ref) => _TestAuthNotifier()),
            gameProvider.overrideWith(
              (ref) => _TestGameNotifier(
                ref,
                GameNotifierState(
                  matchId: matchId,
                  gameState: battleState,
                  playerNum: 1,
                ),
              ),
            ),
          ],
          child: MaterialApp(
            home: GameScreen(
              key: ValueKey(matchId),
              matchId: matchId,
              supabaseClient: client,
            ),
          ),
        );
      }

      await tester.pumpWidget(buildMatchScreen('match-1'));
      await tester.pump();
      await tester.pump();

      expect(requestCount, 1);
      expect(
        find.byKey(const ValueKey('playingcard-https://cdn.example.com/match1/card-spades-a.png')),
        findsOneWidget,
      );

      // Enter a second match: keep match-1 snapshot visible while match-2 fetch is in flight.
      await tester.pumpWidget(buildMatchScreen('match-2'));
      await tester.pump();

      expect(requestCount, 2);
      expect(
        find.byKey(const ValueKey('playingcard-https://cdn.example.com/match1/card-spades-a.png')),
        findsOneWidget,
      );

      // Complete match-2 catalog response and verify UI swaps to new artwork.
      match2Gate.complete();
      await tester.pump();
      await tester.pump();

      expect(
        find.byKey(const ValueKey('playingcard-https://cdn.example.com/match2/card-spades-a.png')),
        findsOneWidget,
      );
    });
  });
}
