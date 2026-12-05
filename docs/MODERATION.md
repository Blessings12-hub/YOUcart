# How listings are checked

Written in plain words. The database enforces every rule below; the app screens only guide the moderator.
Nothing here has been tried on a real phone or on the live site yet.

## What a moderator does
1. Open **Listings to review**. Each listing shows its photos (tap to enlarge), the seller's facts, any matching photos and earlier decisions.
2. Tick the **four checks** (photos match the title, price is reasonable, category is right, nothing banned). All four are needed to approve.
3. Choose one of three decisions:
   - **Approve**.
   - **Needs changes**: the seller sees what to fix and sends it back. This is not a punishment and does not count against the seller.
   - **Turn down**: needs a reason from a fixed list (a written note is needed for "Other").
4. Optionally **ask for proof of ownership** (serial/IMEI photo, receipt, a photo with a handwritten note, or a certificate). The seller has a few days to answer. A moderator cannot approve until the proof is accepted or refused.
5. Optionally **call or message the seller**. Showing the phone number is recorded in the audit log, and so is the result of the check.

## Rules that run automatically
- **Same photo on another seller's listing** (exact same file): the listing is held for review and a moderator must write what they checked to approve it. Resized or screenshot copies are not caught.
- **Trusted sellers** (enough completed sales, no confirmed problems): can be approved automatically only if the switch is on. It is **off** by default. High-value listings, risky categories and flagged sellers are always checked by a person.
- **Confirmed problems** (support marks a dispute as not as described, fake, or not delivered) lower the seller's trust. At the risk threshold the seller is put on "always review" and their other live listings go back to review. A moderator can clear the flag with a written reason.
- **New sellers cannot promote** until they have the required number of completed sales (default 3; 0 turns it off). There are no payments yet, so a payout hold does not apply.
- **Turning down a verified seller's listing** needs a second moderator (not the first one) to agree. If they disagree the listing returns to the queue.
- **Weekly audit**: a random sample of approvals is re-checked by a moderator who did not approve them. Anything that should not have been approved goes back to review.
- Drafts are not reviewed until the seller publishes them.

## Settings (Staff tools > Review rules, tech admin only)
Each change needs a reason and is written to the audit log. Allowed ranges: review every listing 0-1; trusted skip review 0-1; sales to be trusted 1-100; problems before always-review 1-10; proof days 1-30; sales before promotion 0-50; high-value price 100-1,000,000 Kwacha.

## Honest limits
- We say a listing was **reviewed**, never that it is guaranteed genuine.
- Proof is text and photos judged by a person; it can be faked.
- Nothing is rejected automatically by the system; people make every no.
- Legal wording and retention of proof replies and call notes should be checked by a Zambian lawyer.
