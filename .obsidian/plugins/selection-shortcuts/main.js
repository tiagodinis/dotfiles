const { Plugin, PluginSettingTab, Setting, MarkdownView } = require('obsidian');

const DEFAULT_SETTINGS = {
  enableKeyRepeat: true,
  repeatInterval: 0, // ms between repeat steps; 0 = no throttle (OS rate)
};

// --- movement functions ---

// Movement is delegated to the EditorView rather than the document. A `Text`
// document only knows hard newlines; soft wrapping is purely a rendering
// concern, so `doc.lineAt()` treats every wrapped row as the same line.
// `EditorView.moveVertically()` / `moveToLineBoundary()` use the rendered
// layout, which makes wrapped rows behave like the lines the user sees.

function moveUp(cm, sel) {
  return cm.moveVertically(sel, false);
}

function moveDown(cm, sel) {
  return cm.moveVertically(sel, true);
}

function cursorAt(cm, pos) {
  return cm.state.selection.constructor.cursor(pos);
}

function wordStartLeft(cm, pos) {
  if (pos === 0) return cursorAt(cm, 0);
  const text = cm.state.doc.sliceString(0, pos);
  let i = text.length - 1;
  while (i >= 0 && !/\w/.test(text[i])) i--;
  while (i >= 0 && /\w/.test(text[i])) i--;
  return cursorAt(cm, i + 1);
}

function wordEndRight(cm, pos) {
  const doc = cm.state.doc;
  if (pos === doc.length) return cursorAt(cm, doc.length);
  const text = doc.sliceString(pos);
  let i = 0;
  while (i < text.length && !/\w/.test(text[i])) i++;
  while (i < text.length && /\w/.test(text[i])) i++;
  return cursorAt(cm, pos + i);
}

// e.code -> function(cm, sel) -> new SelectionRange.
// All movement uses view-level APIs so it follows visual line wrapping.
const CODE_TO_MOVE = {
  KeyI:      moveUp,
  KeyK:      moveDown,
  KeyU:      (cm, sel) => cm.moveByChar(sel, false),
  KeyO:      (cm, sel) => cm.moveByChar(sel, true),
  KeyJ:      (cm, sel) => wordStartLeft(cm, sel.head),
  KeyL:      (cm, sel) => wordEndRight(cm, sel.head),
  KeyH:      (cm, sel) => cm.moveToLineBoundary(sel, false, true),
  Semicolon: (cm, sel) => cm.moveToLineBoundary(sel, true, true),
};

// --- settings tab ---

class SelectionShortcutsSettingTab extends PluginSettingTab {
  constructor(app, plugin) {
    super(app, plugin);
    this.plugin = plugin;
  }

  display() {
    const { containerEl } = this;
    containerEl.empty();
    new Setting(containerEl)
      .setName('Enable key repeat')
      .setDesc('When a key is held down, the cursor keeps moving — same as holding an arrow key.')
      .addToggle(toggle => toggle
        .setValue(this.plugin.settings.enableKeyRepeat)
        .onChange(async (value) => {
          this.plugin.settings.enableKeyRepeat = value;
          await this.plugin.saveSettings();
        }));

    new Setting(containerEl)
      .setName('Repeat speed (ms between steps)')
      .setDesc('Minimum delay between repeat movements when a key is held. 0 = OS rate (fastest). Higher = slower.')
      .addSlider(slider => slider
        .setLimits(0, 200, 10)
        .setValue(this.plugin.settings.repeatInterval)
        .setDynamicTooltip()
        .onChange(async (value) => {
          this.plugin.settings.repeatInterval = value;
          await this.plugin.saveSettings();
        }));
  }
}

// --- plugin ---

module.exports = class SelectionShortcuts extends Plugin {
  async onload() {
    await this.loadSettings();
    this.addSettingTab(new SelectionShortcutsSettingTab(this.app, this));

    this._lastRepeat = 0; // timestamp of the last processed repeat event

    // Use capture phase so our handler fires before CM6's own keydown handlers.
    // Without this, CM6 processes the key first (e.g. cmd+u has a CM6 default
    // binding) and moves the cursor before we can intercept.
    this.registerDomEvent(document, 'keydown', (e) => {
      // Only act on Cmd combos (no Ctrl, no Alt/Option)
      if (!e.metaKey || e.ctrlKey || e.altKey) return;

      const moveFn = CODE_TO_MOVE[e.code];
      if (!moveFn) return;

      const view = this.app.workspace.getActiveViewOfType(MarkdownView);
      if (!view) return;
      const cm = view.editor.cm;
      if (!cm || !cm.dom.contains(document.activeElement)) return;

      // Always cancel the event once we own the key combo — even when skipping
      // or throttling — so CM6's default bindings (e.g. cmd+shift+k = deleteLine)
      // never fire on the events we swallow.
      e.preventDefault();
      e.stopImmediatePropagation();

      // Skip repeating keystrokes if the setting is off
      if (e.repeat && !this.settings.enableKeyRepeat) return;
      // Throttle repeats to the configured interval
      if (e.repeat && this.settings.repeatInterval > 0) {
        const now = Date.now();
        if (now - this._lastRepeat < this.settings.repeatInterval) return;
        this._lastRepeat = now;
      }

      const sel = cm.state.selection.main;
      const moved = moveFn(cm, sel);
      const EditorSelection = cm.state.selection.constructor;
      // Shift held = extend selection; no shift = collapse cursor to new position.
      // Keep the goal column from moveVertically so repeated up/down stays in
      // the same visual column across short/wrapped lines.
      const range = e.shiftKey
        ? EditorSelection.range(sel.anchor, moved.head, moved.goalColumn)
        : moved;

      cm.dispatch(cm.state.update({
        selection: EditorSelection.create([range]),
        scrollIntoView: true,
        userEvent: e.shiftKey ? 'select' : 'move',
      }));
    }, { capture: true });
  }

  async loadSettings() {
    this.settings = Object.assign({}, DEFAULT_SETTINGS, await this.loadData());
  }

  async saveSettings() {
    await this.saveData(this.settings);
  }
};
