// Truth harness for batch769:
// editor/contrib/colorPicker/browser/hoverColorPicker/hoverColorPickerParticipant.ts.
// Loads the REAL TypeScript source (transpiled by TypeScript) and supplies
// fake editor / hover provider / color picker / color utils / service modules.
// Every case starts from a fresh `env`, so no fake state leaks between cases.
// The recorded JSON is replayed verbatim by test/monaco_batch769_test.dart.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/contrib/colorPicker/browser/hoverColorPicker/hoverColorPickerParticipant.ts');
const OUT = path.join(__dirname, 'batch769_truth.json');

function transpile(file, resolver) {
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2020,
    },
  }).outputText;
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', code)(resolver, mod, mod.exports);
  return mod.exports;
}

// ---------------------------------------------------------------------------
// Resettable fake environment.
// ---------------------------------------------------------------------------
let env;
function reset() {
  env = {
    journal: [],
    idCounter: 0,
    detector: null,
    modelListeners: {},
    contentListener: null,
    lastWidget: null,
    options: {
      colorDecoratorsActivatedOn: 'hover',
      lineHeight: 20,
      pixelRatio: 2,
    },
    hasModel: true,
  };
}

function nextId(prefix) {
  env.idCounter++;
  return prefix + ':' + env.idCounter;
}

/** Recursive normalizer applied to every recorded value. */
function norm(v) {
  if (v === undefined || v === null) return null;
  if (Array.isArray(v)) return v.map(norm);
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (typeof v === 'function') return v.__tokenName || v.name || 'fn';
  if (typeof v === 'object') {
    if (typeof v.id === 'string') return v.id;
    if (typeof v.name === 'string' && Object.keys(v).length <= 2) return v.name;
    const out = {};
    for (const k of Object.keys(v).sort()) {
      if (k === 'dispose' || k === 'layout' || k === 'cb' || k === 'callback'
          || k === 'provider' || k === 'getStartPosition' || k === 'equals'
          || k === 'domNode' || k === 'renderedHoverParts') {
        continue;
      }
      out[k] = norm(v[k]);
    }
    return out;
  }
  return String(v);
}

function descRange(range) {
  if (!range) return null;
  return [range.startLineNumber, range.startColumn, range.endLineNumber, range.endColumn];
}

// ---------------------------------------------------------------------------
// Fake modules.
// ---------------------------------------------------------------------------
class FakeAsyncIterableProducer {
  constructor(itemsPromise) {
    this._itemsPromise = itemsPromise;
  }
  static fromPromise(promise) {
    return new FakeAsyncIterableProducer(promise.then((items) => items.slice()));
  }
  asyncIterator() {
    let itemsPromise = this._itemsPromise;
    let index = 0;
    return {
      next: async () => {
        const items = await itemsPromise;
        if (index < items.length) {
          return { done: false, value: items[index++] };
        }
        return { done: true, value: undefined };
      },
    };
  }
}

async function drain(producer) {
  const iterator = producer.asyncIterator();
  const items = [];
  for (;;) {
    const result = await iterator.next();
    if (result.done) break;
    items.push(result.value);
  }
  return items;
}

class FakeDisposableStore {
  constructor() {
    this.kind = 'store';
    env.journal.push(['storeCreate']);
  }
  add(o) {
    env.journal.push(['storeAdd', o && o.kind ? o.kind : 'object']);
    return o;
  }
  dispose() {
    env.journal.push(['storeDispose']);
  }
}

class FakeDimension {
  constructor(width, height) {
    this.width = width;
    this.height = height;
  }
}

class FakeColor {
  constructor(r, g, b, a) {
    this.id = nextId('color');
    this.rgba = [r, g, b, a];
  }
}

class FakeBaseColor {
  constructor(range, model, provider) {
    this.range = range;
    this.model = model;
    this.provider = provider;
  }
}

class FakeColorPickerWidget {
  constructor(container, model, pixelRatio, themeService, type) {
    this.kind = 'widget';
    this.id = nextId('widget');
    this.container = container;
    this.model = model;
    this.domNode = { id: nextId('domNode') };
    env.journal.push([
      'widgetCreate',
      container && container.id ? container.id : null,
      model && model.id ? model.id : null,
      pixelRatio,
      themeService && themeService.id ? themeService.id : null,
      type,
    ]);
    env.lastWidget = this;
  }
  layout() {
    env.journal.push(['layout', this.id]);
  }
  dispose() {
    env.journal.push(['widgetDispose', this.id]);
  }
}

