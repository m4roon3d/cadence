// Which kind of writing a window is for, from its title. Windows only shares titles, not app names, without extra permissions.
const _places = [
  ('email', ['outlook', 'gmail', ' - mail', 'thunderbird', 'proton mail', 'zoho mail']),
  ('code', ['visual studio', 'intellij', 'pycharm', 'webstorm', 'android studio', 'cursor', 'windows powershell', 'command prompt', 'terminal', 'notepad++', 'sublime text', 'github']),
  ('note', ['notion', 'onenote', 'obsidian', '- word', 'google docs', 'evernote', 'keep', 'notepad']),
  ('message', ['whatsapp', 'slack', 'teams', 'discord', 'telegram', 'signal', 'messenger', 'linkedin']),
];

String placeForTitle(String title) {
  final t = title.toLowerCase();
  for (final (place, marks) in _places) {
    if (marks.any(t.contains)) return place;
  }
  return 'message';
}
