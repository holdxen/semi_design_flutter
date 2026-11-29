// Truth harness for batch791: editor/test/common/testTextModel.ts.
// Loads the REAL TS source with fake service classes / TextModel, records
// resolveOptions merges and factory call sequences.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/test/common/testTextModel.ts');
const OUT = path.join(__dirname, 'batch791_truth.json');

function transpile() {
  let out = ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
  out += '\nexports.__resolveOptions = resolveOptions;\n';
  return out;
}

function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'string' || typeof v === 'number' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) {
      if (typeof v[k] === 'function') continue;
      out[k] = norm(v[k], seen);
    }
    return out;
  }
  return String(v);
}

const DEFAULT_OPTIONS = {
  isForSimpleWidget: false,
  tabSize: 4,
  indentSize: 4,
  insertSpaces: true,
  detectIndentation: true,
  defaultEOL: 1,
  trimAutoWhitespace: true,
  largeFileOptimizations: true,
  bracketPairColorizationOptions: { enabled: true, independentColorPoolPerBracketType: false },
};

function makeDeps(env) {
  const ServiceMarker = (name) => class { constructor() { this.name = name; } };
  return {
    'base/common/lifecycle.js': {
      DisposableStore: class { add(o) { return o; } dispose() {} },
    },
    'base/common/uri.js': { URI: class {} },
    'common/model.js': {
      DefaultEndOfLine: { LF: 1, CRLF: 2 },
    },
    'common/model/textModel.js': {
      TextModel: class {
        static DEFAULT_CREATION_OPTIONS = DEFAULT_OPTIONS;
        _register(d) { return d; }
        registerDisposable(d) { env.journal.push(['registerDisposable']); this._d = d; }
        dispose() { env.journal.push(['modelDispose']); }
      },
    },
    'common/languages/language.js': {},
    'common/languages/languageConfigurationRegistry.js': {},
    'common/services/languageService.js': { LanguageService: ServiceMarker('LanguageService') },
    'common/services/textResourceConfiguration.js': {},
    'modes/testLanguageConfigurationService.js': { TestLanguageConfigurationService: ServiceMarker('TestLanguageConfigurationService') },
    'platform/configuration/common/configuration.js': {},
    'platform/configuration/test/common/testConfigurationService.js': { TestConfigurationService: ServiceMarker('TestConfigurationService') },
    'platform/dialogs/common/dialogs.js': {},
    'platform/dialogs/test/common/testDialogService.js': { TestDialogService: ServiceMarker('TestDialogService') },
    'platform/instantiation/common/instantiation.js': {},
    'platform/log/common/log.js': { NullLogService: ServiceMarker('NullLogService') },
    'platform/notification/common/notification.js': {},
    'platform/notification/test/common/testNotificationService.js': { TestNotificationService: ServiceMarker('TestNotificationService') },
    'platform/theme/common/themeService.js': {},
    'platform/theme/test/common/testThemeService.js': { TestThemeService: ServiceMarker('TestThemeService') },
    'platform/undoRedo/common/undoRedo.js': {},
    'platform/undoRedo/common/undoRedoService.js': { UndoRedoService: ServiceMarker('UndoRedoService') },
    'services/testTextResourcePropertiesService.js': { TestTextResourcePropertiesService: ServiceMarker('TestTextResourcePropertiesService') },
    'common/services/model.js': {},
    'common/services/modelService.js': { ModelService: ServiceMarker('ModelService') },
    'platform/instantiation/test/common/instantiationServiceMock.js': {
      ServiceIdCtorPair: {},
      createServices: (disposables, services) => {
        env.journal.push(['createServices', services.length]);
        return {
          createInstance: (type, text, languageId, options, uri) => {
            env.journal.push(['createInstance', text, languageId, norm(options), norm(uri)]);
            return new type();
          },
        };
      },
      TestInstantiationService: class {},
    },
    'common/languages/modesRegistry.js': { PLAINTEXT_LANGUAGE_ID: 'plaintext' },
    'common/services/languageFeatureDebounce.js': { LanguageFeatureDebounceService: ServiceMarker('LanguageFeatureDebounceService') },
    'common/services/languageFeatures.js': {},
    'common/services/languageFeaturesService.js': { LanguageFeaturesService: ServiceMarker('LanguageFeaturesService') },
    'platform/environment/common/environment.js': {},
    'base/test/common/mock.js': { mock: () => class {} },
    'common/services/treeSitter/treeSitterLibraryService.js': {},
    'services/testTreeSitterLibraryService.js': { TestTreeSitterLibraryService: ServiceMarker('TestTreeSitterLibraryService') },
  };
}

function loadModule(env) {
  const deps = makeDeps(env);
  const resolver = (id) => {
    for (const [k, v] of Object.entries(deps)) if (id.endsWith(k)) return v;
    return new Proxy({}, { get: () => () => {} });
  };
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', transpile())(resolver, mod, mod.exports);
  return mod.exports;
}

const truth = { source: 'testTextModel.ts', cases: [] };
function run(name, fn) {
  const env = { journal: [] };
  const mod = loadModule(env);
  const value = fn(mod, env);
  truth.cases.push([name, {
    journal: env.journal.slice(),
    result: JSON.parse(JSON.stringify(norm(value))),
  }]);
}

// resolveOptions is private but reachable at runtime via transpiled function.
run('resolve_default', (mod) => mod.__resolveOptions({}));
run('resolve_override', (mod) => mod.__resolveOptions({
  tabSize: 2,
  indentSize: 'tabSize',
  insertSpaces: false,
  detectIndentation: false,
  trimAutoWhitespace: false,
  defaultEOL: 2,
  isForSimpleWidget: true,
  largeFileOptimizations: false,
  bracketColorizationOptions: { enabled: false, independentColorPoolPerBracketType: true },
}));
run('resolve_partial', (mod) => mod.__resolveOptions({ tabSize: 8, defaultEOL: 2 }));

run('create_text_model', (mod, env) => {
  const model = mod.createTextModel('hello\nworld');
  return { modelType: model.constructor.name || 'TestTextModel' };
});

run('create_model_services', (mod, env) => {
  mod.createModelServiceCount = 0;
  const disposables = { add(o) { return o; }, dispose() {} };
  mod.createModelServices(disposables);
  return { pairs: env.journal.filter((e) => e[0] === 'createServices').map((e) => e[1]) };
});

run('with_editor_model', (mod, env) => {
  let seen = null;
  mod.withEditorModel(['a', 'b'], (model) => { seen = model.constructor.name || 'TestTextModel'; });
  return { seen };
});

fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
console.log('wrote', OUT, truth.cases.length, 'cases');