class FakeRenderedHoverParts {
  constructor(parts) {
    this.renderedHoverParts = parts;
  }
}

class FakeColorDetector {
  constructor(id) {
    this.id = id;
    this.decorations = Object.create(null);
    this.data = Object.create(null);
  }
  isColorDecoration(decoration) {
    const result = this.decorations[decoration.id] === true;
    env.journal.push(['isColorDecoration', decoration.id, result]);
    return result;
  }
  getColorData(position) {
    const key = position.lineNumber + ':' + position.column;
    const data = this.data[key] || null;
    env.journal.push(['getColorData', key, data ? data.id : null]);
    return data;
  }
}

function makeFakeModel(id) {
  const model = {
    id: id,
    onColorFlushed(cb) {
      const name = 'onColorFlushed';
      env.modelListeners[name] = cb;
      env.journal.push(['listen', name]);
      return { kind: 'listener', name: name, dispose() {} };
    },
    onDidChangeColor(cb) {
      const name = 'onDidChangeColor';
      env.modelListeners[name] = cb;
      env.journal.push(['listen', name]);
      return { kind: 'listener', name: name, dispose() {} };
    },
  };
  return model;
}

function makeProvider(id) {
  return { id: id };
}

function makeColorData(id, range, provider) {
  return {
    id: id,
    colorInfo: {
      range: { startLineNumber: range[0], startColumn: range[1], endLineNumber: range[2], endColumn: range[3] },
      color: { red: 1, green: 0, blue: 0, alpha: 1 },
    },
    provider: provider,
  };
}

function makeDecoration(id, range) {
  return {
    id: id,
    range: {
      startLineNumber: range[0], startColumn: range[1], endLineNumber: range[2], endColumn: range[3],
      getStartPosition() {
        return { lineNumber: range[0], column: range[1] };
      },
    },
  };
}

function makeEditor() {
  const editor = {
    id: 'editor',
    hasModel() {
      env.journal.push(['hasModel', env.hasModel]);
      return env.hasModel;
    },
    getModel() {
      return { id: 'editorModel', getValueInRange: () => '#ff0000' };
    },
    getOption(option) {
      const value = env.options[option];
      env.journal.push(['getOption', option, value === undefined ? null : value]);
      return value;
    },
    getContribution(id) {
      env.journal.push(['getContribution', id, env.detector ? env.detector.id : null]);
      return env.detector;
    },
    onDidChangeModelContent(cb) {
      env.contentListener = cb;
      env.journal.push(['listen', 'onDidChangeModelContent']);
      return { kind: 'listener', name: 'onDidChangeModelContent', dispose() {} };
    },
    focus() {
      env.journal.push(['focus']);
    },
  };
  return editor;
}

function makeContext() {
  return {
    fragment: { id: 'fragment' },
    statusBar: { id: 'statusBar' },
    setMinimumDimensions(dim) {
      env.journal.push(['setMinimumDimensions', dim.width, dim.height]);
    },
    hide() {
      env.journal.push(['hide']);
    },
    focus() {
      env.journal.push(['focusContext']);
    },
  };
}

