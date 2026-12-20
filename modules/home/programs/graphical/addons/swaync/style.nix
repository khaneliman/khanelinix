{
  config,
  overrides ? { },
}:
let
  colors = config.khanelinix.theme.active // overrides;

  emptyInbox = builtins.toFile "empty-inbox.svg" ''
    <svg xmlns="http://www.w3.org/2000/svg" width="224" height="168" viewBox="0 0 112 84" fill="none"
         stroke-linejoin="round" stroke-linecap="round">
      <g stroke="${colors.accent}" stroke-width="1.6">
        <path d="M15 20v8m-4-4h8m78 13v5m-2.5-2.5h5M86 9v6m-3-3h6"/>
        <path d="M27 21l-4-5m8 51-5 4m61-14 6 3" opacity=".5"/>
      </g>
      <circle cx="94" cy="24" r="1.5" fill="${colors.tertiary}"/>
      <circle cx="21" cy="47" r="1.7" fill="${colors.tertiary}"/>
      <g stroke="${colors.accent}" stroke-width="2.25">
        <path d="M27 51l8-23a5 5 0 0 1 5-4h32a5 5 0 0 1 5 4l8 23v13a6 6 0 0 1-6 6H33a6 6 0 0 1-6-6Z" fill="${colors.surface}"/>
        <path d="M27 51h17l4 6h16l4-6h17v13a6 6 0 0 1-6 6H33a6 6 0 0 1-6-6Z" fill="${colors.surfaceRaised}"/>
      </g>
      <circle cx="56" cy="26" r="17" fill="${colors.background}" stroke="${colors.secondary}" stroke-width="2.25"/>
      <path d="m49 26 5 5 10-11" stroke="${colors.secondary}" stroke-width="3"/>
    </svg>
  '';
