import Alpine from 'alpinejs';
import { fetchSessionStudent, endSession, logAuditEvent } from './api';
import type { AppStore } from './store';
import type { DashboardStore } from '../components/dashboard';
import type { MgmtStore } from '../components/mgmt';

function store(): AppStore {
  return Alpine.store('app') as AppStore;
}

export function handleLogout(): void {
  const emp = store().currentEmployee;
  if (emp) {
    void logAuditEvent({
      actor_id: emp.homebase_id,
      actor_name: emp.name,
      action: 'logout',
      target_id: emp.homebase_id,
      target_name: emp.name,
      description: `${emp.name} signed out`,
    }).catch(() => {});
  }
  void endSession().catch(() => {});
  store().clearEmployee();
  store().showScreen('login');
}

export async function restoreSession(): Promise<boolean> {
  const raw = localStorage.getItem('employee');
  if (!raw) return false;

  try {
    // The saved copy only says someone was signed in. Who they are and what
    // role they hold comes from the server, so editing it grants nothing.
    const emp = await fetchSessionStudent();
    if (!emp) {
      store().clearEmployee();
      return false;
    }
    store().setEmployee(emp);

    const isManager = emp.role_id === 3;
    if (isManager) {
      store().showScreen('mgmt');
      await (Alpine.store('mgmt') as MgmtStore).load();
    } else {
      store().showScreen('dashboard');
      await (Alpine.store('dashboard') as DashboardStore).load(emp.homebase_id);
    }
    return true;
  } catch {
    store().clearEmployee();
    return false;
  }
}
