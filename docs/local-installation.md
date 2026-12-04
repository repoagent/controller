# Install RepoAgent locally

Run one controller for your repository and get your first Codex reply in a GitHub Discussion. This guide uses the shared GitHub App and polling, so your host needs no public URL. If you have your own App or an existing controller enrollment, see [other setups](#other-setups).

## Before you start

- **Repository.** Enable Discussions and install [Repo Agent Connector](https://github.com/apps/repo-agent-connector) on the repository. Accept its requested permissions.
- **Host.** Start Docker with Linux containers on Windows, Linux or WSL. The controller image targets `linux/amd64`. Use PowerShell 7.4 or later.
- **GitHub sign-in.** Sign in to the GitHub CLI (`gh`) on the host with an account that can read and write the repository's Agent variables. The installer uses this account for approval. The running controller uses the App's identity.
- **Codex sign-in.** The installer can import `auth.json` from your Codex home directory (usually `$HOME/.codex`). For another location, set `CodexAuthPath` in the options below. For a new sign-in or credentials stored only in your OS keyring, set `DeviceLogin = $true`.

## Get the released image

1. Open [controller releases](https://github.com/repoagent/controller/releases?q=controller-v) and choose the newest stable `controller-vX.Y.Z` release with a `controller-release.json` asset.
2. Download **Source code (zip)** and **controller-release.json** from that release. The ZIP contains the PowerShell installer and its modules. The separate `repoagent-controller-…-linux-amd64.tar.gz` is for native Linux installations.
3. Extract the ZIP, place `controller-release.json` next to `install.ps1`, and open PowerShell in that folder. Pull the exact image recorded in the release.

```powershell
$release = Get-Content -Raw ./controller-release.json | ConvertFrom-Json
$env:REPOAGENT_IMAGE = $release.image
docker pull --platform linux/amd64 $env:REPOAGENT_IMAGE
```

## Preview and start

Replace `owner/repo` with the repository where your team will use Codex. The credential broker issues the controller's GitHub tokens. This example uses the shared App's [published broker URL](azure-auth-deployment.md#current-state).

Add `Clone = $true` inside `$setup` if you want Codex to read your source code. [Optional permissions](#optional-permissions)

```powershell
$setup = @{
    Repository   = 'owner/repo'
    BrokerOrigin = 'https://repoagent-auth.livelydune-309701b4.swedencentral.azurecontainerapps.io'
    Instance     = 'team'
}
./install.ps1 @setup -SkipBuild
```

Check the repository, permissions and storage in the read-only preview. To approve that setup and start the controller, run the next command in the same PowerShell session.

```powershell
./install.ps1 @setup -SkipBuild -Apply
```

The installer records approval, checks both sign-ins and starts the released image. Look for **Selected runtime is ready.** Keep Docker and the controller running to receive messages.

## Get your first reply

1. Mention the agent in a Discussion post, comment or reply. Try “@repoagent Please summarize this Discussion.” On releases that predate the short-mention default, use `@repo-agent-connector[bot]` or enable the short name with `MentionUser = 'repoagent'` in `$setup` during installation.
2. Watch for a 👀 reaction when Codex accepts your message. The App posts the answer in the Discussion.
3. Reply with a follow-up. Everyone in that Discussion shares the same session across its comment threads.

If the bot stays silent, check this instance's status and logs from the extracted release folder.

```powershell
$env:REPOAGENT_INSTANCE = 'team'
./repoagent.ps1 status
./repoagent.ps1 logs --follow
```

## Optional permissions

| To enable | Choose during installation |
| --- | --- |
| Source code, repository instructions and skills | `-Clone` grants Contents read and trusts the repository's configuration. Idle refreshes discard local changes in `/workspace/repository`. Keep edits in separate worktrees. [Checkout refresh](controller-operations.md#managed-checkout-refresh) |
| Repository model defaults, concurrency and automatic starts by Discussion category | `-RepositorySettings` lets the controller and Codex read **every direct repository Agent variable**. Keep secrets in GitHub Secrets or private storage. [Repository settings](repository-settings.md) |
| Images in Discussion replies | `-ImagePublishing` grants repository-wide Contents write. The agent stores assets on a dedicated branch. [Image publishing](discussion-images.md) |

Changing these permissions later requires a fresh instance. Codex account apps default to disabled and can be selected separately. [Connected apps](connected-apps.md)

## Other setups

- **Set up with Codex.** Ask Codex to use the `setup-repoagent` skill to prepare and preview your installation. [Agent-assisted setup](connected-apps.md#agent-assisted-setup)
- **Your own GitHub App.** In `$setup`, replace `BrokerOrigin` with your `AppId` and `KeyPath` (the path to the App's PEM private key). Own-App installation works without a host `gh` sign-in. [App permissions and key setup](github-app-auth.md#configure-the-app) · [Bash installer](container-setup.md#install-with-bash)
- **An existing controller enrollment.** Use the private enrollment file and the broker origin supplied with it. [Start with an issued enrollment](local-runtime.md)
- **Webhook delivery.** Guided shared-App setup requires `-Clone` for webhooks. Choose `-Mode fixed-url -PublicUrl YOUR_HTTPS_URL` or `-Mode quick-tunnel`. [Fixed URL](webhooks.md) · [Quick Tunnel](quick-tunnel.md)
- **Custom tools.** Build your own image when the agent needs additional tools. [Controller image options](image-composition.md)

## Resume or change an installation

Keep the instance's named Docker volumes and its private host state directory (by default `$HOME/.repoagent/instances/team` for this example). Together they hold the controller enrollment, configuration and conversation history.

- **Setup was interrupted.** Retry the same release, instance and state directory with `-SkipBuild -Apply`. In a new PowerShell session, set `REPOAGENT_IMAGE` from the same release metadata again. [Enrollment recovery](controller-enrollment.md#private-state-and-recovery)
- **Updating configuration.** Set `$env:REPOAGENT_INSTANCE` to your instance name and run `./repoagent.ps1 stop` before applying installer changes. For image upgrades and older approvals, use [image updates](local-runtime.md#update-an-immutable-image-or-restore-the-prior-image) or [issue and PR reauthorization](issue-pr-context.md).
- **Checkout recovery.** If status reports `admissionBlocked: true` after an interruption, follow the offline recovery steps before starting more work. [Managed checkout recovery](controller-operations.md#managed-checkout-startup-recovery)
