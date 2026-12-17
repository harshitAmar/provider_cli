import 'dart:convert';
import 'dart:io';
import 'package:yaml/yaml.dart';
import 'package:yaml_edit/yaml_edit.dart';

const _version = '0.0.4';

Future<void> runCLI(List<String> args) async {
  try {
    if (args.isEmpty ||
        args.contains('--help') ||
        args.contains('-h') ||
        args.contains('help')) {
      _help();
      return;
    }
    if (args.contains('--version') || args.contains('-v')) {
      stdout.writeln('provider_cli $_version');
      return;
    }
    final root = Directory.current.path;
    switch (args.first) {
      case 'init':
        await _init(root, force: args.contains('--force'));
        return;
      case 'config':
        final file = File('$root/.provider_cli.json');
        if (args.contains('--edit')) {
          await _init(root, force: args.contains('--force'));
          return;
        }
        if (!file.existsSync())
          throw StateError('No configuration. Run provider_cli init.');
        stdout.writeln(const JsonEncoder.withIndent('  ')
            .convert(jsonDecode(file.readAsStringSync())));
        return;
      case 'create':
        if (args.length < 3)
          throw FormatException(
              'Usage: provider_cli create feature|screen <name>');
        final kind = args[1], name = _snake(args[2]);
        final force = args.contains('--force');
        final config = _load(root);
        final gen = _Generator(root, config, force);
        if (kind == 'feature') {
          gen.feature(name);
        } else if (kind == 'screen') {
          final fi = args.indexOf('--feature');
          if (fi < 0 || fi + 1 >= args.length)
            throw FormatException(
                'Screen generation requires --feature <feature>');
          gen.screen(name, _snake(args[fi + 1]),
              withState: !args.contains('--without-state'),
              withRepository: args.contains('--with-repository'),
              withUseCase: args.contains('--with-usecase'),
              withModel: args.contains('--with-model'),
              withDatasource: args.contains('--with-datasource'),
              withEntity: args.contains('--with-entity'));
        } else {
          throw FormatException('Unknown generator: $kind');
        }
        gen.finish();
        return;
      default:
        throw FormatException('Unknown command: ${args.first}');
    }
  } catch (e, st) {
    stderr.writeln('provider_cli: $e');
    if (Platform.environment['PROVIDER_CLI_DEBUG'] == '1') stderr.writeln(st);
    exitCode = 1;
  }
}

void _help() => stdout.writeln('''
Provider CLI $_version
  provider_cli init
  provider_cli init [--force]
  provider_cli create feature <name> [--force]
  provider_cli create screen <name> --feature <feature> [--without-state] [--with-repository] [--with-usecase] [--with-model] [--with-datasource] [--with-entity] [--force]
  provider_cli config [--edit] [--force]
  provider_cli --version
''');

String _ask(String title, String fallback) {
  stdout.write('$title [$fallback]: ');
  final s = stdin.readLineSync()?.trim() ?? '';
  return s.isEmpty ? fallback : s;
}

String _choose(String title, List<String> options, String fallback) {
  stdout.writeln('\n$title');
  for (var i = 0; i < options.length; i++) {
    stdout.writeln('  ${i + 1}. ${options[i]}');
  }
  stdout.write('Select [${options.indexOf(fallback) + 1}]: ');
  final n = int.tryParse(stdin.readLineSync()?.trim() ?? '');
  return n == null || n < 1 || n > options.length ? fallback : options[n - 1];
}

Future<void> _init(String root, {bool force = false}) async {
  if (!File('$root/pubspec.yaml').existsSync())
    throw StateError('Run init from the root of an existing Flutter project.');
  Map<String, dynamic>? oldConfig;
  final oldConfigFile = File('$root/.provider_cli.json');
  if (oldConfigFile.existsSync()) {
    try {
      final decoded = jsonDecode(oldConfigFile.readAsStringSync());
      if (decoded is Map<String, dynamic>) oldConfig = decoded;
    } catch (_) {
      oldConfig = null;
    }
  }
  stdout.writeln('Provider CLI project configuration');
  final architecture = _choose('Architecture',
      ['clean', 'mvvm', 'mvc', 'mvp', 'layered', 'feature-first'], 'clean');
  final state = _choose('State management', ['provider', 'custom'], 'provider');
  final providerStyle = state == 'provider'
      ? _choose(
          'Provider strategy',
          ['changeNotifier', 'valueNotifier', 'proxyProvider'],
          'changeNotifier')
      : 'custom';
  final networking =
      _choose('Networking', ['dio', 'http', 'custom', 'none'], 'dio');
  final routing = _choose('Routing',
      ['go_router', 'named', 'imperative', 'custom', 'none'], 'go_router');
  final navigationStyle = routing == 'none'
      ? 'none'
      : _choose('Route constants', ['paths', 'names', 'both'], 'both');
  final di = _choose('Dependency injection',
      ['getit', 'getit-injectable', 'manual', 'custom', 'none'], 'getit');
  final datasource = _choose(
      'Datasource', ['remote', 'local', 'both', 'custom', 'none'], 'remote');
  final serialization = _choose('Serialization',
      ['json_serializable', 'freezed', 'manual', 'custom'], 'manual');
  final featureDirectory = _ask('Feature directory', 'features');
  final cfg = {
    'version': 1,
    'architecture': architecture,
    'stateManagement': state,
    'providerStyle': providerStyle,
    'networking': networking,
    'routing': routing,
    'navigationStyle': navigationStyle,
    'dependencyInjection': di,
    'dataSource': datasource,
    'serialization': serialization,
    'featureDirectory': featureDirectory
  };
  _validateConfig(cfg);
  File('$root/.provider_cli.json').writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(cfg)}\n');
  final configurationUnchanged =
      oldConfig != null && cfg.keys.every((key) => oldConfig![key] == cfg[key]);
  final fs = _Files(force, preserveMarkers: !force || configurationUnchanged);
  if (di == 'getit' || di == 'getit-injectable')
    fs.write(
        '$root/lib/core/di/injection.dart',
        di == 'getit-injectable'
            ? '''import 'package:get_it/get_it.dart';
import 'package:injectable/injectable.dart';
import 'injection.config.dart';
// @provider_cli:di-imports
final getIt = GetIt.instance;
@InjectableInit()
Future<void> setupDI() async {
  getIt.init();
  // @provider_cli:di-registrations
}
'''
            : '''import 'package:get_it/get_it.dart';
// @provider_cli:di-imports
final getIt = GetIt.instance;
Future<void> setupDI() async {
  // @provider_cli:di-registrations
}
''');
  if (routing == 'go_router')
    fs.write('$root/lib/core/routes/app_router.dart',
        '''import 'package:go_router/go_router.dart';
// @provider_cli:route-imports
final appRouter = GoRouter(routes: [
  // @provider_cli:go-routes
]);
''');
  if (routing == 'named' || routing == 'imperative')
    fs.write('$root/lib/core/routes/app_routes.dart',
        '''import 'package:flutter/widgets.dart';
// @provider_cli:route-imports
class AppRoutes {
 static const paths = <String, String>{
  // @provider_cli:path-map
 };
 static const names = <String, String>{
  // @provider_cli:name-map
 };
 static final routes = <String, WidgetBuilder>{
  // @provider_cli:named-routes
 };
${routing == 'imperative' ? ' // @provider_cli:imperative-helpers\n' : ''}
}
''');
  if (routing != 'none' &&
      routing != 'custom' &&
      (navigationStyle == 'paths' ||
          navigationStyle == 'names' ||
          navigationStyle == 'both')) {
    fs.write(
        '$root/lib/core/routes/route_constants.dart', '''class AppRoutePaths {
  // @provider_cli:path-constants
}
class AppRouteNames {
  // @provider_cli:name-constants
}
''');
  }
  if (networking == 'dio') {
    fs.write('$root/lib/core/network/api_client.dart',
        r'''import 'package:dio/dio.dart';
class ApiClient {
  ApiClient({String baseUrl='https://example.com/api/', String? authToken}) : dio=Dio(BaseOptions(baseUrl:baseUrl, connectTimeout:const Duration(seconds:30), sendTimeout:const Duration(seconds:30), receiveTimeout:const Duration(seconds:30))) { dio.interceptors.add(InterceptorsWrapper(onRequest:(options,handler){if(authToken!=null)options.headers['Authorization']='Bearer $authToken';handler.next(options);},onResponse:(response,handler)=>handler.next(response),onError:(error,handler)=>handler.next(error))); dio.interceptors.add(LogInterceptor(requestBody:true,responseBody:true)); }
  final Dio dio;
}
''');
    if (di == 'getit' || di == 'getit-injectable') {
      fs.inject(
          '$root/lib/core/di/injection.dart',
          '// @provider_cli:di-imports',
          "import '../network/api_client.dart';");
      fs.inject(
          '$root/lib/core/di/injection.dart',
          '// @provider_cli:di-registrations',
          "getIt.registerLazySingleton<ApiClient>(()=>ApiClient());");
    }
    fs.write('$root/lib/core/network/api_result.dart',
        '''sealed class ApiResult<T> { const ApiResult(); }
class ApiSuccess<T> extends ApiResult<T> { final T data; const ApiSuccess(this.data); }
class ApiFailure<T> extends ApiResult<T> { final String message; final Object? cause; const ApiFailure(this.message,[this.cause]); }
''');
    fs.write('$root/lib/core/network/api_exception.dart',
        '''import 'package:dio/dio.dart';
class ApiException implements Exception { final String message; final int? statusCode; const ApiException(this.message,{this.statusCode}); factory ApiException.fromDio(DioException error)=>ApiException(error.message??'Request failed',statusCode:error.response?.statusCode); @override String toString()=>message; }
''');
    fs.write('$root/lib/core/network/base_repository.dart',
        '''import 'package:dio/dio.dart';
import 'api_exception.dart';
import 'api_result.dart';
abstract class BaseRepository {
 Future<ApiResult<T>> guard<T>(Future<T> Function() operation) async {
  try { return ApiSuccess<T>(await operation()); }
  catch(error) { final cause=error is DioException ? ApiException.fromDio(error) : error; return ApiFailure<T>(cause.toString(),cause); }
 }
}
''');
    fs.write(
        '$root/lib/core/network/api_endpoints.dart', '''class ApiEndpoints {
 static const String health='/health';
 // Add application endpoint constants here.
}
''');
  } else if (networking == 'http') {
    fs.write('$root/lib/core/network/api_client.dart',
        r'''import 'package:http/http.dart' as http;
class ApiClient { ApiClient({http.Client? client, this.baseUrl='https://example.com/api/'}) : client=client??http.Client(); final http.Client client; final String baseUrl; Uri uri(String path)=>Uri.parse(baseUrl).resolve(path); Future<http.Response> get(String path,{Map<String,String>? headers})=>client.get(uri(path),headers:headers); Future<http.Response> post(String path,{Object? body,Map<String,String>? headers})=>client.post(uri(path),body:body,headers:headers); void close()=>client.close(); }
''');
    if (di == 'getit' || di == 'getit-injectable') {
      fs.inject(
          '$root/lib/core/di/injection.dart',
          '// @provider_cli:di-imports',
          "import '../network/api_client.dart';");
      fs.inject(
          '$root/lib/core/di/injection.dart',
          '// @provider_cli:di-registrations',
          'getIt.registerLazySingleton<ApiClient>(()=>ApiClient());');
    }
    fs.write('$root/lib/core/network/api_result.dart',
        '''sealed class ApiResult<T> { const ApiResult(); }
class ApiSuccess<T> extends ApiResult<T> { final T data; const ApiSuccess(this.data); }
class ApiFailure<T> extends ApiResult<T> { final String message; final Object? cause; const ApiFailure(this.message,[this.cause]); }
''');
    fs.write('$root/lib/core/network/api_exception.dart',
        '''class ApiException implements Exception { final String message; final int? statusCode; const ApiException(this.message,{this.statusCode}); @override String toString()=>message; }
''');
    fs.write('$root/lib/core/network/base_repository.dart',
        '''import 'api_result.dart';
abstract class BaseRepository {
 Future<ApiResult<T>> guard<T>(Future<T> Function() operation) async {
  try { return ApiSuccess<T>(await operation()); }
  catch(error) { return ApiFailure<T>(error.toString(),error); }
 }
}
''');
    fs.write('$root/lib/core/network/api_endpoints.dart',
        '''class ApiEndpoints { static const String health='/health'; }
''');
  }
  if (networking == 'none' || networking == 'custom') {
    final readme = File('$root/lib/core/network/README.md');
    fs.write(readme.path,
        'Networking is configured as ${networking}. Add your own client and implement feature datasource contracts. No third-party networking package was added.\n');
  }
  if (di == 'manual' || di == 'custom' || di == 'none') {
    final diGuide = File('$root/lib/core/di/README.md');
    fs.write(diGuide.path,
        'Dependency injection is configured as ${di}. Register datasource, repository, use case, and state classes in your app composition root. No DI package was added.\n');
  }
  if (routing == 'custom') {
    fs.write('$root/lib/core/routes/README.md',
        'Routing is configured as custom. Add routes to your chosen router and connect each generated screen manually. No routing package was added.\n');
  }
  if (di == 'getit-injectable' &&
      File('$root/lib/core/di/injection.dart').existsSync()) {
    fs.inject(
        '$root/lib/core/di/injection.dart',
        'Future<void> setupDI() async {',
        "// Injectable registrations can be added here; run build_runner after annotating services.");
  }
  if (serialization == 'json_serializable' || serialization == 'freezed') {
    stdout.writeln(
        'Serialization dependencies added. Run dart run build_runner build --delete-conflicting-outputs after generation.');
  }
  final deps = <String>[];
  if (state == 'provider') deps.add('provider');
  if (di == 'getit' || di == 'getit-injectable') deps.add('get_it');
  if (di == 'getit-injectable') {
    deps.addAll(['injectable', 'dev:injectable_generator', 'dev:build_runner']);
  }
  if (networking == 'dio') deps.add('dio');
  if (networking == 'http') deps.add('http');
  if (routing == 'go_router') deps.add('go_router');
  if (serialization == 'json_serializable')
    deps.addAll(
        ['json_annotation', 'dev:json_serializable', 'dev:build_runner']);
  if (serialization == 'freezed')
    deps.addAll([
      'freezed_annotation',
      'dev:freezed',
      'dev:build_runner',
      'dev:json_serializable'
    ]);
  _addDeps(root, deps);
  final dependencyExitCode = _runPubGet(root);
  stdout.writeln('\nConfiguration saved to .provider_cli.json');
  stdout.writeln(
      'No existing main.dart was overwritten. Add appRouter/setupDI to your app entry point when ready.');
  fs.summary();
  if (dependencyExitCode != 0) exitCode = dependencyExitCode;
}

