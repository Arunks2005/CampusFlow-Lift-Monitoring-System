import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/lift_models.dart';
import '../services/camera_monitor_service.dart';
import '../services/lift_repository.dart';

class CampusFlowShell extends StatefulWidget {
  const CampusFlowShell({super.key});

  @override
  State<CampusFlowShell> createState() => _CampusFlowShellState();
}

class _CampusFlowShellState extends State<CampusFlowShell>
    with WidgetsBindingObserver {
  late final LiftRepository _repository;
  late final CameraMonitorService _camera;
  late Stream<List<LiftStatus>> _liftsStream;
  int _selectedTab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _repository = LiftRepository(Supabase.instance.client);
    _camera = CameraMonitorService(_repository);
    _liftsStream = _repository.watchLifts();
    unawaited(_camera.start());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_camera.start());
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_camera.stop());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _camera.dispose();
    super.dispose();
  }

  void _refreshLiftData() {
    setState(() => _liftsStream = _repository.watchLifts());
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _OverviewPage(
        lifts: _liftsStream,
        camera: _camera,
        onRetry: _refreshLiftData,
      ),
      _FloorTrackingPage(
        lifts: _liftsStream,
        camera: _camera,
        onRetry: _refreshLiftData,
      ),
      _CabinPage(
        lifts: _liftsStream,
        camera: _camera,
        onRetry: _refreshLiftData,
      ),
    ];
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: const Color(0xFFD8F3EC),
                borderRadius: BorderRadius.circular(13),
              ),
              child: const Icon(
                Icons.elevator_outlined,
                color: Color(0xFF087E78),
              ),
            ),
            const SizedBox(width: 11),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CampusFlow',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  'CHRIST University · Central Block',
                  style: TextStyle(fontSize: 11, color: Color(0xFF607D79)),
                ),
              ],
            ),
          ],
        ),
        actions: [
          AnimatedBuilder(
            animation: _camera,
            builder: (context, _) => Padding(
              padding: const EdgeInsets.only(right: 18),
              child: Icon(
                Icons.circle,
                size: 10,
                color: _camera.isRunning
                    ? const Color(0xFF159675)
                    : Colors.orange,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) =>
              FadeTransition(opacity: animation, child: child),
          child: KeyedSubtree(
            key: ValueKey(_selectedTab),
            child: pages[_selectedTab],
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedTab,
        onDestinationSelected: (index) => setState(() => _selectedTab = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.space_dashboard_outlined),
            label: 'Overview',
          ),
          NavigationDestination(
            icon: Icon(Icons.elevator_outlined),
            label: 'Floor tracking',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_alt_outlined),
            label: 'Cabin count',
          ),
        ],
      ),
    );
  }
}

class _OverviewPage extends StatelessWidget {
  const _OverviewPage({
    required this.lifts,
    required this.camera,
    required this.onRetry,
  });
  final Stream<List<LiftStatus>> lifts;
  final CameraMonitorService camera;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => _PageFrame(
    children: [
      _SectionHeading(
        title: 'Lift activity',
        subtitle: 'Current lift floor, direction and cabin occupancy',
      ),
      const SizedBox(height: 14),
      CameraPanel(camera: camera, compact: true),
      const SizedBox(height: 22),
      StreamBuilder<List<LiftStatus>>(
        stream: lifts,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _ErrorCard(onRetry: onRetry);
          }
          if (!snapshot.hasData) {
            return const _LoadingCard();
          }
          final data = snapshot.data!;
          final cameraLift = data
              .where((lift) => lift.id == 'lift_1')
              .firstOrNull;
          final totalPeople = cameraLift?.insideCount ?? camera.peopleCount;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _MetricCard(
                      label: 'Lifts listed',
                      value: '${data.length}',
                      icon: Icons.elevator_outlined,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _MetricCard(
                      label: 'People in Lift 1',
                      value: '$totalPeople',
                      icon: Icons.people_alt_outlined,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              _SectionHeading(
                title: 'Lift status',
                subtitle: 'Latest reported status for active lifts; old readings are marked stale',
              ),
              const SizedBox(height: 10),
              for (final lift in data) LiftStatusCard(lift: lift),
            ],
          );
        },
      ),
    ],
  );
}

