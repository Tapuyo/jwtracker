const StatusesPage = {
  statuses: [],

  async refresh() {
    this.statuses = await Data.fetchStatuses();
    this._render();
  },

  _render() {
    const host = document.getElementById('statuses-table-wrap');
    host.innerHTML = '';
    if (!this.statuses.length) {
      host.appendChild(UI.el('div', { class: 'empty-state' }, 'No statuses yet.'));
      return;
    }

    const table = UI.el('table', {}, [
      UI.el('thead', {}, UI.el('tr', {}, [
        UI.el('th', {}, 'Color'), UI.el('th', {}, 'Name'), UI.el('th', {}, 'Sort order'),
        UI.el('th', {}, 'Active'), UI.el('th', {}, ''),
      ])),
    ]);
    const tbody = UI.el('tbody');

    for (const s of this.statuses) {
      tbody.appendChild(UI.el('tr', {}, [
        UI.el('td', {}, UI.el('span', { class: 'swatch', style: `background:${s.color}` })),
        UI.el('td', {}, s.name),
        UI.el('td', {}, String(s.sort_order)),
        UI.el('td', {}, s.is_active ? 'Yes' : UI.el('span', { class: 'muted' }, 'No')),
        UI.el('td', {}, UI.el('div', { class: 'row-actions' }, [
          UI.el('button', { class: 'btn btn-secondary btn-sm', type: 'button', onclick: () => this._openEdit(s) }, 'Edit'),
          UI.el('button', {
            class: `btn btn-sm ${s.is_active ? 'btn-danger' : 'btn-secondary'}`,
            type: 'button',
            onclick: () => this._toggleActive(s),
          }, s.is_active ? 'Deactivate' : 'Activate'),
        ])),
      ]));
    }

    table.appendChild(tbody);
    host.appendChild(table);
  },

  _openAdd() {
    this._openForm({ title: 'Add status', onSubmit: async (fd) => {
      await Data.createStatus({
        name: fd.get('name'),
        color: fd.get('color'),
        sortOrder: Number(fd.get('sortOrder') || 0),
      });
      UI.toast('Status added.');
      await this.refresh();
    } });
  },

  _openEdit(status) {
    this._openForm({
      title: 'Edit status',
      status,
      onSubmit: async (fd) => {
        await Data.updateStatus(status.id, {
          name: fd.get('name'),
          color: fd.get('color'),
          sort_order: Number(fd.get('sortOrder') || 0),
        });
        UI.toast('Status updated.');
        await this.refresh();
        MapView.refresh();
      },
    });
  },

  _openForm({ title, status, onSubmit }) {
    const nameInput = UI.el('input', { name: 'name', required: 'required', value: status?.name || '' });
    const colorInput = UI.el('input', { name: 'color', type: 'color', value: status?.color || '#1652C4' });
    const sortInput = UI.el('input', { name: 'sortOrder', type: 'number', value: String(status?.sort_order ?? 0) });

    const body = UI.el('div', {}, [
      UI.field('Name', nameInput),
      UI.field('Color', UI.el('div', { class: 'color-row' }, [colorInput])),
      UI.field('Sort order', sortInput),
    ]);

    UI.openModal({ title, bodyNode: body, onSubmit });
  },

  async _toggleActive(status) {
    await Data.updateStatus(status.id, { is_active: !status.is_active });
    UI.toast(`Status ${status.is_active ? 'deactivated' : 'activated'}.`);
    await this.refresh();
  },
};

document.getElementById('add-status-btn').addEventListener('click', () => StatusesPage._openAdd());