const deps = [
  ['base/common/async.js', { AsyncIterableProducer: FakeAsyncIterableProducer }],
  ['base/common/cancellation.js', { CancellationToken: { None: {} } }],
  ['browser/editorBrowser.js', {}],
  ['common/core/range.js', {
    Range: class Range {
      constructor(startLineNumber, startColumn, endLineNumber, endColumn) {
        this.startLineNumber = startLineNumber;
        this.startColumn = startColumn;
        this.endLineNumber = endLineNumber;
        this.endColumn = endColumn;
      }
    },
  }],
  ['common/model.js', {}],
  ['common/languages.js', { DocumentColorProvider: class DocumentColorProvider {} }],
  ['colorDetector.js', {
    ColorDetector: {
      get(editor) {
        env.journal.push(['colorDetectorGet', editor.id]);
        return env.detector;
      },
    },
  }],
  ['colorPickerModel.js', { ColorPickerModel: class ColorPickerModel {} }],
  ['colorPickerWidget.js', { ColorPickerWidget: FakeColorPickerWidget }],
  ['hoverTypes.js', {
    HoverAnchorType: { Range: 1, ForeignElement: 2 },
    RenderedHoverParts: FakeRenderedHoverParts,
  }],
  ['themeService.js', {}],
  ['nls.js', {
    localize(key, message) {
      env.journal.push(['localize', key, message]);
      return message;
    },
  }],
  ['colorPickerParticipantUtils.js', {
    BaseColor: FakeBaseColor,
    ColorPickerWidgetType: { Hover: 'hover', Standalone: 'standalone' },
    createColorHover: async (editorModel, colorInfo, provider) => {
      const r = descRange(colorInfo.range);
      env.journal.push(['createColorHover', r, provider.id]);
      const model = makeFakeModel(nextId('model'));
      return new FakeBaseColor({
        startLineNumber: r[0], startColumn: r[1], endLineNumber: r[2], endColumn: r[3],
      }, model, provider);
    },
    updateColorPresentations: async (editorModel, model, color, range, colorHover) => {
      env.journal.push([
        'updateColorPresentations', editorModel.id, model.id, color.id,
        descRange(range), colorHover.provider.id,
      ]);
    },
    updateEditorModel: (editor, range, model) => {
      env.journal.push(['updateEditorModel', descRange(range), model.id]);
      return {
        startLineNumber: range.startLineNumber,
        startColumn: range.startColumn + 1,
        endLineNumber: range.endLineNumber,
        endColumn: range.endColumn + 1,
      };
    },
  }],
  ['common/config/editorOptions.js', {
    EditorOption: {
      colorDecoratorsActivatedOn: 'colorDecoratorsActivatedOn',
      lineHeight: 'lineHeight',
      pixelRatio: 'pixelRatio',
    },
  }],
  ['base/browser/dom.js', { Dimension: FakeDimension }],
  ['base/common/lifecycle.js', { DisposableStore: FakeDisposableStore }],
  ['base/common/color.js', { Color: FakeColor }],
  ['hoverOperation.js', {
    HoverStartSource: { Mouse: 0, Click: 1, Keyboard: 2 },
  }],
];

function loadModule() {
  return transpile(SRC, (id) => {
    for (const [k, v] of deps) {
      if (id.endsWith(k)) return v;
    }
    return {};
  });
}

// ---------------------------------------------------------------------------
// Case helpers.
// ---------------------------------------------------------------------------
const truth = { cases: [] };
async function run(name, fn) {
  reset();
  const mod = loadModule();
  const value = await fn(mod);
  truth.cases.push([name, { journal: env.journal, result: norm(value) }]);
}

function makeHoverRangeAnchor(range) {
  return {
    type: 1,
    priority: 1,
    range: {
      startLineNumber: range[0], startColumn: range[1], endLineNumber: range[2], endColumn: range[3],
    },
  };
}

function makeForeignAnchor(range) {
  return {
    type: 2,
    priority: 1,
    owner: { id: 'owner' },
    range: {
      startLineNumber: range[0], startColumn: range[1], endLineNumber: range[2], endColumn: range[3],
    },
  };
}

function descHover(hover) {
  if (!hover) return null;
  return {
    forceShowAtRange: hover.forceShowAtRange,
    range: descRange(hover.range),
    modelId: hover.model && hover.model.id ? hover.model.id : null,
    providerId: hover.provider && hover.provider.id ? hover.provider.id : null,
  };
}

function descParts(parts) {
  if (!parts) return null;
  return parts.map((p) => ({
    hoverPart: descHover(p.hoverPart),
    hoverElement: p.hoverElement && p.hoverElement.id ? p.hoverElement.id : null,
    hasDispose: typeof p.dispose === 'function',
  }));
}

function makeParticipant(mod, options, detector) {
  if (options) Object.assign(env.options, options);
  env.detector = detector || null;
  const editor = makeEditor();
  const themeService = { id: 'theme' };
  const participant = new mod.HoverColorPickerParticipant(editor, themeService);
  return { participant, editor, themeService };
}

