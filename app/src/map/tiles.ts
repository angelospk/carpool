// Where the map comes from, and why there is not one by default.
//
// The app draws nothing until somebody configures a tile source. That is not an
// oversight: OpenStreetMap's own tile servers are for OSM's own site and their
// policy asks applications not to use them, so an app that shipped pointing at
// tile.openstreetmap.org would be freeloading on a charity's bandwidth and
// would be cut off. Every alternative — MapTiler, Stadia, Protomaps — has a
// free tier and wants a key, and a key belongs to whoever deploys this, not to
// a file in the repository.
//
// So: one environment variable holding an XYZ template, and no map without it.
// Raster rather than vector because it is the one shape every provider offers
// and the one both platforms can draw with what is already installed.
//
//   EXPO_PUBLIC_MAP_TILES_URL=https://tiles.example/{z}/{x}/{y}.png?key=…
//
// The attribution travels with it, because every one of those providers
// requires it on the map itself and OSM's licence requires crediting the
// contributors whatever the provider.

// Read when asked rather than captured at import. Expo inlines these at build
// time either way, so nothing is lost — and it means a test can decide what is
// configured without reloading the module, which under jest would hand it a
// second copy of React and break every hook in the component.
export function tileURL() {
  return (process.env.EXPO_PUBLIC_MAP_TILES_URL ?? '').trim();
}

export function attribution() {
  // Empty counts as unset: a build passes the variable on whether or not
  // anybody set it, and a map with no credit breaks OSM's licence.
  return (process.env.EXPO_PUBLIC_MAP_ATTRIBUTION ?? '').trim() || '© OpenStreetMap contributors';
}

/** Whether a map can be drawn at all. */
export function haveTiles() {
  return tileURL().length > 0;
}

/**
 * The style, built here rather than fetched.
 *
 * What is configured is one XYZ template, and a style wrapped around a raster
 * source is six lines — so both platforms draw the same thing from the same
 * function, and a provider that offers vector tiles can be pointed at through
 * the same variable and simply be drawn as raster.
 */
export function rasterStyle() {
  return {
    version: 8 as const,
    sources: {
      base: {
        type: 'raster' as const,
        tiles: [tileURL()],
        tileSize: 256,
        attribution: attribution(),
      },
    },
    layers: [{ id: 'base', type: 'raster' as const, source: 'base' }],
  };
}
