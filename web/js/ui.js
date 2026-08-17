// Small shared UI helpers used across pages.
const UI = {
  el(tag, attrs = {}, children = []) {
    const node = document.createElement(tag);
    for (const [key, value] of Object.entries(attrs)) {
      if (key === 'class') node.className = value;
      else if (key === 'html') node.innerHTML = value;
      else if (key.startsWith('on') && typeof value === 'function') {
        node.addEventListener(key.slice(2), value);
      } else if (value !== null && value !== undefined) {
        node.setAttribute(key, value);
      }
    }
    for (const child of [].concat(children)) {
      if (child === null || child === undefined) continue;
      node.appendChild(typeof child === 'string' ? document.createTextNode(child) : child);
    }
    return node;
  },

  escapeHtml(str) {
    return String(str ?? '').replace(/[&<>"']/g, (c) => ({
      '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
    }[c]));
  },

  fmtDate(iso) {
    if (!iso) return '—';
    try {
      return new Date(iso).toLocaleString(undefined, {
        year: 'numeric', month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit',
      });
    } catch { return iso; }
  },

  toast(message, isError = false) {
    let host = document.getElementById('toast-host');
    if (!host) {
      host = this.el('div', { id: 'toast-host', style: 'position:fixed;bottom:20px;right:20px;z-index:2000;display:flex;flex-direction:column;gap:8px;' });
      document.body.appendChild(host);
    }
    const node = this.el('div', {
      style: `background:${isError ? '#e53935' : '#101a33'};color:#fff;padding:10px 16px;border-radius:8px;font-size:13px;box-shadow:0 4px 14px rgba(0,0,0,.2);`,
    }, message);
    host.appendChild(node);
    setTimeout(() => node.remove(), 3200);
  },

  openModal({ title, bodyNode, onSubmit, submitLabel = 'Save' }) {
    this.closeModal();
    const form = this.el('form', {});
    form.appendChild(bodyNode);

    const errorBox = this.el('div', { class: 'error-msg hidden' });
    form.appendChild(errorBox);

    const actions = this.el('div', { class: 'modal-actions' }, [
      this.el('button', { type: 'button', class: 'btn btn-secondary', onclick: () => UI.closeModal() }, 'Cancel'),
      this.el('button', { type: 'submit', class: 'btn btn-primary' }, submitLabel),
    ]);
    form.appendChild(actions);

    form.addEventListener('submit', async (e) => {
      e.preventDefault();
      const submitBtn = actions.querySelector('button[type=submit]');
      submitBtn.disabled = true;
      errorBox.classList.add('hidden');
      try {
        await onSubmit(new FormData(form));
        UI.closeModal();
      } catch (err) {
        errorBox.textContent = err.message || String(err);
        errorBox.classList.remove('hidden');
      } finally {
        submitBtn.disabled = false;
      }
    });

    const modal = this.el('div', { class: 'modal' }, [
      this.el('h3', {}, title),
      form,
    ]);
    const backdrop = this.el('div', { class: 'modal-backdrop', id: 'active-modal' }, [modal]);
    backdrop.addEventListener('click', (e) => { if (e.target === backdrop) UI.closeModal(); });
    document.getElementById('modal-root').appendChild(backdrop);
  },

  closeModal() {
    const existing = document.getElementById('active-modal');
    if (existing) existing.remove();
  },

  field(labelText, inputNode) {
    return this.el('div', { class: 'field' }, [
      this.el('label', {}, labelText),
      inputNode,
    ]);
  },

  // Shared "household members" list-and-add editor, used inside both the
  // map drawer's edit form and the Houses table's edit modal. Writes happen
  // immediately per add/remove (not bundled into the house's Save button),
  // since members are their own row, not a field on the house.
  async buildMembersEditor(houseId) {
    const container = this.el('div', { class: 'field' }, [
      this.el('label', {}, 'Household members'),
    ]);
    const list = this.el('div', { style: 'display:flex;flex-direction:column;gap:6px;margin-bottom:10px;' });
    container.appendChild(list);

    const renderList = async () => {
      list.innerHTML = '';
      const members = await Data.fetchHouseholdMembers(houseId);
      if (!members.length) {
        list.appendChild(this.el('div', { class: 'muted', style: 'font-size:12px;' }, 'No household members yet.'));
      }
      for (const m of members) {
        list.appendChild(this.el('div', { style: 'display:flex;align-items:center;justify-content:space-between;gap:8px;font-size:13px;' }, [
          this.el('span', {}, m.full_name),
          this.el('button', {
            type: 'button', class: 'btn btn-danger btn-sm',
            onclick: async () => {
              await Data.setHouseholdMemberDeleted(m.id, true);
              UI.toast('Member removed.');
              await renderList();
            },
          }, 'Remove'),
        ]));
      }
    };

    const nameInput = this.el('input', { type: 'text', placeholder: 'Full name' });
    const addMember = async () => {
      const name = nameInput.value.trim();
      if (!name) return;
      await Data.createHouseholdMember({ houseId, fullName: name });
      nameInput.value = '';
      UI.toast('Member added.');
      await renderList();
    };
    // Enter shouldn't submit the outer house-edit form — it should add the member.
    nameInput.addEventListener('keydown', (e) => {
      if (e.key === 'Enter') { e.preventDefault(); addMember(); }
    });

    container.appendChild(this.el('div', { style: 'display:flex;gap:6px;' }, [
      nameInput,
      this.el('button', { type: 'button', class: 'btn btn-secondary btn-sm', onclick: addMember }, 'Add'),
    ]));

    await renderList();
    return container;
  },

  // Right-side drawer — used by the map view instead of a Leaflet popup, so
  // house detail/edit UI is plain app DOM rather than something nested
  // inside Leaflet's own panes (which made it fight z-index with the map).
  openDrawer({ title, bodyNode }) {
    document.getElementById('drawer-title').textContent = title;
    const body = document.getElementById('drawer-body');
    body.innerHTML = '';
    body.appendChild(bodyNode);
    document.getElementById('house-drawer').classList.add('open');
    document.getElementById('drawer-backdrop').classList.add('open');
  },

  closeDrawer() {
    document.getElementById('house-drawer').classList.remove('open');
    document.getElementById('drawer-backdrop').classList.remove('open');
  },
};

document.getElementById('drawer-close').addEventListener('click', () => UI.closeDrawer());
document.getElementById('drawer-backdrop').addEventListener('click', () => UI.closeDrawer());