Map<String, dynamic> _load(String root) {
  final f = File('$root/.provider_cli.json');
  if (!f.existsSync()) throw StateError('Run provider_cli init first.');
  final decoded = jsonDecode(f.readAsStringSync());
  if (decoded is! Map<String, dynamic>)
    throw FormatException('Configuration must be a JSON object.');
  final c = decoded;
  for (final key in [
    'architecture',
    'stateManagement',
    'providerStyle',
    'networking',
    'routing',
    'dependencyInjection',
    'dataSource',
    'serialization',
    'featureDirectory'
  ]) {
    if (c[key] == null) throw FormatException('Missing config key $key');
  }
  _validateConfig(c);
  return c;
}

void _validateConfig(Map<String, dynamic> c) {
  const allowed = <String, Set<String>>{
    'architecture': {'clean', 'mvvm', 'mvc', 'mvp', 'layered', 'feature-first'},
    'stateManagement': {'provider', 'custom'},
    'providerStyle': {
      'changeNotifier',
      'valueNotifier',
      'proxyProvider',
      'custom'
    },
    'networking': {'dio', 'http', 'custom', 'none'},
    'routing': {'go_router', 'named', 'imperative', 'custom', 'none'},
    'navigationStyle': {'paths', 'names', 'both', 'none'},
    'dependencyInjection': {
      'getit',
      'getit-injectable',
      'manual',
      'custom',
      'none'
    },
    'dataSource': {'remote', 'local', 'both', 'custom', 'none'},
    'serialization': {'json_serializable', 'freezed', 'manual', 'custom'},
  };
  for (final entry in allowed.entries) {
    if (!entry.value.contains(c[entry.key])) {
      throw FormatException('Unknown ${entry.key} value: ${c[entry.key]}');
    }
  }
  if (c['featureDirectory'] is! String ||
      (c['featureDirectory'] as String).trim().isEmpty ||
      (c['featureDirectory'] as String).contains('..')) {
    throw FormatException(
        'featureDirectory must be a non-empty relative directory.');
  }
}

String _pascal(String s) => s
    .split(RegExp(r'[^A-Za-z0-9]+'))
    .where((e) => e.isNotEmpty)
    .map((e) => e[0].toUpperCase() + e.substring(1))
    .join();
String _camel(String s) {
  final value = _pascal(s);
  return value.isEmpty
      ? value
      : '${value[0].toLowerCase()}${value.substring(1)}';
}

String _snake(String s) => s
    .replaceAllMapped(RegExp(r'([a-z0-9])([A-Z])'), (m) => '${m[1]}_${m[2]}')
    .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
    .toLowerCase();

class PubGetInvocation {
  final String executable;
  final List<String> arguments;
  const PubGetInvocation(this.executable, this.arguments);
}

bool isFvmProject(String root) =>
    Directory('$root/.fvm').existsSync() || File('$root/.fvmrc').existsSync();

/// Resolves the package command without embedding a machine-specific SDK path.
/// A configured FVM project must use FVM so it cannot silently use another SDK.
PubGetInvocation? resolvePubGetInvocation({
  required bool fvmProject,
  required bool fvmAvailable,
  required bool flutterAvailable,
  required bool dartAvailable,
}) {
  if (fvmProject) {
    return fvmAvailable
        ? const PubGetInvocation('fvm', ['flutter', 'pub', 'get'])
        : null;
  }
  if (flutterAvailable) {
    return const PubGetInvocation('flutter', ['pub', 'get']);
  }
  if (dartAvailable) return const PubGetInvocation('dart', ['pub', 'get']);
  return null;
}

