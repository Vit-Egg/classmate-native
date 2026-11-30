import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/settings.dart';
import '../theme/cm_icon.dart';
import '../theme/cm_theme.dart';
import 'nav.dart';
import 'search.dart';
import 'updater.dart';

/// Rozložení jako .shell na webu: postranní menu 228 px, pod 860 px spodní lišta + panel „Více“.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.location, required this.child});

  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final visible = navItems.where((i) => s.hasFeature(i.feature)).toList();
    final cm = context.cm;

    return DefaultTextStyle(
      style: cm.body,
      child: context.isMobile
          ? Scaffold(
              backgroundColor: cm.c.bg,
              extendBody: true,
              body: SafeArea(bottom: false, child: Column(children: [const UpdateBar(), Expanded(child: child)])),
              bottomNavigationBar: _BottomBar(location: location, visible: visible),
            )
          : Scaffold(
              backgroundColor: cm.c.bg,
              body: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: 228, child: _Sidebar(location: location, visible: visible, settings: s)),
                  Expanded(child: Column(children: [const UpdateBar(), Expanded(child: child)])),
                ],
              ),
            ),
    );
  }
}

/// Obsah stránky s odsazením jako .main (40px clamp(20px, 3.4vw, 64px) 80px; mobil 24 16 100).
class CmPage extends StatelessWidget {
  const CmPage({super.key, required this.children, this.wide = false});

  final List<Widget> children;

  /// .wide – bez omezení šířky (rozvrh)
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final mobile = context.isMobile;
    final side = mobile ? 16.0 : (w * 0.034).clamp(20.0, 64.0);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(side, mobile ? 24 : 40, side, mobile ? 100 : 80),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: wide ? double.infinity : 1640),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- postranní menu

class _Sidebar extends ConsumerWidget {
  const _Sidebar({required this.location, required this.visible, required this.settings});

  final String location;
  final List<NavItem> visible;
  final AppSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cm = context.cm;
    final top = visible.where((i) => i.path != '/nastaveni').toList();
    final bottom = visible.where((i) => i.path == '/nastaveni').toList();

    final groups = <Widget>[];
    for (final g in navGroups) {
      final list = g.paths.map((p) => top.where((i) => i.path == p).firstOrNull).whereType<NavItem>().toList();
      if (list.isEmpty) continue;
      final shut = g.label.isNotEmpty && settings.closedGroups.contains(g.id);
      if (g.label.isNotEmpty) {
        groups.add(const SizedBox(height: 10));
        groups.add(_GroupHeader(label: g.label, shut: shut, onTap: () => ref.read(settingsProvider.notifier).toggleGroup(g.id)));
      }
      // při sbalení zůstane vidět jen stránka, na které právě jsi
      for (final i in list) {
        if (!shut || location.startsWith(i.path)) groups.add(_NavLink(item: i, active: location.startsWith(i.path)));
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(15, 22, 15, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Classmate', style: cm.brand),
              const SizedBox(height: 10),
              Text(settings.classConnected ? 'Třída' : 'Bez třídy', style: TextStyle(fontSize: 12, color: cm.c.muted, letterSpacing: -0.12)),
            ]),
          ),
          const SizedBox(height: 18),
          _SearchButton(),
          const SizedBox(height: 18),
          Expanded(
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: ListView(padding: EdgeInsets.zero, children: groups),
            ),
          ),
          const SizedBox(height: 10),
          for (final i in bottom) _NavLink(item: i, active: location.startsWith(i.path)),
        ],
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.label, required this.shut, required this.onTap});
  final String label;
  final bool shut;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return _Hover(
      onTap: onTap,
      radius: 10,
      builder: (hover) => SizedBox(
        height: 26,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            Text(label.toUpperCase(),
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.06 * 11.5, color: (hover ? cm.c.text : cm.c.muted).withValues(alpha: hover ? 1 : 0.85))),
            const Spacer(),
            AnimatedRotation(
              turns: shut ? -0.25 : 0,
              duration: const Duration(milliseconds: 180),
              child: CmIcon(CmIcons.chevron, size: 13, color: hover ? cm.c.text : cm.c.muted),
            ),
          ]),
        ),
      ),
    );
  }
}

