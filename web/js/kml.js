// Minimal client-side KML reader tailored to Google My Maps exports (the
// format the territory file was made in): <Style> blocks with Line/Poly
// color, and <Placemark> entries containing either a <Polygon> or a <Point>.
// Google's own KmlLayer only accepts a publicly-hosted URL (it fetches the
// file server-side), which a local file can't satisfy — parsing it
// ourselves and drawing plain google.maps.Polygon/Marker objects works
// entirely client-side instead.
const KML = {
  async load(url) {
    const res = await fetch(url);
    if (!res.ok) throw new Error(`Failed to load KML (${res.status})`);
    const text = await res.text();
    return this.parse(text);
  },

  parse(xmlText) {
    const doc = new DOMParser().parseFromString(xmlText, 'text/xml');
    const parseError = doc.querySelector('parsererror');
    if (parseError) throw new Error('Could not parse KML file.');

    const styles = this._parseStyles(doc);
    const placemarks = [];

    for (const pm of Array.from(doc.getElementsByTagName('Placemark'))) {
      const name = pm.getElementsByTagName('name')[0]?.textContent?.trim() || 'Untitled';
      const styleUrlEl = pm.getElementsByTagName('styleUrl')[0];
      const styleId = styleUrlEl ? styleUrlEl.textContent.trim().replace(/^#/, '') : null;
      const style = styles[styleId] || {};

      const polygon = pm.getElementsByTagName('Polygon')[0];
      if (polygon) {
        const coordsEl = polygon.getElementsByTagName('coordinates')[0];
        const path = this._parseCoordinates(coordsEl?.textContent);
        if (path.length) {
          placemarks.push({ type: 'polygon', name, path, style });
          continue;
        }
      }

      const point = pm.getElementsByTagName('Point')[0];
      if (point) {
        const coordsEl = point.getElementsByTagName('coordinates')[0];
        const pos = this._parseCoordinates(coordsEl?.textContent)[0];
        if (pos) {
          placemarks.push({ type: 'point', name, position: pos });
        }
      }
    }

    return placemarks;
  },

  _parseStyles(doc) {
    const styles = {};
    for (const styleEl of Array.from(doc.getElementsByTagName('Style'))) {
      const id = styleEl.getAttribute('id');
      if (!id) continue;
      const lineColor = styleEl.getElementsByTagName('LineStyle')[0]?.getElementsByTagName('color')[0]?.textContent;
      const polyColor = styleEl.getElementsByTagName('PolyStyle')[0]?.getElementsByTagName('color')[0]?.textContent;
      styles[id] = {
        strokeColor: lineColor ? this._kmlColorToRgba(lineColor) : null,
        fillColor: polyColor ? this._kmlColorToRgba(polyColor) : null,
      };
    }
    return styles;
  },

  // KML colors are aabbggrr hex — alpha, blue, green, red (reverse of CSS).
  _kmlColorToRgba(kmlColor) {
    const c = kmlColor.trim();
    if (c.length !== 8) return null;
    const a = parseInt(c.slice(0, 2), 16) / 255;
    const b = parseInt(c.slice(2, 4), 16);
    const g = parseInt(c.slice(4, 6), 16);
    const r = parseInt(c.slice(6, 8), 16);
    return { rgb: `rgb(${r},${g},${b})`, alpha: a };
  },

  _parseCoordinates(text) {
    if (!text) return [];
    return text
      .trim()
      .split(/\s+/)
      .map((triplet) => {
        const [lng, lat] = triplet.split(',').map(Number);
        if (Number.isNaN(lng) || Number.isNaN(lat)) return null;
        return { lat, lng };
      })
      .filter(Boolean);
  },
};