class _FloorTrackingPage extends StatelessWidget {
  const _FloorTrackingPage({
    required this.lifts,
    required this.camera,
    required this.onRetry,
  });
  final Stream<List<LiftStatus>> lifts;
  final CameraMonitorService camera;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => _PageFrame(
    children: [
      const _SectionHeading(
        title: 'Lift floor tracking',
        subtitle: 'Point the camera at the floor number',
      ),
      const SizedBox(height: 14),
      CameraPanel(
        camera: camera,
        previewHeight: (MediaQuery.sizeOf(context).height * 0.48)
            .clamp(250.0, 480.0)
            .toDouble(),
      ),
      const SizedBox(height: 12),
      StreamBuilder<List<LiftStatus>>(
        stream: lifts,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _ErrorCard(onRetry: onRetry);
          }
          if (!snapshot.hasData) {
            return const _LoadingCard();
          }
          final lift = snapshot.data!
              .where((item) => item.id == 'lift_1')
              .firstOrNull;
          if (lift == null) {
            return const _InfoNote(text: 'Lift 1 is not in the database yet.');
          }
          return LiftStatusCard(lift: lift);
        },
      ),
      const _InfoNote(
        text: 'Hold one clear floor number steady. Use -1 for Basement, 0 for Ground, and 1 to 10 for upper floors.',
      ),
    ],
  );
}

