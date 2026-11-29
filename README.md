# myfit

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## MyFit build and deployment

Codemagic uses Flutter 3.50.1. Run `flutter pub get --enforce-lockfile`,
`flutter analyze --no-fatal-infos`, and `flutter test` with that version.
Web builds use `flutter build web`. The ML Kit photo scanner is available on
mobile builds. Web users can use the barcode scanner or food search.

Deploy the updated Firestore rules before releasing the app so signed-in users
can sync their saved foods, recipes and food-search history. Earlier app versions
stored this data under shared device keys. Those values remain on the device
because they have no recorded account owner.
