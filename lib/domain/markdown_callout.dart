enum CalloutType {
  note('Note'),
  tip('Tip'),
  info('Info'),
  success('Success'),
  warning('Warning'),
  danger('Danger'),
  caution('Caution'),
  important('Important'),
  question('Question'),
  quote('Quote');

  const CalloutType(this.label);
  final String label;
}

enum CalloutFold { fixed, collapsed, expanded }

final calloutQuotePrefix = RegExp(r'^ {0,3}>[ \t]?');

class CalloutHeader {
  const CalloutHeader(this.type, this.fold, this.title);

  final CalloutType type;
  final CalloutFold fold;
  final String title;

  static final _pattern = RegExp(r'^\[!([a-zA-Z]+)\]([+-]?)(?:[ \t]+(.*))?$');

  static final _types = CalloutType.values.asNameMap();

  static CalloutHeader? parse(String line) {
    final match = _pattern.firstMatch(line.trimRight());
    if (match == null) return null;
    final type = _types[match[1]!.toLowerCase()];
    if (type == null) return null;
    return CalloutHeader(type, switch (match[2]) {
      '-' => CalloutFold.collapsed,
      '+' => CalloutFold.expanded,
      _ => CalloutFold.fixed,
    }, match[3]?.trim() ?? '');
  }

  String get markdown {
    final marker = switch (fold) {
      CalloutFold.fixed => '',
      CalloutFold.collapsed => '-',
      CalloutFold.expanded => '+',
    };
    return '[!${type.name}]$marker${title.isEmpty ? '' : ' $title'}';
  }
}