in
/* css */ ''
  @define-color base ${colors.background};
  @define-color controls ${
    if colors.surface == colors.surfaceRaised then colors.shadow else colors.surface
  };
  @define-color contrast ${colors.accentForeground};
  @define-color text ${colors.foreground};
  @define-color muted ${colors.muted};
  @define-color on-raised ${colors.onRaised or "@muted"};
  @define-color raised ${colors.surfaceRaised};
  @define-color border ${colors.border};
  @define-color hover ${colors.hover or "mix(@raised, @border, 0.56)"};
  @define-color track ${colors.track or "mix(@controls, @text, 0.70)"};
  @define-color accent ${colors.accent};
  @define-color indicator ${colors.secondary};
  @define-color alert ${colors.danger};

  :root {
    --mpris-album-art-icon-size: 44px;
    --mpris-album-art-shadow: none;
    --notification-icon-size: 34px;
    --notification-group-icon-size: 22px;
    --notification-shadow: none;
    --noti-bg-hover: @raised;
    --noti-bg-focus: transparent;
    --text-color: @text;
    --noti-bg-darker: @controls;
  }

  .control-center *, .floating-notifications * {
    font-family: "Inter", "Symbols Nerd Font", sans-serif;
    color: @text;
  }

  .control-center {
    background: @base;
    border: none;
    padding: 0;
    border-radius: 20px;
    outline: 1px solid @border;
    outline-offset: -1px;
  }

  .control-center .widget { margin: 0; padding: 0; border-radius: 0; }

  .control-center button, .floating-notifications .notification-action button {
    background: @raised;
    color: @text;
    border: none;
    border-radius: 10px;
    box-shadow: none;
    min-height: 36px;
    padding: 0 12px;
    font-size: 14px;
    font-weight: 500;
  }

  .control-center button label { color: inherit; }
  .control-center button:hover,
  .control-center .widget-mpris button:hover,
  .floating-notifications .notification-action button:hover { background: @hover; }
  .control-center button:checked {
    background: alpha(@accent, 0.12);
    box-shadow: inset 0 0 0 1px @accent;
  }
  .control-center button:focus-visible, .control-center scale:focus-visible {
    outline: 2px solid @indicator;
    outline-offset: -2px;
  }

  .control-center .widget-title { padding: 15px 20px 5px; }
  .widget-title > label { font: bold 22px "${config.khanelinix.fonts.monaspace.families.neon}"; }
  .control-center .widget-title > button, .control-center .notification-action button {
    font-size: 13px;
    min-height: 32px;
  }
  .widget-title > button:disabled {
    background: alpha(@raised, 0.65);
    color: @muted;
    opacity: 1;
  }
  .widget-title > button:disabled label { filter: none; opacity: 1; }

  .control-center .widget-dnd { padding: 7px 20px 15px; }
  .widget-dnd label { font-size: 15px; color: @muted; }
  .widget-dnd switch, .widget-dnd switch slider {
    border-radius: 999px;
    border: none;
    box-shadow: none;
  }
  .widget-dnd switch {
    background: @border;
    min-height: 24px;
    min-width: 42px;
    padding: 1px;
  }
  .widget-dnd switch slider, .control-center scale slider {
    min-width: 18px;
    min-height: 18px;
    background: @text;
  }
  .widget-dnd switch slider { margin: 2px; }
  .widget-dnd switch:checked { background: @accent; }
  .widget-dnd switch:checked slider { background: @contrast; }
  .widget-dnd switch:not(:checked) { box-shadow: inset 0 0 0 1px @track; }

  .control-center .widget-notifications {
    border-top: 1px solid @raised;
    margin: 0 12px;
    /* Keep the empty state balanced and one card visible when short screens scroll. */
    min-height: 160px;
    padding: 4px 0;
  }
  .control-center-list-placeholder { opacity: 1; }
  .control-center-list-placeholder label { color: @muted; font-size: 15px; font-weight: 500; }
  .control-center-list-placeholder image {
    color: transparent;
    background-image: url("${emptyInbox}");
    background-position: center;
    background-size: 72px 54px;
    background-repeat: no-repeat;
    margin: -22px 0 -30px;
  }

  /* Shared by the feed and floating notifications. */
  .notification .notification-default-action:hover { background: mix(@base, @accent, 0.08); }
  .notification .image { margin: 0 12px 0 0; border-radius: 0; }
  .notification .summary { font-size: 15px; font-weight: 650; color: @text; }
  .notification .body { font-size: 14px; color: @muted; margin-top: 3px; }
  .notification .time { font-size: 12px; color: @muted; font-weight: 400; }
  .notification progressbar trough { background: @raised; }
  .notification progressbar progress { background: @accent; }

  .floating-notifications .notification-row .notification-background { padding: 6px 12px; }
  .floating-notifications .notification {
    background: @base;
    border: 1px solid @border;
    border-radius: 14px;
  }
  .floating-notifications .notification.critical { border-left: 4px solid @alert; }
  .floating-notifications .notification-default-action { padding: 13px 15px; }
  .floating-notifications .notification .image { -gtk-icon-size: 36px; }
  .floating-notifications .notification-alt-actions { padding: 0 7px 7px; }
  .floating-notifications .notification-action button {
    min-height: 34px;
    padding: 0;
    border-radius: 9px;
  }
  .floating-notifications .close-button { background: @raised; color: @text; }

  .notification-group .notification-background { padding: 2px 0; }
  .control-center .notification { background: @base; border-radius: 12px; border: none; }
  .control-center .notification.critical {
    background: alpha(@alert, 0.08);
    border-left: 3px solid @alert;
  }
  .control-center-list .notification-default-action { padding: 5px 9px; }
  .control-center-list .time { margin: 2px 24px 0 6px; }
  .control-center .notification-alt-actions { padding: 0 4px 4px; }
  .control-center .notification-group .close-button {
    min-height: 24px;
    min-width: 24px;
    margin: 7px 4px 0 0;
    padding: 0;
    border-radius: 99px;
  }

  .notification-group-headers { margin: 0 8px; }
  .notification-group-header { color: @text; font-size: 14px; }
  .notification-group:not(.collapsed) .notification-group-buttons { margin: 3px 8px; }
  .control-center .notification-group-buttons button { padding: 0; min-width: 32px; min-height: 32px; }
  .notification-group:not(.collapsed) .notification { background: transparent; }
  .notification-group:not(.collapsed):focus-within {
    outline: 2px solid @accent;
    outline-offset: -2px;
    border-radius: 12px;
  }
  .notification-group.collapsed.not-expanded { opacity: 1; }
  .notification-group.collapsed:focus-within .notification {
    background: alpha(@accent, 0.12);
    box-shadow: inset 0 0 0 2px @accent;
  }
  .notification-group.collapsed .notification-row:not(:only-child) .notification { background: @raised; }
  .notification-group.collapsed .notification-row:not(:last-child) .notification {
    background: @border;
    box-shadow: none;
  }
  .notification-group.collapsed .notification-row:not(:only-child) .body,
  .notification-group.collapsed .notification-row:not(:only-child) .time { color: @on-raised; }

  .control-center .widget-mpris,
  .control-center .widget-volume,
  .control-center .widget-slider,
  .control-center .widget-backlight,
  .control-center .widget-buttons-grid,
  .control-center .widget-menubar { background: @controls; }

  .control-center .widget-mpris { padding: 10px 12px 0; }
  .widget-mpris-player, .widget-mpris-player .mpris-overlay {
    background: @raised;
    border-radius: 12px;
  }
  .widget-mpris-player { padding: 0; margin: 0 6px; }
  .widget-mpris-player .mpris-background { filter: none; opacity: 0; }
  .widget-mpris-player .mpris-overlay { padding: 10px 12px 6px; }
  .widget-mpris-album-art { border-radius: 7px; }
  .widget-mpris-title { font-size: 15px; font-weight: 600; color: @text; }
  .widget-mpris-subtitle { font-size: 13px; color: @on-raised; }
  .control-center .widget-mpris button {
    padding: 0;
    min-height: 34px;
    min-width: 36px;
    border-radius: 18px;
    background: transparent;
  }
  .widget-mpris .mpris-overlay button:nth-child(3) image { color: @indicator; }
  .widget-mpris > box > button image { -gtk-icon-style: symbolic; color: @text; }
  .widget-mpris > box > button:disabled { opacity: 0.45; }

  .control-center .widget-volume { padding: 10px 19px 6px; }
  .widget-volume label, .widget-slider label { font-size: 14px; font-weight: 500; }
  .control-center .widget-volume > box > button { min-height: 34px; border-radius: 9px; }
  .control-center .widget-slider,
  .control-center .widget-backlight { padding: 0 19px 6px; }
  .control-center scale { margin: 0 6px; }
  .control-center scale trough { border-radius: 12px; background: @track; min-height: 5px; }
  .control-center scale trough highlight { background: @accent; border-radius: 12px; }
  .control-center scale slider { border-radius: 12px; box-shadow: 0 0 0 2px @controls; }
  .per-app-volume { background: @base; margin: 6px 0 0; border-radius: 10px; padding: 4px 8px; }
  .per-app-volume label { margin-left: 6px; font-size: 13px; }
  .per-app-volume row { padding: 0 0 0 2px; min-height: 36px; }

  .control-center .widget-buttons-grid { padding: 0 15px 6px; }
  .widget-buttons-grid flowboxchild { padding: 3px 4px; }
  .control-center .widget-buttons-grid flowboxchild > button { padding: 0 6px; font-weight: 550; }
  .control-center .widget-buttons-grid button:checked {
    background: @accent;
    color: @contrast;
  }
  .control-center .widget-menubar { padding: 0 15px 14px; }
  .widget-menubar .widget-menubar-container { margin: 0; }
  .widget-menubar .widget-menubar-container.end { margin-top: 6px; }
  .widget-menubar .widget-menubar-container button {
    margin: 0 4px;
    padding: 0 4px;
    font-size: 13px;
    border-radius: 9px;
  }
  .control-center .widget-menubar .menu-button-bar button:checked {
    background: @base;
    color: @indicator;
    box-shadow: inset 0 0 0 1px @indicator;
  }
  .widget-menubar > revealer * { margin: 0; }
  .widget-menubar > revealer > box {
    background: @base;
    border-radius: 10px;
    margin: 6px 4px 0;
    padding: 5px;
  }
  .control-center .widget-menubar > revealer button {
    background: transparent;
    min-height: 34px;
    border-radius: 7px;
    font-size: 14px;
  }
  .control-center .widget-menubar > revealer button:hover { background: @hover; }
  .control-center .widget-menubar > revealer button.selected {
    background: @raised;
    color: @indicator;
    font-weight: 600;
  }
  .control-center .command-menu button + button { margin-top: 2px; }
  .control-center .command-menu button > box { color: inherit; }
  .control-center .command-menu button label.action {
    color: @muted;
    font-size: 13px;
    font-weight: 500;
  }
  .control-center .command-menu button.selected label.action { color: @on-raised; }
  .widget-menubar .command-menu > label {
    margin: 5px 12px;
    color: @muted;
    font-weight: 600;
    font-size: 13px;
  }
  .widget-menubar .command-menu spinner { margin: 6px; color: @accent; }
  .widget-menubar .session button:last-child { color: @alert; }
''
