let
  onCleanBranch = action: /* Bash */ ''
    !f() {
        if [ "$#" -gt 1 ]; then
            echo 'Expected at most one branch name.' >&2
            return 1
        fi
        current=$(git branch --show-current) || return 1
        branch=$(git check-ref-format --branch "''${1-$current}") || return 1
        check_worktree() {
            if [ "$(git branch --show-current)" != "$current" ] ||
                    ! git diff --quiet -- || ! git diff --cached --quiet --; then
                echo 'Check your branch and commit or stash your changes first.' >&2
                return 1
            fi
        }
        confirm_and_fetch() {
            printf '%s [y/N]: ' "$1"
            IFS= read -r response || return 1
            case "$response" in
                y|Y|yes|YES) git fetch origin "$2" && check_worktree;;
                *) echo 'Cancelled.'; return 1;;
            esac
        }
        check_worktree || return 1
        ${action}
    }; f'';

  refreshBranch = tracking: /* Bash */ ''
    confirm_and_fetch "Replace local commits on $branch with origin/$branch and switch to it?" \
        "+refs/heads/$branch:refs/remotes/origin/$branch" &&
    git -c branch.autoSetupMerge=${tracking} switch --no-overwrite-ignore -C "$branch" "refs/remotes/origin/$branch"
  '';

  rebaseOnto =
    base:
    onCleanBranch /* Bash */ ''
      base=${base} || return 1
      confirm_and_fetch "Rebase $branch onto $base?" "refs/heads/$base" &&
      git switch --no-overwrite-ignore -- "$base" &&
      git merge --no-overwrite-ignore --ff-only FETCH_HEAD &&
      git switch --no-overwrite-ignore -- "$branch" || return
      # Rebase can overwrite ignored files tracked only in intermediate commits.
      collisions=$(
          set -o pipefail
          git log --format= --name-only --no-renames -z "refs/heads/$base..HEAD" -- |
          while IFS= read -r -d "" file; do
              # A file or directory symlink can block any ancestor.
              parent=$file
              while [ "$parent" != "''${parent%/*}" ]; do
                  parent=''${parent%/*}
                  if [ -L "$parent" ] || [ ! -d "$parent" ]; then
                      file=$parent
                  fi
              done
              printf '%s\0' "$file"
          done |
              xargs -0 -r git --literal-pathspecs ls-files --others --directory --
      ) || return 1
      if [ -n "$collisions" ]; then
          printf 'Move untracked files before rebasing:\n%s\n' "$collisions" >&2
          return 1
      fi
      git rebase --no-autostash "refs/heads/$base"
    '';
in
{
  aliases = {
    a = "add";
    ap = "add -p";
    ### Commit, checkout, and push
    c = "commit --verbose";
    co = "checkout";
    p = "push";
    ### Status
    s = "status -sb";
    ### Stash and list stashes
    st = "stash";
    stl = "stash list";
    ### Diff, diff stat, diff cached
    d = "diff";
    ds = "diff --stat";
    dc = "diff --cached";
    ### Add remote origin
    rao = "remote add origin";
    ### Print remote default branch, falling back to main
    default-branch = /* Bash */ ''
      !f() {
          local ref;
          if ref=$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null); then
              printf '%s\n' "''${ref#origin/}";
          else
              printf '%s\n' main;
          fi;
      }; f'';

    ## Git Flow Operations
    ### Commit all, commit all with message, add and commit all, amend commit
    ca = "commit -a --verbose";
    cam = "commit -a -m";
    ac = "!git add . && git commit -am";
    m = "commit --amend --verbose";
    ### Checkout, create and checkout new branch, checkout default branch, checkout develop
    cob = "checkout -b";
    com = "!git checkout $(git default-branch)";
    cod = "checkout develop";
    ### Sync and cleanup with remote
    up = "!git pull --rebase --prune $@ && git submodule update --init --recursive";
    ### Pushes current branch
    done = "!git push origin HEAD";
    ### Creates a savepoint commit
    save = "!git add -A && git commit -m 'SAVEPOINT'";
    ### Creates a wip commit
    wip = "!git add -u && git commit -m  \"WIP\"";
    ### Go back a single commit
    undo = "reset HEAD~1 --mixed";
    ### Reset working directory discarding/removing all files
    res = /* Bash */ ''
      !f() {
          printf 'Discard all tracked changes with git reset --hard? [y/N]: ';
          IFS= read -r response;
          case "$response" in
              y|Y|yes|YES) git reset --hard;;
              *) echo 'Not resetting.'; return 1;;
          esac;
      }; f'';
    ### Pushes current branch
    mr = "push -u origin HEAD";
    ### Create a silent savepoint commit and reset back a commit
    wipe = /* Bash */ ''
      !f() {
          printf 'Create WIPE savepoint, then reset hard? [y/N]: ';
          IFS= read -r response;
          case "$response" in
              y|Y|yes|YES) git add -A && git commit -qm 'WIPE SAVEPOINT' && git reset HEAD~1 --hard;;
              *) echo 'Not wiping.'; return 1;;
          esac;
      }; f'';
    ### Add all, commit, and push in one
    rdone = "!f() { git ac \"$1\"; git done; };f";
    ### Branch Delete:
    #>This checks out your local default branch and deletes all local branches that have already been merged there
    brd = /* Bash */ ''
      !f() {
          local base=$(git default-branch);
          git checkout "$base" && git branch --merged | grep -v '\*' | xargs -n 1 git branch -d;
      }; f'';
    ### Branch Delete Here:
    #> Deletes all local branches that have already been merged to the branch that you're currently on
    brdhere = "!sh -c \"git branch --merged | grep -v '\\*' | xargs -n 1 git branch -d\"";
    ### Local branch and worktree cleanup:
    #> git gone [--dry-run] [base] previews worktree removal and merged branch deletion using existing local refs. Tracked changes prevent worktree removal. Unmerged branches are kept, and detached-only commits are saved on gone/detached/<commit> branches before removal, except disposable nixpkgs-review cache checkouts. Untracked and ignored files in removed worktrees are discarded. The base defaults to upstream/HEAD, origin/HEAD, or the primary checkout's branch; squash/rebase landings need separate verification.
    gone = "!bash ${./gone.sh}";
    ### Push everything to remote
    pushitgood = "push -u origin --all";
    ### Push current to remote
    po = "!echo 'Ah push it' && git push origin && echo 'PUSH IT REAL GOOD'";
    ### Merge Test
    mergetest = "merge-tree --write-tree -- HEAD";
    ### Rebase interactive against default branch and dev
    ria = "!git rebase -i $(git merge-base HEAD $(git default-branch))";
    rid = "!git rebase -i $(git merge-base HEAD develop)";

    ## History / Listing

    ### One-line log
    l = "!git log --pretty=format:\"%C(yellow)%h\\ %ad%Cred%d\\ %Creset%s%Cblue\\ [%cn]\" --decorate --date=short";
    ### Pretty formatted git log
    lg = "!git log --pretty=format:\"%C(magenta)%h%Creset -%C(red)%d%Creset %s %C(dim green)(%cr) [%an]\" --abbrev-commit -30";
    ### List aliases
    la = "!git config -l | grep alias | cut -c 7-";
    ### List branches sorted by last modified
    lb = "!git for-each-ref --sort='-authordate' --format='%(authordate)%09%(objectname:short)%09%(refname)' refs/heads | sed -e 's-refs/heads/--'";
    ### List branches and their tracked remotes
    lbr = "branch -vv";
    ### Display current branch
    b = "rev-parse --abbrev-ref HEAD";
    ### Aside from providing one-line logs, it also shows the branching in/out
    hist = "!git log --pretty=format:'%h %ad | %s%d [%an]' --graph --date=short";

    # Random
    ### Random dad joke if typo on git add
    dad = "!curl https://icanhazdadjoke.com/ && echo";

    # Check repository integrity without pruning recovery data.
    fix = "fsck --full";

    ### Forced refresh of the current branch only
    pullf = onCleanBranch ''
      if [ "$branch" != "$current" ]; then
          echo 'Check out the requested branch before running pullf.' >&2
          return 1
      fi
      ${refreshBranch "false"}
    '';

    ### Pull only the current branch and dont update refs of all remotes
    pullhead = /* Bash */ ''
      !f() {
          local b=''${1:-$(git rev-parse --abbrev-ref HEAD)};
          git pull origin $b;
      }; f'';

    ### Forced refresh and switch to the requested branch
    smash = onCleanBranch (refreshBranch "true");

    ### Rebase onto the updated default branch or develop
    rbm = rebaseOnto "$(git default-branch)";
    rbd = rebaseOnto "develop";

    # Sort branch by date
    # Usage: git bd [-a] [-<line_limit>]
    #     -a             include remote branches and tags
    #     -<line_limit>  number of lines to tail
    # Example: git bd
    # Example: git bd -3
    # Example: git bd -a
    # Example: git bd -a -20
    # Example: git bd -a20
    bd = /* Bash */ ''
      !f() {
          case $1 in
              -a) refs='--'; shift;;
              -a*) refs='--'; one=''${1/-a/-}; shift; set -- $one $@;;
              *) refs='refs/heads/';;
          esac;
          git for-each-ref --color --count=1 1>/dev/null 2>&1 && color_flag=yes;
          format='--format=%(refname) %00%(committerdate:format:%s)%(taggerdate:format:%s) %(color:red)%(committerdate:relative)%(taggerdate:relative)%(color:reset)%09%00%(color:yellow)%(refname:short)%(color:reset) %00%(subject)%00 %(color:reset)%(color:dim cyan)<%(color:reset)%(color:cyan)%(authorname)%(taggername)%(color:reset)%(color:dim cyan)>%(color:reset)';
          {
              {
                  [ "$color_flag" = yes ] && git for-each-ref --color $format $refs || git -c color.ui=always for-each-ref $format $refs;
              } |
                  grep -v '^refs/stash/';
              [ "$refs" = '--' ] && git show-ref -q --verify refs/stash && git log --color --walk-reflogs --format='%gd %x00%ct %C(red)%cr%C(reset)%x09%x00%C(yellow)%gd%C(reset) %x00%s%x00 %C(reset)%C(dim cyan)<%C(reset)%C(cyan)%an%C(reset)%C(dim cyan)>%C(reset)' refs/stash;
          } |
              awk '{sub(/^refs\/tags\/[^x00]*x00([^x00]*)x00([^x00]*)/, "\\1(tag) \\2"); sub(/^[^x00]*x00([^x00]*)x00/, "\\1"); sub(/x00([^x00]{0,50})([^x00]*)x00/, "\\1\\033[1;30m\\2\\033[0m"); print}' |
              sort -n -k1,1 |
              cut -d' ' -f2- |
              tail ''${@:--n+0};
      }; f'';

    fetch-pr = /* Bash */ ''
      !f() {
          git remote get-url "$1" >/dev/null 2>&1 || { printf >&2 'Usage: git fetch-pr <remote> [<pr-number>]\n'; exit 1; };
          pr=$2;
          [ -z "$pr" ] && pr='*';
          git fetch "$1" "+refs/pull/$pr/head:refs/remotes/$1/pr/$pr";
      }; f'';

    stash-staged = "!f() { ${builtins.readFile ./stash-selected.sh} }; f staged";
    stash-unstaged = "!f() { ${builtins.readFile ./stash-selected.sh} }; f unstaged";
  };
}
