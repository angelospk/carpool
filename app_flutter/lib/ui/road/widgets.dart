import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'latin.dart';
import 'lucide.dart';
import 'tokens.dart';

/// A Lucide icon, as the prototype draws it.
class RoadIcon extends StatelessWidget {
  const RoadIcon(this.name, {super.key, this.size = 22, this.color, this.label});

  final String name;
  final double size;
  final Color? color;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = color ?? IconTheme.of(context).color ?? Road.of(context).ink;
    final svg = SvgPicture.string(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" '
      'stroke="#000" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
      '${lucide[name] ?? ''}</svg>',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(c, BlendMode.srcIn),
    );
    return label == null
        ? ExcludeSemantics(child: svg)
        : Semantics(label: label, image: true, child: svg);
  }
}

/// The blue road sign. It only ever holds a place, and what concerns the road:
/// distance, time, how many rides.
class RoadSign extends StatelessWidget {
  const RoadSign({
    super.key,
    required this.place,
    this.right,
    this.rightSub,
    this.onTap,
    this.flat = false,
    this.leading,
    this.square = false,
  });

  final String place;
  final String? right;
  final String? rightSub;
  final VoidCallback? onTap;

  /// No white rim: a sign inside a card or a screen.
  final bool flat;
  final Widget? leading;

  /// Stacked inside one frame, so no corners of its own.
  final bool square;

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final radius = BorderRadius.circular(square ? 0 : 12);
    return Material(
      color: r.blue,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: flat || square
            ? BorderSide.none
            : const BorderSide(color: Colors.white, width: 3),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 12)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      place,
                      style: const TextStyle(
                        fontFamily: Road.condensed,
                        fontWeight: FontWeight.w700,
                        fontSize: 27,
                        height: 1.05,
                        color: Road.yellow,
                      ),
                    ),
                    ExcludeSemantics(
                      child: Text(
                        latin(place),
                        style: const TextStyle(
                          fontFamily: Road.condensed,
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                          height: 1.1,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (right != null) ...[
                const SizedBox(width: 12),
                // Never more than this: the place name is what must be read.
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 120),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      right!,
                      style: const TextStyle(
                        fontFamily: Road.condensed,
                        fontWeight: FontWeight.w700,
                        fontSize: 23,
                        height: 1.1,
                        color: Colors.white,
                      ),
                    ),
                    if (rightSub != null)
                      Text(
                        rightSub!,
                        style: const TextStyle(
                          fontFamily: Road.condensed,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: Colors.white,
                        ),
                      ),
                  ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// One line: icon, title, a second line, something on the right.
class RoadRow extends StatelessWidget {
  const RoadRow({
    super.key,
    this.icon,
    required this.title,
    this.sub,
    this.trailing,
    this.onTap,
    this.divider = true,
    this.chevron,
  });

  final String? icon;
  final String title;
  final String? sub;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool divider;

  /// Defaults to showing when there is something to tap and no [trailing].
  final bool? chevron;

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final row = Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: divider
          ? BoxDecoration(border: Border(bottom: BorderSide(color: r.line)))
          : null,
      child: Row(
        children: [
          if (icon != null) ...[
            RoadIcon(icon!, color: r.text2),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 17, height: 1.3)),
                if (sub != null)
                  Text(sub!,
                      style: TextStyle(
                          color: r.text2, fontSize: 15, height: 1.25)),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          if (chevron ?? (onTap != null && trailing == null)) ...[
            const SizedBox(width: 8),
            RoadIcon('ChevronRight', size: 20, color: r.text2),
          ],
        ],
      ),
    );
    if (onTap == null) return row;
    return Semantics(button: true, child: InkWell(onTap: onTap, child: row));
  }
}

enum RoadButtonKind { primary, quiet, white, danger }

/// One filled button per screen, at the bottom, under the thumb.
class RoadButton extends StatelessWidget {
  const RoadButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.kind = RoadButtonKind.primary,
    this.icon,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final RoadButtonKind kind;
  final String? icon;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final (bg, fg) = switch (kind) {
      RoadButtonKind.primary => (r.blue, Colors.white),
      RoadButtonKind.quiet => (r.fill, r.ink),
      RoadButtonKind.white => (Colors.white, const Color(0xFF0B4FB3)),
      RoadButtonKind.danger => (r.fill, r.bad),
    };
    final big = kind == RoadButtonKind.primary || kind == RoadButtonKind.white;
    return FilledButton(
      onPressed: busy ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: fg,
        disabledBackgroundColor: r.fill2,
        disabledForegroundColor: r.text2,
        minimumSize: Size(64, big ? 58 : 52),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: TextStyle(
          fontFamily: Road.sans,
          fontSize: big ? 19 : 17,
          fontWeight: FontWeight.w600,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            RoadIcon(icon!, size: 20, color: fg),
            const SizedBox(width: 8),
          ],
          Flexible(child: Text(label, textAlign: TextAlign.center)),
        ],
      ),
    );
  }
}

/// A back arrow and the screen's question.
class RoadHead extends StatelessWidget {
  const RoadHead(this.title, {super.key, this.back = true, this.trailing});

  final String title;
  final bool back;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          if (back)
            IconButton(
              onPressed: () => Navigator.maybePop(context),
              icon: const RoadIcon('ArrowLeft', size: 26),
              tooltip: 'Πίσω',
            ),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 28, height: 1.15, fontWeight: FontWeight.w700)),
            ),
          ),
          ?trailing,
        ],
      );
}

