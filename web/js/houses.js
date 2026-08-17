const HousesPage = {
  houses: [],
  statuses: [],

  async refresh() {
    const showDeleted = document.getElementById('houses-show-deleted').checked;
    const [houses, statuses] = await Promise.all([
      Data.fetchHouses({ includeDeleted: showDeleted }),
      Data.fetchStatuses(),
    ]);
    this.houses = houses;
    this.statuses = statuses;
    this._populateStatusFilter();
    this._render();
  },

  _populateStatusFilter() {
    const select = document.getElementById('houses-status-filter');
    const current = select.value;
    select.innerHTML = '<option value="">All statuses</option>';
    for (const s of this.statuses) {
      select.appendChild(UI.el('option', { value: s.id }, s.name));
    }
    select.value = current;
  },

  _render() {
    const search = document.getElementById('houses-search').value.trim().toLowerCase();
    const statusFilter = document.getElementById('houses-status-filter').value;

    const rows = this.houses.filter((h) => {
      if (statusFilter && h.status_id !== statusFilter) return false;
      if (search) {
        const haystack = `${h.name || ''} ${h.description || ''}`.toLowerCase();
        if (!haystack.includes(search)) return false;
      }
      return true;
    });

    const host = document.getElementById('houses-table-wrap');
    host.innerHTML = '';

    if (!rows.length) {
      host.appendChild(UI.el('div', { class: 'empty-state' }, 'No houses match.'));
      return;
    }

    const table = UI.el('table', {}, [
      UI.el('thead', {}, UI.el('tr', {}, [
        UI.el('th', {}, 'Name'), UI.el('th', {}, 'Status'), UI.el('th', {}, 'Description'),
        UI.el('th', {}, 'Updated'), UI.el('th', {}, 'Updated by'), UI.el('th', {}, ''),
      ])),
    ]);
    const tbody = UI.el('tbody');

    for (const h of rows) {
      const status = h.statuses;
      const actions = UI.el('div', { class: 'row-actions' }, [
        UI.el('button', { class: 'btn btn-secondary btn-sm', type: 'button', onclick: () => this._openEdit(h) }, 'Edit'),
        h.is_deleted
          ? UI.el('button', { class: 'btn btn-secondary btn-sm', type: 'button', onclick: () => this._restore(h) }, 'Restore')
          : UI.el('button', { class: 'btn btn-danger btn-sm', type: 'button', onclick: () => this._delete(h) }, 'Delete'),
      ]);

      tbody.appendChild(UI.el('tr', {}, [
        UI.el('td', {}, h.name || UI.el('span', { class: 'muted' }, 'Unnamed')),
        UI.el('td', {}, status
          ? UI.el('span', { class: 'badge' }, [UI.el('span', { class: 'dot', style: `background:${status.color}` }), status.name])
          : UI.el('span', { class: 'muted' }, '—')),
        UI.el('td', {}, h.description ? (h.description.length > 60 ? h.description.slice(0, 60) + '…' : h.description) : '—'),
        UI.el('td', {}, UI.fmtDate(h.updated_at)),
        UI.el('td', {}, h.updated_by_name || '—'),
        UI.el('td', {}, actions),
      ]));
    }

    table.appendChild(tbody);
    host.appendChild(table);
  },

  async _openEdit(house) {
    const nameInput = UI.el('input', { name: 'name', value: house.name || '' });
    const statusSelect = UI.el('select', { name: 'statusId' },
      this.statuses.map((s) => UI.el('option', { value: s.id, ...(s.id === house.status_id ? { selected: 'selected' } : {}) }, s.name)));
    const descInput = UI.el('textarea', { name: 'description' }, house.description || '');
    descInput.value = house.description || '';
    const membersEditor = await UI.buildMembersEditor(house.id);

    const body = UI.el('div', {}, [
      UI.field('Name', nameInput),
      UI.field('Status', statusSelect),
      UI.field('Description', descInput),
      membersEditor,
    ]);

    UI.openModal({
      title: 'Edit house',
      bodyNode: body,
      onSubmit: async (formData) => {
        await Data.updateHouse(house.id, {
          name: formData.get('name') || null,
          status_id: formData.get('statusId'),
          description: formData.get('description') || null,
        });
        UI.toast('House updated.');
        await this.refresh();
        MapView.refresh();
      },
    });
  },

  async _delete(house) {
    if (!confirm(`Mark "${house.name || 'this house'}" as deleted?`)) return;
    await Data.setHouseDeleted(house.id, true);
    UI.toast('House deleted.');
    await this.refresh();
    MapView.refresh();
  },

  async _restore(house) {
    await Data.setHouseDeleted(house.id, false);
    UI.toast('House restored.');
    await this.refresh();
    MapView.refresh();
  },
};

document.getElementById('houses-search').addEventListener('input', () => HousesPage._render());
document.getElementById('houses-status-filter').addEventListener('change', () => HousesPage._render());
document.getElementById('houses-show-deleted').addEventListener('change', () => HousesPage.refresh());
