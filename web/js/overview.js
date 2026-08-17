const OverviewPage = {
  async refresh() {
    const [statuses, houses, visitCount] = await Promise.all([
      Data.fetchStatuses(),
      Data.fetchHouses(),
      Data.fetchVisitCount(),
    ]);

    const counts = {};
    for (const h of houses) counts[h.status_id] = (counts[h.status_id] || 0) + 1;

    const statGrid = document.getElementById('overview-stats');
    statGrid.innerHTML = '';
    statGrid.appendChild(this._statCard(houses.length, 'Active houses'));
    statGrid.appendChild(this._statCard(visitCount, 'Logged visits'));
    statGrid.appendChild(this._statCard(statuses.filter((s) => s.is_active).length, 'Active statuses'));

    const breakdown = document.getElementById('overview-status-breakdown');
    breakdown.innerHTML = '';
    if (!statuses.length) {
      breakdown.appendChild(UI.el('div', { class: 'empty-state' }, 'No statuses configured yet.'));
      return;
    }
    const table = UI.el('table', {}, [
      UI.el('thead', {}, UI.el('tr', {}, [
        UI.el('th', {}, 'Status'), UI.el('th', {}, 'Houses'), UI.el('th', {}, 'Share'),
      ])),
    ]);
    const tbody = UI.el('tbody');
    const total = houses.length || 1;
    for (const s of statuses) {
      const n = counts[s.id] || 0;
      tbody.appendChild(UI.el('tr', {}, [
        UI.el('td', {}, UI.el('span', { class: 'badge' }, [
          UI.el('span', { class: 'dot', style: `background:${s.color}` }), s.name,
        ])),
        UI.el('td', {}, String(n)),
        UI.el('td', {}, `${Math.round((n / total) * 100)}%`),
      ]));
    }
    table.appendChild(tbody);
    breakdown.appendChild(table);
  },

  _statCard(value, label) {
    return UI.el('div', { class: 'stat-card' }, [
      UI.el('div', { class: 'value' }, String(value)),
      UI.el('div', { class: 'label' }, label),
    ]);
  },
};
