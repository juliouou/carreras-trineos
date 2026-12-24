import 'package:flutter/material.dart';

import '../data/local_db.dart';
import '../data/sync_service.dart';
import '../engine3d/obj_parser.dart';
import '../models/racer.dart';
import '../models/track.dart';
import '../widgets/compliance_sheet.dart';
import 'leaderboard_screen.dart';
import 'race_screen.dart';

/// Contenedor principal con navegación entre "Carrera 3D" y "Leaderboard",
/// switch global de "Modo Avión", contador `pending` y configuración/cumplimiento.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final SyncService _syncService = SyncService(localDb: LocalDb.instance);

  int _tabIndex = 0;
  RaceTrack _selectedTrack = kRaceTracks.first;
  RacerProfile _selectedRacer = kRacers.first;
  SledMesh? _sledMesh;
  Map<String, SledMesh> _biomeProps = const {};
  Map<String, SledMesh> _biomeHeroes = const {};
  SledMesh? _raceFlagMesh;
  SledMesh? _itemBoxMesh;
  SledMesh? _grandstandMesh;
  int _pendingCount = 0;
  int _refreshTick = 0;

  @override
  void initState() {
    super.initState();
    _initResources();
  }

  Future<void> _initResources() async {
    // Cargar la malla 3D de Blender sin bloquear por la apertura de SQLite en Web.
    final mesh = await SledMesh.loadBase();
    if (!mounted) return;
    setState(() {
      _sledMesh = mesh;
    });

    // Cargar los props secundarios, Hero Landmarks, bandera, cajas ? y gradas en paralelo.
    try {
      final results = await Future.wait<Object?>([
        SledMesh.loadBiomeProps(),
        SledMesh.loadBiomeHeroes(),
        SledMesh.loadRaceFlag(),
        SledMesh.loadItemBox(),
        SledMesh.loadGrandstand(),
      ]);
      if (!mounted) return;
      setState(() {
        _biomeProps = results[0] as Map<String, SledMesh>;
        _biomeHeroes = results[1] as Map<String, SledMesh>;
        _raceFlagMesh = results[2] as SledMesh?;
        _itemBoxMesh = results[3] as SledMesh?;
        _grandstandMesh = results[4] as SledMesh?;
      });
    } catch (_) {}

    try {
      final pending = await LocalDb.instance.countPendingLaps();
      if (!mounted) return;
      setState(() {
        _pendingCount = pending;
      });
    } catch (_) {
      // Si SQLite falla al iniciar, la pista y los trineos 3D siguen operativos.
    }
  }

  Future<void> _refreshPendingCounter() async {
    final pending = await LocalDb.instance.countPendingLaps();
    if (!mounted) return;
    setState(() {
      _pendingCount = pending;
      _refreshTick += 1;
    });
  }

  void _toggleAirplaneMode() {
    setState(() {
      _syncService.airplaneMode = !_syncService.airplaneMode;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: _syncService.airplaneMode
            ? const Color(0xFFB91C1C)
            : const Color(0xFF047857),
        content: Text(
          _syncService.airplaneMode
              ? 'Modo avión ACTIVADO: las vueltas se guardarán solo en SQLite local.'
              : 'Conectado: ya puedes pulsar "Sincronizar" en el Leaderboard.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final offline = _syncService.airplaneMode;

    return Scaffold(
      backgroundColor: const Color(0xFF020617),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        title: const Row(
          children: [
            Icon(Icons.downhill_skiing, color: Color(0xFF38BDF8)),
            SizedBox(width: 8),
            Text(
              'Carreras de Trineos',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
            ),
          ],
        ),
        actions: [
          // Interruptor visible de Modo Avión para la demo en clase
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: _toggleAirplaneMode,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: offline ? const Color(0xFF7F1D1D) : const Color(0xFF064E3B),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: offline ? const Color(0xFFF87171) : const Color(0xFF34D399),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      offline ? Icons.airplanemode_active : Icons.wifi,
                      size: 16,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      offline ? 'Avión' : 'Online',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Privacidad y URL del servidor',
            icon: const Icon(Icons.verified_user_outlined),
            onPressed: () {
              showSettingsAndComplianceSheet(
                context,
                currentServerUrl: _syncService.baseUrl,
                onServerUrlChanged: (url) {
                  if (url.isNotEmpty) {
                    setState(() => _syncService.baseUrl = url);
                  }
                },
              );
            },
          ),
        ],
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: [
          RaceScreen(
            selectedTrack: _selectedTrack,
            selectedRacer: _selectedRacer,
            onTrackChanged: (t) => setState(() => _selectedTrack = t),
            onRacerChanged: (r) => setState(() => _selectedRacer = r),
            sledMesh: _sledMesh,
            biomeProps: _biomeProps,
            biomeHeroes: _biomeHeroes,
            raceFlagMesh: _raceFlagMesh,
            itemBoxMesh: _itemBoxMesh,
            grandstandMesh: _grandstandMesh,
            airplaneMode: offline,
            onLapSaved: _refreshPendingCounter,
          ),
          LeaderboardScreen(
            selectedTrack: _selectedTrack,
            onTrackChanged: (t) => setState(() => _selectedTrack = t),
            syncService: _syncService,
            refreshTick: _refreshTick,
            onSyncCompleted: _refreshPendingCounter,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: const Color(0xFF0F172A),
        indicatorColor: const Color(0xFF0284C7).withValues(alpha: 0.35),
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) {
          setState(() => _tabIndex = idx);
          if (idx == 1) _refreshPendingCounter();
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.sports_esports_outlined, color: Colors.white70),
            selectedIcon: Icon(Icons.sports_esports, color: Color(0xFF38BDF8)),
            label: 'Carrera 3D',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _pendingCount > 0,
              label: Text('$_pendingCount'),
              child: const Icon(Icons.leaderboard_outlined, color: Colors.white70),
            ),
            selectedIcon: Badge(
              isLabelVisible: _pendingCount > 0,
              label: Text('$_pendingCount'),
              child: const Icon(Icons.leaderboard, color: Color(0xFF38BDF8)),
            ),
            label: 'Leaderboard',
          ),
        ],
      ),
    );
  }
}
