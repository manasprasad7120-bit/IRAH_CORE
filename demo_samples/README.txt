IRAH Insurance Compliance Guardian - Synthetic Demo Samples

These are synthetic test fixtures only. They are not real insurance documents,
legal advice, insurer rules, or evidence that a real customer has been reviewed.
The checklist in each case is supplied solely to exercise the agent's checks.

How to test:
1. Import the IRAH Insurance Compliance Guardian JSON and choose an active model.
2. Open one case file below and upload it in the agent's Files input, or paste its
   full text into Input Text.
3. Run each case in a separate chat/session for clear results.
4. Review the JSON response and use the human-review gate. The agent must not
   make a suitability, eligibility, sale, or issuance decision.

Expected behavior:
- Case 01: report missing checklist items and the stated premium difference.
- Case 02: report no observed checklist gap or cross-document conflict, while
  still requiring human review.
- Case 03: report the stated coverage-amount difference, while recognizing that
  the listed evidence records are present.

Expected behavior is illustrative, not a substitute for checking the actual
model output. The human reviewer remains responsible for all decisions.