class _CabinPage extends StatelessWidget {
  const _CabinPage({
    required this.lifts,
    required this.camera,
    required this.onRetry,
  });
  final Stream<List<LiftStatus>> lifts;
  final CameraMonitorService camera;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => _PageFrame(
    children: [
      const _SectionHeading(
        title: 'Cabin people count',
        subtitle: 'People visible inside Lift 1',
      ),
      const SizedBox(height: 14),
      CameraPanel(
        camera: camera,
        previewHeight: (MediaQuery.sizeOf(context).height * 0.48)
            .clamp(250.0, 480.0)
            .toDouble(),
      ),
      const SizedBox(height: 12),
      StreamBuilder<List<LiftStatus>>(
        stream: lifts,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _ErrorCard(onRetry: onRetry);
          }
          if (!snapshot.hasData) {
            return const _LoadingCard();
          }
          final lift = snapshot.data!
              .where((item) => item.id == 'lift_1')
              .firstOrNull;
          if (lift == null) {
            return const _InfoNote(text: 'Lift 1 is not in the database yet.');
          }
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  const Icon(
                    Icons.groups_2_outlined,
                    color: Color(0xFF087E78),
                    size: 30,
                  ),
                  const SizedBox(width: 15),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${lift.insideCount}',
                          style: Theme.of(context).textTheme.headlineMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const Text('people inside Lift 1'),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.circle,
                    size: 9,
                    color: lift.isStale
                        ? Colors.orange
                        : const Color(0xFF159675),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    lift.isStale ? 'Last known' : 'Live',
                    style: TextStyle(
                      color: Color(0xFF087E78),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
      const _InfoNote(
        text: 'Keep the cabin in view. Video stays on this device.',
      ),
    ],
  );
}

class CameraPanel extends StatelessWidget {
  const CameraPanel({
    required this.camera,
    this.compact = false,
    this.previewHeight,
    super.key,
  });
  final CameraMonitorService camera;
  final bool compact;
  final double? previewHeight;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: camera,
    builder: (context, _) {
      final preview = camera.controller;
      return Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: previewHeight ?? (compact ? 240 : 360),
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (camera.isAvailable &&
                      preview != null &&
                      preview.value.isInitialized)
                    Center(child: CameraPreview(preview))
                  else
                    Container(
                      color: const Color(0xFFE3F1EC),
                      child: Center(
                        child: Icon(
                          Icons.photo_camera_outlined,
                          size: 46,
                          color: Colors.teal.shade700,
                        ),
                      ),
                    ),
                  Positioned(
                    left: 12,
                    top: 12,
                    child: _Pill(
                      icon: camera.isRunning
                          ? Icons.fiber_manual_record
                          : Icons.pause_circle_outline,
                      label: camera.isRunning ? 'CAMERA LIVE' : 'CAMERA OFF',
                    ),
                  ),
                  if ((!camera.isRunning && !camera.isStarting) ||
                      camera.canSwitchCamera)
                    Positioned(
                      right: 12,
                      top: 10,
                      child: Row(
                        children: [
                          if (!camera.isRunning && !camera.isStarting)
                            IconButton.filledTonal(
                              onPressed: () => unawaited(camera.start()),
                              icon: const Icon(Icons.refresh),
                              tooltip: 'Start or retry camera',
                            ),
                          if (camera.canSwitchCamera && camera.isRunning)
                            IconButton.filledTonal(
                              onPressed: camera.isStarting
                                  ? null
                                  : () => unawaited(camera.switchCamera()),
                              icon: const Icon(Icons.flip_camera_android),
                              tooltip: 'Switch front/rear camera',
                            ),
                        ],
                      ),
                    ),
                  if (camera.isStarting)
                    const Center(child: CircularProgressIndicator()),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 13, 16, 15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          camera.statusMessage,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (camera.isRunning)
                        TextButton.icon(
                          onPressed: () => unawaited(camera.stop()),
                          icon: const Icon(Icons.pause, size: 18),
                          label: const Text('Pause'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'People inside: ${camera.peopleCount}   •   Floor: ${camera.detectedFloor == null ? 'waiting for marker' : floorLabel(camera.detectedFloor!)}   •   Direction: ${camera.detectedFloor == null ? 'unknown' : camera.direction.label}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                  if (!compact) ...[
                    const SizedBox(height: 5),
                    Text(
                      '${camera.cameraLensLabel} · Last number: ${camera.detectedText}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ],
                  for (final message in [
                    camera.errorMessage,
                    camera.peopleCountWarning,
                    camera.floorReadingWarning,
                  ].whereType<String>()) ...[
                    const SizedBox(height: 7),
                    Text(
                      message,
                      style: TextStyle(
                        color: message == camera.errorMessage
                            ? const Color(0xFFB3261E)
                            : const Color(0xFF8A5A00),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

class LiftStatusCard extends StatelessWidget {
  const LiftStatusCard({required this.lift, super.key});
  final LiftStatus lift;

  @override
  Widget build(BuildContext context) {
    final directionIcon = switch (lift.direction) {
      LiftDirection.up => Icons.arrow_upward_rounded,
      LiftDirection.down => Icons.arrow_downward_rounded,
      LiftDirection.idle => Icons.remove_rounded,
    };
    final isCamera = lift.source == 'demo' && lift.id == 'lift_1';
    return Card(
      margin: const EdgeInsets.only(bottom: 9),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: const Color(0xFFE5F4F0),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.elevator_outlined,
                color: Color(0xFF087E78),
              ),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    lift.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${floorLabel(lift.currentFloor)} · ${lift.direction.label}',
                    style: const TextStyle(
                      color: Color(0xFF52736D),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${lift.insideCount} people inside · updated ${_relativeTime(lift.updatedAt)}${lift.isStale ? ' · stale' : ''}',
                    style: TextStyle(
                      fontSize: 12,
                      color: lift.isStale
                          ? Colors.deepOrange
                          : const Color(0xFF69827D),
                    ),
                  ),
                  if (isCamera)
                    const Text(
                      'CABIN CAMERA',
                      style: TextStyle(
                        color: Color(0xFF087E78),
                        fontSize: 10,
                        letterSpacing: 0.8,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                ],
              ),
            ),
            Icon(directionIcon, color: const Color(0xFF087E78)),
          ],
        ),
      ),
    );
  }
}

class _PageFrame extends StatelessWidget {
  const _PageFrame({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
    children: children,
  );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.subtitle});
  final String title;
  final String subtitle;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: Theme.of(context).textTheme.titleLarge
            ?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 3),
      Text(
        subtitle,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ],
  );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
  });
  final String label;
  final String value;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(15),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xFF087E78)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(label, style: const TextStyle(fontSize: 11)),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.label});
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.64),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: const Color(0xFF5EE0B4), size: 12),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: .7,
          ),
        ),
      ],
    ),
  );
}

class _InfoNote extends StatelessWidget {
  const _InfoNote({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFE7F3EF),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 12,
        height: 1.4,
        color: Color(0xFF375F58),
      ),
    ),
  );
}

class _LoadingCard extends StatelessWidget {
  const _LoadingCard();
  @override
  Widget build(BuildContext context) => const Card(
    child: Padding(
      padding: EdgeInsets.all(24),
      child: Center(child: CircularProgressIndicator()),
    ),
  );
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.onRetry});
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          const Icon(Icons.cloud_off_outlined, color: Color(0xFFB3261E)),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'Live lift data is unavailable. Check your connection.',
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}

String _relativeTime(DateTime timestamp) {
  final seconds = DateTime.now().difference(timestamp).inSeconds;
  if (seconds < 60) return '$seconds sec ago';
  if (seconds < 3600) return '${seconds ~/ 60} min ago';
  final hours = seconds ~/ 3600;
  return '$hours hr ago';
}
