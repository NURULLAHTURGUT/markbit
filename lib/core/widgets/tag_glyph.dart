// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// What a tag shows next to its name. Stored on the tag as a short string:
/// `null` is the plain colour dot, `icon:<name>` a Lucide icon from
/// [tagIcons], `emoji:<emoji>` an emoji and `text:<AB>` a monogram.
abstract final class TagIconSpec {
  static const _icon = 'icon:', _emoji = 'emoji:', _text = 'text:';

  static String icon(String name) => '$_icon$name';
  static String emoji(String emoji) => '$_emoji$emoji';
  static String monogram(String text) => '$_text$text';

  static String? iconName(String? spec) =>
      spec != null && spec.startsWith(_icon)
      ? spec.substring(_icon.length)
      : null;
  static String? emojiOf(String? spec) =>
      spec != null && spec.startsWith(_emoji)
      ? spec.substring(_emoji.length)
      : null;
  static String? monogramOf(String? spec) =>
      spec != null && spec.startsWith(_text)
      ? spec.substring(_text.length)
      : null;
}

/// The icons a tag can use, by a stable name (saved with the tag, so the
/// names must not change). Search matches the words of the name.
const Map<String, IconData> tagIcons = {
  'tag': LucideIcons.tag,
  'bookmark': LucideIcons.bookmark,
  'star': LucideIcons.star,
  'heart': LucideIcons.heart,
  'flag': LucideIcons.flag,
  'pin': LucideIcons.pin,
  'bell': LucideIcons.bell,
  'zap': LucideIcons.zap,
  'flame': LucideIcons.flame,
  'sparkles': LucideIcons.sparkles,
  'target': LucideIcons.target,
  'lightbulb': LucideIcons.lightbulb,
  'brain': LucideIcons.brain,
  'circleCheck': LucideIcons.circleCheck,
  'listTodo': LucideIcons.listTodo,
  'kanban': LucideIcons.kanban,
  'calendar': LucideIcons.calendar,
  'clock': LucideIcons.clock,
  'alarmClock': LucideIcons.alarmClock,
  'hourglass': LucideIcons.hourglass,
  'folder': LucideIcons.folder,
  'archive': LucideIcons.archive,
  'inbox': LucideIcons.inbox,
  'fileText': LucideIcons.fileText,
  'notebookPen': LucideIcons.notebookPen,
  'bookOpen': LucideIcons.bookOpen,
  'library': LucideIcons.library,
  'graduationCap': LucideIcons.graduationCap,
  'pencil': LucideIcons.pencil,
  'penTool': LucideIcons.penTool,
  'quote': LucideIcons.quote,
  'newspaper': LucideIcons.newspaper,
  'layers': LucideIcons.layers,
  'briefcase': LucideIcons.briefcase,
  'building': LucideIcons.building2,
  'handshake': LucideIcons.handshake,
  'megaphone': LucideIcons.megaphone,
  'users': LucideIcons.users,
  'user': LucideIcons.user,
  'mail': LucideIcons.mail,
  'messageCircle': LucideIcons.messageCircle,
  'phone': LucideIcons.phone,
  'atSign': LucideIcons.atSign,
  'hash': LucideIcons.hash,
  'link': LucideIcons.link,
  'code': LucideIcons.code,
  'terminal': LucideIcons.terminal,
  'bug': LucideIcons.bug,
  'database': LucideIcons.database,
  'server': LucideIcons.server,
  'cpu': LucideIcons.cpu,
  'bot': LucideIcons.bot,
  'monitor': LucideIcons.monitor,
  'laptop': LucideIcons.laptop,
  'smartphone': LucideIcons.smartphone,
  'wifi': LucideIcons.wifi,
  'settings': LucideIcons.settings,
  'wrench': LucideIcons.wrench,
  'hammer': LucideIcons.hammer,
  'rocket': LucideIcons.rocket,
  'flaskConical': LucideIcons.flaskConical,
  'atom': LucideIcons.atom,
  'lock': LucideIcons.lock,
  'key': LucideIcons.key,
  'shield': LucideIcons.shield,
  'chartLine': LucideIcons.chartLine,
  'chartPie': LucideIcons.chartPie,
  'calculator': LucideIcons.calculator,
  'wallet': LucideIcons.wallet,
  'creditCard': LucideIcons.creditCard,
  'banknote': LucideIcons.banknote,
  'piggyBank': LucideIcons.piggyBank,
  'receipt': LucideIcons.receipt,
  'scale': LucideIcons.scale,
  'shoppingCart': LucideIcons.shoppingCart,
  'shoppingBag': LucideIcons.shoppingBag,
  'gift': LucideIcons.gift,
  'package': LucideIcons.package,
  'truck': LucideIcons.truck,
  'ticket': LucideIcons.ticket,
  'house': LucideIcons.house,
  'map': LucideIcons.map,
  'mapPin': LucideIcons.mapPin,
  'globe': LucideIcons.globe,
  'compass': LucideIcons.compass,
  'plane': LucideIcons.plane,
  'car': LucideIcons.car,
  'bike': LucideIcons.bike,
  'tent': LucideIcons.tent,
  'anchor': LucideIcons.anchor,
  'mountain': LucideIcons.mountain,
  'trees': LucideIcons.trees,
  'leaf': LucideIcons.leaf,
  'sprout': LucideIcons.sprout,
  'flower': LucideIcons.flower2,
  'sun': LucideIcons.sun,
  'moon': LucideIcons.moon,
  'cloud': LucideIcons.cloud,
  'umbrella': LucideIcons.umbrella,
  'snowflake': LucideIcons.snowflake,
  'droplet': LucideIcons.droplet,
  'palette': LucideIcons.palette,
  'brush': LucideIcons.brush,
  'camera': LucideIcons.camera,
  'image': LucideIcons.image,
  'film': LucideIcons.film,
  'music': LucideIcons.music,
  'headphones': LucideIcons.headphones,
  'mic': LucideIcons.mic,
  'gamepad': LucideIcons.gamepad2,
  'puzzle': LucideIcons.puzzle,
  'trophy': LucideIcons.trophy,
  'medal': LucideIcons.medal,
  'crown': LucideIcons.crown,
  'gem': LucideIcons.gem,
  'smile': LucideIcons.smile,
  'ghost': LucideIcons.ghost,
  'baby': LucideIcons.baby,
  'dog': LucideIcons.dog,
  'cat': LucideIcons.cat,
  'coffee': LucideIcons.coffee,
  'utensils': LucideIcons.utensils,
  'pizza': LucideIcons.pizza,
  'apple': LucideIcons.apple,
  'dumbbell': LucideIcons.dumbbell,
  'heartPulse': LucideIcons.heartPulse,
  'stethoscope': LucideIcons.stethoscope,
  'pill': LucideIcons.pill,
};

/// Draws a tag's mark in a [size] square: its icon, emoji or monogram in
/// [color], or the classic colour dot when it has none.
class TagGlyph extends StatelessWidget {
  const TagGlyph({
    super.key,
    required this.spec,
    required this.color,
    this.size = 14,
  });

  final String? spec;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final Widget mark;
    if (TagIconSpec.iconName(spec) case final name?) {
      mark = Icon(tagIcons[name] ?? LucideIcons.tag, size: size, color: color);
    } else if (TagIconSpec.emojiOf(spec) case final emoji?) {
      mark = Text(
        emoji,
        textScaler: TextScaler.noScaling,
        style: TextStyle(fontSize: size * .9, height: 1),
      );
    } else if (TagIconSpec.monogramOf(spec) case final text?) {
      mark = FittedBox(
        child: Text(
          text,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            color: color,
            fontSize: size * (text.characters.length > 1 ? .62 : .8),
            fontWeight: FontWeight.w700,
            height: 1,
          ),
        ),
      );
    } else {
      mark = DecoratedBox(
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: SizedBox.square(dimension: size * .58),
      );
    }
    return SizedBox.square(
      dimension: size,
      child: Center(child: mark),
    );
  }
}