/// The yellow microphone, the one button of the voice.
class MicButton extends StatelessWidget {
  const MicButton({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Μίλα',
        child: Material(
          color: Road.yellow,
          shape: const CircleBorder(),
          child: InkWell(
            key: const Key('mic'),
            onTap: onPressed,
            customBorder: const CircleBorder(),
            child: const SizedBox.square(
              dimension: 64,
              child: Center(
                  child: RoadIcon('Mic', size: 30, color: Road.inkLight)),
            ),
          ),
        ),
      );
}

class RoadTab {
  const RoadTab(this.icon, this.label);
  final String icon;
  final String label;
}

/// The bottom bar: two places, the microphone, two places.
class RoadTabBar extends StatelessWidget {
  const RoadTabBar({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
    this.onMic,
  });

  final List<RoadTab> tabs;
  final int selected;
  final ValueChanged<int> onSelected;
  final VoidCallback? onMic;

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    Widget tab(int i) {
      final on = i == selected;
      final color = on ? r.link : r.text2;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: InkWell(
            onTap: () => onSelected(i),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  RoadIcon(tabs[i].icon, size: 24, color: color),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      tabs[i].label,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 13,
                        color: color,
                        fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final half = tabs.length ~/ 2;
    return Container(
      decoration: BoxDecoration(
        color: r.bg,
        border: Border(top: BorderSide(color: r.line)),
      ),
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (var i = 0; i < half; i++) tab(i),
            if (onMic != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: MicButton(onPressed: onMic),
              ),
            for (var i = half; i < tabs.length; i++) tab(i),
          ],
        ),
      ),
    );
  }
}

/// Two phrases beside the microphone. Each is a button that does what saying it
/// would do.
class SayBar extends StatelessWidget {
  const SayBar({
    super.key,
    required this.left,
    this.right,
    this.onLeft,
    this.onRight,
    this.onMic,
  });

  final String left;
  final String? right;
  final VoidCallback? onLeft;
  final VoidCallback? onRight;
  final VoidCallback? onMic;

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    Widget say(String text, VoidCallback? onTap) => OutlinedButton(
            onPressed: onTap,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 52),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              side: BorderSide(color: r.line),
              foregroundColor: r.text2,
              disabledForegroundColor: r.text2,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              textStyle: const TextStyle(
                  fontFamily: Road.sans,
                  fontSize: 14,
                  fontWeight: FontWeight.w500),
            ),
            child: Text('«$text»', textAlign: TextAlign.center),
        );
    return Container(
      decoration: BoxDecoration(
        color: r.bg,
        border: Border(top: BorderSide(color: r.line)),
      ),
      padding: const EdgeInsets.all(12),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(builder: (context, box) {
          final mic = MicButton(onPressed: onMic);
          final second = right == null ? null : say(right!, onRight);
          // Side by side only while a word of a phrase still fits its button.
          if (box.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 320) {
            return Row(children: [
              mic,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    say(left, onLeft),
                    if (second != null) ...[const SizedBox(height: 6), second],
                  ],
                ),
              ),
            ]);
          }
          return Row(children: [
            Expanded(child: say(left, onLeft)),
            const SizedBox(width: 12),
            mic,
            const SizedBox(width: 12),
            Expanded(child: second ?? const SizedBox.shrink()),
          ]);
        }),
      ),
    );
  }
}

/// A Greek number plate.
class PlateBadge extends StatelessWidget {
  const PlateBadge(this.plate, {super.key});

  final String plate;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: Road.inkLight, width: 2),
          borderRadius: BorderRadius.circular(6),
        ),
        clipBehavior: Clip.antiAlias,
        child: IntrinsicHeight(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExcludeSemantics(
                child: Container(
                  color: const Color(0xFF0B4FB3),
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  alignment: Alignment.bottomCenter,
                  child: const Text('GR',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w600)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(plate,
                    style: const TextStyle(
                        fontFamily: Road.condensed,
                        fontWeight: FontWeight.w700,
                        fontSize: 22,
                        height: 1.4,
                        color: Road.inkLight)),
              ),
            ],
          ),
        ),
      );
}

/// One of a few choices in a line.
class RoadChip extends StatelessWidget {
  const RoadChip(this.label, {super.key, required this.on, required this.onTap});

  final String label;
  final bool on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? r.blue : r.fill,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: on ? Colors.white : r.ink,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// − value +, on round buttons.
class RoadStepper extends StatelessWidget {
  const RoadStepper({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.less,
    required this.more,
    required this.onChanged,
  });

  final int value;
  final int min;
  final int max;
  final String less;
  final String more;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final change = onChanged;
    Widget button(String icon, String tooltip, int to) => IconButton(
          tooltip: tooltip,
          style: IconButton.styleFrom(
              backgroundColor: r.fill, minimumSize: const Size.square(44)),
          onPressed:
              change == null || to < min || to > max ? null : () => change(to),
          icon: RoadIcon(icon, size: 20),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button('Minus', less, value - 1),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 36),
          child: Text('$value',
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontFamily: Road.condensed,
                  fontSize: 26,
                  fontWeight: FontWeight.w700)),
        ),
        button('Plus', more, value + 1),
      ],
    );
  }
}

/// The one filled button of a screen, pinned under the content.
class RoadFooter extends StatelessWidget {
  const RoadFooter({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );
}
