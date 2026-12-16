/// Where the counter looks for the newest release, tried in order. The first
/// is our own site once it exists; GitHub Releases always works.
final List<Uri> defaultUpdateManifestUrls = [
  Uri.parse(
    'https://github.com/wellnoctech/dishboard/releases/latest/download/latest.json',
  ),
];
