const App = {
  currentPage: 'overview',

  pageLoaders: {
    overview: () => OverviewPage.refresh(),
    map: () => MapView.ensureLoaded(),
    houses: () => HousesPage.refresh(),
    statuses: () => StatusesPage.refresh(),
    labels: () => LabelsPage.refresh(),
  },

  pageTitles: {
    overview: 'Overview',
    map: 'Territory Map',
    houses: 'Houses',
    statuses: 'Statuses',
    labels: 'Labels',
  },

  async init() {
    document.querySelectorAll('.nav-item').forEach((item) => {
      item.addEventListener('click', () => this.showPage(item.dataset.page));
    });
    document.getElementById('refresh-btn').addEventListener('click', () => this._loadCurrentPage());

    const user = await Auth.init();
    this.onAuthChange(user);
  },

  onAuthChange(user) {
    const loginView = document.getElementById('view-login');
    const appView = document.getElementById('view-app');
    if (user) {
      loginView.classList.add('hidden');
      appView.classList.remove('hidden');
      document.getElementById('current-user-email').textContent = user.email || '';
      document.getElementById('login-form').reset();
      this._loadCurrentPage();
    } else {
      loginView.classList.remove('hidden');
      appView.classList.add('hidden');
    }
  },

  showPage(page) {
    if (!this.pageLoaders[page]) return;
    this.currentPage = page;

    document.querySelectorAll('.nav-item').forEach((item) => {
      item.classList.toggle('active', item.dataset.page === page);
    });
    document.querySelectorAll('.page').forEach((section) => {
      section.classList.toggle('active', section.id === `page-${page}`);
    });
    document.getElementById('page-title').textContent = this.pageTitles[page];

    this._loadCurrentPage();
  },

  async _loadCurrentPage() {
    try {
      await this.pageLoaders[this.currentPage]();
    } catch (err) {
      UI.toast(err.message || String(err), true);
    }
  },
};

App.init();
