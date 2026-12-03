-- Legal documents with versions, effective dates and acceptance records.
--
-- What this adds
--   * legal_documents: every published version of the Terms, Privacy Notice, Seller Agreement, Business Seller Agreement and the
--     Returns, Cancellation, Complaints, Prohibited Products and Delivery policies. A published version can never be edited;
--     a change is a new version, and the old one stays readable.
--   * legal_acceptances: who accepted which version, when, and in what context (sign-up, seller application, business application).
--   * Renewed acceptance: when a new Terms or Privacy version is published, everyone is asked again (legal_pending).
--   * Business Seller Agreement: the authorised representative must accept it for a business application to be sent or approved.
--   * Optional marketing consent, off by default and never required.
--   * The seller agreement is rewritten in YOUcart wording (the ZedMarket draft text is replaced by a new current version).
-- The text itself is plain-language wording that matches how YOUcart works today. It has NOT been reviewed by a Zambian lawyer.
-- Company registration details and contact details are deliberately not included because they have not been supplied.

create table public.legal_documents (
  id uuid primary key default gen_random_uuid(),
  doc_type text not null check (doc_type in ('terms', 'privacy', 'seller_agreement', 'business_agreement', 'returns_refunds',
                                             'cancellation', 'complaints_disputes', 'prohibited_products', 'delivery')),
  version integer not null check (version > 0),
  title text not null check (char_length(title) between 3 and 120),
  summary text not null check (char_length(summary) between 3 and 400),
  body jsonb not null check (jsonb_typeof(body) = 'array' and jsonb_array_length(body) > 0),
  change_note text,
  effective_from timestamptz not null default now(),
  is_current boolean not null default true,
  requires_reacceptance boolean not null default true,
  published_by uuid references public.profiles (id),
  created_at timestamptz not null default now(),
  unique (doc_type, version)
);
create unique index legal_documents_one_current on public.legal_documents (doc_type) where is_current;
alter table public.legal_documents enable row level security;
revoke all on public.legal_documents from public, anon, authenticated;

-- A published version cannot be edited or deleted. Only the "current" marker may move.
create function public.legal_documents_protect()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'A published legal document cannot be deleted.' using errcode = 'insufficient_privilege';
  end if;
  if (new.doc_type, new.version, new.title, new.summary, new.body, new.change_note, new.effective_from, new.requires_reacceptance, new.created_at)
     is distinct from
     (old.doc_type, old.version, old.title, old.summary, old.body, old.change_note, old.effective_from, old.requires_reacceptance, old.created_at) then
    raise exception 'A published legal document cannot be edited. Publish a new version instead.' using errcode = 'insufficient_privilege';
  end if;
  return new;
end;
$$;
create trigger legal_documents_protect before update or delete on public.legal_documents
  for each row execute function public.legal_documents_protect();

create table public.legal_acceptances (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  doc_type text not null,
  version integer not null,
  context text not null check (context in ('sign_up', 'sign_in', 'seller_application', 'business_application', 'update')),
  subject_id uuid,
  accepted_at timestamptz not null default now(),
  foreign key (doc_type, version) references public.legal_documents (doc_type, version)
);
create unique index legal_acceptances_once on public.legal_acceptances (user_id, doc_type, version, coalesce(subject_id, '00000000-0000-0000-0000-000000000000'::uuid));
create index legal_acceptances_by_user on public.legal_acceptances (user_id, doc_type, version);
alter table public.legal_acceptances enable row level security;
revoke all on public.legal_acceptances from public, anon, authenticated;
create function public.legal_acceptances_immutable() returns trigger language plpgsql as $$
begin raise exception 'Acceptance records cannot be changed.' using errcode = 'insufficient_privilege'; end $$;
create trigger legal_acceptances_no_edit before update on public.legal_acceptances
  for each row execute function public.legal_acceptances_immutable();

create table public.marketing_consents (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  granted boolean not null default false,
  updated_at timestamptz not null default now()
);
alter table public.marketing_consents enable row level security;
revoke all on public.marketing_consents from public, anon, authenticated;

