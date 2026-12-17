# BCP Game V2 — CMC Activation, Closure & Crisis Communications
Status: **Boss-confirmed gameplay requirement / design specification**, 2026-12-17 13:48 Asia/Bangkok. **Not implemented, migrated, tested, or deployed by this document.**

## Source authority and non-negotiable invariants
- TCCC Basic Plan v1.0 June 2026: §§5.1–5.4 CMC/CMD/CMT/LRTs, §6.1 CMC BCP activation, §6.2 CMC deactivation criteria, §7 communications. Official document governs corporate decision authority and safety.
- Boss 2026-12-17: Make CMC explicitly **announce BCP activation and closure after issue resolution**, and emphasize communication. Earlier confirmed 2026-12-11: **one CMD across HO+PPD+NKL**, CMC corporate authority remains singular in existing game; CMT/LRT site groups remain.
- Boss earlier game-specific per-CHP deck gate: Each CHP (e.g. CHP-2, CHP-12) requires specific CMC declaration; scope/level/escalation amendment, not company-wide BCP activation repeated. Corporate BCP activation and per-CHP game unlock are distinct objects.
- Keep original 287 CHP Action Card records and Cash/BC values unchanged. New CMC BCP decisions are mandatory **Basic Plan lifecycle commands**, not zero-priced original Action Cards, do not silently charge Cash or add unapproved BC penalties.
- Immediate health/life-safety response cannot be delayed while CMC/players wait for game announcements.

## New mandatory Basic Plan CMC commands

### CMC-BCP-01 — ประกาศเปิดใช้แผน BCP (Activate)
Owner: **CMC only**. Trigger: after central CMD submits assessment and recommendation, when corporate activation is warranted by Basic Plan (e.g. significant Level 2 or 3 crisis).
Required captured data:
- crisis severity and evidence; incident summary and type; confirmed/unknown facts
- affected Site scope (HO, PPD, NKL; 1–3) and active CHP declarations that are proposed/authorized; effective time and round
- CMD recommendation reference, specific decision rationale, approving CMC identity/time
- response objectives, authorized CMD instructions, internal communication recipients/channel
Result: atomic, auditable transition `NOT_ACTIVATED → ACTIVE`. Do not create multiple company-wide activations for the same active crisis; later escalation is `AMEND`.
Preconditions: CMC authenticated current role, active game, non-stale Round/Twist and CMD assessment available; ensure explicit CMC affirmative action, no automatic approval by mere Ready.
Disapproval/recommendation to defer: record reason; preserve ability of local safety response, escalate.

### CMC-BCP-02 — ประกาศยกเลิกใช้ BCP (Deactivate)
Owner: **CMC only**, upon CMD/CMT recovery-readiness report.
Require evidence under §6.2:
1. Critical business functions restored to acceptable level.
2. No material likelihood of additional escalation.
3. Process/system recovery targets reached or exceeded.
4. Workplace, systems and employees safe to resume.
5. CMC decision approving BCP end (final authority).
Capture a separate rationale and unresolved risk owners; distinguish full closure from staged recovery. Result: `ACTIVE → CLOSED` with timestamp; cannot close before activation, cannot close on incomplete evidence, cannot close merely because Round 4 elapsed. If unresolved, retain `ACTIVE / RECOVERY_PENDING`, record reason and next review even if simulation time ends.
Closing does NOT rewrite earlier rounds or remove CHP/audit trail.

### CMC-BCP-AMEND — เปลี่ยนขอบเขต/เพิ่ม CHP/ยกระดับ
Company BCP stays `ACTIVE`. CMC explicitly authorizes new CHP, scope, incident level or response changes, following CMD report. New CHP-specific gate remains mandatory before unlocking that CHP deck under prior Boss game rule. Distinct from CMC-BCP-01.

