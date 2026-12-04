# RepoAgent

RepoAgent brings Codex into your team's GitHub Discussions. You run one controller per repository, and Codex replies as your installed GitHub App.

- **Pick up where a teammate left off.** Each Discussion has one persistent Codex session. Comments and replies across its threads share the same context.
- **Ask about a change.** Link an issue or pull request in your repository and ask Codex to summarize a proposal, explain review comments or suggest what to test.
- **Explore the code.** Enable a checkout so Codex can trace an implementation on your default branch and use your repository's instructions and skills.
- **Work on several topics at once.** Separate Discussions can run in parallel. Follow-ups queue while their Discussion is busy.

## Get started

Paste this prompt into Codex or ChatGPT desktop on the computer that will run RepoAgent.

<!-- x-release-please-start-version -->

```text
Help me set up RepoAgent for GitHub Discussions. Use the prebuilt Docker image
and the installer from the Source code ZIP for the same release as this skill.
https://raw.githubusercontent.com/repoagent/controller/controller-v2.3.1/.agents/skills/setup-repoagent/SKILL.md

If that release is still publishing, use the newest stable controller release
with controller-release.json and follow its copy of the skill.

Ask which repository to connect and what access I want to grant. Show me the
installer preview. After I approve, install RepoAgent, verify it's running,
and help me get my first reply from @repoagent. Walk me through any steps
that need my sign-in or local terminal.
```

<!-- x-release-please-end -->

To run the installer yourself, follow the [local installation guide](docs/local-installation.md). It uses polling by default, so your host needs no public URL.

### What you need for the guided installer

- A GitHub repository with Discussions enabled and a compatible GitHub App installed.
- A Codex sign-in, PowerShell 7.4 or later, and Docker running Linux amd64 containers.
- For the shared App, a GitHub CLI (`gh`) sign-in that can write repository Agent variables. The installation guide supplies the shared credential broker's URL.

If you run your own GitHub App, use your App ID and private key. [App setup](docs/github-app-auth.md#configure-the-app) · [Bash installer](docs/container-setup.md#install-with-bash)

## Use RepoAgent

1. **Mention `@repoagent`** in a Discussion post, comment or reply. New installs recognize this mention by default. Try it with an issue number from your repository.

   > @repoagent What should we test before closing issue #42?

2. **Watch for 👀.** The reaction means Codex accepted your message. Its answer appears in the Discussion.
3. **Follow up without another mention.** You or a teammate can ask “Which of those tests would catch the original bug?” Start a new Discussion for a separate task.

GitHub supports native pull request mentions for Copilot and partner agents such as Claude. With agent app registration still in early access, RepoAgent uses a real GitHub user account, `@repoagent`, as a short mention in Discussions. The shared App posts replies as `@repo-agent-connector[bot]`. [GitHub’s coding agents](https://docs.github.com/en/copilot/concepts/agent-capabilities/about-agents/about-third-party-coding-agents) · [Agent app registration](https://github.com/features/preview/agent-apps-for-github)

Keep the controller running to receive activity. Preserve its state and Codex storage across restarts so each Discussion can resume its session.

## Configure your controller

- Choose a model with a Discussion label. Enable repository settings for model defaults, concurrency limits and automatic starts in selected categories. [Repository settings and model labels](docs/repository-settings.md)
- Publish diagrams with repository-wide Contents write access, or enable selected Codex account apps (disabled by default). [Discussion images](docs/discussion-images.md) · [Connected apps](docs/connected-apps.md)
- Check queued work, enable a Discussion dashboard or troubleshoot a missing reply. [Controller operations](docs/controller-operations.md)
- Update an existing controller or enable issue and PR reading on an older installation. [Image updates and rollback](docs/local-runtime.md#update-an-immutable-image-or-restore-the-prior-image) · [Reauthorize issue and PR access](docs/issue-pr-context.md)