bool commandAvailableOnPath(String command,
    {required Map<String, String> environment, required bool isWindows}) {
  String environmentValue(String name) {
    for (final entry in environment.entries) {
      if (isWindows
          ? entry.key.toLowerCase() == name.toLowerCase()
          : entry.key == name) return entry.value;
    }
    return '';
  }

  final pathValue = environmentValue('PATH');
  final pathSeparator = isWindows ? ';' : ':';
  final fileSeparator = isWindows ? String.fromCharCode(92) : '/';
  final pathExtensions = environmentValue('PATHEXT');
  final extensions = isWindows
      ? (pathExtensions.isEmpty ? '.EXE;.BAT;.CMD' : pathExtensions).split(';')
      : const [''];
  for (final directory in pathValue.split(pathSeparator)) {
    if (directory.isEmpty) continue;
    for (final extension in extensions) {
      if (File('$directory$fileSeparator$command$extension').existsSync()) {
        return true;
      }
    }
  }
  return false;
}

typedef PubGetProcessRunner = ProcessResult Function(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
  bool runInShell,
});

String pubGetUnavailableMessage(bool fvmProject) => fvmProject
    ? 'This project is FVM-managed, but `fvm` was not found on PATH. Install FVM or run `fvm flutter pub get` manually.'
    : 'Could not find `flutter` or `dart` on PATH. Add the SDK bin directory, then run `flutter pub get` (or `dart pub get`) manually.';

int runPubGet(String root,
    {Map<String, String>? environment,
    bool? isWindows,
    PubGetProcessRunner? processRunner}) {
  final env = environment ?? Platform.environment;
  final windows = isWindows ?? Platform.isWindows;
  final fvmProject = isFvmProject(root);
  final invocation = resolvePubGetInvocation(
    fvmProject: fvmProject,
    fvmAvailable:
        commandAvailableOnPath('fvm', environment: env, isWindows: windows),
    flutterAvailable:
        commandAvailableOnPath('flutter', environment: env, isWindows: windows),
    dartAvailable:
        commandAvailableOnPath('dart', environment: env, isWindows: windows),
  );
  if (invocation == null) {
    stderr.writeln(pubGetUnavailableMessage(fvmProject));
    return 1;
  }
  try {
    final r = processRunner != null
        ? processRunner(invocation.executable, invocation.arguments,
            workingDirectory: root, runInShell: windows)
        : Process.runSync(invocation.executable, invocation.arguments,
            workingDirectory: root, runInShell: windows);
    if (r.stdout.toString().isNotEmpty) stdout.write(r.stdout);
    if (r.exitCode != 0) {
      stderr.writeln('Dependency resolution failed: ${r.stderr}');
      return r.exitCode;
    }
    return 0;
  } catch (e) {
    stderr.writeln('Could not run pub get automatically: $e');
    return 1;
  }
}

int _runPubGet(String root) => runPubGet(root);

void _addDeps(String root, List<String> deps) {
  final f = File('$root/pubspec.yaml');
  if (!f.existsSync()) return;
  final original = f.readAsStringSync();
  final editor = YamlEditor(original);
  var parsed = loadYaml(original);
  if (parsed is! YamlMap && parsed is! Map) {
    throw FormatException('pubspec.yaml must contain a YAML mapping.');
  }
  const versions = <String, String>{
    'provider': '^6.1.5',
    'get_it': '^7.6.7',
    'dio': '^5.8.0',
    'http': '^1.3.0',
    'go_router': '^14.8.1',
    'json_annotation': '^4.9.0',
    'json_serializable': '^6.9.0',
    'build_runner': '^2.4.13',
    'freezed_annotation': '^2.5.7',
    'freezed': '^2.5.7',
    'injectable': '^2.5.0',
    'injectable_generator': '^2.6.2',
  };
  final missingSections = <String, Map<String, String>>{};
  for (final dep in deps) {
    final dev = dep.startsWith('dev:');
    final name = dev ? dep.substring(4) : dep;
    final section = dev ? 'dev_dependencies' : 'dependencies';
    final sectionValue = parsed[section];
    if (sectionValue != null &&
        sectionValue is! YamlMap &&
        sectionValue is! Map) {
      throw FormatException('pubspec.yaml `$section` must be a mapping.');
    }
    // Keep a package's existing version and source exactly as configured.
    if (sectionValue is Map && sectionValue.containsKey(name)) {
      continue;
    }
    if (sectionValue == null) {
      missingSections.putIfAbsent(section, () => {})[name] =
          versions[name] ?? 'any';
      continue;
    }
    editor.update([section, name], versions[name] ?? 'any');
    // Refresh the parsed view for subsequent dependencies added to a missing
    // section and for validation of the edited document.
    final updated = loadYaml(editor.toString());
    if (updated is! YamlMap && updated is! Map) {
      throw FormatException('pubspec.yaml must contain a YAML mapping.');
    }
    parsed = updated;
  }
  var updatedYaml = editor.toString();
  if (missingSections.isNotEmpty) {
    final additions = StringBuffer();
    for (final entry in missingSections.entries) {
      if (updatedYaml.isNotEmpty && !updatedYaml.endsWith('\n')) {
        additions.writeln();
      }
      if (updatedYaml.isNotEmpty) additions.writeln();
      additions.writeln('${entry.key}:');
      for (final dependency in entry.value.entries) {
        additions.writeln('  ${dependency.key}: ${dependency.value}');
      }
    }
    updatedYaml = '$updatedYaml${additions.toString()}';
    // Parse once more before writing so malformed edits never replace the
    // user's manifest.
    loadYaml(updatedYaml);
  }
  f.writeAsStringSync(updatedYaml);
}

class _Files {
  final bool force;
  final bool preserveMarkers;
  final created = <String>[],
      modified = <String>[],
      skipped = <String>[],
      warnings = <String>[];
  _Files(this.force, {this.preserveMarkers = true});
  void write(String path, String content) {
    final f = File(path);
    f.parent.createSync(recursive: true);
    if (f.existsSync() && !force) {
      skipped.add(path);
      stdout.writeln('SKIP $path');
      return;
    }
    if (f.existsSync()) {
      final original = f.readAsStringSync();
      final b = File('$path.provider_cli.bak');
      b.writeAsStringSync(original);
      if (force && preserveMarkers) {
        content = _preserveMarkedEntries(original, content);
      }
      modified.add(path);
    } else {
      created.add(path);
    }
    f.writeAsStringSync(content);
    stdout.writeln('WRITE $path');
  }

  String _preserveMarkedEntries(String original, String generated) {
    final oldLines = original.split('\n');
    for (final marker in RegExp(r'// @provider_cli:[a-z-]+')
        .allMatches(generated)
        .map((match) => match.group(0)!)
        .toList()) {
      final pattern = marker.contains('imports')
          ? RegExp(r'^\s*import\s+')
          : marker.contains('path-map')
              ? RegExp(r"^\s*'[^']+':\s*'/")
              : marker.contains('name-map')
                  ? RegExp(r"^\s*'[^']+':\s*'[A-Za-z_]")
                  : marker.contains('named-routes')
                      ? RegExp(r"^\s*'[^']+':\s*\(context\)")
                      : marker.contains('path-constants')
                          ? RegExp(r"^\s*static const [A-Za-z0-9_]+\s*=\s*'/")
                          : marker.contains('name-constants')
                              ? RegExp(
                                  r"^\s*static const [A-Za-z0-9_]+\s*=\s*'[A-Za-z_]")
                              : marker.contains('di-registrations')
                                  ? RegExp(r'\bgetIt\.register')
                                  : marker.contains('go-routes')
                                      ? RegExp(r'\bGoRoute\(')
                                      : null;
      if (pattern == null) continue;
      final preserved = oldLines
          .where((line) => pattern.hasMatch(line) && !generated.contains(line))
          .toList();
      if (preserved.isNotEmpty) {
        generated =
            generated.replaceFirst(marker, '${preserved.join('\n')}\n$marker');
      }
    }
    return generated;
  }

  void inject(String path, String marker, String content) {
    final f = File(path);
    if (!f.existsSync()) {
      warnings.add('Could not integrate $path (not found)');
      return;
    }
    var s = f.readAsStringSync();
    if (!s.contains(marker)) {
      warnings.add('Could not integrate $path (marker $marker missing)');
      return;
    }
    if (s.contains(content) && !force) return;
    if (force) {
      final lines = s.split('\n');
      String? routePath;
      String? stableKey;
      String? stableValue;
      String? registrationType;
      if (marker.contains('go-routes')) {
        routePath = RegExp(r"path: '([^']+)'").firstMatch(content)?.group(1);
      } else if (marker.contains('named-routes')) {
        routePath = RegExp(r"'([^']+)':").firstMatch(content)?.group(1);
      } else if (marker.contains('path-constants')) {
        routePath = RegExp(r"= '([^']+)'").firstMatch(content)?.group(1);
      } else if (marker.contains('name-constants')) {
        stableKey = RegExp(r'static const ([A-Za-z0-9_]+)')
            .firstMatch(content)
            ?.group(1);
        stableValue = RegExp(r"= '([^']+)'").firstMatch(content)?.group(1);
      } else if (marker.contains('path-map') || marker.contains('name-map')) {
        stableKey = RegExp(r"'([^']+)':").firstMatch(content)?.group(1);
        if (marker.contains('path-map')) {
          routePath = RegExp(r": '([^']+)'").firstMatch(content)?.group(1);
        }
      } else if (marker.contains('di-registrations')) {
        registrationType = RegExp(r'register(?:LazySingleton|Factory)<([^>]+)>')
            .firstMatch(content)
            ?.group(1);
      } else if (marker.contains('route-imports')) {
        stableValue = RegExp(r"import '([^']+)'").firstMatch(content)?.group(1);
        registrationType ??=
            RegExp(r'=>([A-Z][A-Za-z0-9]*)\(').firstMatch(content)?.group(1);
      }
      if (routePath != null ||
          stableKey != null ||
          stableValue != null ||
          registrationType != null) {
        final backup = File('$path.provider_cli.bak');
        if (backup.existsSync() == false) backup.writeAsStringSync(s);
        lines.removeWhere((line) =>
            (routePath != null &&
                line.contains(routePath) &&
                (!marker.contains('named-routes') ||
                    line.contains('(context)'))) ||
            (stableKey != null &&
                line.contains(stableKey) &&
                (marker.contains('name-constants') ||
                    marker.contains('path-map') &&
                        line.contains(routePath ?? '') ||
                    marker.contains('name-map') &&
                        line.contains(": '$stableKey'"))) ||
            (stableValue != null && line.contains(stableValue)) ||
            (registrationType != null && line.contains(registrationType)));
        s = lines.join('\n');
      }
    }
    if (s.contains(content)) return;
    f.writeAsStringSync(s.replaceFirst(marker, '$content\n$marker'));
    modified.add(path);
  }

