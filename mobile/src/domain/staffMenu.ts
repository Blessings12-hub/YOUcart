import {
  canHandleReports, canManageTeam, canModerate, canReadTrust, canReviewApplications, canSeeFinance, canSeeTrustAudit, canSupport, canWorkTickets,
  type AdminRole,
} from './admin';

// The Staff tools home. Which rows show is decided here from the person's roles, but the database is what actually
// allows or refuses every action; hiding a row is only a convenience.
export type StaffMenuItem = { key: string; title: string; note: string; href: string; allowed: (roles: AdminRole[], perms: readonly string[]) => boolean };
export type StaffMenuSection = { title: string; items: StaffMenuItem[] };

const anyStaff = (roles: AdminRole[]) => roles.length > 0;

const SECTIONS: { title: string; items: StaffMenuItem[] }[] = [
  {
    title: 'Your alerts',
    items: [
      { key: 'staff_alerts', title: 'Staff alerts', note: 'New tickets, reports, disputes and applications for your role. Customer notices never show here', href: '/notifications?audience=staff', allowed: anyStaff },
    ],
  },
  {
    title: 'Moderation',
    items: [
      { key: 'listings', title: 'Listings to review', note: 'Approve or reject products waiting for a check', href: '/admin/listings', allowed: canModerate },
      { key: 'second_review', title: 'Second look at turn-downs', note: 'Check another moderator\'s turn-down of a verified seller before it stands', href: '/admin/second-review', allowed: canModerate },
      { key: 'audit_sample', title: 'Weekly approval check', note: 'Re-check a random sample of approved listings for mistakes', href: '/admin/audit-sample', allowed: canModerate },
      { key: 'appeals', title: 'Appeals', note: 'Decisions people have asked us to look at again', href: '/admin/appeals', allowed: canModerate },
      { key: 'promotions', title: 'Promotion requests', note: 'Check the listing behind a paid promotion request, then approve or reject it', href: '/admin/promotions', allowed: canModerate },
      { key: 'flags', title: 'Risk flags', note: 'Accounts and listings the system has marked', href: '/admin/flags', allowed: canModerate },
      { key: 'reports', title: 'Reports', note: 'Reports from buyers and sellers. Moderators and Support both handle these', href: '/admin/reports', allowed: canHandleReports },
    ],
  },
  {
    title: 'Verification',
    items: [
      { key: 'seller_apps', title: 'Seller applications', note: 'A person who wants to sell. Check their ID, calls and documents, then approve or turn them down as a seller', href: '/trust/seller-applications', allowed: canReviewApplications },
      { key: 'business_apps', title: 'Business applications', note: 'A shop, company or informal trader who wants a Verified Business badge. This is separate from the owner\'s own seller check', href: '/trust/business-applications', allowed: canReviewApplications },
      { key: 'verifications', title: 'Old verification requests', note: 'Requests sent with the old form, before applications existed. New people use the two lists above, so this is usually empty', href: '/admin/verifications', allowed: canSupport },
    ],
  },
  {
    title: 'People and support',
    items: [
      { key: 'users', title: 'Users and trust', note: 'Look up one person: history, notes and account state (not applications)', href: '/trust', allowed: canSeeTrustAudit },
      { key: 'disputes', title: 'Disputes', note: 'Orders where buyer and seller disagree (money questions go to Finance)', href: '/admin/disputes', allowed: canSupport },
      { key: 'cases', title: 'Conversations with users', note: 'Messages we start about a listing, seller, business or order, and complaints from users', href: '/admin/cases', allowed: (r) => canModerate(r) || canWorkTickets(r) },
      { key: 'support_numbers', title: 'Support numbers and AI helper', note: 'Phone numbers shown to users in the help chat, and the AI helper switch', href: '/admin/support-numbers', allowed: canWorkTickets },
      { key: 'helpdesk', title: 'Help desk', note: 'Customer tickets and replies (reports are under Moderation)', href: '/helpdesk', allowed: canWorkTickets },
    ],
  },
  {
    title: 'Finance',
    items: [
      { key: 'finance', title: 'Payments and refunds', note: 'Reconcile payments, request and decide refunds', href: '/finance', allowed: canSeeFinance },
      { key: 'money', title: 'Campaigns, plans and fees', note: 'The money side only: campaign payments, seller plans and fees owed. Approving a promotion is under Moderation', href: '/admin/money', allowed: (r) => canSeeFinance(r) || canModerate(r) },
    ],
  },
  {
    title: 'Delivery',
    items: [
      { key: 'delivery_admin', title: 'Delivery administration', note: 'Create delivery companies and appoint their managers, handle disputes, record payments and read the delivery audit log', href: '/delivery-admin', allowed: (_r, p) => p.includes('delivery.admin') },
      { key: 'delivery_team', title: 'Delivery administrators', note: 'Appoint or remove the people who run the delivery department', href: '/admin/delivery-team', allowed: canManageTeam },
    ],
  },
  {
    title: 'Platform',
    items: [
      { key: 'switches', title: 'Money and delivery switches', note: 'Turn payments, tracking, fees and promotion on or off (all start off)', href: '/admin/switches', allowed: canManageTeam },
      { key: 'review_rules', title: 'Review rules', note: 'How much checking listings get: trusted sellers, high-value limit, proof time, promotion hold', href: '/admin/review-rules', allowed: canManageTeam },
      { key: 'verification_conflicts', title: 'Checks that did not match', note: 'Guided steps that failed, or where the officer\'s view was better than the answers', href: '/admin/verification-conflicts', allowed: canManageTeam },
      { key: 'health', title: 'App health', note: 'What is broken or stuck right now: crashes, late tickets, stuck queues', href: '/admin/health', allowed: canManageTeam },
      { key: 'operations', title: 'Daily summary and reports', note: 'Today at a glance, unusual sign-ins, what staff did, sellers with problems (you see the parts your role allows)', href: '/admin/operations', allowed: anyStaff },
      { key: 'stats', title: 'Statistics', note: 'Totals and trends (see App health for problems)', href: '/admin/stats', allowed: (r) => canSeeFinance(r) || canReadTrust(r) || canManageTeam(r) },
      { key: 'team', title: 'Staff team', note: 'Who has which staff role', href: '/admin/team', allowed: canManageTeam },
      { key: 'access', title: 'Pause or restore access', note: 'Switch a department off or on for one person', href: '/admin/access', allowed: canManageTeam },
      { key: 'audit', title: 'Audit log', note: 'A permanent record of staff actions', href: '/admin/audit', allowed: canManageTeam },
    ],
  },
  {
    title: 'Media',
    items: [
      { key: 'media', title: 'Media Department', note: 'Content, library, campaigns and announcements', href: '/media', allowed: (_r, p) => p.includes('media.access') },
      { key: 'media_people', title: 'Media staff', note: 'Appoint, remove and set permissions for Media staff', href: '/media/people', allowed: (r) => canManageTeam(r) },
      { key: 'media_ask', title: 'Ask Media for something', note: 'Request a poster, announcement or campaign', href: '/media/requests', allowed: (r, p) => anyStaff(r) && !p.includes('media.requests') },
    ],
  },
  {
    title: 'Our team',
    items: [
      { key: 'jobs', title: 'Your jobs', note: 'What your role is responsible for', href: '/admin/jobs', allowed: anyStaff },
      { key: 'votes', title: 'Votes and proposals', note: 'Staff decisions that need a two-thirds vote', href: '/admin/votes', allowed: anyStaff },
      { key: 'birthdays', title: 'Birthdays and wishes', note: 'Calendar and messages for colleagues', href: '/admin/birthdays', allowed: anyStaff },
    ],
  },
];

// Media rows depend on permissions (not only roles), so the permission list is passed in when it is known.
export function staffMenu(roles: AdminRole[], perms: readonly string[] = []): StaffMenuSection[] {
  return SECTIONS.map((s) => ({ title: s.title, items: s.items.filter((i) => i.allowed(roles, perms)) })).filter((s) => s.items.length > 0);
}

export const STAFF_MENU_KEYS = SECTIONS.flatMap((s) => s.items.map((i) => i.key));