/// .nav a – výška 39, zaoblení 14, aktivní: accent-soft pozadí a accent text.
class _NavLink extends StatelessWidget {
  const _NavLink({required this.item, required this.active});
  final NavItem item;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: _Hover(
        onTap: () => context.go(item.path),
        radius: 14,
        background: (hover) => active ? cm.c.accentSoft : (hover ? cm.c.surface2 : null),
        builder: (hover) {
          final color = active ? cm.c.accent : (hover ? cm.c.text : cm.c.muted);
          return SizedBox(
            height: 39,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [
                // ikona se při najetí pootočí (translateX(2px) rotate(-8deg))
                AnimatedSlide(
                  offset: hover && !active ? const Offset(2 / 18, 0) : Offset.zero,
                  duration: const Duration(milliseconds: 200),
                  child: AnimatedRotation(
                    turns: hover && !active ? -8 / 360 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: CmIcon(item.icon, color: color),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, color: color, fontWeight: active ? FontWeight.w600 : FontWeight.w400)),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }
}

class _SearchButton extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return _Hover(
      onTap: () => openSearch(context),
      radius: 12,
      border: (hover) => hover ? cm.c.borderStrong : cm.c.border,
      background: (_) => cm.c.surface,
      builder: (hover) {
        final color = hover ? cm.c.text : cm.c.muted;
        return SizedBox(
          height: 34,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              CmIcon(CmIcons.search, size: 15, color: color),
              const SizedBox(width: 8),
              Text('Hledat', style: TextStyle(fontSize: 14, color: color)),
              const Spacer(),
              _Kbd('Ctrl K'),
            ]),
          ),
        );
      },
    );
  }
}

class _Kbd extends StatelessWidget {
  const _Kbd(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: cm.c.surface2,
        borderRadius: BorderRadius.circular(6),
        border: Border(
          top: BorderSide(color: cm.c.borderStrong),
          left: BorderSide(color: cm.c.borderStrong),
          right: BorderSide(color: cm.c.borderStrong),
          bottom: BorderSide(color: cm.c.borderStrong, width: 2),
        ),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: cm.c.text, fontFamily: 'monospace')),
    );
  }
}

// ---------------------------------------------------------------- telefon

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.location, required this.visible});
  final String location;
  final List<NavItem> visible;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final primary = visible.where((i) => primaryPaths.contains(i.path)).toList();
    final moreActive = visible.any((i) => !primaryPaths.contains(i.path) && location.startsWith(i.path));
    final pad = MediaQuery.paddingOf(context).bottom;

    // background: color-mix(bg 92 %), backdrop-filter: blur(14px), border-top
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          decoration: BoxDecoration(
            color: cm.c.bg.withValues(alpha: 0.92),
            border: Border(top: BorderSide(color: cm.c.border)),
          ),
          padding: EdgeInsets.fromLTRB(8, 6, 8, 6 + pad),
          child: Row(children: [
            for (final i in primary)
              Expanded(child: _TabButton(icon: i.icon, label: i.label, active: location.startsWith(i.path), onTap: () => context.go(i.path))),
            Expanded(
              child: _TabButton(icon: CmIcons.dots, label: 'Více', active: moreActive, onTap: () => _showMore(context, location, visible)),
            ),
          ]),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({required this.icon, required this.label, required this.active, required this.onTap});
  final String icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final color = active ? cm.c.accent : cm.c.muted;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 54,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(color: active ? cm.c.accentSoft : null, borderRadius: BorderRadius.circular(12)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          CmIcon(icon, color: color),
          const SizedBox(height: 3),
          Text(label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.5, height: 1.1, color: color, fontWeight: active ? FontWeight.w600 : FontWeight.w400)),
        ]),
      ),
    );
  }
}

/// Panel „Více“ (.more-sheet): mřížka 3 sloupců, nejdřív kategorie, po klepnutí jejich stránky.
void _showMore(BuildContext context, String location, List<NavItem> visible) {
  showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Zavřít',
    barrierColor: Colors.black.withValues(alpha: 0.25),
    transitionDuration: const Duration(milliseconds: 140),
    pageBuilder: (ctx, _, _) => _MoreSheet(location: location, visible: visible, parent: context),
    transitionBuilder: (ctx, a, _, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(a), alignment: Alignment.bottomCenter, child: child),
    ),
  );
}