  void removeInjected(String path, String marker, bool Function(String) match) {
    final f = File(path);
    if (!f.existsSync()) return;
    final lines = f.readAsLinesSync();
    final markerIndex = lines.indexOf(marker);
    if (markerIndex < 0) {
      warnings.add('Could not update $path (marker $marker missing)');
      return;
    }
    final setupIndex = lines.lastIndexWhere(
        (line) => line.contains('setupDI') && line.contains('{'), markerIndex);
    if (setupIndex < 0) {
      warnings.add('Could not update $path (setupDI block not found)');
      return;
    }
    final remove = <int>[];
    for (var i = setupIndex + 1; i < markerIndex; i++) {
      if (match(lines[i].trim())) remove.add(i);
    }
    if (remove.isEmpty) return;
    final backup = File('$path.provider_cli.bak');
    if (!backup.existsSync()) backup.writeAsStringSync(f.readAsStringSync());
    for (final index in remove.reversed) {
      lines.removeAt(index);
    }
    f.writeAsStringSync('${lines.join('\n')}\n');
    modified.add(path);
    stdout.writeln('UPDATE $path (removed obsolete generated registrations)');
  }

  void summary() {
    stdout.writeln(
        '\n${created.length} created, ${modified.length} modified, ${skipped.length} skipped');
    for (final w in warnings) stdout.writeln('WARNING: $w');
  }
}

class _Generator {
  final String root;
  final Map<String, dynamic> c;
  final _Files fs;
  _Generator(this.root, this.c, bool force) : fs = _Files(force);
  String get lib => '$root/lib/${c['featureDirectory']}';
  String _stateClass(String p) => switch (c['architecture']) {
        'mvvm' => '${p}ViewModel',
        'mvp' => '${p}Presenter',
        _ => '${p}Controller'
      };
  String _controller(String p, {bool useCase = false}) {
    final clean = (c['architecture'] == 'clean' ||
            c['architecture'] == 'feature-first') &&
        useCase;
    final layered = c['architecture'] == 'layered' && useCase;
    final other = useCase && !clean;
    final stateClass = _stateClass(p);
    final repoImport = c['architecture'] == 'layered'
        ? "import '../data/${_snake(p)}_repository.dart';\n"
        : "import '../repositories/${_snake(p)}_repository.dart';\n";
    final imports = clean
        ? "import '../../domain/entities/${_snake(p)}_entity.dart';\nimport '../../domain/usecases/get_${_snake(p)}_use_case.dart';\n"
        : layered
            ? "import '../business/${_snake(p)}_use_case.dart';\n"
            : other
                ? '$repoImport${c['architecture'] == 'mvp' ? "import '../contracts/${_snake(p)}_view.dart';\n" : ''}'
                : '';
    final ctor = clean
        ? 'final Get${p}UseCase useCase; $stateClass(this.useCase); List<${p}Entity> items=[];'
        : layered
            ? 'final ${p}UseCase useCase; $stateClass(this.useCase);'
            : other
                ? 'final ${p}Repository repository; $stateClass(this.repository);'
                : '$stateClass(); List<dynamic> items=[];';
    final operation = clean
        ? 'items=await useCase();'
        : layered
            ? 'await useCase.execute();'
            : other
                ? c['architecture'] == 'layered'
                    ? 'await repository.fetchData();'
                    : 'await repository.fetchData();'
                : '/* Add the screen or feature operation here. */';
    final style = c['providerStyle'];
    if (c['stateManagement'] != 'provider') {
      return '''$imports
/// Framework-neutral state contract. Connect [onStateChanged] to the
/// notification mechanism selected by the application.
class $stateClass {
 $ctor
 bool isLoading=false; String? error; void Function()? onStateChanged;
 void _changed()=>onStateChanged?.call();
 Future<void> load() async { isLoading=true; error=null; _changed(); try { $operation } catch(e) { error=e.toString(); } finally { isLoading=false; _changed(); } }
}
''';
    }
    if (style == 'proxyProvider') {
      return '''import 'package:flutter/foundation.dart';
$imports
class ${p}Dependency { final String value; const ${p}Dependency(this.value); }
class $stateClass extends ChangeNotifier { $ctor bool isLoading=false; String? error; String? dependencyValue; void updateDependency(${p}Dependency dependency){ if(dependencyValue==dependency.value)return; dependencyValue=dependency.value; notifyListeners(); } void refresh(){notifyListeners();} Future<void> load() async { isLoading=true; notifyListeners(); try { $operation } catch(e) { error=e.toString(); } finally { isLoading=false; notifyListeners(); } } }
''';
    }
    if (style == 'valueNotifier')
      return '''import 'package:flutter/foundation.dart';
$imports
class $stateClass { $ctor final isLoading=ValueNotifier<bool>(false); final value=ValueNotifier<int>(0); String? error; Future<void> load() async { isLoading.value=true; try { $operation value.value++; } catch(e) { error=e.toString(); } finally { isLoading.value=false; } } void dispose(){isLoading.dispose();value.dispose();} }
''';
    final presenterInterface =
        c['architecture'] == 'mvp' ? 'implements ${p}View' : '';
    final presenterMethods = c['architecture'] == 'mvp'
        ? '@override void showLoading(bool value){isLoading=value;notifyListeners();} @override void showError(String message){error=message;notifyListeners();}'
        : '';
    return '''import 'package:flutter/foundation.dart';
$imports
class $stateClass extends ChangeNotifier $presenterInterface {
 $ctor bool isLoading=false; String? error;
 $presenterMethods
 Future<void> load() async { isLoading=true; error=null; notifyListeners(); try { $operation } catch(e) { error=e.toString(); } finally { isLoading=false; notifyListeners(); } }
}
''';
  }

  String _screen(String p, String feature, String screen) {
    final arch = c['architecture'];
    final stateClass = _stateClass(_pascal(feature));
    if (c['stateManagement'] == 'provider' &&
        c['providerStyle'] != 'valueNotifier') {
      final stateDir = switch (arch) {
        'clean' || 'feature-first' => '../controllers',
        'mvvm' => '../viewmodels',
        'mvc' => '../controllers',
        'mvp' => '../presenters',
        'layered' => '.',
        _ => '../controllers'
      };
      final suffix = arch == 'mvvm'
          ? 'view_model'
          : arch == 'mvp'
              ? 'presenter'
              : 'controller';
      final stateFile = arch == 'layered'
          ? '${feature}_controller.dart'
          : '${feature}_$suffix.dart';
      final isClean = arch == 'clean' || arch == 'feature-first';
      final content = isClean
          ? "if(controller.isLoading){return const Center(child:CircularProgressIndicator());} if(controller.error!=null){return Center(child:Text(controller.error!));} if(controller.items.isEmpty){return const Center(child:Text('No data'));} return ListView.builder(itemCount:controller.items.length,itemBuilder:(context,index)=>ListTile(title:Text(controller.items[index].id)));"
          : "if(controller.isLoading){return const Center(child:CircularProgressIndicator());} return Center(child:Text(controller.error??'$p screen'));";
      return '''import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '$stateDir/$stateFile';
class ${p}Screen extends StatefulWidget {
 const ${p}Screen({super.key});
 @override State<${p}Screen> createState()=>_${p}ScreenState();
}
class _${p}ScreenState extends State<${p}Screen> {
 @override void initState(){super.initState(); WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)context.read<$stateClass>().load();});}
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('$p')),body:Consumer<$stateClass>(builder:(context,controller,_) { $content }));
}
''';
    } else if (c['stateManagement'] == 'provider' &&
        c['providerStyle'] == 'valueNotifier') {
      final stateDir = switch (arch) {
        'mvvm' => '../viewmodels',
        'mvc' => '../controllers',
        'mvp' => '../presenters',
        'layered' => '.',
        _ => '../controllers'
      };
      final suffix = arch == 'mvvm'
          ? 'view_model'
          : arch == 'mvp'
              ? 'presenter'
              : 'controller';
      final stateFile = arch == 'layered'
          ? '${feature}_controller.dart'
          : '${feature}_$suffix.dart';
      return '''import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '$stateDir/$stateFile';
class ${p}Screen extends StatefulWidget { const ${p}Screen({super.key}); @override State<${p}Screen> createState()=>_${p}ScreenState(); }
class _${p}ScreenState extends State<${p}Screen> { @override void initState(){super.initState(); WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)context.read<$stateClass>().load();});} @override Widget build(BuildContext context) { final state=context.watch<$stateClass>(); return Scaffold(appBar:AppBar(title:const Text('$p')),body:ValueListenableBuilder<int>(valueListenable:state.value,builder:(context,value,_)=>Center(child:Text('\$value')))); } }
''';
    }
    final integrationHint = c['stateManagement'] == 'custom'
        ? 'Connect this screen to the application state mechanism and ${stateClass}.'
        : '$p screen';
    return '''import 'package:flutter/material.dart';
class ${p}Screen extends StatelessWidget { const ${p}Screen({super.key}); @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('$p')),body:const Center(child:Text('$integrationHint'))); }
''';
  }

