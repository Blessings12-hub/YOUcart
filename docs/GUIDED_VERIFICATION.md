# Guided verification (migration 0096)

Every call, interview, document check and listing review is now a **guided step**. The system gives each question; staff type only what the person said or what they see. The system compares the answers with the application (staff never see the expected answers) and works out passed / failed / not conclusive itself.

## Steps
- Seller: call, interview (higher risk only), documents.
- Business: line call (registered only), representative call, interview, documents.
- Listing: review (8 questions), call the seller.

## Rules that make it hard to fake
- Questions must be answered in order; answers cannot be changed.
- Document questions need the document opened first (recorded).
- Wrong answer on a critical question = failed, even if the officer says "passed". The officer's own view can only make the result stricter; a more hopeful view is saved as a conflict and tech admins are alerted.
- Too fast, or the same typed answers across many subjects = not conclusive.
- After a failed or unclear step, a different officer must repeat it.
- Direct recording of calls, checks and interviews is refused by the database. "Ask the applicant for more" uses fixed wording (plus an optional short detail).
- A moderator cannot approve a listing without a passing guided review by themselves after the latest edit.

## Honest limits
The system cannot hear the call. An officer who deliberately types the application's own values can still pass; timing, repeat-answer, document-open and retry rules reduce this, and conflicts are visible to tech admins. Have the question wording reviewed by the owner and a Zambian lawyer.

Switch: `verification.require_scripts` in platform settings (1 = on).
