{
  gatewayAvailable ? false,
  # Installing explicit model routes does not opt semantic roles into the gateway.
  gatewayRolesEnabled ? false,
  lib,
  pkgs ? null,
  pluginSource ? null,
  ...
}:

let
  modelRouting = import ./model-routing.nix {
    inherit lib;
    gatewayEnabled = gatewayRolesEnabled;
  };
  aiAgents = import ./agents.nix {
    inherit gatewayAvailable lib modelRouting;
  };
  codexManagedRequirements = import ./codex-managed-requirements.nix;
  permissions = import ./permissions.nix;

  base = ./base.md;
  claudeContextOverride = builtins.readFile base;
  codexContext = ./codex.md;
  codexContextOverride = lib.concatStringsSep "\n\n" [
    (builtins.readFile base)
    (builtins.readFile codexContext)
  ];
  skillsDir = ./skills;
  frontendDesignPlugin = "frontend-design@claude-plugins-official";
  programOrchestrationDir = ./program-orchestration;
  programOrchestration = {
    canonicalSkill = skillsDir + "/program-orchestration";

    codex.requirements = import (programOrchestrationDir + "/codex/requirements.nix");
  };
  planningWithFilesDir = ./planning-with-files;
  planningWithFilesCommandsDir = planningWithFilesDir + "/commands";
  planningWithFilesCommandNames = [
    "plan"
    "plan-attest"
    "plan-goal"
    "plan-loop"
    "pwf"
    "status"
  ];
  planningWithFilesCommands = builtins.listToAttrs (
    map (name: {
      inherit name;
      value = planningWithFilesCommandsDir + "/${name}.md";
    }) planningWithFilesCommandNames
  );
  planningWithFiles = {
    commands = planningWithFilesCommands;
    canonicalSkill = skillsDir + "/planning-with-files";
    codex = {
      hooks = planningWithFilesDir + "/codex/hooks";
      requirements = import (planningWithFilesDir + "/codex/requirements.nix");
    };
    piCodingAgent.package =
      let
        nativePackage = planningWithFilesDir + "/pi/skills/planning-with-files";
        inherit (planningWithFiles) canonicalSkill;
        skill = pkgs.writeText "pi-planning-with-files.md" (
          lib.replaceStrings [ "name: planning-with-files\n" ] [ "name: pi-planning-with-files\n" ] (
            builtins.readFile (canonicalSkill + "/SKILL.md")
          )
          + "\n"
          + builtins.readFile (planningWithFilesDir + "/pi/addendum.md")
        );
        manifest = builtins.fromJSON (builtins.readFile (nativePackage + "/package.json"));
        packageJson = pkgs.writeText "pi-planning-package.json" (
          builtins.toJSON (
            manifest
            // {
              files = [ "shared/" ] ++ builtins.filter (path: path != "SKILL.md") manifest.files;
              pi = manifest.pi // {
                skills = [ "shared/SKILL.md" ];
              };
            }
          )
        );
      in
      if pkgs == null then
        throw "Pi planning package requires pkgs"
      else
        pkgs.runCommand "pi-planning-with-files" { } ''
          cp -R ${nativePackage} $out
          chmod u+w $out
          cp -R ${canonicalSkill} $out/shared
          chmod u+w $out/shared
          rm $out/SKILL.md
          cp --remove-destination ${skill} $out/shared/SKILL.md
          cp --remove-destination ${packageJson} $out/package.json
        '';
  };

  okfMemoryDir = ./okf-memory;
  okfMemory = {
    canonicalSkill = skillsDir + "/okf-memory";
    hook = okfMemoryDir + "/hooks/okf_memory_hook.py";

    codex = {
      requirements = import (okfMemoryDir + "/codex/requirements.nix");
    };
  };

  technicalWriting = {
    canonicalSkill = skillsDir + "/technical-writing";
    guard = skillsDir + "/technical-writing/scripts/style_guard.py";

    codex.requirements.Stop = [
      {
        hooks = [
          {
            type = "command";
            command = "python3 /etc/codex/hooks/technical-writing/style_guard.py hook codex";
            timeout = 5;
          }
        ];
      }
    ];
  };

  skillRoutingDir = ./skill-routing;
  skillRouting = {
    hook = skillRoutingDir + "/hooks/skill_routing_hook.py";
  };

  workerLanes = {
    hook = ./worker-lanes/hooks/worker_lanes_hook.py;
    codex.requirements = import ./worker-lanes/codex/requirements.nix;
  };

  # Antigravity loads plugin.json and hooks.json from each plugin directory;
  # hooks.json maps the plugin name to its event handlers.
  mkAntigravityPlugin =
    name: events:
    if pkgs == null then
      null
    else
      let
        pluginJson = pkgs.writeText "antigravity-${name}-plugin.json" (builtins.toJSON { inherit name; });
        hooksJson = pkgs.writeText "antigravity-${name}-hooks.json" (builtins.toJSON { ${name} = events; });
      in
      pkgs.runCommand "antigravity-${name}-plugin" { } ''
        mkdir -p $out
        cp ${pluginJson} $out/plugin.json
        cp ${hooksJson} $out/hooks.json
      '';

  antigravityHook = command: {
    type = "command";
    inherit command;
    timeout = 5;
  };

  antigravityOkfMemoryPlugin =
    let
      hook =
        event: antigravityHook "${lib.getExe pkgs.python3} -P ${okfMemory.hook} antigravity ${event}";
    in
    mkAntigravityPlugin "okf-memory" {
      PreInvocation = [ (hook "pre-invocation") ];
      Stop = [ (hook "stop") ];
    };

  antigravityWorkerLanesPlugin =
    let
      hook =
        event: antigravityHook "${lib.getExe pkgs.python3} -P ${workerLanes.hook} antigravity ${event}";
    in
    mkAntigravityPlugin "worker-lanes" {
      PostToolUse = [
        {
          matcher = "invoke_subagent";
          hooks = [ (hook "post-tool") ];
        }
      ];
      PreInvocation = [ (hook "pre-invocation") ];
      Stop = [ (hook "stop") ];
    };

  antigravityTechnicalWritingPlugin = mkAntigravityPlugin "technical-writing" {
    Stop = [
      (antigravityHook "${lib.getExe pkgs.python3} -P ${technicalWriting.guard} hook antigravity")
    ];
  };

  codexHooks =
    lib.zipAttrsWith
      (name: values: if name == "managed_dir" then lib.last values else lib.concatLists values)
      [
        codexManagedRequirements.hooks
        okfMemory.codex.requirements
        planningWithFiles.codex.requirements
        programOrchestration.codex.requirements
        technicalWriting.codex.requirements
        workerLanes.codex.requirements
      ];
  codexManagedRequirementsWithHooks = codexManagedRequirements // {
    hooks = codexHooks;
  };

  codexHooksDir =
    if pkgs == null then
      null
    else
      pkgs.runCommand "codex-hooks" { } ''
        mkdir -p $out
        cp ${okfMemory.hook} $out/okf_memory_hook.py
        mkdir -p $out/planning-with-files
        cp ${planningWithFiles.codex.hooks}/*.py $out/planning-with-files/
        cp ${planningWithFiles.codex.hooks}/*.sh $out/planning-with-files/
        mkdir -p $out/program-orchestration
        cp ${programOrchestration.canonicalSkill}/scripts/program_context.py $out/program-orchestration/
        cp ${programOrchestration.canonicalSkill}/scripts/program_state.py $out/program-orchestration/
        mkdir -p $out/technical-writing
        cp ${technicalWriting.guard} $out/technical-writing/style_guard.py
        mkdir -p $out/worker-lanes
        cp ${workerLanes.hook} $out/worker-lanes/worker_lanes_hook.py
      '';

  isSkillDirectory =
    name: type: type == "directory" && builtins.pathExists (skillsDir + "/${name}/SKILL.md");
  allSkills = lib.filterAttrs isSkillDirectory (builtins.readDir skillsDir);
  skills = lib.mapAttrs (name: _: skillsDir + "/${name}") allSkills;

  inherit (aiAgents) agents;

  systemSkillNames = {
    claudeCode = [
      "skill-creator"
    ];

    codex = [
      "imagegen"
      "openai-docs"
      "plugin-creator"
      "skill-creator"
      "skill-installer"
    ];
  };

  harnessSkillPolicy = {
    codex = {
      excludeLocal = [
        "mcp-builder"
        "security-toolkit"
      ];
      preferSystem = [
        "imagegen"
        "openai-docs"
        "skill-creator"
      ];
      disableSystem = [
        "plugin-creator"
        "skill-installer"
      ];
      disablePluginSkills = map (name: "mattpocock-skills:${name}") [
        "code-review"
        "diagnosing-bugs"
        "implement"
        "research"
        "resolving-merge-conflicts"
        "tdd"
        "to-spec"
        "to-tickets"
        "triage"
        "writing-for-agents"
      ];
    };

    claudeCode = {
      excludeLocal = [
        "mcp-builder"
        "security-toolkit"
      ];
      preferSystem = [
        "skill-creator"
      ];
    };

    opencode = {
      disablePluginSkills = [
        "frontend-ui-ux"
        "git-master"
        "playwright"
        "playwright-cli"
      ];
    };

    piCodingAgent.excludeLocal = [
      "planning-with-files"
    ];

  };

  validateSkillPolicy =
    harnessName: policy:
    let
      unknownLocalSkills = builtins.filter (name: !(builtins.hasAttr name allSkills)) (
        policy.excludeLocal or [ ]
      );
      knownSystemSkills = systemSkillNames.${harnessName} or [ ];
      unknownSystemSkills = builtins.filter (name: !(lib.elem name knownSystemSkills)) (
        (policy.preferSystem or [ ]) ++ (policy.disableSystem or [ ])
      );
    in
    if unknownLocalSkills != [ ] then
      throw "Unknown local skills in ${harnessName} policy: ${lib.concatStringsSep ", " unknownLocalSkills}"
    else if unknownSystemSkills != [ ] then
      throw "Unknown system skills in ${harnessName} policy: ${lib.concatStringsSep ", " unknownSystemSkills}"
    else
      policy;

  checkedHarnessSkillPolicy = lib.mapAttrs validateSkillPolicy harnessSkillPolicy;

  skillPolicyFor = harnessName: checkedHarnessSkillPolicy.${harnessName} or { };

  localSkillFilterFor =
    harnessName:
    let
      policy = skillPolicyFor harnessName;
      exclude = lib.unique ((policy.excludeLocal or [ ]) ++ (policy.preferSystem or [ ]));
    in
    {
      keepNames = builtins.filter (name: !(lib.elem name exclude)) (builtins.attrNames allSkills);
    };

  skillsForHarness =
    harnessName:
    let
      filter = localSkillFilterFor harnessName;
      shouldKeep = name: lib.elem name filter.keepNames;

      shouldKeepPath =
        path:
        let
          relPath = lib.removePrefix (toString skillsDir + "/") (toString path);
          parts = lib.splitString "/" relPath;
          topLevel = if relPath == "" then "" else lib.head parts;
          isPluginMetadata = lib.any (
            part:
            lib.elem part [
              ".codex-plugin"
              ".claude-plugin"
            ]
          ) parts;
        in
        !isPluginMetadata && (topLevel == "" || shouldKeep topLevel);
    in
    builtins.filterSource (path: _: shouldKeepPath path) skillsDir;

  skillsAttrsForHarness =
    harnessName:
    let
      harnessSkills = skillsForHarness harnessName;
      filter = localSkillFilterFor harnessName;
      shouldKeep = name: lib.elem name filter.keepNames;
    in
    lib.mapAttrs (name: _: harnessSkills + "/${name}") (
      lib.filterAttrs (name: _: shouldKeep name) allSkills
    );

  skillEnabledForHarness =
    harnessName: skillName: builtins.hasAttr skillName (skillsAttrsForHarness harnessName);

  disabledSystemSkillsForHarness = harnessName: (skillPolicyFor harnessName).disableSystem or [ ];

  disabledPluginSkillsForHarness =
    harnessName: (skillPolicyFor harnessName).disablePluginSkills or [ ];
in
{
  # Both CLIs require a positive limit. Worker sizing belongs to the task,
  # current provider quota, and host capacity rather than a small fixed cap.
  workerConcurrencyLimit = 2147483647;

  inherit
    agents
    base
    claudeContextOverride
    codexContext
    codexContextOverride
    checkedHarnessSkillPolicy
    okfMemory
    modelRouting
    permissions
    planningWithFiles
    programOrchestration
    skillRouting
    skills
    skillsDir
    systemSkillNames
    technicalWriting
    workerLanes
    ;

  claudeCode = {
    plugins = lib.optionalAttrs (pluginSource != null) {
      frontend-design = pluginSource + "/plugins/frontend-design";
    };
    commands = planningWithFilesCommands;
    agents = aiAgents.toClaudeMarkdown;
    contextOverride = claudeContextOverride;
    okfMemoryEnabled = skillEnabledForHarness "claudeCode" "okf-memory";
    skills = skillsForHarness "claudeCode";
    inherit skillsDir;
  };

  antigravityCli = {
    okfMemoryPlugin = antigravityOkfMemoryPlugin;
    technicalWritingPlugin = antigravityTechnicalWritingPlugin;
    workerLanesPlugin = antigravityWorkerLanesPlugin;
    skills = skillsAttrsForHarness "antigravityCli";
  };

  codex = {
    marketplaces = lib.optionalAttrs (pluginSource != null) {
      claude-plugins-official = {
        source_type = "local";
        source = toString pluginSource;
      };
    };
    plugins = lib.optionalAttrs (pluginSource != null) {
      ${frontendDesignPlugin}.enabled = true;
    };
    disabledSystemSkills = disabledSystemSkillsForHarness "codex";
    disabledPluginSkills = disabledPluginSkillsForHarness "codex";
    agents = aiAgents.toCodexAgents;
    contextOverride = codexContextOverride;
    managedRequirements = codexManagedRequirementsWithHooks;
    hooksDir = codexHooksDir;
    okfMemoryEnabled = skillEnabledForHarness "codex" "okf-memory";
    skills = skillsForHarness "codex";
    skillSources = skillsAttrsForHarness "codex";
  };

  githubCopilotCli = {
    agents = aiAgents.toCopilotMarkdown;
    context = base;
    skills = skillsAttrsForHarness "githubCopilotCli";
    inherit base;
  };

  opencode = {
    disabledPluginSkills = disabledPluginSkillsForHarness "opencode";
    skills = skillsForHarness "opencode";
    skillSources = skillsAttrsForHarness "opencode";
    renderAgents = aiAgents.toOpenCodeMarkdown;
  };

  piCodingAgent = {
    skills = skillsForHarness "piCodingAgent";
  };
}
