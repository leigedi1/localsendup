import 'package:localsend_app/gen/strings.g.dart';

Future<void> initI18n() async {
  await LocaleSettings.setPluralResolver(
    locale: AppLocale.zhCn,
    cardinalResolver: (n, {zero, one, two, few, many, other}) => other ?? n.toString(),
    ordinalResolver: (n, {zero, one, two, few, many, other}) => other ?? n.toString(),
  );
}

extension AppLocaleExt on AppLocale {
  String getLocaleName() => switch (this) {
    AppLocale.en => 'English',
    AppLocale.zhCn => '简体中文',
  };
}
