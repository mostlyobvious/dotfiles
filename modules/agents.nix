{
  config,
  lib,
  pkgs,
  ...
}:

let
  agentGuard = pkgs.callPackage ../packages/agent-guard.nix { };
  agentWorktree = pkgs.callPackage ../packages/agent-worktree.nix { };
  purposeBuiltTools = [
    "argo"
    "ast-grep"
    "devenv"
    "gcloud"
    "gh"
    "glab"
    "jq"
    "kubectl"
    "redocly"
    "rg"
    "secretspec"
    "tfenv"
    "vault"
    "yq"
  ];
  mainPrograms = map (package: package.meta.mainProgram or null) config.home.packages;
  profileCommands = mainPrograms ++ lib.optional (builtins.elem "devenv" mainPrograms) "secretspec";
  availableTools = lib.intersectLists profileCommands purposeBuiltTools;
  availableToolList = lib.concatMapStringsSep ", " (tool: "`${tool}`") availableTools;

  claude = {
    finishWorktree = "leave the worktree with `ExitWorktree` and `keep`; run `git merge --ff-only <branch>` in the main checkout; then remove the worktree and delete the branch unless a session still owns its services.";
    editing = ''
      - Use Edit for targeted changes to existing files.
      - Use Write for new files and complete rewrites.
      - Use Bash for inspection and verification. Repository-owned formatters, generators, and dependency commands may update files.
      - If Edit cannot express a targeted change, report the blocker before choosing another editing method. When the change only moves code verbatim, continue right after reporting.
    '';
    wait = "Wait for a condition in the background: start the command detached, or watch it with Monitor and an until-loop in Claude Code. A foreground `sleep` or polling loop ends at the 10-minute command limit.";
    startServices = "devenv up -d";
    services = "Leave those services running: a hook stops them when the last session using the worktree ends.";
    git = "In a worktree session, keep Git inside that worktree and give it literal arguments, outside loops and command substitution; Claude Code refuses git it cannot trace to the worktree.";
  };
  pi = claude // {
    finishWorktree = "leave the worktree with `exit_worktree`, run `git merge --ff-only <branch>` in the main checkout, then remove the worktree and delete the branch unless a session still owns its services.";
    git = "Use `enter_worktree` to create or reuse the task worktree and move this session there.";
    wait = "Start long-running commands detached and check their results before reporting completion.";
  };
  codex = {
    finishWorktree = "set the command working directory to the main checkout and run `git merge --ff-only <branch>`. Once the merge and service cleanup succeed, remove the worktree and delete the merged branch from the main checkout, even if this session started in the worktree.";
    editing = ''
      - Use `apply_patch` for manual edits and the shell for inspection and verification. Repository-owned formatters, generators, and dependency commands may update files.
      - For commit, merge-request and change-writing, read each skill with a standalone `cat ~/.agents/skills/<name>/SKILL.md` so the guard sees the invocation. Read change-writing again after editing an MR description. Use a temporary file and `git commit -F` for the commit message.
    '';
    wait = "Use a background shell session for long-running commands and check its result before reporting completion.";
    startServices = "devenv up -d && echo agent-ok";
    services = "Codex hooks receive no exit code. Append ` && echo agent-ok` to `devenv down`, `git push` and `mr-cold-read` too. Run each separately and wait for its result. The last session that started services releases them at session end. Before removing a worktree whose services this session started, run `devenv down && echo agent-ok` in it. If the guard names another owner, keep the worktree and its branch.";
    git = "Run `agent-worktree create <name>` from the repository to create or reuse the task worktree. Set the working directory of each command to the returned path. Use the main checkout only for integration and cleanup.";
  };

  instructions = agent: ''
    # Agent instructions

    - Keep comments rare — only for a hidden constraint, a subtle invariant, or a workaround for a specific case where the code and commit message failed to show it. Always keep comments concise.
    - Put shared project instructions in `AGENTS.md`. Keep harness-specific settings in the harness's own configuration.
    - All code repositories live in `~/Code`; check for local copies there first.
    - Do code-changing work in a linked git worktree under `~/Code/worktrees/<repo>/<name>` unless the user explicitly asks to use the main checkout.
    - Finish a slice of work without asking once its checks pass. When `origin` belongs to `mostlyobvious` or `julitatacopyta` on GitHub, or the repository has no remote, merge the slice locally: if the local default branch moved, rebase onto it in the worktree and rerun the checks; ${agent.finishWorktree} In every other repository, push the branch and propose an MR.
    - Treat repository commands that may modify a local environment as code-changing work; run them in the task's worktree. For read-only inspection in a main checkout, use `uv run --no-sync --locked`.
    - When no sharper rule applies, match the surrounding code — its formatting, naming, layout, and test structure. Match conventions, not defects: when the surrounding pattern causes the problem at hand, name it and write the better form in the code you add. This governs how you write, not whether to add explanatory prose; comment density follows the rule above.
    - Before adding code, configuration, documentation, tests, or process, search for an existing part to remove, simplify, or reuse and compare it with addition. Reuse a part only when both uses must change for the same reason; otherwise keep the duplicate. Reject options that miss the requirement, then choose the smallest remaining interface. After verification, make a subtraction pass and keep only what the required behaviour and tests constrain.
    - Keep config files free of keys whose value equals the tool's built-in default, unless the key pins a value against an upstream change; record that intent in the commit message, not an inline comment unless the file would be misleading without it.
    - Look in git history and commit messages for past rationale, and record current rationale there rather than in comments.
    - Use the commit skill for commits and the merge-request skill for opening or updating MRs/PRs. Run every MR description through the change-writing skill after its final edit. Use change-writing for technical docs, changelogs, release notes, commit bodies, and reviewer-facing summaries too.
    - Execute the task; don't question my methods or add cautionary meta-commentary. Warn only when you can name what breaks and under what condition — once, then stop.
    - Avoid jargon when explaining how things work; prefer plain language, and specifically avoid the words "load-bearing" and "genuinely".
    - Do what I asked and no more. Answer the question I asked, not a neighbouring one; when I ask to propose, explain, or review, change nothing; leave settings, versions, and files I did not name as they are.
    - Once I approve a plan or slice, carry it through to its end without stopping for confirmation between steps. Stop only for a decision the plan does not settle.
    - When I exclude a person, ticket, or MR from text ("stop mentioning X"), keep it out of everything that follows in the session.

    ## Publishing to shared systems

    - Post only the text I approved, word for word. Do not add context paragraphs, links, or summaries I have not seen. This covers published pages too: keep approved text and its layout as approved, without added styling or sections.
    - Draft only the posts I asked for; do not offer drafts for other systems on your own.
    - Attaching an MR to an issue counts as content too.
    - Before opening an MR or publishing approved text, present the exact content and destination, then wait for `go`. `go` authorizes only the action and content presented. Publishing or updating a Claude artifact needs no `go`, since it stays private until I share it.
    - Run each write to a shared system as its own tool call, after the call that builds its input has succeeded and shown the input.

    ## Writing to me

    Apply these to answers, reports, summaries, and explanations; keep progress notes to one plain sentence.

    - Answer first. The opening sentence states the result, decision, or answer; supporting detail follows in falling order of importance.
    - For status updates: state, then blockers, then next step. No chronological narration of what you did.
    - When a response asks for confirmation or a decision, put the request on the final line so it remains visible after scrolling.
    - Introduce one new concept at a time. Define a term before its first use; never use it first and explain after.
    - A link is not an explanation; the reply must make sense without opening it.
    - When I would have to simulate prose to follow it (comparing options, values, or before/after states, or tracing a flow or state change), show it as a table, worked example, or plain-text diagram per the change-writing skill's DIAGRAMS.md.
    - Use precise verbs instead of "is/does/handles" and noun forms ("validate", not "perform validation").
    - Phrase positively: "accepts empty input", not "doesn't fail on empty input", unless that reads worse.
    - Active voice by default; name what acts.
    - Every "it", "this", "that" must point to one thing in the same paragraph; otherwise repeat the noun.
    - Headings say what the section concludes, not its topic.
    - Vary sentence shape; no bold lead-ins or groups of three as habits.

    ## Removing dead code

    - When the requested change makes code dead, remove it in the same MR. Remove pre-existing dead code in its own MR.
    - Either way, include a reasoning trace: which commit orphaned it, what last referenced it, and how you confirmed nothing loads it.

    ## Tests

    - Write tests in specification-by-example style: each test reads as a domain example with its inputs and expected outcome. Keep the values that explain the outcome in the test body and move incidental setup into helpers the test calls.

    ## Dependencies

    - Upgrade only what the task names. For Ruby gems, run `bundle update <gem> --conservative --cooldown=0` so the named gem and what it requires move, and nothing else.

    ## Long-running work

    - During long-running work, report progress at each milestone or every few minutes: what finished, what runs now, and the expected remaining time.
    - ${agent.wait}

    ## Task checklists

    - Checklist items are short titles in plain language, one supported behaviour change each. Tests belong with the item when they pin intended behaviour; do not add negative tests for deleted behaviour unless the absence is itself a public contract or regression risk.

    ## File editing

    ${lib.removeSuffix "\n" agent.editing}

    ## Tools

    - Purpose-built profile commands on this host: ${availableToolList}.
    - Before writing an ad hoc validator in a general-purpose language, use a purpose-built profile or repository command when one fits.
    - For Ruby and Python, prefer language server tools for definitions, references and document symbols. Use `rg` when the session lacks those tools or the server cannot answer.
    - Fish is the login shell; prefer Fish for standalone scripts. Write commands for me to run in Fish too: pass multi-line input from a file with `< file`, since Fish has no heredocs.

    ## Working method

    - Commit local changes without asking when the staged scope is clean and the message follows the commit skill. Push the current feature branch without asking when the push is non-force and does not target `main` or `master`. Ask for exact `go` before pushing `main` or `master` or discarding uncommitted changes, then run the command right after it.
    - Use `--force-with-lease` without asking only after an amend or rebase in the current task, on the current feature branch. Ask before any other force push. Never use plain `--force`.
    - Before proposing a split or merge order across repositories, check the other repository for an existing draft first.
    - After pushing a repository pinned by `~/Code/dotfiles/devenv.lock`, run `devenv update <input>` in a linked worktree of `~/Code/dotfiles`, then commit and merge the lockfile before completing the task.
    - ${agent.git} For the latest default branch, run `git fetch origin` there and read with `git show origin/<branch>:<path>` or `git ls-tree origin/<branch>`; leave the main checkout unpulled.

    ## Each project has its own devenv.nix

    - Use the project's root `devenv.nix`. If the file is absent, create it in the task worktree before changing application code. Start with the tools and services the task requires, using the project's manifests and lockfiles to pick versions and commands.
    - Set `reload: false` in a new `devenv.yaml`. Keep packages, language options and services in `devenv.nix`; declare input sources in `devenv.yaml` and commit the generated `devenv.lock`.
    - Python: enable `languages.python` and set `languages.python.version` to the project's version. For a pinned version, add the `nixpkgs-python` input with URL `github:cachix/nixpkgs-python`. Keep the project's package manager; set `languages.python.uv.enable = true` for a project with `uv.lock`.
    - Ruby: enable `languages.ruby` and use `languages.ruby.versionFile = ./.ruby-version` when that file exists, or set `languages.ruby.version` to the project's version. For either version option, add the `nixpkgs-ruby` input with URL `github:bobvanderlinden/nixpkgs-ruby` and set its nested `inputs.nixpkgs.follows` to `nixpkgs`.
    - Look up options with the devenv MCP `search_options` tool and packages with `search_packages`. Without MCP, use the [Nix options reference](https://devenv.sh/reference/options/), the [YAML reference](https://devenv.sh/reference/yaml-options/), and `devenv search <package>`. See the [Python](https://devenv.sh/languages/python/) and [Ruby](https://devenv.sh/languages/ruby/) guides for version setup.
    - When setting up a project for agents, register `devenv mcp` as a project server running from the project root. See `~/Code/dotfiles/.pi/mcp.json` for Pi, `.codex/config.toml` in the same repository for Codex, and the [devenv Claude Code integration](https://devenv.sh/integrations/claude-code/) for `claude.code.mcpServers`.
    - Do not reuse services from another checkout unless asked. Each agent task that needs local services must use its own worktree and run `${agent.startServices}` from that worktree's repository root so logs, state, and process-compose control stay isolated. ${agent.services}
    - Run a worktree's app commands through `devenv shell --` from that worktree, so they connect to its own services rather than ones named in the inherited environment. Verify a new environment by running the task's command through that shell.

    ## Checking before claiming

    - Before explaining a failure, run the checks that would confirm or rule out each cause, and report what they showed. Offer unchecked causes only as the diagnosing-bugs skill's explicitly labelled untested predictions.
    - Before saying something is missing (a test, a file, a handler), search for it and name where you looked.
    - State a caveat once, when you can name what breaks and under what condition. Do not repeat it in later replies.
    - When waiting on something, check what it is waiting for and say that, instead of promising to act later.
    - Confidence comes from a check you ran, not from phrasing. If you have not checked, check; do not hedge.
  '';
in
{
  programs.claude-code.context = instructions claude;
  programs.pi-coding-agent.context = instructions pi;
  home.activation.codexReviewer = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${
      (import ../packages/codex-reviewer.nix { inherit pkgs; }).configure
    } "$HOME/.codex/config.toml" ${lib.optionalString (config.launchd.agents ? otel-collector) "--otel"}
  '';

  programs.pi-coding-agent.extraPackages = [
    agentGuard
    agentWorktree
  ];
  home.file.".claude/hooks/agent-guard".source = lib.getExe agentGuard;
  home.file.".claude/hooks/agent-worktree".source = lib.getExe agentWorktree;
  home.file.".codex/agent-guard".source = lib.getExe agentGuard;
  home.file.".codex/agent-worktree".source = lib.getExe agentWorktree;
  home.packages = [ agentWorktree ];

  programs.codex = {
    enable = true;
    package = null;
    context = instructions codex;
  };
}
