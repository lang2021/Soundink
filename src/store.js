// App state store — lightweight pub/sub

export const store = {
  mode: 'bars',      // 'bars' | 'waveform' | 'radial' | 'sphere'
  theme: 'cyan',     // 'cyan' | 'purple' | 'gold'
  sensitivity: 50,   // 0–100
  isActive: false,   // microphone active

  themes: {
    cyan: {
      name: 'Aurora',
      primary: '#00d2ff',
      secondary: '#0077aa',
      accent: '#00ff88',
      accent2: '#00ffcc',
      particle: '#88ffff',
      bg: '#0a0a0f',
      bgHex: 0x0a0a0f,
    },
    purple: {
      name: 'Neon',
      primary: '#aa44ff',
      secondary: '#ff006e',
      accent: '#ff88cc',
      accent2: '#cc44ff',
      particle: '#ffaaff',
      bg: '#0a000f',
      bgHex: 0x0a000f,
    },
    gold: {
      name: 'Ember',
      primary: '#ffaa00',
      secondary: '#ff4400',
      accent: '#ffdd44',
      accent2: '#ff8800',
      particle: '#ffeeaa',
      bg: '#0a0800',
      bgHex: 0x0a0800,
    },
  },

  getTheme() {
    return this.themes[this.theme];
  },

  _listeners: [],

  subscribe(fn) {
    this._listeners.push(fn);
    return () => {
      this._listeners = this._listeners.filter((l) => l !== fn);
    };
  },

  set(key, value) {
    this[key] = value;
    this._listeners.forEach((fn) => fn(key, value));
  },
};