  String _model(String p) {
    final mode = c['serialization'];
    if (mode == 'json_serializable')
      return """import 'package:json_annotation/json_annotation.dart';
part '${_snake(p)}_model.g.dart';
@JsonSerializable(explicitToJson:true)
class ${p}Details { final String city; const ${p}Details({required this.city}); factory ${p}Details.fromJson(Map<String,dynamic> json)=>_\$${p}DetailsFromJson(json); Map<String,dynamic> toJson()=>_\$${p}DetailsToJson(this); }
@JsonSerializable(explicitToJson:true)
class ${p}Model { final String id; final String? nickname; final ${p}Details? details; final List<String> tags; const ${p}Model({required this.id,this.nickname,this.details,this.tags=const []}); factory ${p}Model.fromJson(Map<String,dynamic> json)=>_\$${p}ModelFromJson(json); Map<String,dynamic> toJson()=>_\$${p}ModelToJson(this); }
""";
    if (mode == 'freezed')
      return """import 'package:freezed_annotation/freezed_annotation.dart';
part '${_snake(p)}_model.freezed.dart';
part '${_snake(p)}_model.g.dart';
@freezed
abstract class ${p}Details with _\$${p}Details { const factory ${p}Details({required String city}) = _${p}Details; factory ${p}Details.fromJson(Map<String,dynamic> json)=>_\$${p}DetailsFromJson(json); }
@freezed
abstract class ${p}Model with _\$${p}Model { const factory ${p}Model({required String id,String? nickname,${p}Details? details,@Default(<String>[]) List<String> tags}) = _${p}Model; factory ${p}Model.fromJson(Map<String,dynamic> json)=>_\$${p}ModelFromJson(json); }
""";
    return """class ${p}Details { final String city; const ${p}Details({required this.city}); factory ${p}Details.fromJson(Map<String,dynamic> json)=>${p}Details(city:json['city']?.toString()??''); Map<String,dynamic> toJson()=>{'city':city}; }
class ${p}Model { final String id; final String? nickname; final ${p}Details? details; final List<String> tags; const ${p}Model({required this.id,this.nickname,this.details,this.tags=const []}); factory ${p}Model.fromJson(Map<String,dynamic> json){final details=json['details']; final tags=json['tags']; return ${p}Model(id:json['id']?.toString()??'',nickname:json['nickname']?.toString(),details:details is Map ? ${p}Details.fromJson(Map<String,dynamic>.from(details)) : null,tags:tags is List ? tags.whereType<String>().toList() : const []);} Map<String,dynamic> toJson()=>{'id':id,'nickname':nickname,'details':details?.toJson(),'tags':tags}; }
""";
  }

  String _repository(String p) =>
      '''abstract interface class ${p}Repository { Future<void> fetchData(); }
''';
  String _implementation(String p) => '''import '${_snake(p)}_repository.dart';
class ${p}RepositoryImpl implements ${p}Repository {
 @override Future<void> fetchData() async { /* Implement API or local persistence. */ }
}
''';

  String _layeredImplementation(String p) {
    final source = c['dataSource'];
    if (source == 'none') {
      return '''import '${_snake(p)}_repository.dart';
class ${p}RepositoryImpl implements ${p}Repository { @override Future<void> fetchData() async {} }
''';
    }
    if (source == 'local') {
      return '''import '${_snake(p)}_repository.dart';
import '${_snake(p)}_local_data_source.dart';
class ${p}RepositoryImpl implements ${p}Repository { final ${p}LocalDataSource source; const ${p}RepositoryImpl(this.source); @override Future<void> fetchData() async { await source.fetch(); } }
''';
    }
    if (source == 'both') {
      return '''import '${_snake(p)}_repository.dart';
import '${_snake(p)}_remote_data_source.dart';
import '${_snake(p)}_local_data_source.dart';
class ${p}RepositoryImpl implements ${p}Repository { final ${p}RemoteDataSource remote; final ${p}LocalDataSource local; const ${p}RepositoryImpl(this.remote,this.local); @override Future<void> fetchData() async { final values=await remote.fetch(); for(final value in values){await local.save(value);} await local.fetch(); } }
''';
    }
    return '''import '${_snake(p)}_repository.dart';
import '${_snake(p)}_remote_data_source.dart';
class ${p}RepositoryImpl implements ${p}Repository { final ${p}RemoteDataSource source; const ${p}RepositoryImpl(this.source); @override Future<void> fetchData() async { await source.fetch(); } }
''';
  }

  void feature(String f) {
    final p = _pascal(f), base = '$lib/$f';
    final arch = c['architecture'];
    if (arch == 'clean' || arch == 'feature-first') {
      fs.write('$base/domain/entities/${f}_entity.dart',
          '''class ${p}Entity { final String id; const ${p}Entity({required this.id}); }
''');
      fs.write('$base/domain/repositories/${f}_repository.dart',
          "import '../entities/${f}_entity.dart';\nabstract interface class ${p}Repository { Future<List<${p}Entity>> fetch(); }\n");
      fs.write('$base/domain/usecases/get_${f}_use_case.dart',
          "import '../entities/${f}_entity.dart';\nimport '../repositories/${f}_repository.dart';\nclass Get${p}UseCase { final ${p}Repository repository; const Get${p}UseCase(this.repository); Future<List<${p}Entity>> call()=>repository.fetch(); }\n");
      fs.write('$base/data/models/${f}_model.dart', _model(p));
      if (c['dataSource'] == 'local') {
        fs.write('$base/data/datasources/${f}_local_data_source.dart',
            _localDataSource(p));
      } else if (c['dataSource'] == 'none') {
        // No data source configured.
      } else if (c['dataSource'] == 'custom') {
        fs.write('$base/data/datasources/${f}_remote_data_source.dart',
            _datasource(p));
      } else if (c['dataSource'] == 'both') {
        fs.write('$base/data/datasources/${f}_remote_data_source.dart',
            _datasource(p));
        fs.write('$base/data/datasources/${f}_local_data_source.dart',
            _localDataSource(p));
      } else if (c['dataSource'] == 'remote') {
        fs.write('$base/data/datasources/${f}_remote_data_source.dart',
            _datasource(p));
      }
      final repositoryImplementation = c['dataSource'] == 'none'
          ? "import '../../domain/entities/${f}_entity.dart';\nimport '../../domain/repositories/${f}_repository.dart';\nclass ${p}RepositoryImpl implements ${p}Repository { @override Future<List<${p}Entity>> fetch() async => <${p}Entity>[]; }\n"
          : c['dataSource'] == 'both'
              ? "import '../../domain/entities/${f}_entity.dart';\nimport '../../domain/repositories/${f}_repository.dart';\nimport '../datasources/${f}_remote_data_source.dart';\nimport '../datasources/${f}_local_data_source.dart';\nclass ${p}RepositoryImpl implements ${p}Repository { final ${p}RemoteDataSource remote; final ${p}LocalDataSource local; ${p}RepositoryImpl(this.remote,this.local); @override Future<List<${p}Entity>> fetch() async { final items=await remote.fetch(); for(final item in items){await local.save(item);} return (await local.fetch()).map((e)=>${p}Entity(id:e.id)).toList(); } }\n"
              : c['dataSource'] == 'local'
                  ? "import '../../domain/entities/${f}_entity.dart';\nimport '../../domain/repositories/${f}_repository.dart';\nimport '../datasources/${f}_local_data_source.dart';\nclass ${p}RepositoryImpl implements ${p}Repository { final ${p}LocalDataSource source; ${p}RepositoryImpl(this.source); @override Future<List<${p}Entity>> fetch() async => (await source.fetch()).map((e)=>${p}Entity(id:e.id)).toList(); }\n"
                  : "import '../../domain/entities/${f}_entity.dart';\nimport '../../domain/repositories/${f}_repository.dart';\nimport '../datasources/${f}_remote_data_source.dart';\nclass ${p}RepositoryImpl implements ${p}Repository { final ${p}RemoteDataSource source; ${p}RepositoryImpl(this.source); @override Future<List<${p}Entity>> fetch() async => (await source.fetch()).map((e)=>${p}Entity(id:e.id)).toList(); }\n";
      fs.write('$base/data/repositories/${f}_repository_impl.dart',
          repositoryImplementation);
      fs.write('$base/presentation/controllers/${f}_controller.dart',
          _controller(p, useCase: true));
      fs.write('$base/presentation/pages/${f}_screen.dart', _screen(p, f, f));
      fs.write('$base/presentation/widgets/${f}_empty_state.dart', _empty(p));
    } else if (arch == 'mvvm') {
      fs.write('$base/models/${f}_model.dart', _model(p));
      fs.write('$base/repositories/${f}_repository.dart', _repository(p));
      fs.write(
          '$base/repositories/${f}_repository_impl.dart', _implementation(p));
      fs.write('$base/viewmodels/${f}_view_model.dart',
          _controller(p, useCase: true));
      fs.write('$base/views/${f}_screen.dart', _screen(p, f, f));
      fs.write('$base/views/widgets/${f}_empty_state.dart', _empty(p));
    } else if (arch == 'mvc') {
      fs.write('$base/models/${f}_model.dart', _model(p));
      fs.write('$base/repositories/${f}_repository.dart', _repository(p));
      fs.write(
          '$base/repositories/${f}_repository_impl.dart', _implementation(p));
      fs.write('$base/controllers/${f}_controller.dart',
          _controller(p, useCase: true));
      fs.write('$base/views/${f}_screen.dart', _screen(p, f, f));
    } else if (arch == 'mvp') {
      fs.write('$base/models/${f}_model.dart', _model(p));
      fs.write('$base/contracts/${f}_view.dart',
          'abstract interface class ${p}View { void showLoading(bool value); void showError(String message); }\n');
      fs.write('$base/repositories/${f}_repository.dart', _repository(p));
      fs.write('$base/presenters/${f}_presenter.dart',
          _controller(p, useCase: true));
      fs.write('$base/views/${f}_screen.dart', _screen(p, f, f));
    } else if (arch == 'layered') {
      if (c['dataSource'] == 'local') {
        fs.write('$base/data/${f}_local_data_source.dart', _localDataSource(p));
      } else if (c['dataSource'] == 'both') {
        fs.write('$base/data/${f}_remote_data_source.dart', _datasource(p));
        fs.write('$base/data/${f}_local_data_source.dart', _localDataSource(p));
      } else if (c['dataSource'] == 'remote' || c['dataSource'] == 'custom') {
        fs.write('$base/data/${f}_remote_data_source.dart', _datasource(p));
      }
      fs.write('$base/data/${f}_model.dart', _model(p));
      fs.write('$base/data/${f}_repository.dart', _repository(p));
      fs.write(
          '$base/data/${f}_repository_impl.dart', _layeredImplementation(p));
      fs.write('$base/business/${f}_use_case.dart',
          '''import '../data/${f}_repository.dart';
class ${p}UseCase { final ${p}Repository repository; const ${p}UseCase(this.repository); Future<void> execute()=>repository.fetchData(); }
''');
      fs.write('$base/presentation/${f}_controller.dart',
          _controller(p, useCase: true));
      fs.write('$base/presentation/${f}_screen.dart', _screen(p, f, f));
    } else {
      throw FormatException('Unsupported architecture $arch');
    }
    _integrate(f, p);
  }

