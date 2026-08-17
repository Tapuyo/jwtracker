// Thin data-access layer over Supabase — every page reads/writes through
// these so table names and column names live in exactly one place.
const Data = {
  async fetchStatuses({ activeOnly = false } = {}) {
    let query = supabaseClient.from('statuses').select('*').order('sort_order', { ascending: true });
    if (activeOnly) query = query.eq('is_active', true);
    const { data, error } = await query;
    if (error) throw error;
    return data;
  },

  async fetchLabels({ activeOnly = false } = {}) {
    let query = supabaseClient.from('labels').select('*').order('name', { ascending: true });
    if (activeOnly) query = query.eq('is_active', true);
    const { data, error } = await query;
    if (error) throw error;
    return data;
  },

  async fetchHouses({ includeDeleted = false } = {}) {
    let query = supabaseClient
      .from('houses')
      .select('*, statuses(id, name, color)')
      .order('updated_at', { ascending: false });
    if (!includeDeleted) query = query.eq('is_deleted', false);
    const { data, error } = await query;
    if (error) throw error;
    return data;
  },

  async fetchVisitCount() {
    const { count, error } = await supabaseClient
      .from('visits')
      .select('id', { count: 'exact', head: true })
      .eq('is_deleted', false);
    if (error) throw error;
    return count ?? 0;
  },

  async createHouse({ latitude, longitude, name, statusId, description }) {
    const attribution = this._attribution();
    const { data, error } = await supabaseClient
      .from('houses')
      .insert({
        latitude, longitude, name: name || null, status_id: statusId,
        description: description || null, ...attribution,
      })
      .select()
      .single();
    if (error) throw error;
    return data;
  },

  async updateHouse(id, patch) {
    const { error } = await supabaseClient
      .from('houses')
      .update({ ...patch, updated_by_name: this._attribution().updated_by_name, updated_by_group: this._attribution().updated_by_group })
      .eq('id', id);
    if (error) throw error;
  },

  async setHouseDeleted(id, isDeleted) {
    return this.updateHouse(id, { is_deleted: isDeleted });
  },

  async fetchHouseholdMembers(houseId) {
    const { data, error } = await supabaseClient
      .from('household_members')
      .select('*')
      .eq('house_id', houseId)
      .eq('is_deleted', false)
      .order('full_name', { ascending: true });
    if (error) throw error;
    return data;
  },

  async createHouseholdMember({ houseId, fullName }) {
    const { error } = await supabaseClient
      .from('household_members')
      .insert({ house_id: houseId, full_name: fullName, ...this._attribution() });
    if (error) throw error;
  },

  async setHouseholdMemberDeleted(id, isDeleted) {
    const { error } = await supabaseClient
      .from('household_members')
      .update({
        is_deleted: isDeleted,
        updated_by_name: this._attribution().updated_by_name,
        updated_by_group: this._attribution().updated_by_group,
      })
      .eq('id', id);
    if (error) throw error;
  },

  async createStatus({ name, color, sortOrder }) {
    const { error } = await supabaseClient.from('statuses').insert({ name, color, sort_order: sortOrder ?? 0 });
    if (error) throw error;
  },

  async updateStatus(id, patch) {
    const { error } = await supabaseClient.from('statuses').update(patch).eq('id', id);
    if (error) throw error;
  },

  async createLabel({ name, color }) {
    const { error } = await supabaseClient.from('labels').insert({ name, color: color || null });
    if (error) throw error;
  },

  async updateLabel(id, patch) {
    const { error } = await supabaseClient.from('labels').update(patch).eq('id', id);
    if (error) throw error;
  },

  // Houses/visits have no login-based ownership — attribution is a
  // denormalized label. We use the signed-in admin's email as a stand-in
  // for name/group since the dashboard has no separate profile form.
  _attribution() {
    const email = Auth.user?.email || 'admin@dashboard';
    return {
      created_by_name: email,
      created_by_group: 'Admin Dashboard',
      updated_by_name: email,
      updated_by_group: 'Admin Dashboard',
    };
  },
};
