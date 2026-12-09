/// Which build this is: the GitHub Actions run number of "Build APK"
/// (`--dart-define=APP_BUILD=...`), shown on the home screen so the
/// installed app can be told apart from a newer one. 'dev' for local builds.
const appBuild = String.fromEnvironment('APP_BUILD', defaultValue: 'dev');
