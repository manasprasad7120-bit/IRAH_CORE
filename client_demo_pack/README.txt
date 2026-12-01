IRAH Insurance Evidence Review - Client Demo Pack

Everything in this pack is synthetic. It is not a real insurer, product, policy,
customer record, legal requirement, or regulatory checklist.

Import:
1. Import irah-insurance-compliance-guardian-client-demo.json into IRAH.
2. Select an active model in the Large Language Model node and save.
3. Start a new Playground conversation.
The selected model also evaluates the report for the conditional human-review
gate. That is an additional model call; uncertainty defaults to a human pause.

Live demo:
1. Upload all three DEMO-1001 .txt files together:
   - DEMO-1001-application.txt
   - DEMO-1001-product-disclosure.txt
   - DEMO-1001-demo-checklist.txt
2. The agent should read the uploaded text, compare the checklist and stated
   values, and produce a client-readable Markdown report (not JSON).
3. This case intentionally has a premium difference and two missing records.
   The workflow should pause for Human Approval because exceptions were found.
4. Choose Request Supporting Evidence to demonstrate the reviewer handoff.
5. For the no-escalation path, upload DEMO-1002-complete-consistent-evidence.txt.
   It should produce a report without interrupting for human review.

The Human Approval step is a process-routing checkpoint only. It never makes a
suitability, eligibility, sale, underwriting, or policy-issuance decision.

If a .txt attachment is reported unreadable, do not treat that as a finding
about the case contents. Re-upload or paste the text for the demo. Persistent
upload failures need backend attachment/storage logs; changing an agent prompt
cannot repair a file-storage failure.
