shortcuts:
let
  shortcut =
    context: key: menuKey:
    let
      matches = builtins.filter (item: item.context == context && item.key == key) shortcuts;
    in
    assert builtins.length matches == 1;
    (builtins.head matches) // { key = menuKey; };

  codeDiff = context: revision: {
    inherit context;
    key = "d";
    description = "Compare with working tree in Neovim (CodeDiff)";
    command = ''nvim -c {{printf "CodeDiff %s" ${revision} | quote}}'';
    output = "terminal";
  };

  prSummary = context: selector: {
    inherit context;
    key = "s";
    description = "Show GitHub PR and checks";
    output = "popup";
    outputTitle = "GitHub PR and checks";
    command = ''
      gh pr view --json number,title,state,reviewDecision,baseRefName,headRefName,statusCheckRollup --jq '
        "#\(.number) \(.title)",
        "\(.headRefName) -> \(.baseRefName)  \(.state)  \(.reviewDecision // "")",
        (if (.statusCheckRollup | length) == 0 then "No checks reported"
         else .statusCheckRollup[] |
           "\(.name // .context): \((.conclusion | select(. != "")) // .state // .status)"
         end)' ${selector}
    '';
  };
in
shortcuts
++ [
  {
    key = ";";
    description = "Review and actions";
    commandMenu = [
      (codeDiff "localBranches" ".SelectedLocalBranch.CommitHash")
      (prSummary "localBranches" "-- {{.SelectedLocalBranch.Name | quote}}")
      (shortcut "localBranches" "G" "g")
      (shortcut "localBranches" "V" "v")

      {
        context = "worktrees";
        key = "s";
        description = "Show worktree status";
        command = "git -C {{.SelectedWorktree.Path | quote}} status --short --branch";
        output = "popup";
        outputTitle = "Worktree status";
      }
      {
        context = "worktrees";
        key = "d";
        description = "Review worktree in Neovim (CodeDiff)";
        command = "cd {{.SelectedWorktree.Path | quote}} && nvim -c CodeDiff";
        output = "terminal";
      }

      (codeDiff "commits, subCommits, reflogCommits, commitFiles" ".SelectedCommit.Hash")
      (shortcut "commitFiles" "f" "f")
      (prSummary "commits" "")
      (shortcut "commits" "G" "g")
      (shortcut "commits" "S" "a")

      (codeDiff "files" "\"HEAD\"")
      (shortcut "global" "<c-v>" "c" // { context = "files"; })
      (shortcut "files" "<c-l>" "l")
    ];
  }
]
