import 'package:material_ui/material_ui.dart';

import '../../theme/neuro_theme.dart';
import '../../theme/neuro_icons.dart';
import 'home_source.dart';
import 'classroom_invite.dart';

String homeDate(DateTime date) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final d = date.toLocal();
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

class HomeBrand extends StatelessWidget {
  const HomeBrand({super.key});
  @override
  Widget build(BuildContext c) {
    final p = NeuroPalette.of(c);
    return Semantics(
      label: 'NeuroClass',
      header: true,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset(
              'assets/brand/logo-${p.dark ? 'dark' : 'light'}.png',
              width: 28,
              height: 28,
              fit: BoxFit.contain,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text.rich(
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                TextSpan(
                  text: 'Neuro',
                  style: Theme.of(c).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w600),
                  children: [
                    TextSpan(
                      text: 'Class',
                      style: TextStyle(color: p.brand),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class HomeBanner extends StatelessWidget {
  const HomeBanner({
    super.key,
    required this.title,
    required this.caption,
    this.kicker,
  });
  final String title, caption;
  final String? kicker;
  @override
  Widget build(BuildContext c) {
    final p = NeuroPalette.of(c);
    final t = Theme.of(c).textTheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: const Alignment(-1, -.35),
            end: const Alignment(1, .35),
            stops: const [0, .55, 1],
            colors: p.gradient,
          ),
        ),
        child: CustomPaint(
          painter: const _BannerArt(),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(22),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0x25000000), Color(0x0a000000)],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (kicker != null) ...[
                  Text(
                    kicker!,
                    style: t.labelMedium?.copyWith(
                      color: Colors.white,
                      letterSpacing: .75,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: t.headlineMedium?.copyWith(color: Colors.white),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  caption,
                  style: t.bodyMedium?.copyWith(color: Colors.white),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BannerArt extends CustomPainter {
  const _BannerArt();
  @override
  void paint(Canvas c, Size size) {
    c.scale(size.width / 400, size.height / 120);
    final p = Paint()..color = const Color(0x12ffffff);
    c.drawPath(
      Path()
        ..moveTo(260, 0)
        ..lineTo(400, 0)
        ..lineTo(400, 120)
        ..lineTo(200, 120)
        ..close(),
      p,
    );
    p.color = const Color(0x0fffffff);
    c.drawPath(
      Path()
        ..moveTo(320, 0)
        ..lineTo(400, 0)
        ..lineTo(400, 120)
        ..lineTo(260, 120)
        ..close(),
      p,
    );
    c.drawCircle(const Offset(372, 22), 34, p);
  }

  @override
  bool shouldRepaint(_BannerArt old) => false;
}

class ClassTile extends StatelessWidget {
  const ClassTile(
    this.room, {
    super.key,
    required this.onTap,
    this.isTeacher = false,
  });
  final NeuroClassroom room;
  final VoidCallback onTap;
  final bool isTeacher;
  @override
  Widget build(BuildContext c) {
    final p = NeuroPalette.of(c);
    final t = Theme.of(c).textTheme;
    return Semantics(
      button: true,
      label: 'Open ${room.name}',
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Ink(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: p.gradient,
                    stops: const [0, .55, 1],
                  ),
                ),
                child: CustomPaint(
                  painter: const _BannerArt(),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          room.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: t.titleLarge?.copyWith(color: Colors.white),
                        ),
                        if (room.subject.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            room.subject,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.bodySmall?.copyWith(color: Colors.white),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    NeuroIcon(NeuroGlyph.book, size: 17, color: p.muted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        room.joined != null
                            ? 'Joined ${homeDate(room.joined!)}'
                            : room.code.isEmpty
                            ? 'Open classroom'
                            : 'Code: ${room.code}',
                        style: t.bodySmall,
                      ),
                    ),
                    NeuroIcon(NeuroGlyph.chevron, size: 17, color: p.muted),
                  ],
                ),
              ),
              if (isTeacher && room.code.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: ClassroomInviteActions(code: room.code),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class HomeEmpty extends StatelessWidget {
  const HomeEmpty({
    super.key,
    required this.title,
    required this.description,
    this.icon = NeuroGlyph.book,
    this.action,
  });
  final String title, description;
  final NeuroGlyph icon;
  final Widget? action;
  @override
  Widget build(BuildContext c) {
    final p = NeuroPalette.of(c);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
        child: Column(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: p.brandSoft,
                shape: BoxShape.circle,
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: NeuroIcon(icon, color: p.brandInk, size: 26),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(c).textTheme.titleMedium,
            ),
            const SizedBox(height: 3),
            Text(
              description,
              style: Theme.of(c).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

class HomeProblem extends StatelessWidget {
  const HomeProblem(this.error, this.retry, {super.key});
  final Object? error;
  final VoidCallback retry;
  @override
  Widget build(BuildContext c) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Unable to load this section',
            style: Theme.of(c).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(safeHomeError(error)),
          TextButton.icon(
            onPressed: retry,
            icon: const Icon(Icons.refresh, size: 17),
            label: const Text('Retry'),
          ),
        ],
      ),
    ),
  );
}

class HomeLoading extends StatelessWidget {
  const HomeLoading({this.label = 'Loading classrooms', super.key});
  final String label;
  @override
  Widget build(BuildContext c) => Semantics(
    liveRegion: true,
    label: label,
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 10),
          Flexible(child: Text(label)),
        ],
      ),
    ),
  );
}

class HomeHeading extends StatelessWidget {
  const HomeHeading(this.title, {super.key, this.description, this.action});
  final String title;
  final String? description;
  final Widget? action;
  @override
  Widget build(BuildContext c) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 4,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: Theme.of(c).textTheme.titleLarge),
          ),
          ?action,
        ],
      ),
      if (description != null)
        Text(description!, style: Theme.of(c).textTheme.bodySmall),
    ],
  );
}
