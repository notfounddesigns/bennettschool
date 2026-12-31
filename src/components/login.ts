import Alpine from 'alpinejs';
import { loginEmployee, saveSessionToken, logAuditEvent } from '../lib/api';
import type { AppStore } from '../lib/store';
import type { DashboardStore } from './dashboard';
import type { MgmtStore } from './mgmt';

export function loginData() {
  return {
    name: '',
    password: '',
    error: '',
    loading: false,

    async submit() {
      this.error = '';
      // Normalize iPad smart-quote apostrophes so names like "O'Neal" match.
      const name = (this.name as string).trim().replace(/[‘’]/g, "'");
      const password = this.password as string;

      if (!name) { this.error = 'Please enter your first and last name.'; return; }
      if (!password) { this.error = 'Please enter your password.'; return; }

      const parts = name.split(' ').filter(Boolean);
      if (parts.length < 2) { this.error = 'Please enter your first and last name.'; return; }

      const [first, last] = parts;
      this.loading = true;

      try {
        const data = await loginEmployee(first, last, password);
        const store = Alpine.store('app') as AppStore;
        store.setEmployee(data.student);
        saveSessionToken(data.token);
        void logAuditEvent({
          actor_id: data.student.homebase_id,
          actor_name: data.student.name,
          action: 'login',
          target_id: data.student.homebase_id,
          target_name: data.student.name,
          description: `${data.student.name} signed in`,
        }).catch(() => {});

        if (data.result === 'first_time') {
          store.showScreen('setpass');
          return;
        }

        const isManager = data.student.role_id === 3;
        if (isManager) {
          store.showScreen('mgmt');
          await (Alpine.store('mgmt') as MgmtStore).load();
        } else {
          store.showScreen('dashboard');
          await (Alpine.store('dashboard') as DashboardStore).load(data.student.homebase_id);
        }
      } catch (e: unknown) {
        this.error = e instanceof Error ? e.message : 'Network error. Please try again.';
      } finally {
        this.password = '';
        this.loading = false;
      }
    },
  };
}
