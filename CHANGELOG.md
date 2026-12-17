# Changelog

## 0.0.4

### Added
- Framework-neutral custom state management integration
- Custom networking and datasource integration contracts
- Custom routing integration guidance
- Manual and custom dependency injection guidance
- FVM-aware Flutter and Dart executable resolution
- Windows and POSIX executable resolution support
- Runtime architecture tests for all six supported architectures
- GitHub Actions validation workflow for Windows, macOS, and Ubuntu

### Improved
- Clean Architecture, MVVM, MVC, MVP, Layered, and Feature-first code generation
- Layered architecture dependency wiring
- MVP presenter and view contract generation
- HTTP datasource and screen generation
- Pubspec dependency management using YAML-aware editing
- Preservation of existing dependency constraints, overrides, and comments
- Force regeneration and dependency registration cleanup
- Custom state management without unnecessary Provider dependencies
- CLI regression and integration test coverage

### Fixed
- Removed machine-specific Dart SDK paths
- Fixed custom and no-network datasource dependency registration
- Fixed obsolete datasource registrations during force regeneration
- Fixed Layered architecture dependency wiring
- Fixed MVP presenter imports and view contract implementation
- Fixed generated HTTP datasource and screen control flow
- Fixed duplicate dependency insertion and unintended constraint replacement

### Validation
- 37 CLI tests passed
- 30 integration tests passed
- All six architecture runtime flows passed
- Flutter analysis and Dart formatting passed
- Android debug APK and Web builds passed

### Known Limitations
- Actual FVM execution remains unverified
- macOS and Linux CI runner results are pending
- pub.dev dry run requires a clean, reviewed working tree

## 0.0.3

### Added
- VS Code extension compatibility
- Automatic CLI installation support
- `--version` command support

### Improved
- Better CLI detection workflow
- Improved extension integration

## 0.0.2

### Added
- Dynamic route generation support
- GoRouter integration support
- Flutter named route integration support
- Automatic controller import injection in `main.dart`
- Automatic repository import injection in `injection.dart`
- Automatic implementation import injection in `injection.dart`
- Route auto-registration for generated features
- Template resolution for globally activated CLI packages
- Marker-based scalable file injection system

### Improved
- Improved feature generation architecture
- Better route detection logic
- Safer import insertion handling
- Improved CLI initialization workflow

### Fixed
- Fixed global CLI template path resolution issue
- Fixed Windows global activation caching conflicts
- Fixed route insertion inconsistencies
- Fixed template loading for globally activated packages

## 0.0.1

### Added
- Initial release
- Feature generator
- Provider integration
- DI setup