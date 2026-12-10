const _months = [
  'janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho', //
  'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro',
];
const _weekdays = ['seg.', 'ter.', 'qua.', 'qui.', 'sex.', 'sáb.', 'dom.'];

String monthName(int month) => _months[month - 1];

String shortMonthName(int month) => _months[month - 1].substring(0, 3);

String capitalize(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// "qua., 10 de dezembro" (com o ano se não for o atual).
String formatDay(DateTime day, DateTime now) {
  final base = '${_weekdays[day.weekday - 1]}, ${day.day} de ${_months[day.month - 1]}';
  return day.year == now.year ? base : '$base de ${day.year}';
}

/// "Dezembro de 2026".
String formatMonth(int year, int month) => '${capitalize(monthName(month))} de $year';