  String _localDataSource(String p) => c['dataSource'] == 'both'
      ? '''import '${_snake(p)}_remote_data_source.dart';
class ${p}LocalDataSource { final List<${p}Dto> _cache=[]; Future<List<${p}Dto>> fetch()=>Future.value(List.unmodifiable(_cache)); Future<void> save(${p}Dto value) async { _cache.removeWhere((e)=>e.id==value.id); _cache.add(value); } Future<void> clear() async => _cache.clear(); }
'''
      : '''class ${p}LocalDataSource { final List<${p}Dto> _cache=[]; Future<List<${p}Dto>> fetch()=>Future.value(List.unmodifiable(_cache)); Future<void> save(${p}Dto value) async { _cache.removeWhere((e)=>e.id==value.id); _cache.add(value); } Future<void> clear() async => _cache.clear(); }
class ${p}Dto { final String id; const ${p}Dto({required this.id}); }
''';
  String _datasource(String p) {
    final net = c['networking'];
    if (c['dataSource'] == 'local')
      return '''class ${p}LocalDataSource { final List<${p}Dto> _items=[]; Future<List<${p}Dto>> fetch() async=>List.unmodifiable(_items); Future<void> save(${p}Dto value) async { _items.removeWhere((e)=>e.id==value.id); _items.add(value); } }
class ${p}Dto { final String id; const ${p}Dto({required this.id}); }
''';
    if ((c['dataSource'] == 'remote' || c['dataSource'] == 'both') &&
        net == 'dio' &&
        c['dataSource'] != 'none' &&
        c['dataSource'] != 'custom')
      return '''import 'package:dio/dio.dart';
class ${p}RemoteDataSource { final Dio dio; ${p}RemoteDataSource(this.dio); Future<List<${p}Dto>> fetch() async { final response=await dio.get('${_snake(p)}'); final data=response.data; if(data is! List) return <${p}Dto>[]; return data.whereType<Map<String,dynamic>>().map(${p}Dto.fromJson).toList(); } }
class ${p}Dto { final String id; const ${p}Dto({required this.id}); factory ${p}Dto.fromJson(Map<String,dynamic> json)=>${p}Dto(id:json['id']?.toString()??''); }
''';
    if ((c['dataSource'] == 'remote' || c['dataSource'] == 'both') &&
        net == 'http' &&
        c['dataSource'] != 'none' &&
        c['dataSource'] != 'custom')
      return '''import 'dart:convert';
import 'package:http/http.dart' as http;
class ${p}RemoteDataSource { final http.Client client; final Uri baseUri; ${p}RemoteDataSource(this.client,this.baseUri); Future<List<${p}Dto>> fetch() async { final response=await client.get(baseUri.resolve('${_snake(p)}')); if(response.statusCode<200||response.statusCode>=300) { throw Exception('HTTP \${response.statusCode}'); } final body=jsonDecode(response.body); if(body is! List) { return <${p}Dto>[]; } return body.whereType<Map<String,dynamic>>().map(${p}Dto.fromJson).toList(); } }
class ${p}Dto { final String id; const ${p}Dto({required this.id}); factory ${p}Dto.fromJson(Map<String,dynamic> json)=>${p}Dto(id:json['id']?.toString()??''); }
''';
    if (c['networking'] == 'none' ||
        c['networking'] == 'custom' ||
        c['dataSource'] == 'custom')
      return '''abstract interface class ${p}RemoteDataSource { Future<List<${p}Dto>> fetch(); }
class ${p}Dto { final String id; const ${p}Dto({required this.id}); }
''';
    return '''class ${p}RemoteDataSource { Future<List<${p}Dto>> fetch() async => <${p}Dto>[]; }
class ${p}Dto { final String id; const ${p}Dto({required this.id}); }
''';
  }

  String _empty(String p) => '''import 'package:flutter/material.dart';
class ${p}EmptyState extends StatelessWidget { const ${p}EmptyState({super.key}); @override Widget build(BuildContext context)=>const Center(child:Text('No data')); }
''';
  void screen(String name, String feature,
      {required bool withState,
      bool withRepository = false,
      bool withUseCase = false,
      bool withModel = false,
      bool withDatasource = false,
      bool withEntity = false}) {
    final p = _pascal(name), base = '$lib/$feature', arch = c['architecture'];
    final dir = switch (arch) {
      'clean' || 'feature-first' => 'presentation/pages',
      'mvvm' => 'views',
      'mvc' => 'views',
      'mvp' => 'views',
      'layered' => 'presentation',
      _ => 'presentation/pages'
    };
    if ((withEntity || withUseCase) &&
        (arch == 'clean' || arch == 'feature-first')) {
      final entity = File('$base/domain/entities/${feature}_entity.dart');
      if (!entity.existsSync()) {
        fs.write(entity.path,
            "class ${_pascal(feature)}Entity { final String id; const ${_pascal(feature)}Entity({required this.id}); }\n");
      }
    }
    if (withModel) {
      final modelDir = (arch == 'clean' || arch == 'feature-first')
          ? 'data/models'
          : 'models';
      fs.write('$base/$modelDir/${name}_model.dart', _model(p));
    }
    if (withDatasource && c['dataSource'] != 'none') {
      final dsDir = (arch == 'clean' || arch == 'feature-first')
          ? 'data/datasources'
          : arch == 'layered'
              ? 'data'
              : 'services';
      fs.write('$base/$dsDir/${name}_remote_data_source.dart', _datasource(p));
    }
    if (withRepository || withUseCase) {
      final cleanArch = arch == 'clean' || arch == 'feature-first';
      if (cleanArch) {
        final repo =
            File('$base/domain/repositories/${feature}_repository.dart');
        if (!repo.existsSync()) {
          fs.write(repo.path,
              "import '../entities/${feature}_entity.dart';\nabstract interface class ${_pascal(feature)}Repository { Future<List<${_pascal(feature)}Entity>> fetch(); }\n");
        }
        final impl =
            File('$base/data/repositories/${feature}_repository_impl.dart');
        if (!impl.existsSync()) {
          fs.write(impl.path,
              "import '../../domain/entities/${feature}_entity.dart';\nimport '../../domain/repositories/${feature}_repository.dart';\nimport '../datasources/${feature}_remote_data_source.dart';\nclass ${_pascal(feature)}RepositoryImpl implements ${_pascal(feature)}Repository { final ${_pascal(feature)}RemoteDataSource source; ${_pascal(feature)}RepositoryImpl(this.source); @override Future<List<${_pascal(feature)}Entity>> fetch() async => (await source.fetch()).map((e)=>${_pascal(feature)}Entity(id:e.id)).toList(); }\n");
        }
      } else {
        final repoDir = arch == 'layered' ? 'data' : 'repositories';
        fs.write('$base/$repoDir/${name}_repository.dart', _repository(p));
        fs.write(
            '$base/$repoDir/${name}_repository_impl.dart', _implementation(p));
      }
    }
    if (withUseCase && (arch == 'clean' || arch == 'feature-first'))
      fs.write('$base/domain/usecases/get_${feature}_use_case.dart',
          "import '../entities/${feature}_entity.dart';\nimport '../repositories/${feature}_repository.dart';\nclass Get${_pascal(feature)}UseCase { final ${_pascal(feature)}Repository repository; const Get${_pascal(feature)}UseCase(this.repository); Future<List<${_pascal(feature)}Entity>> call()=>repository.fetch(); }\n");
    fs.write('$base/$dir/${name}_screen.dart', _screen(p, feature, name));
    if (withState && c['stateManagement'] == 'provider') {
      final stateDir = switch (arch) {
        'clean' || 'feature-first' => 'presentation/controllers',
        'mvvm' => 'viewmodels',
        'mvc' => 'controllers',
        'mvp' => 'presenters',
        'layered' => 'presentation',
        _ => 'presentation/controllers'
      };
      final suffix = arch == 'mvvm'
          ? 'view_model'
          : arch == 'mvp'
              ? 'presenter'
              : 'controller';
      final stateFile = '$base/$stateDir/${feature}_$suffix.dart';
      if (!File(stateFile).existsSync() || fs.force) {
        final cleanArch = arch == 'clean' || arch == 'feature-first';
        final hasFeatureUseCase = cleanArch &&
            File('$base/domain/usecases/get_${feature}_use_case.dart')
                .existsSync();
        fs.write(
            stateFile,
            _controller(_pascal(feature),
                useCase: withUseCase || hasFeatureUseCase));
      }
      // Feature generation owns shared dependency registrations.
    }
    _integrateRoute(feature, name, p, dir);
  }

