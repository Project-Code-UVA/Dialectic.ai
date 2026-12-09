# Dialectic.ai product requirements

**Engineering edition · December 2026**  
**Product owner:** Hani Moudarres, Project Code

Two friends can ask who made the stronger case. Two roommates can ask what they actually agree on. Those questions use some of the same speech and evidence, but each promises a different result. Alpha and the invite pilot build only these two everyday modes. Competitive debate serves a different market, so it is deferred until a go/no-go decision after the pilot.

| Home mode | What users do | What the app returns | First release |
|---|---|---|---|
| Friendly debate (“Judge our debate”) | Two people agree on a question and take sides. Both see live fact-checks. | A verdict, two scores out of 100 and the reasoning behind the call. | MVP |
| Conflict resolver (“Help us work this out”) | Two people discuss a topic. Both people see new points immediately. The listener gets a response prompt even if speech continues. | Common ground the listener agreed to, open points and evidence. No scores or winner. | MVP |
| Competitive debate | Debaters run a formal, timed practice round without AI assistance during the round. | A ballot on the in-round record, a winning side and independent speaker points. | Deferred: go/no-go after the pilot |
| Study **within Competitive** | One learner researches either side, saves sources and practices a response. | A private case file and qualitative feedback on repeatable drills. | Deferred with Competitive |

### How to use this specification

