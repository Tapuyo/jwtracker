const LabelsPage = {
  labels: [],

  async refresh() {
    this.labels = await Data.fetchLabels();
    this._render();
  },

  _render() {
    const host = document.getElementById('labels-table-wrap');
    host.innerHTML = '';
    if (!this.labels.length) {
      host.appendChild(UI.el('div', { class: 'empty-state' }, 'No labels yet.'));
      return;
    }

    const table = UI.el('table', {}, [
      UI.el('thead', {}, UI.el('tr', {}, [
        UI.el('th', {}, 'Color'), UI.el('th', {}, 'Name'), UI.el('th', {}, 'Active'), UI.el('th', {}, ''),
      ])),
    ]);
    const tbody = UI.el('tbody');

    for (const l of this.labels) {
      tbody.appendChild(UI.el('tr', {}, [
        UI.el('td', {}, l.color ? UI.el('span', { class: 'swatch', style: `background:${l.color}` }) : UI.el('span', { class: 'muted' }, '—')),
        UI.el('td', {}, l.name),
        UI.el('td', {}, l.is_active ? 'Yes' : UI.el('span', { class: 'muted' }, 'No')),
        UI.el('td', {}, UI.el('div', { class: 'row-actions' }, [
          UI.el('button', { class: 'btn btn-secondary btn-sm', type: 'button', onclick: () => this._openEdit(l) }, 'Edit'),
          UI.el('button', {
            class: `btn btn-sm ${l.is_active ? 'btn-danger' : 'btn-secondary'}`,
            type: 'button',
            onclick: () => this._toggleActive(l),
          }, l.is_active ? 'Deactivate' : 'Activate'),
        ])),
      ]));
    }

    table.appendChild(tbody);
    host.appendChild(table);
  },

  _openAdd() {
    this._openForm({ title: 'Add label', onSubmit: async (fd) => {
      await Data.createLabel({ name: fd.get('name'), color: fd.get('color') });
      UI.toast('Label added.');
      await this.refresh();
    } });
  },

  _openEdit(label) {
    this._openForm({
      title: 'Edit label',
      label,
      onSubmit: async (fd) => {
        await Data.updateLabel(label.id, { name: fd.get('name'), color: fd.get('color') || null });
        UI.toast('Label updated.');
        await this.refresh();
      },
    });
  },

  _openForm({ title, label, onSubmit }) {
    const nameInput = UI.el('input', { name: 'name', required: 'required', value: label?.name || '' });
    const colorInput = UI.el('input', { name: 'color', type: 'color', value: label?.color || '#1652C4' });

    const body = UI.el('div', {}, [
      UI.field('Name', nameInput),
      UI.field('Color', UI.el('div', { class: 'color-row' }, [colorInput])),
    ]);

    UI.openModal({ title, bodyNode: body, onSubmit });
  },

  async _toggleActive(label) {
    await Data.updateLabel(label.id, { is_active: !label.is_active });
    UI.toast(`Label ${label.is_active ? 'deactivated' : 'activated'}.`);
    await this.refresh();
  },
};

document.getElementById('add-label-btn').addEventListener('click', () => LabelsPage._openAdd());
