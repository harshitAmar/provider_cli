# Provider CLI

Provider CLI generates Flutter feature scaffolding from a project configuration. It offers clean, MVVM, MVC, MVP, layered, and feature-first layouts; Provider ChangeNotifier, ValueNotifier, and ProxyProvider styles; Dio, HTTP, custom-contract, and no-network modes; GoRouter, named routes, imperative Navigator, custom, and no-routing modes; GetIt, GetIt with Injectable tooling, manual, custom, and no-DI modes; remote, local, both, custom, and no-datasource modes; and json_serializable, Freezed, manual, and custom serialization selections. These options have different levels of integration: generated adapters are documented below, and custom/manual/none modes are integration contracts rather than application implementations.

Some options are scaffolding contracts. Custom state management emits a framework-neutral controller with an `onStateChanged` callback and adds no Provider dependency. Custom networking, routing, DI, datasource, and serialization require application-specific implementation. Custom datasources remain interfaces; register a concrete implementation before resolving a repository. Feature-first currently uses clean architecture feature modules. Injectable adds the packages and GetIt setup; run build_runner after adding Injectable annotations when you add injectable registrations.

## Install

Install the published package:

```sh
dart pub global activate provider_cli
```

Install this checkout during development:

```sh
dart pub global activate --source path .
```

Add the Dart Pub executable directory to `PATH`:

- Windows: `%LOCALAPPDATA%\Pub\Cache\bin`
- macOS/Linux: `$HOME/.pub-cache/bin`

Restart the terminal after changing `PATH`. To install the checkout for development, run the path activation command from the repository root. On Windows, keep the Dart SDK `bin` directory on `PATH` as well so the generated `.bat` shim can find `dart`.

When iterating on a path-activated checkout in Windows, the shim can reuse its package-local snapshot after reactivation. If it still runs old code, deactivate the package, remove `.dart_tool/pub/bin/provider_cli/provider_cli.dart-<Dart version>.snapshot` from the checkout, and activate the local path again.

## Commands

```sh
provider_cli --version
provider_cli --help
provider_cli init
provider_cli init --force
provider_cli config
provider_cli config --edit
provider_cli create feature auth [--force]
provider_cli create screen login --feature auth [--without-state] [--with-repository] [--with-usecase] [--with-model] [--with-datasource] [--with-entity] [--force]
```

`init` prompts for architecture, state management, networking, routing, DI, datasource, serialization, and feature directory, writes `.provider_cli.json`, adds selected dependencies, and creates selected core configuration files. `init --force` regenerates those files, backs up existing files, and carries forward entries previously added at Provider CLI markers. It does not rewrite `main.dart`; connect the generated router and DI setup in the app entry point.

Generated files are skipped when they already exist. `--force` overwrites generated files and saves the original as `<file>.provider_cli.bak`. Marker injection is idempotent and reports missing files or markers as warnings.

## Typical clean feature

```text
lib/features/auth/
├── data/
│   ├── datasources/
│   ├── models/
│   └── repositories/
├── domain/
│   ├── entities/
│   ├── repositories/
│   └── usecases/
└── presentation/
    ├── controllers/
    ├── pages/
    └── widgets/
```

Other architectures use their corresponding `viewmodels`, `controllers`, `presenters`, `views`, `business`, or `data` folders. Screen state is shared within its feature. Use `--with-model`, `--with-entity`, `--with-repository`, `--with-usecase`, and `--with-datasource` to request screen-related artifacts.

## Dependencies

The CLI edits `pubspec.yaml` as YAML while retaining comments and existing constraints, then adds selected dependencies without replacing an existing version. It runs `flutter pub get` (or `dart pub get` when Flutter is not on `PATH`). If the project contains an FVM marker (`.fvm` or `.fvmrc`), it uses `fvm flutter pub get` and reports a clear error when FVM is unavailable rather than silently selecting another SDK. Ensure the selected executable is on `PATH` and inspect the resulting manifest after configuration. Serialization generator modes and Injectable configuration require:

```sh
dart run build_runner build --delete-conflicting-outputs
```

## Known limits

- Custom selections provide integration boundaries and need application-specific code.
- Manual, custom, and none DI modes provide composition-root guidance; they do not register or resolve application services.
- Injectable creates an `@InjectableInit` entry point and dependency configuration import. Annotate your application services, run build_runner, and add application-specific bindings where interfaces are used.
- Imperative Navigator generates `AppRoutes.push`, `AppRoutes.replace`, and `AppRoutes.pop`; named routes use `AppRoutes.routes` with Flutter's named Navigator APIs.
- GoRouter unknown paths use GoRouter's standard error screen unless the application supplies its own error builder.
- The CLI generates scaffolding; it does not infer API schemas, persistence policy, route guards, or domain behavior.
- Initializing over existing core files skips them unless forced. Existing `main.dart` is preserved and must be wired by the application.
- Feature-first currently shares clean architecture output.

Run `dart test` from this repository and run `flutter analyze` and `flutter test` in a generated Flutter project to validate changes.