  void _integrate(String f, String p) {
    final di = '$root/lib/core/di/injection.dart';
    if ((c['dependencyInjection'] == 'getit' ||
            c['dependencyInjection'] == 'getit-injectable') &&
        File(di).existsSync()) {
      if (c['architecture'] == 'clean' ||
          c['architecture'] == 'feature-first') {
        if (c['dataSource'] == 'remote' ||
            c['dataSource'] == 'both' ||
            c['dataSource'] == 'custom') {
          fs.inject(di, '// @provider_cli:di-imports',
              "import '../../${c['featureDirectory']}/$f/data/datasources/${f}_remote_data_source.dart';");
        }
        fs.inject(di, '// @provider_cli:di-imports',
            "import '../../${c['featureDirectory']}/$f/data/repositories/${f}_repository_impl.dart';");
        fs.inject(di, '// @provider_cli:di-imports',
            "import '../../${c['featureDirectory']}/$f/domain/repositories/${f}_repository.dart';");
        fs.inject(di, '// @provider_cli:di-imports',
            "import '../../${c['featureDirectory']}/$f/domain/usecases/get_${f}_use_case.dart';");
        fs.inject(di, '// @provider_cli:di-imports',
            "import '../../${c['featureDirectory']}/$f/presentation/controllers/${f}_controller.dart';");
        final remoteSource = c['networking'] == 'dio'
            ? '${p}RemoteDataSource(getIt<ApiClient>().dio)'
            : c['networking'] == 'http'
                ? "${p}RemoteDataSource(getIt<ApiClient>().client,getIt<ApiClient>().uri(''))"
                : '${p}RemoteDataSource()';
        final hasConcreteRemoteSource =
            c['networking'] != 'custom' && c['networking'] != 'none';
        if (!hasConcreteRemoteSource || c['dataSource'] == 'custom') {
          fs.removeInjected(
              di,
              '// @provider_cli:di-registrations',
              (line) =>
                  line.startsWith(
                      'getIt.registerLazySingleton<${p}RemoteDataSource>') &&
                  line.contains('=>${p}RemoteDataSource('));
        }
        if ((c['dataSource'] == 'remote' || c['dataSource'] == 'both') &&
            hasConcreteRemoteSource) {
          fs.inject(di, '// @provider_cli:di-registrations',
              "getIt.registerLazySingleton<${p}RemoteDataSource>(()=>$remoteSource);");
        }
        if (c['dataSource'] == 'local' || c['dataSource'] == 'both') {
          fs.inject(di, '// @provider_cli:di-imports',
              "import '../../${c['featureDirectory']}/$f/data/datasources/${f}_local_data_source.dart';");
          fs.inject(di, '// @provider_cli:di-registrations',
              "getIt.registerLazySingleton<${p}LocalDataSource>(()=>${p}LocalDataSource());");
        }
        final repositoryArgs = c['dataSource'] == 'both'
            ? 'getIt<${p}RemoteDataSource>(),getIt<${p}LocalDataSource>()'
            : c['dataSource'] == 'local'
                ? 'getIt<${p}LocalDataSource>()'
                : c['dataSource'] == 'none'
                    ? ''
                    : 'getIt<${p}RemoteDataSource>()';
        if (c['dataSource'] == 'custom' ||
            ((c['networking'] == 'custom' || c['networking'] == 'none') &&
                (c['dataSource'] == 'remote' || c['dataSource'] == 'both'))) {
          stdout.writeln(
              'Custom datasource contract generated for $p. Register a concrete ${p}RemoteDataSource implementation in setupDI before resolving ${p}Repository.');
        }
        fs.inject(di, '// @provider_cli:di-registrations',
            "getIt.registerLazySingleton<${p}Repository>(()=>${p}RepositoryImpl($repositoryArgs));");
        fs.inject(di, '// @provider_cli:di-registrations',
            "getIt.registerFactory(()=>Get${p}UseCase(getIt<${p}Repository>()));");
        fs.inject(di, '// @provider_cli:di-registrations',
            "getIt.registerFactory(()=>${_stateClass(p)}(getIt<Get${p}UseCase>()));");
      } else if (c['architecture'] == 'layered') {
        _integrateLayeredDI(f, p, di);
      } else {
        final repoDir =
            c['architecture'] == 'layered' ? 'data' : 'repositories';
        final stateDir = switch (c['architecture']) {
          'mvvm' => 'viewmodels',
          'mvc' => 'controllers',
          'mvp' => 'presenters',
          'layered' => 'presentation',
          _ => 'controllers'
        };
        final stateSuffix = c['architecture'] == 'mvvm'
            ? 'view_model'
            : c['architecture'] == 'mvp'
                ? 'presenter'
                : 'controller';
        fs.inject(di, '// @provider_cli:di-imports',
            "import '../../${c['featureDirectory']}/$f/$repoDir/${f}_repository.dart';");
        fs.inject(di, '// @provider_cli:di-imports',
            "import '../../${c['featureDirectory']}/$f/$repoDir/${f}_repository_impl.dart';");
        fs.inject(di, '// @provider_cli:di-imports',
            "import '../../${c['featureDirectory']}/$f/$stateDir/${f}_$stateSuffix.dart';");
        fs.inject(di, '// @provider_cli:di-registrations',
            "getIt.registerLazySingleton<${p}Repository>(()=>${p}RepositoryImpl());");
        fs.inject(di, '// @provider_cli:di-registrations',
            "getIt.registerFactory(()=>${_stateClass(p)}(getIt<${p}Repository>()));");
      }
    }
    if (c['routing'] == 'go_router' ||
        c['routing'] == 'named' ||
        c['routing'] == 'imperative') {
      final route = c['routing'] == 'go_router'
          ? '$root/lib/core/routes/app_router.dart'
          : '$root/lib/core/routes/app_routes.dart';
      final dir = switch (c['architecture']) {
        'mvvm' => 'views',
        'mvc' => 'views',
        'mvp' => 'views',
        'layered' => 'presentation',
        _ => 'presentation/pages'
      };
      if (File(route).existsSync()) _integrateRoute(f, f, p, dir);
    }
  }