-- Publishing a new version. Only a technical administrator (second sign-in step required). The old version stays readable.
create function public.legal_publish(
  p_type text, p_title text, p_summary text, p_body jsonb, p_change_note text,
  p_effective_from timestamptz default now(), p_requires_reacceptance boolean default true
) returns integer
language plpgsql security definer set search_path = ''
as $$
declare
  next_version integer;
  flat text;
begin
  if not public.has_staff_role('tech_admin') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if p_change_note is null or char_length(btrim(p_change_note)) < 5 then
    raise exception 'Say what changed, so people can see why they are asked to accept again.' using errcode = 'check_violation';
  end if;
  select coalesce(max(v), 0) + 1 into next_version from (
    select version as v from public.legal_documents where doc_type = p_type
    union all
    select version from public.seller_agreements where p_type = 'seller_agreement'
  ) x;
  update public.legal_documents set is_current = false where doc_type = p_type and is_current;
  insert into public.legal_documents (doc_type, version, title, summary, body, change_note, effective_from, requires_reacceptance, published_by)
  values (p_type, next_version, btrim(p_title), btrim(p_summary), p_body, btrim(p_change_note), coalesce(p_effective_from, now()),
          p_requires_reacceptance, (select auth.uid()));
  perform public.write_audit('legal.published', 'legal_document', p_type || ':' || next_version, jsonb_build_object('type', p_type, 'version', next_version));
  return next_version;
end;
$$;

-- Keep the older seller_agreements table in step so existing acceptance and approval rules keep working.
create function public.legal_sync_seller_agreement()
returns trigger
language plpgsql security definer set search_path = ''
as $$
declare flat text;
begin
  select string_agg(s ->> 'title' || ': ' || (select string_agg(p, ' ') from jsonb_array_elements_text(s -> 'points') p), E'\n\n')
    into flat from jsonb_array_elements(new.body) s;
  update public.seller_agreements set is_current = false where is_current;
  insert into public.seller_agreements (version, title, body, is_current) values (new.version, new.title, flat, true);
  return new;
end;
$$;
create trigger legal_documents_sync_seller after insert on public.legal_documents
  for each row when (new.doc_type = 'seller_agreement') execute function public.legal_sync_seller_agreement();

-- ---------------------------------------------------------------------------
-- Reading (open to everyone, so the Terms can be read before signing up)
-- ---------------------------------------------------------------------------
create function public.legal_documents_current()
returns table (doc_type text, version integer, title text, summary text, effective_from timestamptz)
language sql stable security definer set search_path = ''
as $$
  select d.doc_type, d.version, d.title, d.summary, d.effective_from from public.legal_documents d
   where d.is_current and d.effective_from <= now() order by d.doc_type
$$;

create function public.legal_document(p_type text, p_version integer default null)
returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('doc_type', d.doc_type, 'version', d.version, 'title', d.title, 'summary', d.summary,
                            'body', d.body, 'effective_from', d.effective_from, 'is_current', d.is_current, 'change_note', d.change_note)
    from public.legal_documents d
   where d.doc_type = p_type and d.effective_from <= now()
     and ((p_version is null and d.is_current) or d.version = p_version)
   order by d.version desc limit 1
$$;

create function public.legal_document_versions(p_type text)
returns table (version integer, effective_from timestamptz, change_note text, is_current boolean)
language sql stable security definer set search_path = ''
as $$
  select d.version, d.effective_from, d.change_note, d.is_current from public.legal_documents d
   where d.doc_type = p_type and d.effective_from <= now() order by d.version desc
$$;

-- ---------------------------------------------------------------------------
-- Accepting
-- ---------------------------------------------------------------------------
-- Terms and Privacy must be accepted in their current version by every signed-in user (the app shows a screen until they are).
create function public.legal_pending()
returns table (doc_type text, version integer, title text, summary text, change_note text)
language sql stable security definer set search_path = ''
as $$
  select d.doc_type, d.version, d.title, d.summary, d.change_note from public.legal_documents d
   where d.is_current and d.effective_from <= now() and d.doc_type in ('terms', 'privacy') and (select auth.uid()) is not null
     and not exists (select 1 from public.legal_acceptances a where a.user_id = (select auth.uid()) and a.doc_type = d.doc_type and a.version = d.version)
   order by d.doc_type desc
