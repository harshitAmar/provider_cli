import 'dart:convert';
import 'dart:io';

import 'package:provider_cli/provider_cli.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

void main() {
  late Directory project;
  late Directory originalDirectory;

  setUp(() {
    originalDirectory = Directory.current;
    project = Directory.systemTemp.createTempSync('provider_cli_test_');
    Directory('${project.path}/lib').createSync();
    File('${project.path}/pubspec.yaml').writeAsStringSync('name: fixture\n');
    File('${project.path}/.provider_cli.json').writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert({
        'version': 1,
        'architecture': 'clean',
        'stateManagement': 'provider',
        'providerStyle': 'changeNotifier',
        'networking': 'none',
        'routing': 'none',
        'navigationStyle': 'none',
        'dependencyInjection': 'none',
        'dataSource': 'none',
        'serialization': 'manual',
        'featureDirectory': 'features',
      }),
    );
    Directory.current = project;
  });

  tearDown(() {
    Directory.current = originalDirectory;
    project.deleteSync(recursive: true);
    exitCode = 0;
  });

  test('feature screens consume shared feature state', () async {
    await runCLI(['create', 'feature', 'auth']);
    await runCLI(['create', 'screen', 'login', '--feature', 'auth']);

    final screen = File(
      '${project.path}/lib/features/auth/presentation/pages/login_screen.dart',
    ).readAsStringSync();
    expect(screen, contains("import '../controllers/auth_controller.dart';"));
    expect(screen, contains('context.read<AuthController>()'));
    expect(
        File(
          '${project.path}/lib/features/auth/presentation/controllers/auth_controller.dart',
        ).existsSync(),
        isTrue);
  });

  test('generated HTTP datasource and screen satisfy linted control flow',
      () async {
    final configFile = File('${project.path}/.provider_cli.json');
    final config =
        jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
    config['networking'] = 'http';
    config['dataSource'] = 'remote';
    configFile.writeAsStringSync(jsonEncode(config));

    await runCLI(['create', 'feature', 'auth']);

    final dataSource = File(
      '${project.path}/lib/features/auth/data/datasources/auth_remote_data_source.dart',
    ).readAsStringSync();
    final screen = File(
      '${project.path}/lib/features/auth/presentation/pages/auth_screen.dart',
    ).readAsStringSync();
    expect(dataSource, contains('if(response.statusCode<200||'));
    expect(dataSource, contains('>=300) { throw Exception('));
    expect(dataSource, contains('if(body is! List) {'));
    expect(screen, contains('if(controller.isLoading){'));
    expect(screen, contains('if(controller.error!=null){'));
    expect(screen, contains('if(controller.items.isEmpty){'));
  });

  test('force regeneration backs up the original generated file', () async {
    await runCLI(['create', 'feature', 'auth']);
    final model = File(
      '${project.path}/lib/features/auth/data/models/auth_model.dart',
    );
    model.writeAsStringSync('customized');

    await runCLI(['create', 'feature', 'auth', '--force']);

    expect(File('${model.path}.provider_cli.bak').readAsStringSync(),
        'customized');
    expect(model.readAsStringSync(), contains('class AuthModel'));
  });

  test('force generation preserves named path maps', () async {
    final configFile = File('${project.path}/.provider_cli.json');
    final config =
        jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
    config['routing'] = 'named';
    config['navigationStyle'] = 'both';
    config['dependencyInjection'] = 'none';
    configFile.writeAsStringSync(jsonEncode(config));
    final routes = File('${project.path}/lib/core/routes/app_routes.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('''import 'package:flutter/widgets.dart';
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
 // @provider_cli:imperative-helpers
}
''');
    File('${project.path}/lib/core/routes/route_constants.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('''class AppRoutePaths {
  // @provider_cli:path-constants
}
class AppRouteNames {
  // @provider_cli:name-constants
}
''');
    await runCLI(['create', 'feature', 'auth']);
    await runCLI(['create', 'screen', 'login', '--feature', 'auth', '--force']);
    await runCLI(['create', 'screen', 'login', '--feature', 'auth', '--force']);

    expect(routes.readAsStringSync(), contains("'auth_login': '/auth/login'"));
    expect(routes.readAsStringSync(), contains("'/auth/login': (context)"));
    expect(routes.readAsStringSync(), contains('as auth_login_route'));
    expect("'/auth/login': (context)".allMatches(routes.readAsStringSync()),
        hasLength(1));
  });

  test('imperative routing generates push replacement and back helpers',
      () async {
    final configFile = File('${project.path}/.provider_cli.json');
    final config =
        jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
    config['routing'] = 'imperative';
    config['navigationStyle'] = 'both';
    configFile.writeAsStringSync(jsonEncode(config));

    await runCLI(['create', 'feature', 'auth']);
    final routes = File('${project.path}/lib/core/routes/app_routes.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('''import 'package:flutter/widgets.dart';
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
 // @provider_cli:imperative-helpers
}
''');
    await runCLI(['create', 'screen', 'first', '--feature', 'auth']);

    final generated = routes.readAsStringSync();
    expect(generated, contains('static Future<T?> push<T>'));
    expect(generated, contains('Navigator.of(context).pushNamed<T>'));
    expect(generated, contains('pushReplacementNamed<T, TO>'));
    expect(generated, contains('Navigator.of(context).pop<T>'));
  });

  test('invalid configuration values are rejected', () async {
    final configFile = File('${project.path}/.provider_cli.json');
    final config =
        jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
    config['architecture'] = 'made-up';
    configFile.writeAsStringSync(jsonEncode(config));

    await runCLI(['create', 'feature', 'auth']);

    expect(exitCode, isNonZero);
  });

  for (final style in ['changeNotifier', 'valueNotifier', 'proxyProvider']) {
    test('$style generates screen consumption and a matching state class',
        () async {
      final configFile = File('${project.path}/.provider_cli.json');
      final config =
          jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
      config['providerStyle'] = style;
      configFile.writeAsStringSync(jsonEncode(config));
      await runCLI(['create', 'feature', 'auth']);
      await runCLI(['create', 'screen', 'login', '--feature', 'auth']);

      final controller = File(
              '${project.path}/lib/features/auth/presentation/controllers/auth_controller.dart')
          .readAsStringSync();
      final screen = File(
              '${project.path}/lib/features/auth/presentation/pages/login_screen.dart')
          .readAsStringSync();
      if (style == 'changeNotifier') {
        expect(controller, contains('extends ChangeNotifier'));
        expect(controller, contains('notifyListeners()'));
        expect(screen, contains('Consumer<AuthController>'));
        expect(screen, contains('context.read<AuthController>()'));
      } else if (style == 'valueNotifier') {
        expect(controller, contains('ValueNotifier<int>'));
        expect(controller, contains('value.value++'));
        expect(controller, contains('void dispose()'));
        expect(screen, contains('ValueListenableBuilder<int>'));
      } else {
        expect(controller, contains('AuthDependency'));
        expect(controller, contains('updateDependency'));
        expect(controller, contains('extends ChangeNotifier'));
      }
    });
  }

  test(
      'custom state mode avoids Provider and exposes a framework neutral contract',
      () async {
    final configFile = File('${project.path}/.provider_cli.json');
    final config =
        jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
    config['stateManagement'] = 'custom';
    config['providerStyle'] = 'custom';
    configFile.writeAsStringSync(jsonEncode(config));
    await runCLI(['create', 'feature', 'auth']);
    await runCLI(['create', 'screen', 'login', '--feature', 'auth']);
    final controller = File(
        '${project.path}/lib/features/auth/presentation/controllers/auth_controller.dart');
    expect(controller.existsSync(), isTrue);
    expect(controller.readAsStringSync(), contains('class AuthController'));
    expect(controller.readAsStringSync(), contains('onStateChanged'));
    expect(controller.readAsStringSync(), isNot(contains('ChangeNotifier')));
    expect(controller.readAsStringSync(), isNot(contains('notifyListeners')));
    expect(controller.readAsStringSync(), isNot(contains('package:flutter')));
    final screen = File(
        '${project.path}/lib/features/auth/presentation/pages/login_screen.dart');
    expect(screen.readAsStringSync(), contains('Connect this screen'));
    expect(screen.readAsStringSync(), isNot(contains('package:provider')));
    expect(File('${project.path}/pubspec.yaml').readAsStringSync(),
        isNot(contains('provider:')));
  });

  test('custom datasource DI leaves interface binding to the application',
      () async {
    final configFile = File('${project.path}/.provider_cli.json');
    final config =
        jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
    config['dependencyInjection'] = 'getit';
    config['dataSource'] = 'custom';
    configFile.writeAsStringSync(jsonEncode(config));
    final di = File('${project.path}/lib/core/di/injection.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('''import 'package:get_it/get_it.dart';
// @provider_cli:di-imports
final getIt=GetIt.instance;
Future<void> setupDI() async {
// @provider_cli:di-registrations
}
''');

    await runCLI(['create', 'feature', 'auth']);

    final registration = di.readAsStringSync();
    expect(registration, contains('getIt<AuthRemoteDataSource>()'));
    expect(registration, isNot(contains('AuthRemoteDataSource()')));
    expect(registration,
        isNot(contains('registerLazySingleton<AuthRemoteDataSource>')));
    final source = File(
        '${project.path}/lib/features/auth/data/datasources/auth_remote_data_source.dart');
    expect(source.readAsStringSync(), contains('abstract interface class'));
    final implementation = File(
        '${project.path}/lib/features/auth/data/repositories/auth_repository_impl.dart');
    expect(implementation.readAsStringSync(), contains('this.source'));
  });

  test('layered generation wires controller through its use case', () async {
    final configFile = File('${project.path}/.provider_cli.json');
    final config =
        jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
    config['architecture'] = 'layered';
    config['dependencyInjection'] = 'getit';
    configFile.writeAsStringSync(jsonEncode(config));
    final di = File('${project.path}/lib/core/di/injection.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('''import 'package:get_it/get_it.dart';
// @provider_cli:di-imports
final getIt=GetIt.instance;
Future<void> setupDI() async {
// @provider_cli:di-registrations
}
''');

    await runCLI(['create', 'feature', 'auth']);

    final controller = File(
        '${project.path}/lib/features/auth/presentation/auth_controller.dart');
    expect(controller.readAsStringSync(),
        contains('../business/auth_use_case.dart'));
    expect(controller.readAsStringSync(), contains('await useCase.execute()'));
    expect(controller.readAsStringSync(),
        isNot(contains('AuthRepository repository')));
    expect(
        File('${project.path}/lib/features/auth/data/auth_model.dart')
            .existsSync(),
        isTrue);
    expect(di.readAsStringSync(),
        contains('AuthUseCase(getIt<AuthRepository>())'));
    expect(di.readAsStringSync(),
        contains('AuthController(getIt<AuthUseCase>())'));
  });

  test('MVP presenter implements and publishes its view contract', () async {
    final configFile = File('${project.path}/.provider_cli.json');
    final config =
        jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
    config['architecture'] = 'mvp';
    configFile.writeAsStringSync(jsonEncode(config));

    await runCLI(['create', 'feature', 'auth']);

    final presenter =
        File('${project.path}/lib/features/auth/presenters/auth_presenter.dart')
            .readAsStringSync();
    expect(presenter, contains("import '../contracts/auth_view.dart';"));
    expect(presenter, contains('implements AuthView'));
    expect(presenter, contains('showLoading(bool value)'));
    expect(presenter, contains('showError(String message)'));
  });

  test('custom networking removes stale concrete datasource registration',
      () async {
    final configFile = File('${project.path}/.provider_cli.json');
    final config =
        jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
    config['dependencyInjection'] = 'getit';
    config['networking'] = 'http';
    config['dataSource'] = 'remote';
    configFile.writeAsStringSync(jsonEncode(config));
    final di = File('${project.path}/lib/core/di/injection.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('''import 'package:get_it/get_it.dart';
// @provider_cli:di-imports
final getIt=GetIt.instance;
Future<void> setupDI() async {
// @provider_cli:di-registrations
}
''');

    await runCLI(['create', 'feature', 'auth']);
    expect(di.readAsStringSync(),
        contains('registerLazySingleton<AuthRemoteDataSource>'));

    config['networking'] = 'custom';
    configFile.writeAsStringSync(jsonEncode(config));
    await runCLI(['create', 'feature', 'auth', '--force']);

    final registration = di.readAsStringSync();
    expect(registration, contains('getIt<AuthRemoteDataSource>()'));
    expect(registration, isNot(contains('AuthRemoteDataSource()')));
    expect(registration,
        isNot(contains('registerLazySingleton<AuthRemoteDataSource>')));
    expect(
        File('${project.path}/lib/features/auth/data/datasources/auth_remote_data_source.dart')
            .readAsStringSync(),
        contains('abstract interface class'));
  });

  test('force screen regeneration refreshes state after mode changes',
      () async {
    final configFile = File('${project.path}/.provider_cli.json');
    final config =
        jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
    config['stateManagement'] = 'custom';
    config['providerStyle'] = 'custom';
    configFile.writeAsStringSync(jsonEncode(config));
    await runCLI(['create', 'feature', 'auth']);
    final state = File(
      '${project.path}/lib/features/auth/presentation/controllers/auth_controller.dart',
    );
    final original = state.readAsStringSync();

    config['stateManagement'] = 'provider';
    config['providerStyle'] = 'changeNotifier';
    configFile.writeAsStringSync(jsonEncode(config));
    await runCLI(['create', 'screen', 'login', '--feature', 'auth', '--force']);

    expect(File('${state.path}.provider_cli.bak').readAsStringSync(), original);
    expect(state.readAsStringSync(), contains('List<AuthEntity> items=[]'));
    expect(
      File(
        '${project.path}/lib/features/auth/presentation/pages/login_screen.dart',
      ).readAsStringSync(),
      contains('controller.items'),
    );
  });

  test('none routing adds no router package or generated route imports',
      () async {
    await runCLI(['create', 'feature', 'auth']);
    await runCLI(['create', 'screen', 'login', '--feature', 'auth']);
    final screen = File(
      '${project.path}/lib/features/auth/presentation/pages/login_screen.dart',
    ).readAsStringSync();
    final manifest = File('${project.path}/pubspec.yaml').readAsStringSync();
    expect(screen, isNot(contains('go_router')));
    expect(manifest, isNot(contains('go_router:')));
    expect(Directory('${project.path}/lib/core/routes').existsSync(), isFalse);
  });

  test('custom routing writes an integration contract without router package',
      () async {
    File('${project.path}/.fvmrc').writeAsStringSync('{"flutter":"stable"}');
    final process = await Process.start(
      Platform.resolvedExecutable,
      [
        '--packages=${originalDirectory.path}/.dart_tool/package_config.json',
        '${originalDirectory.path}/bin/provider_cli.dart',
        'init',
        '--force',
      ],
      workingDirectory: project.path,
    );
    process.stdin.write('1\n2\n4\n4\n3\n4\n4\n4\ncustom_features\n');
    await process.stdin.close();
    await process.stdout.drain<void>();
    await process.stderr.drain<void>();
    await process.exitCode;
    expect(
      File('${project.path}/lib/core/routes/README.md').readAsStringSync(),
      contains('connect each generated screen manually'),
    );
    final manifest = File('${project.path}/pubspec.yaml').readAsStringSync();
    expect(manifest, isNot(contains('go_router:')));
  });

  test('dependency update preserves YAML comments and existing constraints',
      () async {
    File('${project.path}/.fvmrc').writeAsStringSync('{"flutter":"stable"}');
    File('${project.path}/pubspec.yaml')
        .writeAsStringSync('''# Keep this project note.
name: fixture
environment:
  sdk: ">=3.0.0 <4.0.0"
dependencies:
  flutter:
    sdk: flutter
  provider: ">=6.0.0 <7.0.0" # user constraint
dependency_overrides:
  http: ^1.0.0
''');
    final process = await Process.start(
      Platform.resolvedExecutable,
      [
        '--packages=${originalDirectory.path}/.dart_tool/package_config.json',
        '${originalDirectory.path}/bin/provider_cli.dart',
        'init',
      ],
      workingDirectory: project.path,
    );
    process.stdin.write('1\n1\n1\n2\n5\n2\n1\n1\nfeatures\n');
    await process.stdin.close();
    await process.stdout.drain<void>();
    await process.stderr.drain<void>();
    await process.exitCode;

    final yamlText = File('${project.path}/pubspec.yaml').readAsStringSync();
    final yaml = loadYaml(yamlText) as YamlMap;
    expect(yamlText, contains('# Keep this project note.'));
    expect(yamlText, contains('# user constraint'));
    expect(yaml['dependencies']['provider'], '>=6.0.0 <7.0.0');
    expect(yaml['dependencies']['http'], '^1.3.0');
    expect(yaml['dependencies']['get_it'], '^7.6.7');
    expect(yaml['dev_dependencies']['build_runner'], '^2.4.13');
    expect(yaml['dependency_overrides']['http'], '^1.0.0');
  });

  test('pub get command selection respects FVM and system PATH choices', () {
    expect(
      resolvePubGetInvocation(
        fvmProject: true,
        fvmAvailable: false,
        flutterAvailable: true,
        dartAvailable: true,
      ),
      isNull,
    );
    expect(
      resolvePubGetInvocation(
        fvmProject: true,
        fvmAvailable: true,
        flutterAvailable: true,
        dartAvailable: true,
      )!
          .arguments,
      ['flutter', 'pub', 'get'],
    );
    expect(
      resolvePubGetInvocation(
        fvmProject: false,
        fvmAvailable: false,
        flutterAvailable: true,
        dartAvailable: true,
      )!
          .arguments,
      ['pub', 'get'],
    );
    expect(
      resolvePubGetInvocation(
        fvmProject: false,
        fvmAvailable: false,
        flutterAvailable: false,
        dartAvailable: true,
      )!
          .executable,
      'dart',
    );
  });

  test('FVM markers and PATH probing handle Windows and POSIX conventions', () {
    expect(isFvmProject(project.path), isFalse);
    File('${project.path}/.fvmrc').writeAsStringSync('{"flutter":"3.41.0"}');
    expect(isFvmProject(project.path), isTrue);
    File('${project.path}/.fvmrc').deleteSync();
    Directory('${project.path}/.fvm').createSync();
    expect(isFvmProject(project.path), isTrue);

    final bin = Directory('${project.path}/tools')..createSync();
    File('${bin.path}/flutter').writeAsStringSync('');
    File('${bin.path}/fvm.CMD').writeAsStringSync('');
    expect(
      commandAvailableOnPath('flutter',
          environment: {'PATH': 'tools:/usr/bin'}, isWindows: false),
      isTrue,
    );
    expect(
      commandAvailableOnPath('fvm',
          environment: {'Path': 'tools;C:\\Windows', 'PATHEXT': '.CMD'},
          isWindows: true),
      isTrue,
    );
  });

  test('FVM pub-get invocation is mockable and propagates process failures',
      () {
    File('${project.path}/.fvmrc').writeAsStringSync('{"flutter":"3.41.0"}');
    final bin = Directory('${project.path}/fvm-bin')..createSync();
    File('${bin.path}/fvm').writeAsStringSync('');
    String? executable;
    List<String>? arguments;
    var shellMode = false;

    final code = runPubGet(
      project.path,
      environment: {'PATH': bin.path},
      isWindows: false,
      processRunner: (program, args, {workingDirectory, runInShell = false}) {
        executable = program;
        arguments = args;
        shellMode = runInShell;
        return ProcessResult(123, 17, 'mock stdout', 'mock failure');
      },
    );

    expect(executable, 'fvm');
    expect(arguments, ['flutter', 'pub', 'get']);
    expect(shellMode, isFalse);
    expect(code, 17);
  });

  test('Windows FVM invocation uses shell mode with the selected shim', () {
    Directory('${project.path}/.fvm').createSync();
    final bin = Directory('${project.path}/windows-bin')..createSync();
    File('${bin.path}/fvm.CMD').writeAsStringSync('@echo off');
    var shellMode = false;
    String? selectedProgram;

    final code = runPubGet(
      project.path,
      environment: {'Path': '${bin.path};C:\\Windows', 'PATHEXT': '.CMD'},
      isWindows: true,
      processRunner: (program, arguments,
          {workingDirectory, runInShell = false}) {
        selectedProgram = program;
        shellMode = runInShell;
        expect(arguments, ['flutter', 'pub', 'get']);
        return ProcessResult(321, 0, '', '');
      },
    );

    expect(selectedProgram, 'fvm');
    expect(shellMode, isTrue);
    expect(code, 0);
  });

  test('FVM unavailable returns failure without falling back to global Flutter',
      () {
    File('${project.path}/.fvmrc').writeAsStringSync('{"flutter":"3.41.0"}');
    final bin = Directory('${project.path}/fallback-bin')..createSync();
    File('${bin.path}/flutter').writeAsStringSync('');
    var processStarted = false;

    final code = runPubGet(
      project.path,
      environment: {'PATH': bin.path},
      isWindows: false,
      processRunner: (program, args, {workingDirectory, runInShell = false}) {
        processStarted = true;
        return ProcessResult(123, 0, '', '');
      },
    );

    expect(processStarted, isFalse);
    expect(code, 1);
    expect(pubGetUnavailableMessage(true),
        contains('FVM-managed, but `fvm` was not found on PATH'));
  });

  test('Injectable setup uses runtime annotations and a generated config',
      () async {
    File('${project.path}/.fvmrc').writeAsStringSync('{"flutter":"stable"}');
    final process = await Process.start(
      Platform.resolvedExecutable,
      [
        '--packages=${originalDirectory.path}/.dart_tool/package_config.json',
        '${originalDirectory.path}/bin/provider_cli.dart',
        'init',
        '--force',
      ],
      workingDirectory: project.path,
    );
    process.stdin.write('1\n2\n4\n5\n2\n5\n3\ninjectable_features\n');
    await process.stdin.close();
    await process.stdout.drain<void>();
    await process.stderr.drain<void>();
    await process.exitCode;

    final injection =
        File('${project.path}/lib/core/di/injection.dart').readAsStringSync();
    final manifest = File('${project.path}/pubspec.yaml').readAsStringSync();
    expect(injection, contains("import 'package:injectable/injectable.dart';"));
    expect(injection, contains("import 'injection.config.dart';"));
    expect(injection, contains('@InjectableInit()'));
    expect(injection, contains('getIt.init();'));
    expect(manifest, contains('\n  injectable:'));
    expect(manifest, contains('\n  injectable_generator:'));
    expect(manifest, contains('\n  build_runner:'));
  });

  test('Dio and HTTP initialization templates expose request integration',
      () async {
    File('${project.path}/.fvmrc').writeAsStringSync('{"flutter":"stable"}');
    Future<void> initialize(String networking, String directory) async {
      final process = await Process.start(
        Platform.resolvedExecutable,
        [
          '--packages=${originalDirectory.path}/.dart_tool/package_config.json',
          '${originalDirectory.path}/bin/provider_cli.dart',
          'init',
          '--force',
        ],
        workingDirectory: project.path,
      );
      process.stdin.write(
        '1\n2\n$networking\n5\n5\n5\n3\n$directory\n',
      );
      await process.stdin.close();
      await process.stdout.drain<void>();
      await process.stderr.drain<void>();
      await process.exitCode;
    }

    await initialize('1', 'dio_features');
    final dioClient = File('${project.path}/lib/core/network/api_client.dart')
        .readAsStringSync();
    expect(dioClient, contains('class ApiClient'));
    expect(dioClient, contains('connectTimeout'));
    expect(dioClient, contains("options.headers['Authorization']"));
    expect(dioClient, contains('onRequest'));
    expect(dioClient, contains('onResponse'));
    expect(dioClient, contains('onError'));
    expect(dioClient, contains('LogInterceptor'));
    expect(
      File('${project.path}/lib/core/network/base_repository.dart')
          .readAsStringSync(),
      contains('ApiException.fromDio'),
    );

    await initialize('2', 'http_features');
    final httpClient = File('${project.path}/lib/core/network/api_client.dart')
        .readAsStringSync();
    expect(httpClient, contains('Future<http.Response> get('));
    expect(httpClient, contains('Future<http.Response> post('));
    expect(httpClient, contains('Map<String,String>? headers'));
    expect(httpClient, contains('Uri uri(String path)'));
  });

  for (final mode in ['manual', 'json_serializable', 'freezed', 'custom']) {
    test('$mode serialization generates nested, nullable and list fields',
        () async {
      final configFile = File('${project.path}/.provider_cli.json');
      final config =
          jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
      config['serialization'] = mode;
      configFile.writeAsStringSync(jsonEncode(config));
      await runCLI(['create', 'feature', 'auth']);
      final model =
          File('${project.path}/lib/features/auth/data/models/auth_model.dart')
              .readAsStringSync();
      expect(model, contains('AuthDetails? details'));
      expect(model, contains('List<String> tags'));
      expect(model, contains('String? nickname'));
      if (mode == 'json_serializable') {
        expect(model, contains('@JsonSerializable'));
        expect(model, contains('auth_model.g.dart'));
      } else if (mode == 'freezed') {
        expect(model, contains('abstract class AuthModel'));
        expect(model, contains('auth_model.freezed.dart'));
      } else {
        expect(model, contains('AuthDetails.fromJson'));
      }
    });
  }
}