  void _integrateLayeredDI(String feature, String p, String di) {
    final dataDir = "../../${c['featureDirectory']}/$feature/data";
    final remoteConfigured = c['dataSource'] == 'remote' ||
        c['dataSource'] == 'both' ||
        c['dataSource'] == 'custom';
    final localConfigured =
        c['dataSource'] == 'local' || c['dataSource'] == 'both';
    final remoteConcrete =
        c['networking'] != 'custom' && c['networking'] != 'none';

    if (remoteConfigured) {
      fs.inject(di, '// @provider_cli:di-imports',
          "import '$dataDir/${feature}_remote_data_source.dart';");
    }
    if (localConfigured) {
      fs.inject(di, '// @provider_cli:di-imports',
          "import '$dataDir/${feature}_local_data_source.dart';");
    }
    fs.inject(di, '// @provider_cli:di-imports',
        "import '$dataDir/${feature}_repository.dart';");
    fs.inject(di, '// @provider_cli:di-imports',
        "import '$dataDir/${feature}_repository_impl.dart';");
    fs.inject(di, '// @provider_cli:di-imports',
        "import '../../${c['featureDirectory']}/$feature/business/${feature}_use_case.dart';");
    fs.inject(di, '// @provider_cli:di-imports',
        "import '../../${c['featureDirectory']}/$feature/presentation/${feature}_controller.dart';");

    if (!remoteConcrete || c['dataSource'] == 'custom') {
      fs.removeInjected(
          di,
          '// @provider_cli:di-registrations',
          (line) =>
              line.startsWith(
                  'getIt.registerLazySingleton<${p}RemoteDataSource>') &&
              line.contains('=>${p}RemoteDataSource('));
    }
    if (remoteConfigured && remoteConcrete && c['dataSource'] != 'custom') {
      final remoteSource = c['networking'] == 'dio'
          ? '${p}RemoteDataSource(getIt<ApiClient>().dio)'
          : c['networking'] == 'http'
              ? "${p}RemoteDataSource(getIt<ApiClient>().client,getIt<ApiClient>().uri(''))"
              : '${p}RemoteDataSource()';
      fs.inject(di, '// @provider_cli:di-registrations',
          'getIt.registerLazySingleton<${p}RemoteDataSource>(()=>$remoteSource);');
    }
    if (localConfigured) {
      fs.inject(di, '// @provider_cli:di-registrations',
          'getIt.registerLazySingleton<${p}LocalDataSource>(()=>${p}LocalDataSource());');
    }

    final repositoryArgs = c['dataSource'] == 'both'
        ? 'getIt<${p}RemoteDataSource>(),getIt<${p}LocalDataSource>()'
        : c['dataSource'] == 'local'
            ? 'getIt<${p}LocalDataSource>()'
            : c['dataSource'] == 'none'
                ? ''
                : 'getIt<${p}RemoteDataSource>()';
    fs.inject(di, '// @provider_cli:di-registrations',
        'getIt.registerLazySingleton<${p}Repository>(()=>${p}RepositoryImpl($repositoryArgs));');
    fs.inject(di, '// @provider_cli:di-registrations',
        'getIt.registerFactory(()=>${p}UseCase(getIt<${p}Repository>()));');
    fs.inject(di, '// @provider_cli:di-registrations',
        'getIt.registerFactory(()=>${p}Controller(getIt<${p}UseCase>()));');

    if (remoteConfigured && (!remoteConcrete || c['dataSource'] == 'custom')) {
      stdout.writeln(
          'Custom datasource contract generated for $p. Register a concrete ${p}RemoteDataSource implementation before resolving ${p}Repository.');
    }
  }

  void _integrateRoute(String f, String n, String p, String dir) {
    if (c['routing'] == 'imperative') {
      fs.inject(
          '$root/lib/core/routes/app_routes.dart',
          '// @provider_cli:imperative-helpers',
          '''static Future<T?> push<T>(BuildContext context, String route, {Object? arguments}) => Navigator.of(context).pushNamed<T>(route, arguments: arguments);
 static Future<T?> replace<T, TO extends Object?>(BuildContext context, String route, {TO? result, Object? arguments}) => Navigator.of(context).pushReplacementNamed<T, TO>(route, result: result, arguments: arguments);
 static void pop<T extends Object?>(BuildContext context, [T? result]) => Navigator.of(context).pop<T>(result);''');
    }
    final constants = '$root/lib/core/routes/route_constants.dart';
    if (c['navigationStyle'] == 'paths' || c['navigationStyle'] == 'both')
      fs.inject(constants, '// @provider_cli:path-constants',
          "static const ${_camel('${f}_$n')} = '/$f/$n';");
    if (c['navigationStyle'] == 'names' || c['navigationStyle'] == 'both')
      fs.inject(constants, '// @provider_cli:name-constants',
          "static const ${_camel('${f}_$n')} = '${f}_$n';");
    if ((c['routing'] == 'named' || c['routing'] == 'imperative') &&
        (c['navigationStyle'] == 'paths' || c['navigationStyle'] == 'both')) {
      fs.inject('$root/lib/core/routes/app_routes.dart',
          '// @provider_cli:path-map', "'${f}_$n': '/$f/$n',");
    }
    if ((c['routing'] == 'named' || c['routing'] == 'imperative') &&
        (c['navigationStyle'] == 'names' || c['navigationStyle'] == 'both')) {
      fs.inject('$root/lib/core/routes/app_routes.dart',
          '// @provider_cli:name-map', "'${f}_$n': '${f}_$n',");
    }
    if (c['routing'] == 'go_router') {
      final route = '$root/lib/core/routes/app_router.dart';
      final routeScreen = '${_snake('${f}_${n}_route')}.${p}Screen';
      fs.inject(route, '// @provider_cli:route-imports',
          "import '../../${c['featureDirectory']}/$f/$dir/${n}_screen.dart' as ${_snake('${f}_${n}_route')};");
      if (c['stateManagement'] == 'provider' &&
          (c['dependencyInjection'] == 'getit' ||
              c['dependencyInjection'] == 'getit-injectable')) {
        final stateDir = switch (c['architecture']) {
          'mvvm' => 'viewmodels',
          'mvc' => 'controllers',
          'mvp' => 'presenters',
          'layered' => 'presentation',
          _ => 'presentation/controllers'
        };
        final suffix = c['architecture'] == 'mvvm'
            ? 'view_model'
            : c['architecture'] == 'mvp'
                ? 'presenter'
                : 'controller';
        fs.inject(route, '// @provider_cli:route-imports',
            "import '../../${c['featureDirectory']}/$f/$stateDir/${f}_$suffix.dart';");
        fs.inject(route, '// @provider_cli:route-imports',
            "import 'package:provider/provider.dart';");
        fs.inject(route, '// @provider_cli:route-imports',
            "import '../di/injection.dart';");
        final stateType = _stateClass(_pascal(f));
        final providerWidget = c['providerStyle'] == 'proxyProvider'
            ? 'Provider<${_pascal(f)}Dependency>.value(value:const ${_pascal(f)}Dependency("generated"),child:ChangeNotifierProxyProvider<${_pascal(f)}Dependency,$stateType>(create: (_) => getIt<$stateType>(), update: (_,dependency,previous){final state=previous??getIt<$stateType>();state.updateDependency(dependency);return state;}, child: const $routeScreen()))'
            : c['providerStyle'] == 'valueNotifier'
                ? 'Provider<$stateType>(create: (_) => getIt<$stateType>(),dispose:(_,state)=>state.dispose(),child:const $routeScreen())'
                : 'ChangeNotifierProvider<$stateType>(create: (_) => getIt<$stateType>(), child: const $routeScreen())';
        if (c['providerStyle'] == 'proxyProvider') {
          fs.inject(
              route,
              '// @provider_cli:route-imports',
              "import '../../${c['featureDirectory']}/$f/$stateDir/${f}_${c['architecture'] == 'mvvm' ? 'view_model' : c['architecture'] == 'mvp' ? 'presenter' : 'controller'}.dart';");
          fs.inject(route, '// @provider_cli:route-imports',
              "import 'package:provider/provider.dart';");
          fs.inject(route, '// @provider_cli:route-imports',
              "import '../di/injection.dart';");
        }
        fs.inject(route, '// @provider_cli:go-routes',
            "GoRoute(path: '/$f/$n', name: '${f}_$n', builder: (context,state)=>$providerWidget),");
      } else {
        fs.inject(route, '// @provider_cli:go-routes',
            "GoRoute(path: '/$f/$n', name: '${f}_$n', builder: (context,state)=>const $routeScreen()),");
      }
    } else if (c['routing'] == 'named' || c['routing'] == 'imperative') {
      final route = '$root/lib/core/routes/app_routes.dart';
      final routeScreen = '${_snake('${f}_${n}_route')}.${p}Screen';
      fs.inject(route, '// @provider_cli:route-imports',
          "import '../../${c['featureDirectory']}/$f/$dir/${n}_screen.dart' as ${_snake('${f}_${n}_route')};");
      var builder = "(context)=>const $routeScreen()";
      if (c['stateManagement'] == 'provider' &&
          (c['dependencyInjection'] == 'getit' ||
              c['dependencyInjection'] == 'getit-injectable')) {
        final stateDir = switch (c['architecture']) {
          'mvvm' => 'viewmodels',
          'mvc' => 'controllers',
          'mvp' => 'presenters',
          'layered' => 'presentation',
          _ => 'presentation/controllers'
        };
        final suffix = c['architecture'] == 'mvvm'
            ? 'view_model'
            : c['architecture'] == 'mvp'
                ? 'presenter'
                : 'controller';
        fs.inject(route, '// @provider_cli:route-imports',
            "import '../../${c['featureDirectory']}/$f/$stateDir/${f}_$suffix.dart';");
        fs.inject(route, '// @provider_cli:route-imports',
            "import 'package:provider/provider.dart';");
        fs.inject(route, '// @provider_cli:route-imports',
            "import '../di/injection.dart';");
        final stateType = _stateClass(_pascal(f));
        builder = c['providerStyle'] == 'proxyProvider'
            ? "(context)=>Provider<${_pascal(f)}Dependency>.value(value:const ${_pascal(f)}Dependency('generated'),child:ChangeNotifierProxyProvider<${_pascal(f)}Dependency,$stateType>(create:(_)=>getIt<$stateType>(),update:(_,dependency,previous){final state=previous??getIt<$stateType>();state.updateDependency(dependency);return state;},child:const $routeScreen()))"
            : c['providerStyle'] == 'valueNotifier'
                ? "(context)=>Provider<$stateType>(create:(_)=>getIt<$stateType>(),dispose:(_,state)=>state.dispose(),child:const $routeScreen())"
                : "(context)=>ChangeNotifierProvider<$stateType>(create:(_)=>getIt<$stateType>(),child:const $routeScreen())";
      }
      fs.inject(route, '// @provider_cli:named-routes', "'/$f/$n': $builder,");
    }
  }

  void finish() => fs.summary();
}