- Use the delivery sequence and acceptance criteria in this file to plan and test each release. The walkthrough-to-test map pairs screen names from the [Dialectic Debate App Prototype](https://open-design.app/artifact/84d7ca14-d6c0-452d-b5a3-b48bd673df37/a7fd6f40-aae4-447f-8084-fc35fdf5f3cf) with the corresponding requirement IDs.
- Release labels describe target behavior, not implementation status. The prototype is a frontend demo: use it for layout, flow and visual design. Where it differs from this file on behavior, this file governs. The prototype uses fixtures. A fixture name, sample score, countdown, toast or enabled button is not proof of a backend operation. Prototype screen paths are reference points, not required production URLs.
- Requirement IDs identify user-observable slices and stay with their issues and tests. Use the dependencies below to split work. The [repository rules](../AGENTS.md) govern code changes and the [architecture and rollout notes](architecture.md) govern infrastructure. Product decisions still needed are listed at the end.

## Delivery sequence

| Milestone | Who can use it | What to deliver or validate |
|---|---|---|
| Internal MVP | Six developers, English, one shared phone or laptop, two seats | A real Friendly or Resolver session from separate consent through transcript, evidence, mode-specific outcome, saved analysis, PDF/text export, export to a guest by email and in-app delivery to another account. Email one-time-code sign-in. |
| Alpha | Team and selected testers of Friendly and Resolver | Friendly and Resolver only. Competitive is not built. Add live common ground, shared text context, persistent resume, report links that the sender can turn off (account-bound or read-only for guests), and Google sign-in. |
| Invite pilot | Five pairs in an isolated production environment, including professional debaters | Observe complete Friendly and Resolver sessions from personal and debater pairs. Debaters test the two built modes, not Competitive. Validate consent, recovery, deletion, spending limits and whether both people understand the result. Collect the debaters' view on adding Competitive (see below). |
| Competitive decision and fixes | Product owner and team | Decide go or no-go on Competitive from the pilot (see [Competitive mode decision](#competitive-mode-decision-after-the-pilot)). Fix what the pilot found before UVA Beta. |
| UVA Beta | Eligible UVA-email accounts | Friendly and Resolver with shared redacted context and Resolver follow-up. Competitive, Study, ballot import and coach review join a later milestone only after a go decision. |
| Public and later | Broader web audience, then native iOS and Android | Sign in with Apple for public mobile. If Competitive gets a go: LD, then PF once four-speaker capture is reliable, then Policy, other circuits, direct private-ballot sync and additional study tools, each with separate readiness criteria. |

### Competitive mode decision after the pilot

Competitive debate (RND-01, RND-02), Study (STU-01 to STU-03) and their report, History, account and test items stay in this file as a deferred specification. Do not build them, and do not plan issues for them, before a go decision. The app hides Competitive and Study entirely: no sign-up goal, Home entry or “coming soon” card. The prototype still shows these screens. They are out of scope until the decision.

During the pilot, ask at least three professional debaters, after they have used Friendly and Resolver, whether adding Competitive mode makes sense for this product. **Go** requires at least two of three to agree. A go places Competitive, starting with Lincoln–Douglas (LD), in a milestone after UVA Beta, together with its rule-ownership decision. A **no-go** removes the deferred sections from this file.

## Domain language and invariants

These are product relationships. Table names, APIs, event transports and component boundaries are implementation choices.

| Domain | Records and relationships | Invariant to test |
|---|---|---|
| Identity and access | An account may host many sessions. A participant is a seat in one session, optionally linked to an account. Consent belongs to a participant and a specific session. | A display name, color, device or team cannot authorize access or stand in for another person's consent. |
| Capture | A session has a mode, participants and an ordered sequence of timestamped turns. A turn has a stable identity, a speaker attribution and a finalization state. Raw audio and the full transcript exist only until the session's analysis is final. | A repeated delivery updates the same turn. A speaker correction preserves its words, time and references. Once the analysis is final, no audio or full transcript remains. |
| Evidence | A claim refers to the turn and wording that raised it. A finding records a check of that wording against source passages. | A new claim version may require a new finding. A source can contradict a factual statement without settling anyone’s preference. |
| Resolution | A point has a raiser, listener, response history and optionally a checked claim. Its wording is the raiser's own words, with only filler removed. An agreement records the listener's Agree against that wording. | Silence, a timeout or an AI suggestion cannot record an Agree. Cleanup cannot change a point's meaning. |
| Judging | Friendly uses a two-speaker scoring rubric. A competitive round (deferred) adds sides, format version, speech phases, prep banks and a ballot. | A competitive side decision and an individual speaker score are separate. An outside source cannot decide the competitive ballot. |
| Reports and distribution | A report (the post-debate analysis) refers to its session, evidence, rubric versions and the quoted excerpts it relies on. It stays until its owner deletes it. A saved copy, hosted access grant and downloaded file have different lifetimes. | Regeneration and retries cannot duplicate a result, silently broaden a grant or revive a deleted report. |
| Study (deferred) | A private case file holds a resolution, cited passages and saved sources. A drill may reference a round exchange or an imported judge comment. | Keep the original judge wording, AI suggestions and learner attempts distinguishable. Coach access requires an explicit grant. |

## Identity, capture and evidence

### APP-01 · Start in the right mode — MVP, expanded by release

**Story.** As a first-time host, I can choose what I want to do and start with someone who has no account.

- Sign-up collects one or more goals, display name and speaker color. Home opens on the first chosen available mode. A returning user can switch modes directly. Each mode explains its outcome and offers a start action. Until a go decision, only Friendly and Resolver are available; Competitive and Study do not appear. If they ship, Study opens inside Competitive with a way back.
- Home, History and Account are persistent destinations outside the focused live flows. Back or dismiss returns to the originating mode. A guest can consent under a name or alias without creating an account.
- Account lets the host preview and edit their display name. Apply the same 20-character limit and whitespace normalization on setup, edit, saved input and API writes. Accept accented and non-Latin names. Preserve stable participant IDs when a name changes. Use the new name in the host’s views without reassigning past quotes or points.
- Check at 360 px and on desktop with keyboard and pointer. Users can enlarge text, reach primary controls, inspect full names and return from a sheet to its trigger. Pair color with names and evidence labels. Announce significant state changes, respect reduced motion and support system/light/dark appearance.

### CAP-01 · Obtain independent consent — MVP

**Story.** As a participant, I can see what will be recorded, what is kept afterwards and who can read it, then make my own choice.

- Show mode, topic, named seats, access, audio and transcript handling, and what is kept before capture. A guest consents on the shared device without an account. Each active person confirms separately. With one missing consent, denied microphone permission or a declined seat, audio never leaves the device. Offer a route back to setup.
- On a shared phone, both people sit on the same side with the phone between them. The live view identifies who is speaking, listening status and Pause/Stop. Each person controls their own consent and Resolver responses. Desktop preserves those controls and the same information.
- Changing participants or starting a rematch requires consent for the new session. If Competitive ships, a PF or Policy round with four seats needs four affirmative decisions. A team captain cannot consent for a teammate.

### CAP-02 · Capture, correct and recover a transcript — MVP

**Story.** As a speaker, I can read what the app heard and correct who said it before relying on the outcome.

- Stream partial text, then finalize the same turn with speaker and timestamp. Distinguish silence, an unheard second speaker, overlapping speech, uncertain attribution, permission loss and disconnection. Show uncertain speech as unassigned until corrected.
- Opening a Friendly source card leaves recording active. Manual Pause stops capture and running clocks immediately. Resume in the current session restores the position. Stop drains acknowledged final words, ends capture and opens a short review where either person can correct speaker attribution before the analysis is final. Offer final or explicitly partial review.
- On reconnect, restore acknowledged turns once, mark any gap and show where capture resumed. A late event cannot reopen a finished session. On transcription failure, pause visibly and preserve the available record. Correcting attribution updates the linked claim, recap and any affected score with a traceable revision.

### EVD-01 · Check an inspectable claim — MVP, Friendly and Resolver

**Story.** As either participant, I can tell exactly which words were checked, what evidence was found and why the app reached its finding.

- Extract checkable assertions from final turns. Keep values, requests and uncorroborated personal accounts attributed. Deduplicate paraphrases and prioritize material disagreements. Exclude private identifiers and sensitive personal context from external search queries.
- Display a quiet evidence box when a claim appears, then keep the card inline at its original transcript turn. Either person can reopen it. Include speaker, time, quoted words, finding, explanation, publisher, source link and exact supporting passage. Use relevant dates and scope, and expose conflicting passages.
- Distinguish checking, supported, contradicted, mixed and insufficient evidence. A failed or capped check stays identifiable as unchecked. Validate quotations, speaker and source references before display. Retry within a limit. Withhold an unsupported conclusion. A retrieval outage leaves the transcript intact.
- Recheck changed wording or new counterevidence against the new claim version. Retain the earlier claim and finding. Test that a repeated callback adds neither a duplicate card nor a second score adjustment.

## Everyday modes

### FR-01 · Agree on the question — MVP

**Story.** As two friends, we can agree on what we are debating and which side each will defend.

- Enter names, pick a suggested topic or write one. Show neutral wording and assign opposing sides. Enable Start only after both confirm that wording and give recording consent. Editing the question before the start invalidates its previous confirmations.
- During the debate, show the agreed question, elapsed time, both seats, transcript and inline fact-checks. Opening a passage and returning preserves the live session and the selected claim.

### FR-02 · Explain who made the stronger case — MVP

**Story.** As either friend, I can see my score and understand why a particular exchange decided the round.

- On a sufficient record, name the winner and show both scores out of 100 side by side. Apply the same versioned rubric to both speakers. Explain credit for sourced claims and substantive rebuttals, and any deductions for contradicted facts or faulty reasoning. Link each consequential adjustment to the exchange and allow clarification.
- Mixed or unchecked evidence carries no automatic deduction. A possible fallacy needs an explanation quoting the relevant words. Overlap alone never costs points. An incomplete or inconclusive record must say why a reliable decision is unavailable. Do not invent decisive evidence or a winner.
- The Pluto fixture must let either person go from the call to the deciding claim about the orbit criterion, then back to the transcript. Saving the result twice creates one History entry. Rematch carries the pair to a new question confirmation with a fresh recording decision.

### RES-01 · Notify both people and give the listener a turn — MVP

**Story.** As the listener, I can see which point needs my response and choose how to answer even if the other person keeps talking.

- As soon as Resolver identifies a distinct point or piece of evidence that needs a response, show both participants a quiet notification on the shared screen. Quote the point, name the speaker and intended listener, and save the card inline. If a fact-check is pending, label it **Checking**. The response prompt can proceed while the source check runs.
- For the first unanswered point, offer **Respond now** on the notification and continue recording. Automatically open the choices at the first natural pause or when the maximum wait expires, whichever comes first. Use **5 seconds of active listening** as the proposed configurable MVP default. Measure from detection when the response slot is free. Continuous speech, overlap, new transcript words and late source results cannot restart the timer.
- Show one active response at a time. If more points arrive, notify both people and queue distinct points in detection order. When the current choice is saved, offer the next point and start its own wait. A duplicate detection updates its existing card. A simultaneous tap, pause and timeout open the same prompt once.
- When the prompt opens, move the point to **awaiting response**, name the listener and show **Agree / Disagree / Clarify / Counterargue**. Suspend microphone capture and transcript advancement during selection. A response resumes capture only when consent is still active and the session is running. Keep Stop available. Ending or disconnecting with a pending point leaves it unanswered.
- Persist exactly one choice for the active prompt on retry. Agree accepts the displayed wording, which is the raiser's own words with only filler removed. Disagree records an objection. Clarify attaches the subsequent spoken question and any revised wording. Counterargue attaches the rebuttal or new evidence. Keep the original point and make its complete response and evidence history accessible from the transcript.

### RES-02 · Distinguish common ground from evidence — MVP recap, Alpha live, Beta follow-up

**Story.** As roommates, we can leave with an accurate account of what we agreed to, even when we still disagree on a solution.

- Quote each point in the raiser's own words. The AI may remove only filler and unintelligible fragments such as “um” and “uh”. It must not paraphrase, summarize or change the meaning, so the raiser does not reconfirm each point. The listener's Agree adds the point to common ground. If a Clarify or Counterargue produces new wording, that wording is a new point that needs its own Agree. Pending, disputed and clarified-but-unsettled items remain open with a reason.
- Test that cleanup leaves every content word, number and negation unchanged, and that an Agree applies to the exact wording on screen.
- Recap confirmed agreements first, open points second and source findings separately. Neither live nor post-session views assign a winner, personal score or XP for concessions. In the electric-bill fixture, the listener can agree to splitting the fixed charge while the allocation of variable usage stays open.
- Alpha projects these same states into a live agreement list. Beta allows a proposed next step to become a commitment only when both approve it, because a commitment binds both people. Later completion or revision preserves who agreed to which version.

### CTX-01 · Give both participants an equal opportunity to supply context — Alpha text, Beta excerpts

**Story.** As either participant, I can contribute context and see what the other person submitted before it informs the shared result.

- Either person can add or decline an attributed text note, including a guest on the same device. Show both parties the exact note and its visibility. Beta adds redacted document excerpts with a preview before inclusion.
- Record its provenance as participant-provided. A private recollection remains attributed. Context unavailable to the other participant cannot influence a shared score or finding.

## Competitive debate and Study (deferred)

Not built in Alpha or the pilot. These requirements apply only after a go decision (see [Competitive mode decision](#competitive-mode-decision-after-the-pilot)). Release labels below are the order within Competitive, not dates.

### RND-01 · Set up the round and run the clock — Deferred: LD first, then PF, later Policy

**Story.** As a practice pair or team, we can run a full round under our format’s rules and see whose turn it is.

- Choose format and resolution, assign named speakers to slots, confirm sides and collect consent. Store format, circuit/season, timings and rubric version with the round. Keep the speaking order separate from the side labels where the selected rules allow either side to speak first.
- Show the active speech or questioning period, its clock, who speaks or asks next, both prep banks and a neutral running transcript. The order sheet shows all phases and the current one without resetting the clock. A team prep action debits only that team's remaining time. Test pause, resume, zero time and advancing once after repeated input.
- During competitive capture, suppress claim cards, evidence labels, live scores, coaching, argument analysis and Study prompts for everyone. Neutral transcript lines can identify individual speakers during cross-examination or grand crossfire. Hold any retrospective checks until the ballot is complete.
- Full PF requires demonstrated four-speaker attribution, including grand crossfire where any of the four can speak. Until then offer only explicitly labeled drills. A shortened practice round must be labeled. Full Policy also requires long-session support and specialist review.

**Walkthrough fixtures for clock tests.** These are the prototype’s presets. Validate the production rules against the supported circuit and season, and record the source with the preset.

| Format | Walkthrough phase sequence, in minutes | Prep in prototype |
|---|---|---|
| Lincoln–Douglas (1 vs 1) | Aff constructive 6, Neg questions 3, Neg constructive 7, Aff questions 3, Aff rebuttal 4, Neg rebuttal 6, Aff rebuttal 3 | 4 minutes per side |
| Public Forum (2 vs 2) | Two constructives of 4, crossfire 3, two rebuttals of 4, crossfire 3, two summaries of 3, grand crossfire 3, two final focuses of 2 | 3 minutes per team |
| Policy (2 vs 2) | Four 8-minute constructives, each followed by 3 minutes of cross-examination, then four 5-minute rebuttals in Neg/Aff/Neg/Aff order | Tournament-configurable |

### RND-02 · Issue a ballot on the round record — Deferred: LD first, then each supported format

**Story.** As a debater, I can identify the decisive clash and see what I personally could improve, whichever side won.

- After the final phase, display the winning side and a reason for decision grounded in what the speakers introduced and answered. Apply the saved format rubric to framework, clash, response and weighing as applicable. Cite the decisive exchanges with speaker and time.
- Award each participant independent speaker points on the rubric’s scale, including all four in a team round. A losing-side debater can earn more speaker points than a winning-side debater. Display qualitative feedback and a specific suggested drill. A partial ballot or insufficient record must be visibly identified.
- Swapping only display names must preserve the substantive result. Post-round source checks may appear as learning material labeled **checked after the round**. A contrary external fact or a high individual score cannot silently reverse the side decision.

### STU-01 · Research a resolution and build a private case file — Beta

**Story.** As a debater preparing outside a round, I can ask follow-up questions for either side and keep the evidence I intend to cite.

- From Competitive, open Study’s Research, Sources and Practice sections. Maintain the resolution and case context across them. Provide a way back to Competitive.
- In chat, open the original source, publisher and passage behind a citation. Visually distinguish verbatim quotes from AI summaries and identify the position the evidence bears on. If a source cannot be verified, label the limitation. Never turn a paraphrase into a quotation.
- Save or remove a source in the learner’s case file. Saving twice keeps one entry. Keep saved and suggested materials distinguishable, preserve provenance and make the saved passage available from practice feedback. Private preparation stays outside the live round and its ballot.

### STU-02 · Practice and retry a rebuttal — Beta

**Story.** As a learner, I can take a specific weakness from feedback, practice addressing it and compare my next attempt.

- Start a timed drill from a case file, an in-round exchange or an authorized judge comment. Show the task, speaker/source and time allowance. Support rebuttal, questioning and weighing practice. Review what the learner actually said.
- Mark criteria met or still missing, quote the attempt, link relevant saved evidence and suggest one concrete revision. Feedback stays qualitative. Retry saves a distinct attempt against the same criterion. The original attempt and source remain available for comparison.

### STU-03 · Use real judge feedback — Beta

**Story.** As a competitor, I can turn feedback I am authorized to use into a private drill without losing the judge’s actual words.

- Accept pasted comments or text-based ballot PDFs, including Tabroom exports. Preview the extracted text, redact names, identify format/event/round and confirm before saving. Reject unreadable imports with a recovery path. Detect duplicates and support removal.
- Keep the judge’s exact words separate from an AI interpretation and proposed exercises. Let the learner choose which exercises to add. A specifically authorized coach can annotate an exchange and assign a redo. Revoked access closes future hosted review.
- Direct private-ballot synchronization is contingent on a supported, authorized access path. A public results page does not establish that access. Source-backed flashcards, quizzes and study games are later options.

## Reports, History and privacy

### REP-01 · Inspect a complete post-debate analysis — MVP Friendly and Resolver, Competitive if approved

**Story.** As a participant, I can follow the result back to the relevant words and sources, then choose a useful next step.

- From **The call**, **Recap** or **Ballot**, open the report for that actual session. Jump between summary, feedback, key moments, evidence and next steps. The full transcript is deleted when the analysis is final, so each key moment, claim, deciding exchange and response keeps the exact quoted words, speaker and time it relies on. Reopen a moment's quote and its evidence. An empty or partial section explains the available record.
- Friendly shows both scores, deciding claims and feedback for each person. Resolver shows agreed and open points, response history and constructive suggestions for each person. If Competitive ships, it shows the ballot, speaker points, decisive moments and suggested drills. It labels retrospective evidence separately. Expose only the sections the viewer is permitted to read.
- A participant can see strengths, areas to work on and a next action grounded in their own turns. A correction to an accepted turn or claim updates affected sections coherently. Saving a report twice keeps one result with its current version.

### HIS-01 · Find and manage previous debates — MVP, expanding with each mode

**Story.** As a returning user, I can find a result I am allowed to see and tell what is still available.

- Open History, search by topic, filter by available mode, open a session summary and inspect its accessible report, including a report received through Send. Cover empty history, no search matches, deleted copies and access loss. Back preserves the filter/search.
- Show Friendly wins, win rate and recent scores. The full experience includes XP, levels, streaks and optional celebration. Resolver tracks confirmed and open points. If Competitive ships, it tracks round wins, results by side and individual speaker points. Each summary uses only eligible records. An inconclusive result cannot count as a win. A duplicate completion cannot award XP twice.
- Analyses have no automatic expiry: each stays in History until its owner deletes it. Deleting an entry makes its analysis, sources, export and sharing inaccessible to that owner through both UI and API. Deleting an account removes its history, private briefs and imported ballots. Explain before deletion that copies already sent or exported to others are not recalled.

### PRV-01 · Enforce data lifetimes — MVP

**Story.** As a participant, I can understand and rely on the data handling we agreed to before speaking.

- Default sessions to private. Delete raw audio and the full transcript when the session ends and its analysis is final, after the correction review in CAP-02. Keep the post-debate analysis, including its quoted excerpts and evidence, until its owner deletes it. State this at consent. Check actual processor behavior, including AssemblyAI's retention, before making the deletion promise in production.
- After transcript deletion or a user's deletion of an analysis, prevent subsequent fetch, refresh, export and link access to the affected content. Tests must exercise an already-open client, a direct report identifier and a background job that completes after deletion. A stale response cannot recreate the content.
- Keep a person’s History removal distinct from copies already delivered to others. Explain what the action deletes and who can still access a copy. A guest’s consent to recording does not register an account.
- Keep private transcript text, identifiers from personal context and raw source queries out of analytics. Aggregate only the operational data needed for quality, latency, completion and costs. Use of examples for model evaluation beyond agreed session processing requires separate permission.

### SHR-01 · Export or send a report — MVP exports and in-app Send, Alpha links

**Story.** As a participant with an account, I can choose exactly what leaves the session and who receives it, including a guest who took part.

- MVP offers a PDF report, a plain-text copy of the analysis with selected evidence, and in-app delivery to selected Dialectic accounts. Exports contain the analysis and its quoted excerpts, not a full transcript, which no longer exists. MVP acceptance includes generating readable files and delivering reports between distinct internal accounts. Preview format, recipients, expiry where applicable and included fields. Let the user explicitly select evidence/sources and anyone else’s feedback. Other participants’ feedback is off by default.
- A participant with an account can export or send their analysis without a second approval from the other participant. Consent to record covers this, and CAP-01 states it before capture. The other participant’s feedback still requires the sender’s explicit choice.
- **Guest copy (MVP).** A guest has no account. The user exports the PDF and emails it from their own mail app. Dialectic does not collect or store the guest’s email address for this.
- **Read-only guest link (Alpha).** The sender can create a read-only link to the hosted report for a guest. It needs no account, so anyone holding it can read the report: make it long and unguessable, give it an expiry, and let the sender turn it off. After it is turned off or expires, every read is denied.
- **Private link (Alpha).** The sender can give a named recipient a link to the hosted report. Only that signed-in recipient can use it. The sender can turn the link off before its expiry. For example, a coach can read the report today, but refreshing or reopening that link after revocation must deny access. Check the grant on every read, including direct requests for included content. Revoking the link cannot recall an earlier download or a separately delivered copy.
- **In-app Send (MVP).** To deliver a copy to another account, search for recipients, select one or more, optionally add a note, then confirm. Enable Send only with a recipient. Successful delivery appears once in each recipient’s History, including after retries. Show success only after confirmation and identify failures so they can be retried independently.
- An exported file cannot be recalled. The UI explains this before download and distinguishes it from revocable hosted access. A participant reviewing another person’s feedback on the shared screen has not thereby acquired distribution rights to it.

### ACC-01 · Manage account controls and notifications — MVP foundation, later controls with their feature

**Story.** As the host, I can find account settings and control the app’s behavior during and after a conversation.

- Account exposes edit name, privacy, recording policy, deletion, sign-out and Settings. Include judge feedback access if Study ships. Changing a personal default does not silently change a prior session’s agreement.
- Support system/light/dark, optional haptic response prompts, keep-screen-awake while listening and Friendly celebration preference. If the device lacks haptics, the named visual prompt still works.
- Support preferences for recap-ready and Friendly streak reminders. Respect opt-outs, suppress obsolete notifications after deletion, and avoid sensitive topic or transcript text in notifications.

### CAP-03 · Continue another day — Alpha

**Story.** As a pair interrupted mid-debate, we can choose to continue later or review the record so far.

- Agree to save a checkpoint. Show last saved turn/time, mode, pending points and remaining round/prep clocks where applicable. On return verify access, restore the acknowledged state once and obtain fresh consent from all participants before recording.
- Offer Continue later, Review so far and Finish. Mark interim reviews as partial. A checkpoint cannot create a second result on retry or keep capturing after pause. While a session is checkpointed, its transcript is kept until the session finishes.

## Engineering contract

| Component | Responsibility visible to a user or tester |
|---|---|
| Web | Next.js, React and strict TypeScript. Render the same session from a phone or desktop. Supabase Auth handles sign-in. All product data flows through FastAPI. A hidden button is insufficient to enforce an access or fairness rule. |
| API and persistence | Python, FastAPI and PydanticAI on Render. Authorize each product operation against the authenticated account, guest seat or scoped grant as applicable. Keep database access server-side. Use Supabase PostgreSQL, migrations and the repository’s RLS rules. |
| Speech and time | AssemblyAI Streaming supplies partial/final words and diarization. Map provider labels to session seats, including unknown speakers. Define a single authoritative elapsed-time basis per clock so a reconnect or UI re-render cannot spend prep twice. |
| Research and analysis | Exa retrieves candidate passages. Read `CLAIM_MODEL` and `ANALYSIS_MODEL` from configuration. Bedrock is preferred if credits cover the selected models, with Gemini as an alternative. Validate structured output and provenance before publication. Finalize the analysis before deleting the transcript, and keep the rubric version and quoted excerpts needed to explain the result. |
| Operations | Vercel hosts web. Isolate production data before the invite pilot. Configure limits for session length, concurrent sessions, searches, retries and spend. Display thresholds before capture and a warning before cutoff. Benchmark an informal 15-minute session. |

**Session behavior to exercise end to end**

| Given | When | Then |
|---|---|---|
| Setup has fewer consents than active seats | Start, refresh or reconnect | No capturing state or outgoing audio. Setup shows the exact outstanding decision. |
| A session is recording | Someone pauses, stops or loses microphone access | Capture visibly stops. The last acknowledged turn survives. Timers stop on pause. A review reports missing material. |
| A Resolver point is detected during ongoing speech | A pause occurs before the configured deadline | Both people see the notification at detection. At the pause the listener sees the four choices and capture stops for selection. |
| The speaker continues without a pause and source retrieval is still pending | The configured wait elapses for the first point in the queue | Open that point’s choices exactly once and suspend capture. A later source result updates the same card. |
| A Resolver response is pending | The listener chooses Clarify twice due to a network retry | Record one response. Capture the follow-up after resumption. The point stays open until the listener agrees to a specific wording. |
| A competitive round is in progress (deferred) | A client requests a report or opens an evidence surface | Expose only authorized neutral round state. Both competitors remain unassisted until completion or explicitly ending for partial review. |
| Results are generating | A correction or repeated finish event arrives | Honor the correction on the saved version. Delete the transcript only after the analysis is saved. Completion, stats, History and delivery remain consistent. |
| An external service fails or a cap is reached | Participants request results | Preserve verified material. Identify missing turns, pending checks and affected conclusions. Provide an honest partial or inconclusive result. |

## Release acceptance and evaluation

These are proposed team targets, not achieved metrics or promises of production accuracy. Report the numerator, denominator, mode and device. Record outages and missing results alongside successful latency samples.

| Stage | Evidence to collect before advancing |
|---|---|
| MVP | Run 10 scripted two-speaker sessions across phone and laptop, covering declined consent, voice overlap, speaker correction, a private recollection, a contradicted fact, retrieval outage and early stop. Open a saved full report, inspect the generated PDF and text file for the agreed fields, then verify one delivery in the intended recipient’s History and denied access for an unrelated account. Verify that raw audio and the full transcript are gone after the analysis is final, and the analysis remains. Every published citation opens to its quoted passage. Zero fabricated citations, unconsented captures or lost acknowledged turns. Target p90 partial transcript ≤3 s from speech and p90 first high-priority finding ≤30 s from end of claim. |
| Alpha | Label at least 50 claim opportunities. Target ≥90% reviewer agreement that published findings have support and ≥80% coverage of high-priority checkable claims. Review false contradictions. Run name/order-swap checks on substantively identical Friendly arguments. Testers use only Friendly and Resolver. |
| Pilot | Invite five pairs across personal use and professional debaters, using Friendly and Resolver only. Aim for at least four pairs to complete unaided and at least four pairs where both recognize their positions. Interview participants separately. Investigate surprise sharing, unexplained decisions and disputed agreements before expanding. Test transcript deletion and user deletion of analyses on the production configuration and set a spend limit from measured cost per session. Ask at least three professional debaters whether Competitive makes sense for the product; go needs at least two of three. |
| UVA Beta | Review debater and personal cohorts independently. Count activation as completing a first session and opening its recap. Prior hypotheses for testing are ≥30% of activated debater pairs practicing again within 14 days and ≥25% of activated personal pairs revisiting an open point or starting a useful session within 30 days. Report raw counts and avoid interpreting rates before roughly 30 activated pairs per cohort. |
| Later (if Competitive gets a go) | Validate four-speaker attribution and consent across crossfires before full PF, then long sessions, specialist rule review and demand before Policy. Other university/professional circuits require their own approved presets. Review age-appropriate consent and sharing before onboarding minors. |

### Walkthrough-to-test map

Use the named steps in the published walkthrough to locate the fixture. The values and sample transcripts are examples. Run outcome assertions against new inputs and real service boundaries as well as these fixtures.

| Walkthrough group / steps | Verification path | Requirement IDs |
|---|---|---|
| Sign-up prologue; Debate home; How it works | Choose goals, preview name, switch between Friendly and Resolver, and confirm Competitive and Study are hidden. | APP-01, ACC-01 |
| Friendly debate, live / The table, Claim detected, Open a fact-check, The call | Agree on the Pluto question, surface and revisit the orbit claim, inspect the deciding exchange and save. | CAP-01, CAP-02, EVD-01, FR-01, FR-02 |
| Conflict resolver, live / Waiting for a pause, Jordan or Maya responds, Point detail, Recap | Notify both people about an electric-bill point. Test an early tap, a natural pause and uninterrupted speech through the deadline. Attach a counterargument and leave an unaccepted allocation open. | RES-01, RES-02, EVD-01 |
| Deferred: Competitive round / Teams of two, Speech order, Prep running, Crossfire, Ballot, Decisive exchange | Test the LD clock first. In the four-seat fixture, identify each crossfire speaker and provide separate points. | CAP-01, RND-01, RND-02 |
| Deferred: Study / Research chat, Open a source, Saved sources, Practice drill, Feedback, Judge feedback | Save a passage from housing research, import a judge’s comment and compare two responses to its drill. | STU-01, STU-02, STU-03 |
| Post-debate analysis / Friendly, Resolver, Competitive, Export, Send to people | Inspect a key moment and its quote, preview a scoped export, export a PDF for a guest and verify actual receipt in History. The prototype's full transcript section is replaced by quoted excerpts. | REP-01, SHR-01, PRV-01 |
| History / Record, No search results; Account / Edit your name, Settings | Reopen an authorized result, delete one and confirm it is gone, edit a 20-character name and verify preferences. The prototype's Expired recap step no longer applies. | APP-01, HIS-01, ACC-01, PRV-01 |
| Cross-cutting stress and recovery | Run light/dark, short and 20-character names, accented names, an 80-character question, long unbroken speech, rapid turns and empty lists. Check 360 px and a desktop viewport. Simulate dropped network, reconnect, repeated finalization, correct speaker and direct links to deleted reports. | APP-01, CAP-02, CAP-03, EVD-01, PRV-01 |

## Preparing GitHub issues

Create vertical issues around a requirement ID and one observable outcome. Include its milestone, actor, prerequisite IDs, relevant walkthrough steps, domain records touched and acceptance cases. Split a large story by release or independently testable outcome. Use the IDs below for sequencing rather than treating each screen or provider as a standalone feature.

| Workstream | Dependency order |
|---|---|
| First real session | APP-01 and PRV-01 establish the seats and what is kept after the session. CAP-01 gates CAP-02. CAP-02 supplies finalized turns to EVD-01. FR-01 and RES-01 provide their separate setup and capture paths. |
| First outcomes | FR-02 uses FR-01 and EVD-01. RES-02 uses RES-01 and the listener's Agree on the raiser's own wording. REP-01 consumes the mode-specific result. HIS-01 reopens authorized results. |
| MVP distribution and Alpha extensions | CAP-03 depends on restored CAP-01 consent and CAP-02 state. CTX-01 extends evidence provenance. SHR-01 depends on authorization, PRV-01, a versioned report and recipient History. |
| Formal practice (deferred) | RND-01 reuses consent, capture and recovery. RND-02 requires the format version and in-round record. Extend reports and History with the ballot. Team configurations also depend on four-seat consent and attribution. |
| Private preparation (deferred) | STU-01 supplies the private case and saved passages. STU-02 consumes a case or round. STU-03 adds authorized imports, coach annotations and assignments to the existing drill flow. |

For each issue, include a normal case and the failure or boundary case that would invalidate its promise. A Resolver confirmation needs a test where wording changes. If Competitive ships, a competitive ballot needs a test where the best individual speaker is on the losing side. A sharing issue needs an unauthorized recipient test. Apply the repository’s behavior-test rules in the affected layer.

### Decisions still needed for implementation

| Decision | Scope of the decision | Work that can proceed |
|---|---|---|
| Friendly rubric and progression calibration | Final weights, tie/inconclusive threshold, XP formula and streak reset. Prototype scores and XP totals are fixtures. | Implement versioned scoring and independently test explanations, unchecked claims, attribution corrections and idempotent awards. |
| Consent and sharing variants | Consent after a guest leaves, sharing rules for four-speaker team sessions if Competitive ships, and the expiry length of read-only guest links. | Implement separate participant confirmations, transcript deletion after the analysis is final, persistent analyses and scoped previews. Leave unsupported sharing paths unavailable. |
| Competitive rule ownership (only after a go) | Rule owner, circuit, season, speaker-point scale, tournament overrides and attribution threshold for each production format. | None until the post-pilot decision. On a go: build the versioned clock, replay the prototype presets and validate eligibility before enabling an official preset. |
| Operating limits | Pilot spending ceiling, concurrent sessions, retry limits and per-mode duration caps, for Friendly and Resolver sessions. | Instrument costs and test cap, retry and recovery behavior with configurable limits. |

## Product rationale and historical research

The advantage to test is whether both participants can trace a consequential outcome to words and evidence, correct it, and see the result change. For a debater pair, test whether both trace the call to the deciding claim. For a personal pair, test whether both recognize the same open question. Compare these tasks with a plain transcript and generic summary. Use minimized, permissioned evaluation material and track voluntary second use by mode.

The following competitive research is retained from the December 3, 2026 proposal for context. Store listings, figures and vendor statements reflect that review date. They do not define engineering acceptance criteria.

Public evidence reviewed includes the rendered Debate Arena website, product and privacy pages, US storefronts, visible reviews and release notes. Features below are publisher descriptions or public demonstrations. No paid or signed-in round was run. Download bands, ratings, testimonials and product demos answer different questions. None establishes active use, revenue, retention, or the demographic mix of paying customers.

### Debate Arena

- **Product and buyer.** The web experience addresses both students and the teacher buying a classroom pilot. Visitors can debate an AI, challenge a friend by link, practice line-by-line responses or flowing, and try a class game. The site demonstrates a reason for decision, speaker feedback, changes over rounds and a suggested drill. It advertises a 12-week curriculum and a paid school pilot. The iOS listing emphasizes ranked personas, saved rounds and scorecards. The US store lists Gold Monthly at $4.99. That price describes the mobile purchase, not the school pilot. [Website](https://www.debatearena.app/) · [US App Store](https://apps.apple.com/us/app/debatearena-debate-with-ai/id6751217293?platform=ipad)
- **Customer evidence.** The site identifies programs including L.T. Brown International School and Lexington Debate Institute. A named teacher describes students feeling more comfortable speaking imperfect English when feedback focused on reasoning. This is a vendor-selected testimonial. The linked US iOS listing showed **4.0/5 from 9 ratings**. Individual reviewers enjoyed repeated practice and the personas. Others described a frozen result that lost a round and a perceived bias in a religious debate. Those comments motivate recovery and fairness tests. They cannot establish how often either problem occurs, or that the web judge has the same behavior. [Website](https://www.debatearena.app/) · [US ratings and reviews](https://apps.apple.com/us/app/debatearena-debate-with-ai/id6751217293?platform=ipad)
- **Public stack.** Its rendered privacy policy names Supabase storage and Google Sign-In, and describes separate adult opt-in for using debates to improve its judge. The exact production judge, transcription vendor, and web/mobile frameworks were unverified. **Implication:** format presets, opt-in data collection, coach involvement and progress charts already have competition. A new entrant has to show how its feedback improves a specific decision or practice attempt. [Privacy policy](https://www.debatearena.app/privacy-policy)

### Who’s Right? AI Debate Judge

- **Product and audience.** TheWall’s Android product turns a phone between two people into an entertainment experience. It offers speaker separation, a live percentage bar, an announced winner, detailed reasoning, a separate accuracy score and optional AI advocates. Google Play lists ads, in-app purchases, introductory free time and additional purchased time. The publisher targets hangouts, households and game nights, with speaking practice as an additional use. Its strongest design choice is how little the pair has to configure. [Google Play](https://play.google.com/store/apps/details?id=com.mobilhakem.mobil_hakem)
- **Customer evidence.** The inspected Play listing showed **5K+ downloads**. A usable public review sample or aggregate rating was unavailable there. A developer release note describes fixes to when the clock starts, clipping the last words and handling a missing second voice. This is evidence of product work, not a customer review. It gives Dialectic.ai three concrete failure cases to test. [Google Play](https://play.google.com/store/apps/details?id=com.mobilhakem.mobil_hakem)
- **Public stack.** The developer’s privacy policy names Speechmatics transcription, Gemini judging with Cerebras, Groq or Mistral fallbacks, ElevenLabs announcements, Firebase Authentication, and AdMob on Android. The exact application framework and production database engine were unverified. **Implication:** speaker identification, live scoring, and access to capable AI providers are already available in a consumer app. [Developer privacy policy, in Turkish](https://tunaes-bit.github.io/MobilHakem_privacy/)

### ArgueResolver: Who’s Right?

- **Product and audience.** The free web judge accepts written accounts. The mobile product records or imports audio, separates speakers, supports 15+ transcription languages, pauses and resumes capture, flags fallacies, permits neutral outcomes, proposes compromises, keeps history and offers follow-up chat. Its marketing includes couples, families, roommates and workplace disagreements. The US iOS listing shows purchases at $6.99 and $49.99. The captured listing did not establish both billing intervals. [Web experience](https://argueresolver.com/) · [US App Store](https://apps.apple.com/us/app/argueresolver-whos-right/id6753915561) · [Google Play](https://play.google.com/store/apps/details?id=com.happread.argueResolver)
- **Customer evidence.** The US iOS listing showed **4.7/5 from 22 ratings**. Google Play showed **50+ downloads**. One iOS reviewer liked winning arguments. Two described recordings or the paid experience failing. The developer pointed to a recording fix in version 1.0.2 and offered to investigate billing. This small sample captures two distinct demands: entertainment and dependable capture. Neither establishes that the app improves relationships. [US reviews and developer responses](https://apps.apple.com/us/app/argueresolver-whos-right/id6753915561?see-all=reviews) · [Google Play](https://play.google.com/store/apps/details?id=com.happread.argueResolver)
- **Public stack and privacy.** Store materials name AssemblyAI. The mobile privacy policy names OpenAI for analysis/chat, an EU-hosted server and database, PostHog, RevenueCat and push delivery through Expo. The database engine was unverified. The store emphasizes on-device storage while the policy describes server-side transcripts and analysis. **Implication:** tell each speaker exactly what leaves the phone, what persists, for how long, and who can delete it. A generic promise of privacy or compromise is weak differentiation. [Mobile listing](https://play.google.com/store/apps/details?id=com.happread.argueResolver) · [Privacy policy](https://argueresolver.happread.com/privacy.html)

### Competitors outside the original list

Factiverse Live and Groundery already describe live transcription, claim detection and source retrieval. Debate AI documents timed rounds, evidence cards, caption-linked review and drills. Debatable has published a small, explicitly qualified British Parliamentary judging benchmark. These alternatives put limits on any exclusivity claim around fact-checking, evidence links, judge evaluation or personalized practice. The opportunity worth testing is whether **two participants can inspect and correct the same evidence record, then use it for the outcome they came for**. [Factiverse Live](https://www.factiverse.ai/solutions/live) · [Groundery](https://www.groundery.com/) · [Debate AI round tools](https://debate-ai.com/docs/features/rounds) · [Debatable benchmark](https://debatable.com/benchmark)

### Competitor shortlist for future comparisons

The team’s shortlist includes **ArgueResolver**, **Debate Arena**, **Debate Bro**, **Orate Meld: Speech & Debate AI**, **Debatly.app**, and **DebatePro**. The December 3 research above covers ArgueResolver and Debate Arena. When comparing the shortlist, use the same tasks across products: trace a verdict to a spoken claim, respond to evidence during a conversation, and turn post-round feedback into a practice drill.
