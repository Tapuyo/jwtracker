// Leaflet + OpenStreetMap view: territory boundaries (parsed from the KML)
// + live house markers colored by status, with click-to-add and click-to-view.
// No API key needed — OSM tiles are free to use within their usage policy
// (https://operations.osmfoundation.org/policies/tiles/), which is plenty
// for a small admin dashboard like this.
//
// House detail/edit/add uses the right-side drawer (js/ui.js openDrawer),
// not a Leaflet popup — a popup lives inside Leaflet's own panes, which
// kept fighting our modal for z-index. The drawer is plain app DOM stacked
// above everything, so that whole class of bug goes away.
const MapView = {
  map: null,
  loaded: false,
  houseMarkers: [],
  statuses: [],

  async ensureLoaded() {
    if (this.loaded) return;
    this._initMap();
    this._renderLegend([]);
    await this._loadTerritory();
    await this.refreshHouses();
    this.loaded = true;
  },

  async refresh() {
    // No-op until the map has actually been opened once — ensureLoaded()
    // fetches fresh houses on its own the first time the Map page is shown.
    if (!this.loaded) return;
    await this.refreshHouses();
  },

  _initMap() {
    this.map = L.map('gmap', {
      center: [9.85, 124.32], // Pilar, Bohol — overridden by fitBounds once the KML loads
      zoom: 14,
    });

    L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', {
      maxZoom: 19,
      attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors',
    }).addTo(this.map);

    this.map.on('click', (e) => {
      // Defensive guard: a tap that lands on a popup/marker/polygon (touch
      // hit targets are forgiving, and mobile Safari can fire a synthetic
      // click after the tap) should never fall through to "add a house
      // here" — only genuine background-map taps should.
      const target = e.originalEvent?.target;
      if (target && target.closest('.leaflet-popup, .leaflet-marker-icon, path')) return;
      this._promptAddHouse(e.latlng.lat, e.latlng.lng);
    });
  },

  async _loadTerritory() {
    try {
      const placemarks = await KML.load(window.APP_CONFIG.territoryKmlUrl);
      const bounds = L.latLngBounds([]);

      for (const pm of placemarks) {
        if (pm.type === 'polygon') {
          const stroke = pm.style.strokeColor;
          const fill = pm.style.fillColor;
          const polygon = L.polygon(pm.path, {
            color: stroke?.rgb || '#1652C4',
            opacity: stroke ? stroke.alpha : 0.9,
            weight: 2,
            fillColor: fill?.rgb || '#1652C4',
            fillOpacity: fill ? fill.alpha : 0.12,
          }).addTo(this.map);
          // Territory boundaries are read-only labels, so a plain Leaflet
          // popup (no buttons/forms inside) is fine here.
          polygon.bindPopup(`<strong>${UI.escapeHtml(pm.name)}</strong><br><span style="color:#667085;font-size:12px;">Territory boundary</span>`);
          polygon.on('click', (e) => L.DomEvent.stopPropagation(e));
          pm.path.forEach((p) => bounds.extend([p.lat, p.lng]));
        } else if (pm.type === 'point') {
          const marker = L.marker([pm.position.lat, pm.position.lng], { title: pm.name }).addTo(this.map);
          marker.bindPopup(`<strong>${UI.escapeHtml(pm.name)}</strong>`);
          marker.on('click', (e) => L.DomEvent.stopPropagation(e));
          bounds.extend([pm.position.lat, pm.position.lng]);
        }
      }

      if (bounds.isValid()) this.map.fitBounds(bounds, { padding: [20, 20] });
    } catch (err) {
      UI.toast('Territory KML failed to load: ' + err.message, true);
    }
  },

  async refreshHouses() {
    const [statuses, houses] = await Promise.all([Data.fetchStatuses(), Data.fetchHouses()]);
    this.statuses = statuses;
    this._renderLegend(statuses);

    this.houseMarkers.forEach((m) => this.map.removeLayer(m));
    this.houseMarkers = [];

    for (const house of houses) {
      const color = house.statuses?.color || '#9E9E9E';
      const marker = L.circleMarker([house.latitude, house.longitude], {
        radius: 11, // bigger than the visual needs, so it's an easy touch target on mobile
        color: '#ffffff',
        weight: 2,
        fillColor: color,
        fillOpacity: 1,
      }).addTo(this.map);
      marker.on('click', (e) => {
        L.DomEvent.stopPropagation(e);
        this._openHouseDrawer(house);
      });
      this.houseMarkers.push(marker);
    }
  },

  _openHouseDrawer(house) {
    const status = house.statuses;
    const body = UI.el('div', {}, [
      UI.el('div', { style: 'display:flex;align-items:center;gap:8px;font-size:13px;' }, [
        UI.el('span', { style: `width:10px;height:10px;border-radius:50%;background:${status?.color || '#9E9E9E'};display:inline-block;flex-shrink:0;` }),
        status?.name || 'Unknown status',
      ]),
      UI.el('p', { class: 'muted', style: 'margin-top:14px;font-size:13px;' },
        house.description || 'No description.'),
      UI.el('div', { class: 'drawer-actions' }, [
        UI.el('button', { type: 'button', class: 'btn btn-secondary', onclick: () => this._openEditHouseDrawer(house) }, 'Edit'),
        UI.el('button', { type: 'button', class: 'btn btn-danger', onclick: () => this._deleteHouse(house) }, 'Delete'),
      ]),
    ]);
    UI.openDrawer({ title: house.name || 'Unnamed house', bodyNode: body });
  },

  async _openEditHouseDrawer(house) {
    const nameInput = UI.el('input', { name: 'name', value: house.name || '' });
    const statusSelect = UI.el('select', { name: 'statusId' },
      this.statuses.map((s) => UI.el('option', { value: s.id, ...(s.id === house.status_id ? { selected: 'selected' } : {}) }, s.name)));
    const descInput = UI.el('textarea', { name: 'description' });
    descInput.value = house.description || '';
    const membersEditor = await UI.buildMembersEditor(house.id);

    const form = this._buildDrawerForm({
      fields: [UI.field('Name', nameInput), UI.field('Status', statusSelect), UI.field('Description', descInput), membersEditor],
      submitLabel: 'Save',
      onCancel: () => this._openHouseDrawer(house),
      onSubmit: async (formData) => {
        await Data.updateHouse(house.id, {
          name: formData.get('name') || null,
          status_id: formData.get('statusId'),
          description: formData.get('description') || null,
        });
        UI.toast('House updated.');
        UI.closeDrawer();
        await this.refreshHouses();
      },
    });

    UI.openDrawer({ title: 'Edit house', bodyNode: form });
  },

  async _deleteHouse(house) {
    if (!confirm(`Mark "${house.name || 'this house'}" as deleted?`)) return;
    await Data.setHouseDeleted(house.id, true);
    UI.toast('House deleted.');
    UI.closeDrawer();
    await this.refreshHouses();
  },

  _renderLegend(statuses) {
    const host = document.getElementById('map-legend');
    host.innerHTML = '';
    for (const s of statuses) {
      host.appendChild(UI.el('span', { class: 'badge' }, [
        UI.el('span', { class: 'dot', style: `background:${s.color}` }),
        s.name,
      ]));
    }
  },

  async _promptAddHouse(lat, lng) {
    const statuses = this.statuses.length ? this.statuses : await Data.fetchStatuses();
    const nameInput = UI.el('input', { name: 'name', placeholder: 'e.g. Corner house, blue gate' });
    const statusSelect = UI.el('select', { name: 'statusId' },
      statuses.map((s) => UI.el('option', { value: s.id }, s.name)));
    const descInput = UI.el('textarea', { name: 'description', placeholder: 'Optional notes' });

    const form = this._buildDrawerForm({
      fields: [
        UI.el('p', { class: 'muted', style: 'margin-top:0;font-size:13px;' }, `New house at ${lat.toFixed(6)}, ${lng.toFixed(6)}`),
        UI.field('Name', nameInput),
        UI.field('Status', statusSelect),
        UI.field('Description', descInput),
      ],
      submitLabel: 'Add house',
      onCancel: () => UI.closeDrawer(),
      onSubmit: async (formData) => {
        await Data.createHouse({
          latitude: lat,
          longitude: lng,
          name: formData.get('name'),
          statusId: formData.get('statusId'),
          description: formData.get('description'),
        });
        UI.toast('House added.');
        UI.closeDrawer();
        await this.refreshHouses();
      },
    });

    UI.openDrawer({ title: 'Add house', bodyNode: form });
  },

  // Shared form-wiring for the drawer's edit/add forms: renders fields +
  // Cancel/Save actions, handles submit (disables the button, shows errors).
  _buildDrawerForm({ fields, submitLabel, onCancel, onSubmit }) {
    const form = UI.el('form', {});
    fields.forEach((f) => form.appendChild(f));

    const errorBox = UI.el('div', { class: 'error-msg hidden' });
    form.appendChild(errorBox);

    const actions = UI.el('div', { class: 'drawer-actions' }, [
      UI.el('button', { type: 'button', class: 'btn btn-secondary', onclick: onCancel }, 'Cancel'),
      UI.el('button', { type: 'submit', class: 'btn btn-primary' }, submitLabel),
    ]);
    form.appendChild(actions);

    form.addEventListener('submit', async (e) => {
      e.preventDefault();
      const submitBtn = actions.querySelector('button[type=submit]');
      submitBtn.disabled = true;
      errorBox.classList.add('hidden');
      try {
        await onSubmit(new FormData(form));
      } catch (err) {
        errorBox.textContent = err.message || String(err);
        errorBox.classList.remove('hidden');
      } finally {
        submitBtn.disabled = false;
      }
    });

    return form;
  },
};