class _MoreSheet extends StatefulWidget {
  const _MoreSheet({required this.location, required this.visible, required this.parent});
  final String location;
  final List<NavItem> visible;
  final BuildContext parent;

  @override
  State<_MoreSheet> createState() => _MoreSheetState();
}

class _MoreSheetState extends State<_MoreSheet> {
  NavGroup? view;

  List<NavItem> itemsOf(NavGroup g) => g.paths.map((p) => widget.visible.where((i) => i.path == p).firstOrNull).whereType<NavItem>().toList();

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final pad = MediaQuery.paddingOf(context).bottom;
    final width = MediaQuery.sizeOf(context).width;
    final cols = width < 380 ? 2 : 3;

    final tiles = <Widget>[];
    if (view == null) {
      for (final g in moreGroups) {
        final list = itemsOf(g);
        if (list.isEmpty) continue;
        tiles.add(_MoreTile(icon: g.icon, label: g.label, active: list.any((i) => widget.location.startsWith(i.path)), onTap: () => setState(() => view = g)));
      }
    } else {
      for (final i in itemsOf(view!)) {
        tiles.add(_MoreTile(
          icon: i.icon,
          label: i.label,
          active: widget.location.startsWith(i.path),
          onTap: () {
            Navigator.of(context).pop();
            widget.parent.go(i.path);
          },
        ));
      }
    }

    return DefaultTextStyle(
      style: cm.body,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(10, 0, 10, 72 + pad),
          child: Material(
            color: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cm.c.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: cm.c.borderStrong),
                boxShadow: const [BoxShadow(color: Color(0x66000000), offset: Offset(0, 20), blurRadius: 50)],
              ),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (view == null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: GestureDetector(
                      onTap: () {
                        Navigator.of(context).pop();
                        openSearch(widget.parent);
                      },
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(color: cm.c.surface2, borderRadius: BorderRadius.circular(14), border: Border.all(color: cm.c.border)),
                        child: Row(children: [
                          CmIcon(CmIcons.search, size: 16, color: cm.c.muted),
                          const SizedBox(width: 10),
                          Text('Hledat', style: TextStyle(fontSize: 15, color: cm.c.muted)),
                        ]),
                      ),
                    ),
                  ),
                if (view != null)
                  GestureDetector(
                    onTap: () => setState(() => view = null),
                    child: SizedBox(
                      height: 44,
                      child: Row(children: [
                        const SizedBox(width: 6),
                        RotatedBox(quarterTurns: 1, child: CmIcon(CmIcons.chevron, size: 16, color: cm.c.muted)),
                        const SizedBox(width: 6),
                        Text(view!.label, style: TextStyle(fontSize: 14, color: cm.c.muted)),
                      ]),
                    ),
                  ),
                GridView.count(
                  crossAxisCount: cols,
                  shrinkWrap: true,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  mainAxisExtent: 78,
                  physics: const NeverScrollableScrollPhysics(),
                  children: tiles,
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _MoreTile extends StatelessWidget {
  const _MoreTile({required this.icon, required this.label, required this.active, required this.onTap});
  final String icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cm = context.cm;
    final color = active ? cm.c.accent : cm.c.text;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: active ? cm.c.accentSoft : cm.c.surface2, borderRadius: BorderRadius.circular(16)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          CmIcon(icon, size: 22, color: color),
          const SizedBox(height: 7),
          Text(label, textAlign: TextAlign.center, maxLines: 2, style: TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w600, color: color)),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- pomocné

/// Prvek s :hover jako na webu (myš na Windows), na dotyku bez hoveru.
class _Hover extends StatefulWidget {
  const _Hover({required this.builder, required this.onTap, this.radius = 0, this.background, this.border});
  final Widget Function(bool hover) builder;
  final VoidCallback onTap;
  final double radius;
  final Color? Function(bool hover)? background;
  final Color? Function(bool hover)? border;

  @override
  State<_Hover> createState() => _HoverState();
}

class _HoverState extends State<_Hover> {
  bool hover = false;

  @override
  Widget build(BuildContext context) {
    final border = widget.border?.call(hover);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            color: widget.background?.call(hover),
            borderRadius: BorderRadius.circular(widget.radius),
            border: border == null ? null : Border.all(color: border),
          ),
          child: widget.builder(hover),
        ),
      ),
    );
  }
}
