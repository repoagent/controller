# Changelog

## [2.3.2](https://github.com/repoagent/controller/compare/controller-v2.3.1...controller-v2.3.2) (2026-12-06)


### Bug Fixes

* **controller:** align guided setup and mention defaults with releases ([#370](https://github.com/repoagent/controller/issues/370)) ([55326ca](https://github.com/repoagent/controller/commit/55326caae1b4d80ff33522802367a9f5296c8677))
* **controller:** refresh bundled cloudflared from 2026.11.2 to 2026.12.0 ([ea61989](https://github.com/repoagent/controller/commit/ea619893800a8675ba04fb8373858d3c16eee832))
* **controller:** refresh bundled Codex from 0.172.0 to 0.174.0 ([c6958c7](https://github.com/repoagent/controller/commit/c6958c7e9948c095e61733262abd11f1f531db50))

## [2.3.1](https://github.com/repoagent/controller/compare/controller-v2.3.0...controller-v2.3.1) (2026-11-30)


### Bug Fixes

* **controller:** refresh bundled cloudflared from 2026.11.0 to 2026.11.1 ([6b6b771](https://github.com/repoagent/controller/commit/6b6b77102661dce2da0924bb0816fccce2b40821))
* **controller:** refresh bundled cloudflared from 2026.11.1 to 2026.11.2 ([3f2da8c](https://github.com/repoagent/controller/commit/3f2da8ce849a2a5bc8fa3eb3169fd74ea988979d))
* **controller:** refresh bundled Codex from 0.169.0 to 0.170.0 ([06ce5e0](https://github.com/repoagent/controller/commit/06ce5e068016e7392cde1c16986dec3fc1723192))
* **controller:** refresh bundled Codex from 0.170.0 to 0.171.0 ([ecae2f5](https://github.com/repoagent/controller/commit/ecae2f597ff0b48f8e805705ef9fb78a7822ba37))
* **controller:** refresh bundled Codex from 0.171.0 to 0.172.0 ([8037a53](https://github.com/repoagent/controller/commit/8037a53e2823f58b98b967ffa749486ae1cae14c))
* **controller:** refresh bundled gh from 2.104.0 to 2.105.0 ([684280b](https://github.com/repoagent/controller/commit/684280b04f1212cdec0f78f9284f21146741b4a0))
* **controller:** refresh bundled gh from 2.105.0 to 2.106.0 ([25b3852](https://github.com/repoagent/controller/commit/25b3852857a0a0057f0dad1adcadb8c9ba47c36c))

## [2.3.0](https://github.com/repoagent/controller/compare/controller-v2.2.0...controller-v2.3.0) (2026-11-16)


### Features

* **controller:** require explicit opt-in for connected apps ([2e23602](https://github.com/repoagent/controller/commit/2e23602cb7ce774f61c5330200e499a8f3766e71)), refs [#361](https://github.com/repoagent/controller/issues/361)


### Bug Fixes

* **build:** adopt stable .NET 11 and prebuilt AOT toolchain ([ec248aa](https://github.com/repoagent/controller/commit/ec248aaf4f2fa33a3023ece7ed9cbc95ee42486d))
* **controller:** address connected-app live acceptance findings ([6b03556](https://github.com/repoagent/controller/commit/6b03556431ad6a20a1416b60547d1d39f382aca9))
* **controller:** refresh bundled cloudflared from 2026.10.7 to 2026.11.0 ([1dc20c4](https://github.com/repoagent/controller/commit/1dc20c4ea394a43ec68f0645082c339e059d386e))
* **controller:** refresh bundled Codex from 0.167.0 to 0.167.1 ([92635be](https://github.com/repoagent/controller/commit/92635bea25c608acd1527069842eb5e78dd8ae5f))
* **controller:** refresh bundled Codex from 0.167.1 to 0.167.2 ([90be89c](https://github.com/repoagent/controller/commit/90be89c29bca12f8d879cef2f2e839655fee7f57))
* **controller:** refresh bundled Codex from 0.167.2 to 0.168.0 ([50bb45e](https://github.com/repoagent/controller/commit/50bb45e4ed357ef83b5dec6dea932f768e3ca0c7))
* **controller:** refresh bundled Codex from 0.168.0 to 0.169.0 ([4fb088b](https://github.com/repoagent/controller/commit/4fb088b0580cfd17d23007e832fe7f33a6d50e13))
* **controller:** refresh bundled gh from 2.103.3 to 2.104.0 ([5166ef4](https://github.com/repoagent/controller/commit/5166ef424b274ccfd06b855479b14f779b533e71))
* **controller:** retry transient snapshot package downloads ([984a993](https://github.com/repoagent/controller/commit/984a993fe0f415c157a1e3a26c26e61d38cb224c))

### Upgrade and rollback notes

- Account-connected apps are disabled by default, including upgrades with no saved policy. Importing a Codex sign-in does not opt in. Operators who need apps must explicitly select app IDs or all current and future connected apps; enabled apps can act as the Codex account owner in response to repository participants.
- Stop the instance before changing policy and restart afterwards. Existing explicit choices persist across restarts, credential replacement and image updates. Check private status for the requested mode and `connectedApps.verification=verified`; a failed or unverifiable policy blocks agent work.
- Use the matching host wrappers and retain a policy-capable image for rollback. Updated wrappers refuse images without `io.repoagent.connected-apps-policy=1`, including older releases. Rollback retains the current local app policy. Preserve enrollment, all seven volumes and Codex/session history; no re-enrollment is required for this image upgrade.
- The distributable `setup-repoagent` skill explains GitHub administrator, repository App and Codex account authority, previews operator choices and verifies the result. See [connected-app setup](https://github.com/repoagent/controller/blob/main/docs/connected-apps.md).
- Six disposable-instance live turns on Codex 0.167.1 passed default-disabled, selected, all, enabled-to-disabled resume, image adoption and same-account credential resupply checks without Gmail data calls or email sends. Credential-free policy qualification also passed on bundled Codex 0.169.0; live model-turn acceptance was not repeated on that newer version. See the [acceptance record and limits](https://github.com/repoagent/controller/blob/main/docs/connected-apps-acceptance.md).
- Rootless Docker's build-helper UID mapping remains a known limitation on the tested host; the acceptance image used native context composition followed by ordinary Docker build. This policy covers account-connected apps, not independently authenticated tools or arbitrary agent-launched processes.
- Runtime package downloads now retry transient snapshot failures five times with 30-second HTTP/HTTPS connection timeouts. Incomplete snapshot indexes fail the build; package pins, signatures and hashes remain enforced.
- Builds now use stable .NET SDK 11.0.100/runtime 11.0.0. The controller uses Microsoft’s digest-pinned Native AOT SDK image with its native compiler and headers already installed, eliminating build-stage snapshot downloads. Matching stable broker build/runtime pins are source changes only; this controller release does not deploy the broker.


## [2.2.0](https://github.com/repoagent/controller/compare/controller-v2.1.0...controller-v2.2.0) (2026-11-07)


### Features

* make issue and PR reading standard with in-place reauthorization ([#359](https://github.com/repoagent/controller/issues/359)) ([20a4fd3](https://github.com/repoagent/controller/commit/20a4fd34e5aa878aa13ec12d1d82bf034205c7fe))


### Bug Fixes

* **controller:** refresh bundled Codex from 0.166.0 to 0.167.0 ([8a79236](https://github.com/repoagent/controller/commit/8a79236eee5dda3ad1ce34f391a127eb6bc14ffb))

### Upgrade and rollback notes

- New broker installations use setup v5 with standard Issues read and Pull requests read. Existing profile names and runtime protocols 1–4 remain unchanged. No issue or PR write permission is added.
- Existing installations retain their old grants after an image update. First deploy broker 2.2.0 or newer and accept the App installation permissions, then update the controller image and run `install.ps1 -Action Reauthorize` with the original instance and private host state directory.
- Reauthorization preserves all seven volumes, settings, Codex sign-in and conversation history. The old enrollment closes before replacement. After interruption, rerun the same command and state; recovery proceeds forward and ordinary startup stays fenced while replacement is incomplete. Normal broker rate limits still apply, and previously issued GitHub tokens retain their normal expiry.
- After replacement, retain a compatible image; older images may reject the new grant, and restoring the withdrawn approval cannot revive the closed enrollment. Previous image-rollback bindings are cleared when replacement is installed. See [the upgrade procedure](https://github.com/repoagent/controller/blob/main/docs/issue-pr-context.md).
- Linux Docker/local-broker acceptance passed for fresh installation, interrupted reauthorization, seven-volume and session preservation, and a real Codex 0.167.0 conversation reading private issue/PR context through its read-only App wrapper.

## [2.1.0](https://github.com/repoagent/controller/compare/controller-v2.0.0...controller-v2.1.0) (2026-11-05)


### Features

* publish Discussion images through explicit App profiles ([5092a68](https://github.com/repoagent/controller/commit/5092a684ba264df1e5f498e7b119f39911d5234b))

### Upgrade and activation notes

* Image publishing is off by default and requires accepted repository-wide Contents write for the App installation. Broker installations must first deploy broker 2.1.0 or later, then create a fresh image-profile enrollment and instance. Use installer `-ImagePublishing` or native startup `--image-publishing` with matching clone/settings selections.
* Own-App installations can use `--image-publishing` with their private-key configuration and accepted Contents-write permission; no credential broker or broker enrollment is required.
* A normal binary upgrade preserves existing enrollment, approval, state and Codex storage. Adopting a fresh image-publishing instance does not automatically migrate prior agent sessions; retain the old instance's history and recovery material.

* Controllers older than 2.1.0 reject runtime-v4 image enrollments. To roll back a broker-backed image instance, stop it, revoke its image enrollment and use a fresh compatible profile/instance. Preserve prior history/state and the published asset branch. Own-App users must remove the unsupported image flag when returning to an older controller.

### Known limitations

* Private-browser image rendering acceptance has not yet been completed. Verify actual images in Discussion posts, comments and replies for authorized viewers, and denied unauthenticated access, before private-repository activation.
* Contents write covers the whole repository; the asset branch/helper is not an authorization boundary. Images and editable sources remain on `repoagent-assets`, and GitHub's native attachment endpoint restriction still applies. See [image setup and acceptance](https://github.com/repoagent/controller/blob/main/docs/discussion-images.md).

## [2.0.0](https://github.com/repoagent/controller/compare/controller-v1.1.0...controller-v2.0.0) (2026-11-04)


### ⚠ BREAKING CHANGES

* RepoAgentController is removed without an alias. Adopt matching native clients, wrappers and images, update invocations and restart the selected controller while preserving enrollment, state and Codex storage.

### Features

* **controller:** retry temporary broker failures and refresh GitHub-rejected tokens ([#343](https://github.com/repoagent/controller/issues/343)) ([43690b2](https://github.com/repoagent/controller/commit/43690b248c3db4c8ea7151407047ac6feb321636))
* enable native Codex owner access through repoagent ([#337](https://github.com/repoagent/controller/issues/337)) ([bb88432](https://github.com/repoagent/controller/commit/bb88432ca73eafdda30c87befd2b4b8b3234c04a))


### Bug Fixes

* **controller:** refresh bundled cloudflared from 2026.10.5 to 2026.10.7 ([4da6736](https://github.com/repoagent/controller/commit/4da67365a6053de4059c74ca26d666161c14ce8e))
* **controller:** refresh bundled Codex from 0.165.0 to 0.166.0 ([51df963](https://github.com/repoagent/controller/commit/51df963ede8121b83e2e1904b68977fd00382c39))

### Upgrade notes

* Existing controller enrollment files, repository approvals, state and Codex storage are preserved. Upgrading to controller 2.0.0 does not require controller re-enrollment; the deployed broker 2.0.0 preserves active enrollment bindings.

## [1.1.0](https://github.com/repoagent/controller/compare/controller-v1.0.2...controller-v1.1.0) (2026-10-29)

### Features

- **Private session activity.** On a running Linux/macOS controller, use `activity --state PATH` to list mapped Discussions, select one with `--discussion NUMBER`, and inspect bounded retained history or `--follow` live responses, tool commands/results and available file-read evidence. Inspection uses the existing agent runtime and never starts a turn. Viewer cancellation leaves agent work running. ([#326](https://github.com/repoagent/controller/pull/326))
- Activity is a local, same-OS-user capability through a private Unix socket, with bounded pages/updates and explicit omissions, truncation or gaps; restart requires a fresh selection/cursor. It supplies no transcript HTTP endpoint or durable live-event replay. Same-UID processes are not isolated. Known controller secrets are redacted, but unknown secrets in tool output can remain visible; treat output and redirected JSON as private operator data. See [activity usage and limits](https://github.com/repoagent/controller/blob/main/docs/controller-operations.md#private-session-activity).
- **Paced accepted-work recovery.** After a correlated failed terminal turn, continue unfinished work after 120 seconds in the same agent session and exact model/reasoning effort. Supported categories are structured `serverOverloaded`, request throttling `rateLimitExceeded`, and `httpConnectionFailed`, `responseStreamConnectionFailed`, `responseStreamDisconnected` or `responseTooManyFailedAttempts` carrying HTTP 408/500/502/503/504. Repeated supported failures get another full wait; pending recovery survives restart and holds later input while releasing the active-session slot. ([#314](https://github.com/repoagent/controller/pull/314), [#328](https://github.com/repoagent/controller/pull/328))
- Recovery waits for the agent's terminal completion and does not compete with its own retries. Usage/quota/credits/plan exhaustion, generic HTTP 429, authentication, context limits, cancellation, generic internal/unknown errors and wrappers without an allowed structured HTTP status are excluded. Continuations inspect prior history, workspace and external effects before finishing the remainder; exactly-once external effects cannot be guaranteed. Status/dashboard retain actual reason, attempts and due time. See [recovery behavior and exclusions](https://github.com/repoagent/controller/blob/main/docs/controller-operations.md#model-capacity-recovery).

### Local development

- Local Aspire AppHost runs explicitly enable private, bounded controller/broker traces in their local collector. Normal production execution has no collector enabled by this feature. Agent/tool children do not inherit tracing exporter configuration or its credentials. Exported diagnostic bundles can include other private process data and must remain private. See [local AppHost tracing](https://github.com/repoagent/controller/blob/main/docs/local-apphost.md). ([#325](https://github.com/repoagent/controller/pull/325))

### Upgrade and qualification

- Deliberately adopt the verified 1.1.0 immutable image or native archive only after completed release metadata is available. Preserve controller enrollment, configuration, state, Codex storage/history and the managed checkout. Keep credential/admission and pending-recovery/checkout fences intact; inspect unfinished or uncertain work before rollback. Resetting state or re-enrolling is not a general recovery fix. This minor release changes no enrollment/profile, wire-protocol or persisted-state schema version.
- Controlled recovery tests and actual shared-runtime normal conversation/activity qualification passed, including live command/read results, viewer cancellation and retained history after restart. Actual failure-specific provider errors, native retry episodes and automatic 120-second/repeated recovery remain unexercised; no live outage or quota exhaustion was induced. These checks do not diagnose historical HTTP 429 incidents or establish production soak coverage. Broker 429 pacing was already present in 1.0.2; process shutdown remains lifecycle ownership, not OS containment.
- Bundled tools are unchanged from 1.0.2: Codex **0.165.0**, GitHub CLI **2.103.3**, cloudflared **2026.10.5**.

## [1.0.2](https://github.com/repoagent/controller/compare/controller-v1.0.1...controller-v1.0.2) (2026-10-29)

### Bug fixes

- Broker-backed controllers on Linux and macOS confirm that captured owned agent processes have stopped before reporting successful shutdown; inability to confirm shutdown is an error. Normal stops still drain accepted work, while loss of broker authority stops owned work. ([#308](https://github.com/repoagent/controller/pull/308))
- Fix trusted Unix launcher startup when Linux or macOS source builds use Windows-style (CRLF) checkout line endings, including native WSL builds. ([#318](https://github.com/repoagent/controller/pull/318))

### Bundled tools

- Update cloudflared from **2026.10.1** to **2026.10.5**. The [qualified tool-refresh run](https://github.com/repoagent/controller/actions/runs/40827240231) passed the real installer, Quick Tunnel, App reply and EYES receipt smoke before updating the pin. Codex **0.165.0** and GitHub CLI **2.103.3** are unchanged.

### Upgrade and limitations

- Adopt a verified `controller-v1.0.2` immutable image or native archive deliberately, preserving configuration, controller state, Codex storage and session history. This patch changes no enrollment/profile, protocol or persisted-state schema; an existing-enrollment live upgrade has not been demonstrated by this release's qualification run.
- Process shutdown confirmation is lifecycle ownership, not OS containment or a guarantee of discovering historical detached processes. See the [ownership limits](https://github.com/repoagent/controller/blob/main/docs/controller-architecture.md#owned-agent-process-shutdown).

## [1.0.1](https://github.com/repoagent/controller/compare/controller-v1.0.0...controller-v1.0.1) (2026-10-28)

### Maintenance

- Repair controller delivery verification on clean environments. The native/archive and image verification gates provision checksum-pinned JMESPath 1.0.1 in a temporary isolated Python environment, without a global package installation. This is a maintainer verification dependency, not a new controller runtime requirement.
- Use the settled controller enrollment, controller secret, agent runtime and agent session terminology in installer status and shipped guidance. Existing legacy credential fields and routes remain supported; do not rewrite private enrollment files or approval markers to rename them.
- Keep controller and broker release proposals independent when ownership-map entries change. Mapping metadata alone does not propose a release; actual owned runtime/build changes still determine component attribution, including genuinely shared changes.

### Upgrade and installation

- Adopt a verified `controller-v1.0.1` immutable image or native archive deliberately. Preserve the existing configuration, controller state, Codex storage and session history. Legacy `baseline-*` installations still require a manual move to a verified semantic image; old release readers may not discover the new tags. There is no self-update.
- No authentication, credential, enrollment/profile, protocol, persisted-state, controller configuration or deployment-epoch migration is required. Existing approval and renewal contracts remain unchanged.
- Bundled tools are unchanged from controller 1.0.0: Codex **0.165.0**, GitHub CLI **2.103.3**, and cloudflared **2026.10.1**. This maintenance release does not change tool pins.
- The native archive still targets **Linux amd64**, requiring **glibc 2.39 or newer** and the normal ICU/OpenSSL dependencies. Windows and ARM native archives are not provided. The archive and image bundle the same version-specific release notes.

### Known limitations

- A [hosted smoke at source dff8a907](https://github.com/repoagent/controller/actions/runs/40786967089) passed installation, Quick Tunnel delivery, an App reply with an EYES receipt, and a second dashboard heartbeat using the unchanged pinned tools. It does not qualify a new tool candidate (#207) or prove renewal of a pre-upgrade existing enrollment against the upgraded deployment (#197).
- Rendered GitHub light/dark and narrow-screen layouts were not inspected. Account usage was unavailable, and no artificial turns were started to measure it. No actual quota-exhaustion, continuous-uptime or recovery guarantee follows from this smoke.
- Cleanup confirmed broker closure but reported outstanding tokens as unsettled. Revocation, positive token settlement and durable owner release remain prerequisites for enrollment replacement; health responses and closure acknowledgments do not establish settlement.

## 1.0.0 (2026-10-28)

### Features and fixes

- First independently versioned controller release, with matching native archives, container version diagnostics and bundled offline release notes. Controller and credential broker versions now advance independently through reviewed Release Please proposals.
- The optional Discussion dashboard leads with a UTC heartbeat, work capacity and current blockers; links to active and idle Discussions; and groups historical failures with expandable evidence. Enable it with installer `-DashboardCategory 'Existing category name'`.
- Dashboard account-usage observations distinguish available values, unsupported or unavailable collection, failed reads and stale data. Account allowances may span repositories; missing observations never mean zero capacity.
- Broker HTTP 429 responses coordinate token-renewal backoff while retaining a current token until its safety cutoff. Startup waits for credentials; definitive credential rejection still stops owned work. Matching upgraded brokers reclaim safely expired issuance capacity and expose bounded rejection diagnostics.
- Controller core lifetime ownership, orderly shutdown and delivery recovery now keep waiting input and retained status/log evidence across restarts. Uncertain checkout activity holds new turns while keeping status available, with an explicit offline recovery command for supported startup cases.
- Private host Codex sign-in files can be imported across different host/container user IDs. Credential replacement waits for active work to finish and preserves session history.

### Upgrade and installation

- Image adoption remains deliberate. Controllers running legacy `baseline-*` images need one manual move to a verified `controller-v1.0.0` image digest; the dashboard reports this as a legacy release migration. Preserve the existing configuration, controller state, Codex storage and session history when replacing the image. A versioned release does not itself migrate or re-enroll an existing installation.
- Existing enrollments retain their original contracts. Only after upgrading both the broker and controller to matching implementations should a fresh enrollment explicitly opt in with `-ControllerEnrollmentVersion 5`. Setup v5 uses canonical enrollment names and a new private-file format; it is not the default. Revocation, broker closure, positive token settlement and owner release remain prerequisites for enrollment replacement.
- Bundled tool pins are unchanged: Codex **0.165.0**, GitHub CLI **2.103.3**, and cloudflared **2026.10.1**. This release does not authorize a tool-pin refresh.
- The native executable is **Linux amd64** and requires **glibc 2.39 or newer**, with normal ICU/OpenSSL dependencies. Windows and ARM native archives are not provided. The archive includes packaged skills, `VERSION`, `RELEASE_NOTES.md` and `SHA256SUMS`; the image bundles the same release-note bytes.

### Acceptance limits

- Usage is observational. No actual quota exhaustion or account-wide capacity guarantee is established by this release; actual provider usage outcomes remain distinct from fixture and local test evidence.
- Dashboard Markdown/API checks do not establish rendered GitHub light/dark or narrow-screen behavior. Actual HTTPS/provider behavior, private-repository availability, native Windows protected-file execution and Docker Desktop credential injection still require their corresponding acceptance evidence.
- Hosted installer acceptance remains limited by [#283](https://github.com/repoagent/controller/issues/283), which records a failed smoke run. No successful tool-pin gate or assembled enrollment/migration acceptance is claimed here. A broker readiness response proves availability only; DELETE 204 proves closure only, never token settlement. Settlement preflight and assembled migration acceptance remain tracked in [#249](https://github.com/repoagent/controller/issues/249).