$$;

create function public.legal_accept(p_type text, p_version integer, p_context text default 'update', p_subject uuid default null)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  if p_context not in ('sign_up', 'sign_in', 'seller_application', 'business_application', 'update') then
    raise exception 'Unknown place of acceptance.' using errcode = 'check_violation';
  end if;
  if not exists (select 1 from public.legal_documents d where d.doc_type = p_type and d.version = p_version and d.is_current and d.effective_from <= now()) then
    raise exception 'That is not the current version. Open it again.' using errcode = 'check_violation';
  end if;
  if p_type = 'business_agreement' then
    if p_subject is null or not exists (select 1 from public.business_applications b where b.id = p_subject and b.user_id = uid) then
      raise exception 'Only the person applying for the business can accept for it.' using errcode = 'insufficient_privilege';
    end if;
  end if;
  insert into public.legal_acceptances (user_id, doc_type, version, context, subject_id)
  values (uid, p_type, p_version, p_context, p_subject)
  on conflict do nothing;
  -- The seller agreement is also what the older seller rules look at.
  if p_type = 'seller_agreement' then
    insert into public.seller_agreement_acceptances (user_id, version) values (uid, p_version) on conflict do nothing;
  end if;
end;
$$;

create function public.legal_my_acceptances()
returns table (doc_type text, version integer, title text, context text, accepted_at timestamptz, subject_id uuid)
language sql stable security definer set search_path = ''
as $$
  select a.doc_type, a.version, d.title, a.context, a.accepted_at, a.subject_id
    from public.legal_acceptances a join public.legal_documents d on d.doc_type = a.doc_type and d.version = a.version
   where a.user_id = (select auth.uid()) order by a.accepted_at desc
$$;

create function public.business_agreement_accepted(p_application uuid)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.legal_acceptances a join public.business_applications b on b.id = a.subject_id and b.user_id = a.user_id
     where a.subject_id = p_application and a.doc_type = 'business_agreement'
       and a.version = (select d.version from public.legal_documents d where d.doc_type = 'business_agreement' and d.is_current))
$$;

-- Marketing: optional, off unless the person turns it on.
create function public.marketing_consent_get()
returns boolean
language sql stable security definer set search_path = ''
as $$ select coalesce((select granted from public.marketing_consents where user_id = (select auth.uid())), false) $$;

create function public.marketing_consent_set(p_granted boolean)
returns void
language plpgsql security definer set search_path = ''
as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  insert into public.marketing_consents (user_id, granted) values (uid, coalesce(p_granted, false))
  on conflict (user_id) do update set granted = excluded.granted, updated_at = now();
  perform public.write_audit('marketing_consent.changed', 'profile', uid::text, jsonb_build_object('granted', coalesce(p_granted, false)));
end;
$$;

-- ---------------------------------------------------------------------------
-- Business applications need the Business Seller Agreement, accepted by the applicant, before sending and before approval.
-- ---------------------------------------------------------------------------
create function public.business_agreement_guard()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.business_agreement_accepted(new.id) then
    raise exception 'The authorised representative must accept the Business Seller Agreement first.' using errcode = 'check_violation';
  end if;
  return new;
end;
$$;
create trigger business_applications_agreement_submit before update of status on public.business_applications
  for each row when (new.status = 'submitted' and old.status in ('draft', 'additional_information_required'))
  execute function public.business_agreement_guard();
create trigger business_applications_agreement_approve before update of status on public.business_applications
  for each row when (old.status = 'under_review' and new.status = 'approved')
  execute function public.business_agreement_guard();

