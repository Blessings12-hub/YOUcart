# Checking YOUcart against Zambian cyber and data laws

Date of check: 19 December 2026. This is **not legal advice**. It was made from summaries and the Data Protection Act text as retrieved from public websites, and from reading this repo. Section numbers below come from that retrieval and **must be confirmed by a Zambian lawyer** against the Acts themselves. Laws, regulations and the Commissioner's guidelines change, so re-check before launch.

## The laws that matter

| Law | What it is | Sources used |
|---|---|---|
| Data Protection Act No. 3 of 2021 | Rules for anyone who handles personal data. This is the main one for YOUcart. | [ZambiaLII](https://zambialii.org/akn/zm/act/2021/3/eng@2021-03-24) |
| Cyber Security Act No. 3 of 2025 | National cyber agency. Duties on owners of "critical information infrastructure". | [Bowmans summary](https://bowmanslaw.com/insights/zambia-new-laws-to-strengthen-cybersecurity-and-cybercrime-capacities/), [Act (PDF)](https://media.zambialii.org/media/legislation/44117/source_file/1295e757d288ef63/2025-3.pdf) |
| Cyber Crimes Act 2025 | Criminal offences online (hacking, fraud, etc.). | Bowmans summary above |
| Electronic Communications and Transactions Act (e-commerce) | Online contracts, advertising, consumer protection. | Not read in detail. I could not retrieve its sections. A lawyer must check what sellers must disclose. |

## Where YOUcart stands

Status: **Done** = the app does it. **Partly** = some of it. **Gap** = not done. **Not sure** = needs a lawyer.

### Data Protection Act 2021

| Requirement (section as retrieved) | Status | Notes |
|---|---|---|
| Register with the Data Protection Commissioner before processing (ss. 19-21) | **Gap** | A company action, not code. Needs the company registered first. Unregistered processing has its own penalty. |
| Appoint a data protection officer (s. 48) | **Gap** | Name a person. Put their contact in the Privacy Notice. |
| Lawful, fair, limited, accurate, secure processing (s. 12) | **Partly** | `docs/LEGAL_DATA_MAPPING.md` maps data to reasons and retention. Several retention periods are still undecided (call records, proof replies, support attachments). |
| Consent that can be withdrawn (s. 15) | **Partly** | Marketing consent exists and is off by default. Terms and Privacy acceptance is recorded with version. |
| Security measures, encryption, regular review (s. 47) | **Partly** | Deny-all row security, audited staff access, second sign-in step for documents, private storage. No outside penetration test yet. Supabase Auth settings in `docs/SECURITY_SETTINGS.md` are still the owner's to check. |
| Tell the Commissioner of a breach within 24 hours, and tell affected people (s. 49) | **Gap** | No written breach procedure, no breach register, no alert. 24 hours is short, so this needs a plan before launch. |
| Rights to access, correct, delete, object, move data (ss. 58-66) | **Partly** | Delete account exists (`account_delete`). Profile edit exists. **No "download my data".** No formal way to object or restrict. |
| Children: parent or guardian consent, age checks (s. 17) | **Gap** | Sign-up has no age question. The Terms do not state a minimum age. |
| Keep data on servers in Zambia; sensitive data must stay in Zambia; transfers abroad only under s. 71 conditions (ss. 70-71) | **Gap / Not sure** | LIVE database is Supabase eu-west-1 (Ireland). The website is on Vercel. The AI help chat sends text to Google Gemini. I am not certain what s. 71 allows (for example consent or Commissioner approval), so a lawyer must say whether this is acceptable and what to write in the notice. |
| Keep data only as long as needed, plus a period (s. 51) | **Partly** | Purge jobs run on LIVE. Retention table in the mapping doc. |

### Cyber Security Act 2025 and Cyber Crimes Act 2025

- The duties I could confirm (register within 30 days, report incidents, yearly audit, keep data in Zambia) apply to controllers of infrastructure the Zambia Cyber Security Agency **designates as critical**. A marketplace app is not obviously designated, but I am not certain. Ask the Agency or a lawyer in writing.
- One source says firms offering a "cyber-security service" or running critical infrastructure need a ZICTA licence. A marketplace is probably neither. Treat this as unconfirmed.
- Practical effect either way: have an incident plan, keep logs, and report serious attacks. Cybercrime offences also cover things like fraud and fake accounts, so the existing reporting and staff tools help.

### E-commerce law

Not checked in detail. Ask the lawyer what seller information must be shown on listings and receipts, and what refund or return wording is required.

## What to do, in order

1. **Before launch (code, I can build):**
   - Breach register and 24-hour countdown that alerts tech admins, plus a one-page breach runbook.
   - "Download my data" for each user.
   - Age confirmation at sign-up and a minimum age in the Terms.
2. **Before launch (you, with a lawyer):**
   - Register the company, then register with the Data Protection Commissioner.
   - Appoint a data protection officer.
   - Decide the overseas hosting question (ss. 70-71): options include asking the Commissioner, consent wording, or moving data. Do not move the database before getting advice.
   - Confirm whether the Cyber Security Agency designation applies.
   - Review the legal text, which currently avoids section numbers.
3. **Before launch (you):** Supabase Auth settings in `docs/SECURITY_SETTINGS.md`, and an outside penetration test.

## What I did not do

I did not change the app or databases in this check. Penalty amounts in the Acts are in "penalty units", and I did not convert them to kwacha.