function makeDetectorWithColor(range, providerId, position) {
  const provider = makeProvider(providerId || 'provider:1');
  const data = makeColorData('colorData:1', range, provider);
  const detector = new FakeColorDetector('colorDetector:1');
  const posKey = (position ? position[0] : range[0]) + ':' + (position ? position[1] : range[1]);
  detector.data[posKey] = data;
  return { detector, provider, data };
}

(async () => {
  // -------------------------------------------------------------------------
  // ColorHover.
  // -------------------------------------------------------------------------
  await run('ColorHover_ctor', async (mod) => {
    const owner = { id: 'owner:1' };
    const model = makeFakeModel('model:1');
    const provider = makeProvider('provider:1');
    const range = [3, 5, 3, 12];
    const hover = new mod.ColorHover(owner, {
      startLineNumber: range[0], startColumn: range[1], endLineNumber: range[2], endColumn: range[3],
    }, model, provider);
    return {
      owner: owner.id,
      desc: descHover(hover),
      ownerIdentity: hover.owner === owner,
      modelIdentity: hover.model === model,
      providerIdentity: hover.provider === provider,
    };
  });

  await run('ColorHover_fromBaseColor', async (mod) => {
    const owner = { id: 'owner:1' };
    const model = makeFakeModel('model:9');
    const provider = makeProvider('provider:9');
    const { data } = makeDetectorWithColor([7, 2, 7, 8], 'provider:9');
    const base = new FakeBaseColor(data.colorInfo.range, model, provider);
    const hover = mod.ColorHover.fromBaseColor(owner, base);
    return {
      ownerIdentity: hover.owner === owner,
      desc: descHover(hover),
      modelIdentity: hover.model === model,
      providerIdentity: hover.provider === provider,
    };
  });

  await run('ColorHover_valid_range_inside', async (mod) => {
    const hover = new mod.ColorHover({ id: 'owner' }, {
      startLineNumber: 4, startColumn: 5, endLineNumber: 4, endColumn: 12,
    }, makeFakeModel('model'), makeProvider('provider'));
    const results = [
      hover.isValidForHoverAnchor(makeHoverRangeAnchor([4, 6, 4, 10])),
      hover.isValidForHoverAnchor(makeHoverRangeAnchor([4, 5, 4, 12])),
      hover.isValidForHoverAnchor(makeHoverRangeAnchor([4, 4, 4, 12])),
      hover.isValidForHoverAnchor(makeHoverRangeAnchor([4, 5, 4, 13])),
      hover.isValidForHoverAnchor(makeHoverRangeAnchor([5, 6, 5, 10])),
    ];
    return { results, forceShowAtRange: hover.forceShowAtRange };
  });

  await run('ColorHover_invalid_foreign_anchor', async (mod) => {
    const hover = new mod.ColorHover({ id: 'owner' }, {
      startLineNumber: 4, startColumn: 5, endLineNumber: 4, endColumn: 12,
    }, makeFakeModel('model'), makeProvider('provider'));
    return {
      result: hover.isValidForHoverAnchor(makeForeignAnchor([4, 6, 4, 10])),
    };
  });

  // -------------------------------------------------------------------------
  // computeSync / computeAsync.
  // -------------------------------------------------------------------------
  await run('participant_constructor_and_computeSync', async (mod) => {
    const { participant } = makeParticipant(mod);
    return {
      hoverOrdinal: participant.hoverOrdinal,
      visible: participant.isColorPickerVisible(),
      sync: norm(participant.computeSync({}, [], 0)),
    };
  });

  await run('compute_no_model', async (mod) => {
    const { participant } = makeParticipant(mod);
    env.hasModel = false;
    const items = await drain(participant.computeAsync({}, [], 0, {}));
    return { items: norm(items.map(descHover)) };
  });

  await run('compute_mouse_off', async (mod) => {
    const { detector } = makeDetectorWithColor([1, 2, 1, 8]);
    const { participant } = makeParticipant(mod, { colorDecoratorsActivatedOn: 'off' }, detector);
    const items = await drain(participant.computeAsync({}, [makeDecoration('d1', [1, 2, 1, 8])], 0, {}));
    return { items: norm(items.map(descHover)) };
  });

  await run('compute_mouse_click_only', async (mod) => {
    const { detector } = makeDetectorWithColor([1, 2, 1, 8]);
    const { participant } = makeParticipant(mod, { colorDecoratorsActivatedOn: 'click' }, detector);
    const items = await drain(participant.computeAsync({}, [makeDecoration('d1', [1, 2, 1, 8])], 0, {}));
    return { items: norm(items.map(descHover)) };
  });

  await run('compute_mouse_hover', async (mod) => {
    const { detector, provider } = makeDetectorWithColor([2, 3, 2, 9], 'provider:hover');
    const decoration = makeDecoration('d1', [2, 3, 2, 9]);
    detector.decorations['d1'] = true;
    const { participant } = makeParticipant(mod, { colorDecoratorsActivatedOn: 'hover' }, detector);
    const items = await drain(participant.computeAsync({}, [decoration], 0, {}));
    return {
      items: norm(items.map((h) => ({ ...descHover(h), ownerIdentity: h.owner === participant }))),
      providerId: provider.id,
    };
  });

  await run('compute_mouse_clickAndHover', async (mod) => {
    const { detector } = makeDetectorWithColor([2, 3, 2, 9]);
    detector.decorations['d1'] = true;
    const { participant } = makeParticipant(mod, { colorDecoratorsActivatedOn: 'clickAndHover' }, detector);
    const items = await drain(participant.computeAsync({}, [makeDecoration('d1', [2, 3, 2, 9])], 0, {}));
    return { items: norm(items.map(descHover)) };
  });

  await run('compute_click_hover_only', async (mod) => {
    const { detector } = makeDetectorWithColor([2, 3, 2, 9]);
    detector.decorations['d1'] = true;
    const { participant } = makeParticipant(mod, { colorDecoratorsActivatedOn: 'hover' }, detector);
    const items = await drain(participant.computeAsync({}, [makeDecoration('d1', [2, 3, 2, 9])], 1, {}));
    return { items: norm(items.map(descHover)) };
  });

  await run('compute_click_clickAndHover', async (mod) => {
    const { detector } = makeDetectorWithColor([2, 3, 2, 9]);
    detector.decorations['d1'] = true;
    const { participant } = makeParticipant(mod, { colorDecoratorsActivatedOn: 'clickAndHover' }, detector);
    const items = await drain(participant.computeAsync({}, [makeDecoration('d1', [2, 3, 2, 9])], 1, {}));
    return { items: norm(items.map(descHover)) };
  });

  await run('compute_keyboard_always', async (mod) => {
    const { detector } = makeDetectorWithColor([2, 3, 2, 9]);
    detector.decorations['d1'] = true;
    const { participant } = makeParticipant(mod, { colorDecoratorsActivatedOn: 'off' }, detector);
    const items = await drain(participant.computeAsync({}, [makeDecoration('d1', [2, 3, 2, 9])], 2, {}));
    return { items: norm(items.map(descHover)) };
  });

  await run('compute_no_detector', async (mod) => {
    const { participant } = makeParticipant(mod, { colorDecoratorsActivatedOn: 'hover' }, null);
    const items = await drain(participant.computeAsync({}, [makeDecoration('d1', [1, 1, 1, 4])], 0, {}));
    return { items: norm(items.map(descHover)) };
  });

  await run('compute_skip_non_color_and_missing_data', async (mod) => {
    const { detector } = makeDetectorWithColor([2, 3, 2, 9]);
    detector.decorations['d2'] = true; // d1 is not a color decoration; d2 has no data at its position
    const decorations = [
      makeDecoration('d1', [1, 1, 1, 4]),
      makeDecoration('d2', [5, 1, 5, 4]),
    ];
    const { participant } = makeParticipant(mod, { colorDecoratorsActivatedOn: 'hover' }, detector);
    const items = await drain(participant.computeAsync({}, decorations, 0, {}));
    return { items: norm(items.map(descHover)) };
  });

  await run('compute_second_color_decoration_wins', async (mod) => {
    const { detector } = makeDetectorWithColor([6, 2, 6, 10]);
    detector.decorations['d1'] = true;
    detector.decorations['d2'] = true;
    const decorations = [
      makeDecoration('d1', [1, 1, 1, 4]),
      makeDecoration('d2', [6, 2, 6, 10]),
    ];
    const { participant } = makeParticipant(mod, { colorDecoratorsActivatedOn: 'hover' }, detector);
    const items = await drain(participant.computeAsync({}, decorations, 0, {}));
    return { items: norm(items.map(descHover)) };
  });

  // -------------------------------------------------------------------------
  // renderHoverParts and lifecycle.
  // -------------------------------------------------------------------------
  function makeRenderHover(mod) {
    const { detector } = makeDetectorWithColor([2, 3, 2, 9]);
    const { participant, editor } = makeParticipant(
      mod, { colorDecoratorsActivatedOn: 'hover', lineHeight: 20, pixelRatio: 2 }, detector);
    const context = makeContext();
    const colorHover = new mod.ColorHover(participant, {
      startLineNumber: 2, startColumn: 3, endLineNumber: 2, endColumn: 9,
    }, makeFakeModel('model:hover'), makeProvider('provider:hover'));
    return { participant, editor, context, colorHover };
  }

  await run('render_empty_parts', async (mod) => {
    const { participant, context } = makeRenderHover(mod);
    const parts = participant.renderHoverParts(context, []);
    return {
      count: parts.renderedHoverParts.length,
      visible: participant.isColorPickerVisible(),
    };
  });

  await run('render_no_model', async (mod) => {
    const { participant, context, colorHover } = makeRenderHover(mod);
    env.hasModel = false;
    const parts = participant.renderHoverParts(context, [colorHover]);
    return {
      count: parts.renderedHoverParts.length,
      visible: participant.isColorPickerVisible(),
    };
  });

  await run('render_full_and_callbacks', async (mod) => {
    const { participant, context, colorHover } = makeRenderHover(mod);
    const parts = participant.renderHoverParts(context, [colorHover]);
    const before = {
      count: parts.renderedHoverParts.length,
      visible: participant.isColorPickerVisible(),
      parts: descParts(parts.renderedHoverParts),
    };

    // onColorFlushed -> updateColorPresentations + updateEditorModel
    const flushedColor = new FakeColor(255, 0, 0, 1);
    await env.modelListeners['onColorFlushed'](flushedColor);
    // First content change is swallowed (editorUpdatedByColorPicker was true).
    env.contentListener({});
    // Second content change hides the hover and focuses the editor.
    env.contentListener({});
    // onDidChangeColor -> only updateColorPresentations.
    env.modelListeners['onDidChangeColor'](new FakeColor(0, 255, 0, 1));

    const after = {
      visible: participant.isColorPickerVisible(),
    };
    // Dispose the rendered part -> the whole DisposableStore is disposed.
    parts.renderedHoverParts[0].dispose();
    return { before, after };
  });

  await run('render_resize_and_layout', async (mod) => {
    const { participant, context, colorHover } = makeRenderHover(mod);
    participant.renderHoverParts(context, [colorHover]);
    const layoutsBefore = env.journal.filter((e) => e[0] === 'layout').length;
    participant.handleResize();
    participant.handleContentsChanged();
    return {
      layoutsBefore,
      layoutsAfter: env.journal.filter((e) => e[0] === 'layout').length,
      visible: participant.isColorPickerVisible(),
    };
  });

  await run('hide_disposes_picker', async (mod) => {
    const { participant, context, colorHover } = makeRenderHover(mod);
    participant.renderHoverParts(context, [colorHover]);
    const visibleBefore = participant.isColorPickerVisible();
    participant.handleHide();
    const visibleAfter = participant.isColorPickerVisible();
    participant.handleResize();
    participant.handleHide();
    return {
      visibleBefore,
      visibleAfter,
      layouts: env.journal.filter((e) => e[0] === 'layout').length,
      widgetDisposals: env.journal.filter((e) => e[0] === 'widgetDispose').length,
    };
  });

  await run('getAccessibleContent', async (mod) => {
    const { participant, colorHover } = makeRenderHover(mod);
    return { text: participant.getAccessibleContent(colorHover) };
  });

  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2));
  console.log('cases:', truth.cases.length);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
