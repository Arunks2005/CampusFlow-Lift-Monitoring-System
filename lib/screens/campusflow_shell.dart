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
  late final Stream<List<LiftStatus>> _liftsStream;
  late final Stream<List<FloorQueue>> _queuesStream;
  int _selectedTab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _repository = LiftRepository(Supabase.instance.client);
    _camera = CameraMonitorService(_repository);
    _liftsStream = _repository.watchLifts();
    _queuesStream = _repository.watchQueues();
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

  @override
  Widget build(BuildContext context) {
    final pages = [
      _OverviewPage(lifts: _liftsStream, camera: _camera),
      _LiftsPage(lifts: _liftsStream, repository: _repository),
      _QueuesPage(queues: _queuesStream, repository: _repository),
      _CabinPage(lifts: _liftsStream, camera: _camera),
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
          Padding(
            padding: const EdgeInsets.only(right: 18),
            child: Icon(
              Icons.circle,
              size: 10,
              color: _camera.isRunning
                  ? const Color(0xFF159675)
                  : Colors.orange,
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) {
            final slide = Tween<Offset>(
              begin: const Offset(0.025, 0),
              end: Offset.zero,
            ).animate(animation);
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(position: slide, child: child),
            );
          },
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
            label: 'Lifts',
          ),
          NavigationDestination(
            icon: Icon(Icons.groups_outlined),
            label: 'Queues',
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
  const _OverviewPage({required this.lifts, required this.camera});
  final Stream<List<LiftStatus>> lifts;
  final CameraMonitorService camera;

  @override
  Widget build(BuildContext context) => _PageFrame(
    children: [
      _SectionHeading(
        title: 'Lift activity',
        subtitle: 'Live view from the Central Block',
      ),
      const SizedBox(height: 14),
      CameraPanel(camera: camera, compact: true),
      const SizedBox(height: 22),
      StreamBuilder<List<LiftStatus>>(
        stream: lifts,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _ErrorCard(message: snapshot.error.toString());
          }
          if (!snapshot.hasData) {
            return const _LoadingCard();
          }
          final data = snapshot.data!;
          final totalPeople = data.fold<int>(
            0,
            (sum, lift) => sum + lift.insideCount,
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _MetricCard(
                      label: 'Lifts monitored',
                      value: '${data.length}',
                      icon: Icons.elevator_outlined,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _MetricCard(
                      label: 'People inside',
                      value: '$totalPeople',
                      icon: Icons.people_alt_outlined,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              _SectionHeading(
                title: 'Lift status',
                subtitle: 'Latest stored values',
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

class _LiftsPage extends StatelessWidget {
  const _LiftsPage({required this.lifts, required this.repository});
  final Stream<List<LiftStatus>> lifts;
  final LiftRepository repository;

  @override
  Widget build(BuildContext context) => _PageFrame(
    children: [
      const _SectionHeading(
        title: 'All lifts',
        subtitle: 'Floor, movement and cabin count',
      ),
      const SizedBox(height: 12),
      StreamBuilder<List<LiftStatus>>(
        stream: lifts,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _ErrorCard(message: snapshot.error.toString());
          }
          if (!snapshot.hasData) {
            return const _LoadingCard();
          }
          return Column(
            children: [
              for (final lift in snapshot.data!) ...[
                LiftStatusCard(lift: lift),
                if (lift.id != 'lift_1')
                  _DemoControls(lift: lift, repository: repository),
              ],
            ],
          );
        },
      ),
      const _InfoNote(
        text: 'Lift 1 is camera-driven. Lifts 2–6 are demo controls until their data source is connected.',
      ),
    ],
  );
}

class _QueuesPage extends StatelessWidget {
  const _QueuesPage({required this.queues, required this.repository});
  final Stream<List<FloorQueue>> queues;
  final LiftRepository repository;

  @override
  Widget build(BuildContext context) => _PageFrame(
    children: [
      const _SectionHeading(
        title: 'Floor queues',
        subtitle: 'Separate Up and Down waiting counts',
      ),
      const SizedBox(height: 12),
      StreamBuilder<List<FloorQueue>>(
        stream: queues,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _ErrorCard(message: snapshot.error.toString());
          }
          if (!snapshot.hasData) {
            return const _LoadingCard();
          }
          return Column(
            children: [
              for (final queue in snapshot.data!)
                _QueueCard(queue: queue, repository: repository),
            ],
          );
        },
      ),
      const _InfoNote(
        text: 'Queue values are currently manual demo values. Camera-based queue counting can be added as a separate module.',
      ),
    ],
  );
}

class _CabinPage extends StatelessWidget {
  const _CabinPage({required this.lifts, required this.camera});
  final Stream<List<LiftStatus>> lifts;
  final CameraMonitorService camera;

  @override
  Widget build(BuildContext context) => _PageFrame(
    children: [
      const _SectionHeading(
        title: 'Cabin people count',
        subtitle: 'Estimate people visible inside Lift 1',
      ),
      const SizedBox(height: 14),
      CameraPanel(camera: camera),
      const SizedBox(height: 12),
      StreamBuilder<List<LiftStatus>>(
        stream: lifts,
        builder: (context, snapshot) {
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
                        const Text('people currently detected in Lift 1'),
                      ],
                    ),
                  ),
                  const Icon(Icons.circle, size: 9, color: Color(0xFF159675)),
                  const SizedBox(width: 5),
                  const Text(
                    'Live',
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
        text: 'Use the camera-switch button to choose the front or rear lens. The selected camera provides both the people estimate and floor-label OCR; point it into the cabin and keep the floor marker readable. People fully hidden behind others can be missed. Video stays on this device.',
      ),
    ],
  );
}

class CameraPanel extends StatelessWidget {
  const CameraPanel({required this.camera, this.compact = false, super.key});
  final CameraMonitorService camera;
  final bool compact;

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
              height: compact ? 190 : 255,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    switchInCurve: Curves.easeOut,
                    child:
                        camera.isAvailable &&
                            preview != null &&
                            preview.value.isInitialized
                        ? CameraPreview(
                            preview,
                            key: ValueKey(preview.description.name),
                          )
                        : Container(
                            key: const ValueKey('camera-placeholder'),
                            color: const Color(0xFFE3F1EC),
                            child: Center(
                              child: Icon(
                                Icons.photo_camera_outlined,
                                size: 46,
                                color: Colors.teal.shade700,
                              ),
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
                  if (camera.isAvailable)
                    Positioned(
                      left: 12,
                      bottom: 12,
                      child: _Pill(
                        icon:
                            camera.controller?.description.lensDirection ==
                                CameraLensDirection.front
                            ? Icons.camera_front_outlined
                            : Icons.camera_rear_outlined,
                        label: camera.activeCameraLabel.toUpperCase(),
                      ),
                    ),
                  if (camera.isRunning && camera.canSwitchCamera)
                    Positioned(
                      right: 12,
                      top: 10,
                      child: IconButton.filledTonal(
                        onPressed: camera.isStarting
                            ? null
                            : () => unawaited(camera.switchCamera()),
                        icon: const Icon(Icons.cameraswitch_outlined),
                        tooltip: 'Switch front/rear camera',
                      ),
                    ),
                  if (!camera.isRunning && !camera.isStarting)
                    Positioned(
                      right: 12,
                      top: 10,
                      child: IconButton.filledTonal(
                        onPressed: () => unawaited(camera.start()),
                        icon: const Icon(Icons.refresh),
                        tooltip: 'Start or retry camera',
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
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SizeTransition(
                        sizeFactor: animation,
                        alignment: Alignment.topCenter,
                        child: child,
                      ),
                    ),
                    child: Text(
                      'People visible: ${camera.peopleCount}   •   Floor: ${camera.detectedFloor == null ? 'waiting for marker' : floorLabel(camera.detectedFloor!)}',
                      key: ValueKey(
                        '${camera.peopleCount}-${camera.detectedFloor}',
                      ),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  if (camera.errorMessage != null) ...[
                    const SizedBox(height: 7),
                    Text(
                      camera.errorMessage!,
                      style: const TextStyle(
                        color: Color(0xFFB3261E),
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
                      'CAMERA DEMO',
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

class _DemoControls extends StatelessWidget {
  const _DemoControls({required this.lift, required this.repository});
  final LiftStatus lift;
  final LiftRepository repository;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(7, 0, 7, 14),
    child: Wrap(
      spacing: 7,
      runSpacing: 6,
      children: [
        for (final floor in [-1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10])
          if (floor != lift.currentFloor)
            ActionChip(
              label: Text(
                floor == -1
                    ? 'B'
                    : floor == 0
                    ? 'G'
                    : '$floor',
              ),
              onPressed: () => _run(
                context,
                () => repository.setDemoLift(
                  id: lift.id,
                  floor: floor,
                  direction: floor > lift.currentFloor
                      ? LiftDirection.up
                      : LiftDirection.down,
                ),
              ),
            ),
        ActionChip(
          avatar: const Icon(Icons.stop_circle_outlined, size: 17),
          label: const Text('Set idle'),
          onPressed: () => _run(
            context,
            () => repository.setDemoLift(
              id: lift.id,
              direction: LiftDirection.idle,
            ),
          ),
        ),
      ],
    ),
  );
}

class _QueueCard extends StatelessWidget {
  const _QueueCard({required this.queue, required this.repository});
  final FloorQueue queue;
  final LiftRepository repository;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 9),
    child: Padding(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  floorLabel(queue.floor),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
              Text(
                '${queue.total} waiting',
                style: const TextStyle(
                  color: Color(0xFF52736D),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _QueueCount(
                  label: 'Going up',
                  count: queue.upCount,
                  onChange: (n) => _run(
                    context,
                    () => repository.changeQueue(
                      floor: queue.floor,
                      direction: 'up',
                      difference: n,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _QueueCount(
                  label: 'Going down',
                  count: queue.downCount,
                  onChange: (n) => _run(
                    context,
                    () => repository.changeQueue(
                      floor: queue.floor,
                      direction: 'down',
                      difference: n,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _QueueCount extends StatelessWidget {
  const _QueueCount({
    required this.label,
    required this.count,
    required this.onChange,
  });
  final String label;
  final int count;
  final ValueChanged<int> onChange;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
    decoration: BoxDecoration(
      color: const Color(0xFFF3F8F6),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 11)),
              Text(
                '$count',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: () => onChange(-1),
          icon: const Icon(Icons.remove_circle_outline),
          visualDensity: VisualDensity.compact,
        ),
        IconButton(
          onPressed: () => onChange(1),
          icon: const Icon(Icons.add_circle_outline),
          visualDensity: VisualDensity.compact,
        ),
      ],
    ),
  );
}

Future<void> _run(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not save: $error')));
    }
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
  const _ErrorCard({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Text(
        'Could not load Supabase data: $message',
        style: const TextStyle(color: Color(0xFFB3261E)),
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
