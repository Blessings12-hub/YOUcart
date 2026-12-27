import * as ImagePicker from 'expo-image-picker';

import { rows, type Row } from '../../domain/deliveryDept';
import { supabase } from '../../lib/supabase';
import { readPhoto, uploadObject } from '../../lib/storage';

async function call<T = unknown>(fn: string, args?: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.rpc(fn, args ?? {});
  if (error) throw error;
  return data as T;
}
const list = async (fn: string, args?: Record<string, unknown>): Promise<Row[]> => rows(await call(fn, args));

// ---- Driver
export const driverMine = () => call<Row | null>('delivery_driver_mine');
export const myInvites = () => list('delivery_driver_invites_mine');
export const driverJobs = () => list('delivery_job_driver_list');
export const driverHistory = () => list('delivery_job_driver_history');
export const setAvailability = (a: 'available' | 'offline') => call('delivery_driver_set_availability', { p_availability: a });
export const respondToJob = (job: string, accept: boolean, reason?: string) => call('delivery_job_respond', { p_job: job, p_accept: accept, p_reason: reason ?? null });
export const collectJob = (job: string, pin: string) => call<Row>('delivery_collect_verify', { p_job: job, p_pin: pin });
export const startTransit = (job: string) => call('delivery_start_transit', { p_job: job });
export const completeJob = (job: string, pin: string) => call<Row>('delivery_complete_verify', { p_job: job, p_pin: pin });
export const failJob = (job: string, kind: string, note: string) => call<Row>('delivery_job_fail', { p_job: job, p_kind: kind, p_note: note || null });

export type DriverForm = {
  company: string; fullName: string; phone: string; email: string; vehicle: string; plate: string; idType: string; idNumber: string;
  licence: string; licenceExpiry: string; emergencyName: string; emergencyPhone: string; locations: number[];
  photo: string | null; idFront: string | null; idBack: string | null; licenceFile: string | null;
};

async function pickPhoto(camera: boolean): Promise<string | null> {
  const res = camera
    ? await ImagePicker.launchCameraAsync({ mediaTypes: ['images'], quality: 0.7 })
    : await ImagePicker.launchImageLibraryAsync({ mediaTypes: ['images'], quality: 0.7 });
  return res.canceled || !res.assets[0] ? null : res.assets[0].uri;
}
export const pickDocument = () => pickPhoto(false);
export const takePhoto = () => pickPhoto(true);

async function uploadDoc(userId: string, kind: string, uri: string | null): Promise<string | null> {
  if (!uri) return null;
  const path = `${userId}/${kind}-${Date.now()}.jpg`;
  await uploadObject('delivery-documents', path, await readPhoto(uri));
  return path;
}

export async function registerDriver(userId: string, f: DriverForm): Promise<void> {
  const [photo, front, back, lic] = await Promise.all([
    uploadDoc(userId, 'photo', f.photo), uploadDoc(userId, 'id-front', f.idFront), uploadDoc(userId, 'id-back', f.idBack), uploadDoc(userId, 'licence', f.licenceFile),
  ]);
  await call('delivery_driver_register', {
    p_company: f.company.trim(), p_full_name: f.fullName, p_phone: f.phone, p_email: f.email || null, p_vehicle_type: f.vehicle,
    p_vehicle_registration: f.plate || null, p_identity_type: f.idType, p_identity_number: f.idNumber, p_licence_number: f.licence || null,
    p_licence_expiry: f.licenceExpiry || null, p_emergency_name: f.emergencyName, p_emergency_phone: f.emergencyPhone,
    p_photo_path: photo, p_id_front_path: front, p_id_back_path: back, p_licence_path: lic, p_locations: f.locations,
  });
}

export async function addProof(userId: string, job: string, kind: 'pickup' | 'delivery' | 'damage' | 'failure'): Promise<boolean> {
  void userId;
  const uri = await takePhoto();
  if (!uri) return false;
  const path = `${job}/${kind}-${Date.now()}.jpg`;
  await uploadObject('delivery-proofs', path, await readPhoto(uri));
  await call('delivery_proof_add', { p_job: job, p_kind: kind, p_path: path });
  return true;
}
export const proofList = (job: string) => list('delivery_proof_list', { p_job: job });