## Crisis communication is a scored learning process, not just a button
Inbound: `LRT/CMT HO, PPD, NKL → CMD central → CMC`; site personnel report what/where/when, verified/uncertain, affected people/operations, escalation, requested help. CMT also shares relevant facts with CMC as authorized under Basic Plan.
Outbound: `CMC formal approval → CMD central communication → CMT/LRTs in each affected Site → employees/stakeholders as appropriate`.
For each CMC declaration or amendment record:
- `decision_id`, `type` (ACTIVATE/AMEND/DEACTIVATE), version, scenario/round/twist, effective time, scope/CHP/level, approved_by + time, reason
- CMD distribution time, message body template and actual safe internal channels (e.g. Teams/company email/backup phone), delivery states `DRAFT → APPROVED → DISTRIBUTED → ACK_PENDING → ACK_COMPLETE`
- separate HO/PPD/NKL acknowledgments: role, recipient, received_at, response/clarification request, failed-delivery flag; no fictitious auto-receipts
- site status reports + changes since previous update; escalation if an acknowledgment is missing
- outbound/public statements require authorized CMC/CMD clearance; avoid exposing protected health/personal data on projector or other Site's private UI
Twist: impacted Site sends updated facts; CMD revises one corporate situation report; CMC approves amendment when necessary; communication update carries new version; previous ACK becomes stale where instructions change.

## Intended 4-round player experience
1. Admin starts the 5-role V2 game. Facilitator reveals Global Situation; CMT/LRTs see private Site facts.
2. Site CMT/LRTs send incident report. CMD central composes integrated HO/PPD/NKL assessment and proposes BCP activation.
3. CMC explicitly approves **CMC-BCP-01** or defers with rationale.
4. CMD broadcasts approved declaration. All affected Site roles acknowledge or request clarification; record evidence.
5. CMC declares CHP(s) and scope per separate GAME gate. Players choose Macro Action children, execute actions at appropriate sites, Cash reserved and later charged per original child costs.
6. Twist/new facts trigger refreshed Site/CMD reports, CMC amendment or new CHP announcement if needed, updated communications/acknowledgments.
7. End-of-Round Ready requires Basic Plan record and relevant communications completed or explicitly unresolved with consequences recorded (exact weighting, Ready enforcement and penalties **pending Boss/OSHE approval**). Time expiry/admin override must never silently forge activation or site receipt; flag missing communication in Debrief.
8. Round 4 or later recovery phase: CMD/CMT document five criteria; CMC chooses **CMC-BCP-02** only if evidence sufficient; CMD sends closure notice and each Site acknowledges. Otherwise end simulation with BCP still active and debrief that unresolved outcome.
9. Final Debrief: display timeline `report → decision → activation → delivery/ACK → CHP escalation → recovery → closure`, timeliness, missing/late acknowledgments, what could have prevented escalation. Keep existing BC/Cash scoring until a new communication rubric is authorized.

## Engineering acceptance criteria (candidate-only, do not deploy yet)
- Database state machine with row locks, optimistic revision or compare-and-swap for stale Twists; no duplicate transitions from multi-click/concurrent actions.
- RPC validates **CMC only** for CMC decisions; **CMD only** for CMD distribution; matching Site CMT/LRT role for acknowledgment, not a caller-provided arbitrary role or site. Admin can inspect, cannot impersonate an approval/ACK; admin override creates explicit override audit distinct from CMC approval.
- Messages sanitized, privacy-by-role: global status safe for common display, site specifics only allowed site/CMD/CMC, no protected employee identifiers.
- Every decision/event timestamp and actor traceable. Realtime updates without leaking privileged reports to other sites.
- No activation before supported CMD recommendation (with emergency exception recorded as special CMC decision), no duplicate corporate BCP opens, no close while activation missing or recovery gate incomplete, no close on mere timer/4th-round completion.
- CHP-2 activation does not unlock CHP-12, scope/level amendments are validated; life-safety response remains allowed outside card gate.
- Regression tests across Set 1–3, Round 1–4, Twist, 5 roles + Admin, duplicate click, stale context, disconnect/reconnect, wrong-role, missing ack, pause/resume, final debrief, BC/Cash unchanged, rollback and original source master unchanged.
- Existing `bcp/basic-plan-macro-v2` PR #1 is a staged candidate with known UAT and original mapping issues; release only after independent checks and Boss approval.

## Status
This file is a **design contract and implementation checklist only**. It does not add backend endpoints, UI controls, scoring, or change production data. Prepare separately reviewed migration/API/UI/tests before release.