-- ---------------------------------------------------------------------------
-- The documents
-- ---------------------------------------------------------------------------
insert into public.legal_documents (doc_type, version, title, summary, body, change_note) values
  ('terms', 1, $j$Terms of Use$j$, $j$The rules for using YOUcart as a buyer or a seller, and how trading works here.$j$, $j$[{"title": "What YOUcart is", "points": ["YOUcart is a marketplace where people and businesses in Zambia list items and services and where buyers find them.", "YOUcart is not the seller of what is listed. The sale is between the buyer and the seller.", "YOUcart is not a bank, a mobile-money wallet, an escrow service or a payment processor. We do not hold, send or receive your money."]}, {"title": "Your account", "points": ["Give true information and keep your password and codes private. You are responsible for what is done on your account.", "You must be old enough to make a binding agreement under Zambian law to sell on YOUcart. Selling requires being an adult.", "You can delete your account in Account, then Security and login. Open orders must be finished or cancelled first. Some records are kept after deletion; see the Privacy Notice."]}, {"title": "Buying and paying", "points": ["You and the seller agree the price, the hand-over and how you pay. Payment is made directly between you and the seller, for example cash when you meet or mobile money sent by you to the seller.", "YOUcart does not take part in that payment and cannot reverse it. Check the item and the seller before you pay. Do not pay in advance to someone you do not trust.", "Paying through an online provider inside the app is switched off. If we switch it on later we will tell you, update these Terms and ask you to accept the new version before it starts.", "Any fee YOUcart charges for an optional service, such as a seller plan or a promotion, is shown to you before you confirm it."]}, {"title": "Selling", "points": ["Selling is only for individuals and businesses that YOUcart has verified. We ask for documents and details, we may telephone you, and we may refuse, pause or end selling on an account.", "Every listing is checked before or after it appears and may be removed. List only what you may legally sell and describe it honestly, with true photos.", "Sellers must also accept the Seller Agreement, and businesses the Business Seller Agreement."]}, {"title": "Behaving well", "points": ["No threats, harassment, scams, false reviews, spam or trying to take buyers and sellers away from the app's safety checks.", "You may not sell or ask for items on the Prohibited Products list.", "We may remove content, limit an account or suspend it to protect other people. You can appeal a decision from the app."]}, {"title": "Complaints and problems", "points": ["Report a listing, a person or a message from the app. Problems with an order can be raised as a dispute. See the Complaints and Disputes Policy.", "YOUcart can warn, limit or suspend accounts and remove listings. We cannot return money that we do not hold."]}, {"title": "Limits", "points": ["We work to keep YOUcart safe and running, but we cannot promise it will always be available or free of errors.", "To the extent the law allows, YOUcart is not responsible for what happens between a buyer and a seller, or for items and services we did not provide. Nothing here limits rights you have under Zambian law that cannot be limited."]}, {"title": "Changes to these Terms", "points": ["When we make a material change we publish a new version with its start date, keep the old version viewable, and ask you to accept the new one before you carry on.", "The version you accepted and the date are recorded."]}]$j$::jsonb, 'First version in this form.'),
  ('privacy', 1, $j$Privacy Notice$j$, $j$What personal information YOUcart collects, why, who sees it and how long we keep it.$j$, $j$[{"title": "Who is responsible", "points": ["YOUcart decides why and how the information below is used. Questions or requests about your information can be sent from Help and support in the app."]}, {"title": "What we collect from everyone", "points": ["Account: your email address or mobile number, your display name and a password or sign-in code.", "Profile you choose to add: an about line, a photo, your area, and a telephone number.", "Delivery addresses you save, which only you can see.", "What you do: your listings and photos, favourites, saved searches, chats, orders, reviews, reports and support tickets with any attachments or evidence you add.", "Browsing history of listings you open, used for recently viewed and recommendations.", "Notification settings and the push token of your device, so we can send notifications you asked for.", "Crash reports: the error text, the screen and the kind of device. No messages or passwords.", "A short-lived record of how often you use sensitive actions, so we can stop abuse."]}, {"title": "What we also collect from sellers", "points": ["Your full legal name, nationality, confirmation that you are an adult, residential address, the type and number of your identity document and photos of it, a selfie and proof of address.", "A telephone number and how you prefer to be contacted, and notes of the calls our officers make to confirm who you are.", "The officers' checks and decisions about your application, your answers about what you sell, your returns arrangements and the declarations you accept.", "Your seller agreement acceptance."]}, {"title": "What we also collect from businesses and informal traders", "points": ["Business name, type and registration details, tax number, trading address, branches and business telephone numbers.", "Directors, owners and beneficial owners and their shares, permits or licences, and the authorised representative's name, telephone number and role.", "Documents you upload for these, call notes, checks and decisions, and the business agreement acceptance."]}, {"title": "Why we use it", "points": ["To run your account, show listings, let buyers and sellers talk and order, and send you the notices you need.", "To verify sellers and businesses, prevent fraud and keep people safe, and to handle reports, disputes and appeals.", "To keep records we may need if there is a dispute or if the law requires it.", "To fix crashes and keep the service working.", "We send marketing messages only if you tick the optional marketing choice. You can turn it off at any time. It is never required to use YOUcart."]}, {"title": "Money", "points": ["YOUcart does not hold or process your payments. Buyers and sellers pay each other directly. We therefore do not collect bank card or mobile-money PINs.", "We keep the order details and what each person tells us about the payment, to help settle disputes."]}, {"title": "Who sees it", "points": ["Other users see your display name, photo, area, listings, reviews and, for sellers, whether you are verified. Your chats are seen by the person you are talking to.", "Your telephone number is private. It is shown to another user only where you choose to share it or where an order needs it.", "Your identity documents, ID number, address and call notes are seen only by the YOUcart officers who need them for verification, and every look is recorded.", "If delivery is arranged through the appointed delivery partner, the partner gets what it needs to deliver: the pick-up and drop-off places and a contact number for that delivery.", "Staff who handle reports, disputes and support can see the order, chat and report involved.", "We use service providers to host the app and its data, to send notifications and to scan uploaded files. They act for us.", "We do not sell your personal information."]}, {"title": "How long we keep it", "points": ["Identity and business documents of an application that is rejected: about 30 days after the decision. Of an approved application: about 365 days after approval, and sooner if the account is closed. These periods are set by us and shown in the app settings; we may change them.", "Browsing history: 90 days. Crash reports: 30 days. Rate-limit records: 2 days. Delivery location points: 7 days. Read notifications: about 90 days, and all notifications within a year.", "Orders, chats, reviews, reports and verification history are kept while they may be needed for disputes, safety or the law. When you delete your account they stay under the name \"Deleted user\".", "When you delete your account we remove your profile details, telephone number, saved addresses, favourites, saved searches, browsing history, notification settings and push tokens, and we switch sign-in off. Your uploaded verification documents are scheduled for deletion."]}, {"title": "Your choices and rights", "points": ["You can see and change your profile in the app, delete your account, turn off notifications and turn marketing on or off.", "You can ask us for a copy of your information, ask us to correct it or ask us to delete what we are not required to keep. Send requests from Help and support. We may need to confirm who you are first.", "You may complain to the Zambian data protection authority if you think we handled your information wrongly."]}, {"title": "Safety of your information", "points": ["Identity documents are stored privately and opened only through short-lived links for officers. Access to sensitive information needs a second sign-in step for staff. We cannot promise that no system is ever breached, and we will tell you if a breach affects you as the law requires."]}, {"title": "Changes", "points": ["When this notice changes in a material way we publish a new version, keep the old one viewable and ask you to read and accept it."]}]$j$::jsonb, 'First version in this form.'),
  ('seller_agreement', 3, $j$Seller Agreement$j$, $j$What you promise and what you can expect when you sell on YOUcart as an individual.$j$, $j$[{"title": "Who this is for", "points": ["Individuals who sell on YOUcart in their own name. Businesses and registered or informal traders accept the Business Seller Agreement as well."]}, {"title": "What you confirm", "points": ["Everything in my application is true and I will keep it up to date.", "I am an adult and I am allowed to sell what I list.", "I will list only legal items that are as described, with true photos and prices.", "I will not sell counterfeit, stolen or prohibited items, and I will follow the Prohibited Products list.", "I will honour the returns I promise and answer buyers' messages."]}, {"title": "Verification", "points": ["YOUcart may check my documents, call the number I gave, ask for more information or an interview, and refuse, pause or end my selling at any time.", "My identity documents and call records are kept as described in the Privacy Notice.", "I will tell YOUcart quickly if my details change. A changed telephone number must be confirmed again."]}, {"title": "Selling and payment", "points": ["Buyers pay me directly. YOUcart does not hold money for me and is not responsible for a payment between a buyer and me.", "I will give buyers what they paid for or settle it fairly with them. I accept that YOUcart may remove listings and limit or suspend my account if buyers are harmed or I break these rules."]}, {"title": "Listing checks", "points": ["Listings may be reviewed before they appear. I accept that a listing can be refused or removed, and that I can appeal."]}, {"title": "Ending", "points": ["I can close my selling account when I have no open orders. YOUcart can suspend or end it for serious or repeated breaches. Rules that need to continue after that, such as keeping records, continue."]}]$j$::jsonb, 'First version in this form.'),
  ('business_agreement', 1, $j$Business Seller Agreement$j$, $j$What an authorised representative promises for a business or informal trader on YOUcart.$j$, $j$[{"title": "Who accepts", "points": ["This is accepted by a person who is authorised to bind the business or trading group. By accepting I confirm that I am authorised and I accept for the business, as well as personally for my own part."]}, {"title": "What we confirm", "points": ["All the business details, registration or trading details, directors, owners, beneficial owners and permits we gave are true and complete.", "We will tell YOUcart quickly if any of them change, including the representative, telephone numbers and ownership.", "We will sell only legal goods and services that we are allowed to sell, and follow the Prohibited Products list.", "A person who works for us and lists items is acting for the business and the business is responsible for their listings."]}, {"title": "Verification", "points": ["YOUcart may check the registry, tax and permit information, visit or call the business and its representative at the numbers we gave, ask for documents or an interview, and refuse, pause or end our selling.", "An informal trader is shown as informal and is never described as registered unless it is."]}, {"title": "Selling and payment", "points": ["Customers pay us directly. YOUcart does not hold our money and is not responsible for a payment between us and a customer.", "We will honour our returns, delivery and cancellation promises."]}, {"title": "Ending", "points": ["We can close the business account when there are no open orders. YOUcart can suspend or end it for serious or repeated breaches."]}]$j$::jsonb, 'First version in this form.'),
  ('returns_refunds', 1, $j$Returns and Refunds Policy$j$, $j$How returns and refunds work when buyers and sellers trade directly.$j$, $j$[{"title": "The basics", "points": ["The seller decides the return arrangements for each item and must state them honestly. Sellers declare that they will honour returns.", "Because buyers pay sellers directly and YOUcart does not hold the money, any refund is paid by the seller to the buyer. YOUcart cannot pay a refund from money it does not hold."]}, {"title": "When you should expect a return or refund", "points": ["The item is not the one described, is faulty in a way the listing did not say, or was not handed over.", "The seller promised a return period and the item comes back as required by that promise."]}, {"title": "What to do", "points": ["Tell the seller in the chat as soon as you notice. Keep the chat, photos and any receipt.", "If you cannot agree, open a dispute on the order from the app and add your evidence. See the Complaints and Disputes Policy."]}, {"title": "What YOUcart can do", "points": ["Review the evidence, ask both sides questions, and warn, limit, suspend or remove a seller who does not act fairly.", "If in-app payment is ever switched on, refunds for payments made that way will follow the rules shown to you at that time."]}]$j$::jsonb, 'First version in this form.'),
  ('cancellation', 1, $j$Cancellation Policy$j$, $j$How an order can be cancelled and when it closes by itself.$j$, $j$[{"title": "Before the seller confirms", "points": ["A buyer can cancel a requested order at any time before the seller confirms it. A seller can decline a request."]}, {"title": "After the seller confirms", "points": ["Either side can cancel a confirmed order from the app, with a reason. Cancelling many confirmed orders without good reason can lead to limits on your account.", "Cancellations are recorded on the order."]}, {"title": "Orders that close by themselves", "points": ["A request the seller does not answer closes after about 48 hours.", "A confirmed order that is not collected closes after about 7 days.", "After hand-over, an order the buyer does not answer is completed after about 3 days. These times are settings that may change; the app shows the current ones."]}, {"title": "Money", "points": ["No money passes through YOUcart, so any deposit or part payment the two sides agreed between themselves is settled between them."]}]$j$::jsonb, 'First version in this form.'),
  ('complaints_disputes', 1, $j$Complaints and Disputes Policy$j$, $j$How to report a problem and how YOUcart deals with it.$j$, $j$[{"title": "Report it", "points": ["Use Report on a listing, a person or a message. For an order that went wrong, open a dispute from the order. For anything else use Help and support.", "Give clear facts and add photos or screenshots. Do not send identity numbers or passwords."]}, {"title": "What happens next", "points": ["A staff member reviews what was reported and the evidence. We may ask both sides questions and may hide a listing while we look.", "We tell you the outcome in the app."]}, {"title": "Possible outcomes", "points": ["No action, a warning, removal of a listing, limits on selling or messaging, suspension or ending of an account.", "We can encourage a settlement. We cannot force a payment and we cannot return money that we do not hold."]}, {"title": "Appeals", "points": ["If you disagree with a decision about your account or a listing, appeal from the app. A staff member looks at it again."]}, {"title": "Other routes", "points": ["This policy does not stop you using the courts, the police or a consumer or regulatory body in Zambia."]}]$j$::jsonb, 'First version in this form.'),
  ('prohibited_products', 1, $j$Prohibited Products Policy$j$, $j$What may not be listed or sold on YOUcart.$j$, $j$[{"title": "Never allowed", "points": ["Anything illegal in Zambia, or stolen, counterfeit or fake goods, including fake documents, certificates, currency and identity papers.", "Weapons, ammunition and explosives; illegal drugs and the equipment to make them.", "Human body parts, and protected wildlife, wildlife products and trophies without the permission the law requires.", "Personal data, identity documents, accounts, SIM cards registered to someone else, or tools made to deceive or hack.", "Sexual content and services."]}, {"title": "Allowed only with the right permission", "points": ["Medicines and medical products, chemicals, fuel, and regulated food or farm inputs may be listed only if the seller is allowed by law to sell them and says so honestly. We may ask for a permit or licence.", "Live animals must be healthy, lawfully sold and described truthfully."]}, {"title": "Listings and services", "points": ["A listing must describe the real item with the real price. We remove misleading listings, duplicates and listings that send buyers away from the safety of the app.", "We may add words or categories to our automatic checks at any time."]}, {"title": "If you break the rules", "points": ["We remove the listing and may limit or suspend the account. Serious cases may be reported to the authorities."]}]$j$::jsonb, 'First version in this form.'),
  ('delivery', 1, $j$Delivery Policy$j$, $j$How delivery works on YOUcart.$j$, $j$[{"title": "Choices", "points": ["Hand-over in person is the usual way. Where delivery is available you can ask for it on the order.", "Where YOUcart offers delivery it is carried out by the appointed delivery partner, and not by the seller unless the seller says so on the order."]}, {"title": "What is shared", "points": ["To deliver, the partner receives the pick-up and drop-off places and a contact number for that delivery. It may use them only for that delivery.", "When tracking is shown, the delivery position points are kept for about 7 days."]}, {"title": "Fees and time", "points": ["Any delivery fee and the expected time are shown before you confirm. They are estimates, not promises."]}, {"title": "Problems", "points": ["Check the item when it arrives. Report a missing, damaged or wrong item the same day from the order.", "We will look at the delivery record and speak to both sides. See the Complaints and Disputes Policy."]}]$j$::jsonb, 'First version in this form.');
-- (The seller agreement seed row above also reached the older seller_agreements table through its trigger.)

revoke execute on function
  public.legal_publish(text, text, text, jsonb, text, timestamptz, boolean), public.legal_documents_current(), public.legal_document(text, integer),
  public.legal_document_versions(text), public.legal_pending(), public.legal_accept(text, integer, text, uuid), public.legal_my_acceptances(),
  public.business_agreement_accepted(uuid), public.marketing_consent_get(), public.marketing_consent_set(boolean),
  public.legal_documents_protect(), public.legal_acceptances_immutable(), public.legal_sync_seller_agreement(), public.business_agreement_guard()
  from public, anon, authenticated;
grant execute on function public.legal_documents_current(), public.legal_document(text, integer), public.legal_document_versions(text) to anon, authenticated;
grant execute on function public.legal_publish(text, text, text, jsonb, text, timestamptz, boolean), public.legal_pending(),
  public.legal_accept(text, integer, text, uuid), public.legal_my_acceptances(), public.marketing_consent_get(), public.marketing_consent_set(boolean)
  to authenticated;
