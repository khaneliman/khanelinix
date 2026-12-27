# Custom commands for lazygit
# See: https://github.com/jesseduffield/lazygit/wiki/Custom-Commands-Compendium
let
  withReviewMenu = import ./with-review-menu.nix;
in
withReviewMenu [
  # Hook bypass commands (override defaults to add --no-verify)
  {
    key = "C";
    context = "files";
    command = "git commit --no-verify";
    description = "Commit with editor (skip hooks)";
    output = "terminal";
  }
  {
    key = "A";
    context = "files";
    command = "git commit --amend --no-verify";
    description = "Amend with editor (skip hooks)";
    output = "terminal";
  }
  {
    key = "S";
    context = "commits";
    command = /* Bash */ ''
      set -eu

      if ! git rev-parse --verify HEAD >/dev/null 2>&1; then
        echo "No commits found on this branch."
        exit 1
      fi

      maxScanCommits=100

      workDir="''${TMPDIR:-/tmp}/lazygit-autosquash-$$"
      rm -rf "$workDir"
      mkdir -p "$workDir"
      trap 'rm -rf "$workDir"' EXIT HUP INT TERM

      historyFile="$workDir/history"
      latestFile="$workDir/latest"
      orderFile="$workDir/order"
      usedFile="$workDir/used"
      tab="$(printf '\t')"

      : > "$latestFile"
      : > "$orderFile"
      : > "$usedFile"

      git --no-pager log --reverse -n "$maxScanCommits" --format='%H%x09%s' HEAD > "$historyFile"

      fixupCount=0
      resolvedCount=0

      while IFS= read -r line; do
        sha="''${line%%"$tab"*}"
        subject="''${line#*"$tab"}"

        case "$subject" in
          "fixup! "*)
            fixupCount=$((fixupCount + 1))
            targetSubject="''${subject#fixup! }"
            ;;
          "squash! "*)
            fixupCount=$((fixupCount + 1))
            targetSubject="''${subject#squash! }"
            ;;
          *)
            printf '%s\t%s\n' "$sha" "$subject" >> "$latestFile"
            printf '%s\n' "$sha" >> "$orderFile"
            continue
            ;;
        esac

        targetSha=""
        while IFS= read -r entry; do
          entrySha="''${entry%%"$tab"*}"
          entrySubject="''${entry#*"$tab"}"

          if [ "$entrySubject" = "$targetSubject" ]; then
            targetSha="$entrySha"
          fi
        done < "$latestFile"

        if [ -n "$targetSha" ]; then
          resolvedCount=$((resolvedCount + 1))
          printf '%s\n' "$targetSha" >> "$usedFile"
        fi
      done < "$historyFile"

      if [ "$fixupCount" -eq 0 ]; then
        echo "No fixup!/squash! commits found in the last $maxScanCommits commits."
        exit 1
      fi

      if [ "$resolvedCount" -eq 0 ]; then
        echo "Found fixup!/squash! commits in the last $maxScanCommits commits, but none target commits in that window."
        exit 1
      fi

      oldestTargetSha=""
      while IFS= read -r candidateSha; do
        targetUsed=0

        while IFS= read -r usedSha; do
          if [ "$usedSha" = "$candidateSha" ]; then
            targetUsed=1
            break
          fi
        done < "$usedFile"

        if [ "$targetUsed" -eq 1 ]; then
          oldestTargetSha="$candidateSha"
          break
        fi
      done < "$orderFile"

      if [ -z "$oldestTargetSha" ]; then
        echo "Unable to determine the oldest fixup target commit."
        exit 1
      fi

      if git rev-parse --verify "$oldestTargetSha^" >/dev/null 2>&1; then
        GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash --no-verify "$oldestTargetSha^"
      else
        GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash --no-verify --root
      fi
    '';
    description = "Autosquash recent fixup/squash commits (last 100 commits)";
    loadingText = "Autosquashing fixup commits...";
    output = "log";
    prompts = [
      {
        type = "confirm";
        key = "ConfirmAutosquash";
        title = "Rewrite commit history?";
        body = "This searches the last 100 commits, rebases from the oldest fixup target it finds, and rewrites commit hashes.";
      }
    ];
  }
  {
    key = "<c-a>";
    context = "files";
    command = "git commit --amend --no-edit --no-verify";
    description = "Amend last commit without editing (skip hooks)";
  }
  {
    key = "<c-l>";
    context = "files";
    command = /* Bash */ ''
      set -eu

      lockFile="$(git rev-parse --git-path index.lock)"

      if [ ! -e "$lockFile" ]; then
        echo "No index.lock file found for this repo."
        exit 1
      fi

      rm -f "$lockFile"
      echo "Removed $lockFile"
    '';
    description = "Remove current repo index.lock";
    loadingText = "Removing index.lock...";
    output = "log";
    prompts = [
      {
        type = "confirm";
        key = "ConfirmRemoveIndexLock";
        title = "Remove index.lock?";
        body = "This deletes the current repo's Git index lock file. Only continue if no other Git process is using it.";
      }
    ];
  }

  # GitHub integration
  {
    key = "G";
    context = "localBranches";
    command = "gh pr view -w -- {{.SelectedLocalBranch.Name | quote}}";
    description = "Open GitHub PR in browser";
  }
  {
    key = "G";
    context = "commits";
    command = "gh pr view -w";
    description = "Open GitHub PR in browser";
  }
  {
    key = "V";
    context = "localBranches";
    loadingText = "Checking out GitHub Pull Request...";
    command = "gh pr checkout -- {{.Form.PullRequestNumber | quote}}";
    description = "Checkout GitHub PR";
    prompts = [
      {
        type = "menuFromCommand";
        title = "Which PR do you want to check out?";
        key = "PullRequestNumber";
        command = ''
          gh pr list --json number,title,headRefName --jq '.[] | "#\(.number): \(.title) - \(.headRefName)"'
        '';
        filter = "#(?P<number>[0-9]+): (?P<title>.+) - (?P<ref_name>[^ ]+).*";
        valueFormat = "{{.number}}";
        labelFormat = "{{\"#\" | black | bold}}{{.number | white | bold}} {{.title | yellow | bold}}{{\" [\" | black | bold}}{{.ref_name | green}}{{\"]\" | black | bold}}";
      }
    ];
  }

  # Branch cleanup
  {
    key = "<c-g>";
    context = "localBranches";
    command = "git fetch -p && for branch in $(git for-each-ref --format '%(refname) %(upstream:track)' refs/heads | awk '$2 == \"[gone]\" {sub(\"refs/heads/\", \"\", $1); print $1}'); do git branch -D $branch; done";
    description = "Prune local branches no longer on remote (gone)";
    loadingText = "Pruning gone branches...";
  }
  {
    key = "p";
    context = "remotes";
    command = "git remote prune {{.SelectedRemote.Name}}";
    description = "Prune deleted remote branches";
    loadingText = "Pruning...";
  }

  # Push commands
  {
    key = "<c-o>";
    context = "global";
    description = "Push to a specific remote repository";
    loadingText = "Pushing...";
    command = "git {{index .PromptResponses 1}} {{index .PromptResponses 0}}";
    prompts = [
      {
        type = "menuFromCommand";
        title = "Which remote repository to push to?";
        command = "bash -c \"git remote --verbose | grep '/.* (push)'\"";
        filter = "(?P<remote>.*)\\s+(?P<url>.*) \\(push\\)";
        valueFormat = "{{ .remote }}";
        labelFormat = "{{ .remote | bold | cyan }} {{ .url }}";
      }
      {
        type = "menu";
        title = "How to push?";
        options = [
          { value = "push"; }
          { value = "push --force-with-lease"; }
          { value = "push --force"; }
        ];
      }
    ];
  }
  {
    key = "<c-p>";
    context = "commits";
    command = "git push {{.SelectedRemote.Name}} {{.SelectedLocalCommit.Sha}}:{{.SelectedLocalBranch.Name}}";
    description = "Push specific commit (and preceding)";
    loadingText = "Pushing commit...";
    output = "log";
  }

  # Difftool
  {
    key = "f";
    context = "commitFiles";
    command = "git difftool -y {{.SelectedCommit.Hash | quote}} -- {{.SelectedCommitFile.Name | quote}}";
    description = "Compare (difftool) with local copy";
  }

  # Conventional commits
  {
    key = "<c-v>";
    context = "global";
    description = "Create conventional commit";
    loadingText = "Creating conventional commit...";
    command = "git commit --message {{ $scope := \"\" }}{{ if .Form.Scope }}{{ $scope = printf \"(%s)\" .Form.Scope }}{{ end }}{{ printf \"%s%s%s: %s\" .Form.Type $scope .Form.Breaking .Form.Message | quote }}{{ if .Form.Body }} --message {{ .Form.Body | quote }}{{ end }}";

    prompts = [
      {
        type = "menu";
        key = "Type";
        title = "Type of change";
        options = [
          {
            name = "feat";
            description = "A new feature";
            value = "feat";
          }
          {
            name = "fix";
            description = "A bug fix";
            value = "fix";
          }
          {
            name = "docs";
            description = "Documentation only changes";
            value = "docs";
          }
          {
            name = "style";
            description = "Changes that do not affect the meaning of the code";
            value = "style";
          }
          {
            name = "refactor";
            description = "A code change that neither fixes a bug nor adds a feature";
            value = "refactor";
          }
          {
            name = "perf";
            description = "A code change that improves performance";
            value = "perf";
          }
          {
            name = "test";
            description = "Adding missing tests or correcting existing tests";
            value = "test";
          }
          {
            name = "build";
            description = "Changes that affect the build system or external dependencies";
            value = "build";
          }
          {
            name = "ci";
            description = "Changes to CI configuration files and scripts";
            value = "ci";
          }
          {
            name = "chore";
            description = "Other changes that don't modify src or test files";
            value = "chore";
          }
          {
            name = "revert";
            description = "Reverts a previous commit";
            value = "revert";
          }
        ];
      }
      {
        type = "input";
        title = "Scope (optional)";
        key = "Scope";
        initialValue = "";
      }
      {
        type = "menu";
        key = "Breaking";
        title = "Breaking change?";
        options = [
          {
            name = "no";
          }
          {
            name = "yes";
            value = "!";
          }
        ];
      }
      {
        type = "input";
        title = "Commit subject";
        key = "Message";
        initialValue = "";
      }
      {
        type = "input";
        title = "Commit body (optional)";
        key = "Body";
        initialValue = "";
      }
      {
        type = "confirm";
        key = "Confirm";
        title = "Commit";
        body = "Are you sure you want to commit?";
      }
    ];
  }
]
