// Local demo storage. Production should use IndexedDB + authenticated API sync.
const Store = {
  read(key, fallback) {
    try { const value = localStorage.getItem(`layerfarm:${key}`); return value ? JSON.parse(value) : fallback; }
    catch { return fallback; }
  },
  write(key, value) {
    localStorage.setItem(`layerfarm:${key}`, JSON.stringify(value));
    document.dispatchEvent(new CustomEvent("layerfarm:saved"));
  }
};