// ---- Company manager
export const companyMine = () => list('delivery_company_mine');
export const driverInvites = (company: string) => list('delivery_driver_invite_list', { p_company: company });
export const inviteDriver = (company: string, user: string) => call('delivery_driver_invite', { p_company: company, p_user: user });
export const cancelInvite = (invite: string) => call('delivery_driver_invite_cancel', { p_invite: invite });
export const companyQueue = (company: string) => list('delivery_job_available', { p_company: company });
export const companyJobs = (company: string, status: string | null, driver: string | null, from: string | null, to: string | null) =>
  list('delivery_job_company_list', { p_company: company, p_status: status, p_driver: driver, p_from: from, p_to: to });
export const companyDrivers = (company: string, status: string | null) => list('delivery_driver_list', { p_company: company, p_status: status });
export const claimJob = (job: string, company: string) => call('delivery_job_claim', { p_job: job, p_company: company });
export const assignJob = (job: string, driver: string) => call('delivery_job_assign', { p_job: job, p_driver: driver });
export const cancelJob = (job: string, reason: string) => call('delivery_job_cancel', { p_job: job, p_reason: reason });
export const reviewDriver = (driver: string, decision: string, note: string) => call('delivery_driver_review', { p_driver: driver, p_decision: decision, p_note: note });
export const earnings = (company: string) => call<Row>('delivery_company_earnings', { p_company: company });
export const incidents = (company: string | null, status: string | null) => list('delivery_incident_list', { p_company: company, p_status: status });
export const resolveIncident = (id: string, outcome: string, reversal: string, note: string) =>
  call('delivery_incident_resolve', { p_incident: id, p_outcome: outcome, p_reversal: reversal, p_note: note });
export const settlements = (company: string | null) => list('delivery_settlement_list', { p_company: company });
export const requeueJob = (job: string, reason: string) => call('delivery_job_requeue', { p_job: job, p_reason: reason });

// ---- Delivery administrator
export const adminCompanies = (status: string | null) => list('delivery_company_list', { p_status: status });
export const reviewCompany = (id: string, decision: string, note: string) => call('delivery_company_review', { p_company: id, p_decision: decision, p_note: note });
export const createSettlement = (company: string) => call('delivery_settlement_create', { p_company: company });
export const markSettlementPaid = (id: string, ref: string) => call('delivery_settlement_mark_paid', { p_settlement: id, p_reference: ref });
export const auditList = () => list('delivery_audit_list', { p_company: null, p_limit: 100 });

export const createCompany = (name: string, phone: string, email: string, manager: string, reason: string) =>
  call('delivery_company_create', { p_name: name, p_phone: phone, p_email: email || null, p_manager: manager, p_reason: reason });
export const addManager = (company: string, user: string, reason: string) => call('delivery_company_manager_add', { p_company: company, p_user: user, p_reason: reason });
export const removeManager = (company: string, user: string, reason: string) => call('delivery_company_manager_remove', { p_company: company, p_user: user, p_reason: reason });
export const deliveryAdmins = () => list('delivery_admin_list');
export const appointDeliveryAdmin = (user: string, reason: string) => call('delivery_admin_grant', { p_user: user, p_reason: reason });
export const removeDeliveryAdmin = (user: string, reason: string) => call('delivery_admin_revoke', { p_user: user, p_reason: reason });

// ---- Who may see which delivery screens (a menu hint only; the database checks every action)
export type DeliveryAccess = { admin: boolean; companies: { id: string; name: string }[]; driver: string | null; invites: number };
export const NO_DELIVERY_ACCESS: DeliveryAccess = { admin: false, companies: [], driver: null, invites: 0 };
export async function deliveryAccess(): Promise<DeliveryAccess> {
  try {
    const r = await call<Partial<DeliveryAccess> | null>('delivery_my_access');
    return { admin: r?.admin === true, companies: Array.isArray(r?.companies) ? r!.companies! : [], driver: typeof r?.driver === 'string' ? r.driver : null, invites: Number(r?.invites ?? 0) };
  } catch {
    return NO_DELIVERY_ACCESS;
  }
}

// ---- Buyer and seller
export const trackJob = (order: string) => call<Row | null>('delivery_job_track', { p_order: order });
export const issueCode = (job: string, purpose: 'collection' | 'delivery') => call<Row>('delivery_code_issue', { p_job: job, p_purpose: purpose });
export const reportProblem = (job: string, kind: string, note: string) => call('delivery_incident_report', { p_job: job, p_kind: kind, p_note: note });
export const myIncidents = (job: string) => list('delivery_incident_mine', { p_job: job });
