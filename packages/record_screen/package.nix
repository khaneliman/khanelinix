{
  lib,
  bc,
  coreutils,
  ffmpeg,
  gifsicle,
  gawk,
  gnugrep,
  hyprland,
  slurp,
  jq,
  libnotify,
  util-linux,
  wl-clipboard,
  wl-screenrec,
  writeShellApplication,
  zenity,
  ...
}:
writeShellApplication {
  name = "record_screen";

  meta = {
    mainProgram = "record_screen";
    platforms = lib.platforms.linux;
  };

  passthru.updateScript = null;

  runtimeInputs = [
    bc
    coreutils
    gifsicle
    ffmpeg
    gawk
    gnugrep
    hyprland
    jq
    libnotify
    util-linux
    slurp
    wl-clipboard
    wl-screenrec
    zenity
  ];

  text = /* bash */ ''
    readonly state_dir="$XDG_RUNTIME_DIR/record_screen"
    readonly TMP_FILE_UNOPTIMIZED="$state_dir/unoptimized.gif"
    readonly TMP_PALETTE_FILE="$state_dir/palette.png"
    readonly TMP_MP4_FILE="$state_dir/recording.mp4"
    readonly TMP_GIF_RESULT="$state_dir/result.gif"
    readonly TMP_GIF_FLAG="$state_dir/gif"
    readonly TMP_PID_FILE="$state_dir/pid"
    readonly APP_NAME="Recorder"

    debug_log() {
        echo "[DEBUG] $*" >&2
    }

    convert_to_gif() {
    	local input_file="$1"
    	local output_file="$2"

        if ! ffmpeg -y -i "$input_file" -filter_complex "[0:v] palettegen" "$TMP_PALETTE_FILE"; then
    		notify "Error" "Failed to generate palette for GIF conversion"
    		return 1
    	fi

        if ! ffmpeg -y -i "$input_file" -i "$TMP_PALETTE_FILE" \
    		-filter_complex "[0:v] fps=10,scale=1400:-1,setpts=0.5*PTS [new];[new][1:v] paletteuse" \
    		"$TMP_FILE_UNOPTIMIZED"; then
    		notify "Error" "Failed to convert video to GIF"
    		return 1
    	fi

    	if ! gifsicle -O3 --lossy=100 -i "$TMP_FILE_UNOPTIMIZED" -o "$output_file"; then
    		notify "Error" "Failed to optimize GIF"
    		return 1
    	fi

    	return 0
    }

    notify() {
    	local title="$1"
    	local message="$2"
    	notify-send -a "$APP_NAME" "$title" "$message" -t 5000
    }

    unused_path() {
        local stem="$1" ext="$2" index=0
        while [[ -e $stem$ext || -L $stem$ext ]]; do
            stem="$1-$((++index))"
        done
        printf '%s%s\n' "$stem" "$ext"
    }

    publish_recording() (
        local source="$1" choice="$2" ext="$3" stage target
        # Stage beside the destination: a cross-device move can unlink a
        # competing file before copying from the runtime directory.
        stage=$(mktemp -d -- "$(dirname -- "$choice")/.recording.XXXXXXXX") || return 1
        trap 'rm -rf -- "$stage"' EXIT
        cp -- "$source" "$stage/clip" || return 1

        # If another writer wins the name, --update=none leaves the clip staged.
        while [[ -f $stage/clip ]]; do
            target=$(unused_path "''${choice%"$ext"}" "$ext")
            mv -T --no-copy --update=none -- "$stage/clip" "$target" || return 1
        done
        printf '%s\n' "$target"
    )

    save_file() {
    	local source="$1"
    	local default_ext="$2"
    	local mime_type="$3"

        local default_path choice save_path
        default_path=$(unused_path "$OUT_DIR/$(date +%Y-%m-%d_%H-%M-%S)" "$default_ext")
        if [[ $inline == true ]] || ! choice=$(zenity --file-selection --save --title="Save recording" \
            --file-filter="*$default_ext" --filename="$default_path") || [[ -z $choice ]]; then
            choice=$default_path
        fi

        if ! save_path=$(publish_recording "$source" "$choice" "$default_ext"); then
            notify "Error" "Failed to save file to $choice"
            return 1
        fi

        # The clipboard process outlives the recorder. Don't pass it the lock.
        if ! wl-copy -t "$mime_type" <"$save_path" 9>&-; then
            notify "Warning" "Failed to copy to clipboard"
        fi

    	echo "$save_path"
    	return 0
    }

    get_monitor_state() {
        # A user service can retain the previous compositor's socket variables.
        local desktop="''${XDG_CURRENT_DESKTOP:-}"
        if [[ -z "$desktop" ]]; then
            if [[ -n ''${NIRI_SOCKET:-} ]]; then
                desktop=niri
            elif [[ -n ''${SWAYSOCK:-} ]]; then
                desktop=sway
            fi
        fi
        case ":''${desktop,,}:" in
            *:niri:*)
                niri msg --json focused-output | jq -er '
                    select(.current_mode != null) | [.name, (.modes[.current_mode] | .width, .height)] | @tsv'
                ;;
            *:sway:*)
                swaymsg -t get_outputs | jq -er '
                    .[] | select(.focused and .current_mode != null) | [.name, (.current_mode | .width, .height)] | @tsv'
                ;;
            *)
                hyprctl -j monitors | jq -er '.[] | select(.focused) | [.name, .width, .height] | @tsv'
                ;;
        esac
    }

    get_scale_factor() {
    	local width="$1"
    	local height="$2"
    	local max_width=4096  # Default max supported width
    	local max_height=4096 # Default max supported height

    	# Calculate scale factors for both dimensions
        local scale_w scale_h
        scale_w=$(awk "BEGIN {print ($max_width / $width)}")
        scale_h=$(awk "BEGIN {print ($max_height / $height)}")

    	# Use the smaller scale factor to maintain aspect ratio
    	if (($(echo "$scale_w < $scale_h" | bc -l))); then
    		echo "$scale_w"
    	else
    		echo "$scale_h"
    	fi
    }

    select_screen() {
        local output="''${1:-}" width="''${2:-}" height="''${3:-}" monitor_state
        if [[ -z $output || -z $width || -z $height ]]; then
            if ! monitor_state=$(get_monitor_state); then
                notify "Error" "Failed to detect active monitor"
                return 1
            fi
            IFS=$'\t' read -r output width height <<<"$monitor_state"
        fi
        if [[ -z $output || ! $width =~ ^[1-9][0-9]*$ || ! $height =~ ^[1-9][0-9]*$ ]]; then
            notify "Error" "Invalid monitor dimensions: ''${width}x''${height}"
            return 1
        fi
    	debug_log "Active monitor: $output"
    	debug_log "Screen dimensions: ''${width}x''${height}"
        if [ "$width" -gt 4096 ] || [ "$height" -gt 4096 ]; then
            local scale_factor scaled_width scaled_height
            scale_factor=$(get_scale_factor "$width" "$height")
            # Leave a margin below the encoder's resolution limit.
            scale_factor=$(echo "$scale_factor * 0.95" | bc -l)
            scaled_width=$(echo "$width * $scale_factor" | bc | cut -d. -f1)
            scaled_height=$(echo "$height * $scale_factor" | bc | cut -d. -f1)
            recorder_args+=(--encode-resolution="''${scaled_width}x''${scaled_height}")
        fi
        recorder_args+=(-o "$output")
    }

    recording_active() {
        local pid=$1
        [[ $pid =~ ^[0-9]+$ && -r /proc/$pid/cmdline ]] &&
            grep -Fzxq -- "$TMP_MP4_FILE" "/proc/$pid/cmdline"
    }

    current_recording() {
        [[ -f $TMP_PID_FILE ]] && recording_active "$(<"$TMP_PID_FILE")"
    }

    recording_status() {
        local started seconds elapsed
        # The PID file is written at launch and can disappear during a poll.
        if ! current_recording 2>/dev/null || ! started=$(stat -c %Y "$TMP_PID_FILE" 2>/dev/null); then
            printf '{"text":""}\n'
            return
        fi
        seconds=$((EPOCHSECONDS - started))
        if (( seconds < 0 )); then seconds=0; fi
        printf -v elapsed '%02d:%02d' "$((seconds / 60 % 60))" "$((seconds % 60))"
        if (( seconds >= 3600 )); then elapsed="$((seconds / 3600)):$elapsed"; fi
        printf '{"text":"● %s","class":"recording","tooltip":"Recording. Click to stop and save."}\n' "$elapsed"
    }

    stop() {
        local pid
        if [[ -f "$TMP_PID_FILE" ]]; then
            read -r pid < "$TMP_PID_FILE"
            if recording_active "$pid"; then
                kill -INT "$pid" || ! recording_active "$pid" || return 1
                while recording_active "$pid"; do sleep 0.1; done
            fi
        fi
        if [[ ! -s "$TMP_MP4_FILE" ]]; then
            notify "Recorder" "No recording available to save"
            return 1
        fi

    	local save_path
    	if [[ -f "$TMP_GIF_FLAG" ]]; then
    		notify "Stopped Recording" "Starting GIF conversion phase..."

    		if ! convert_to_gif "$TMP_MP4_FILE" "$TMP_GIF_RESULT"; then
    			notify "Error" "GIF conversion failed"
    			return 1
    		fi

            save_path=$(save_file "$TMP_GIF_RESULT" ".gif" "image/gif") || return 1
    		notify "GIF conversion completed" "GIF saved to $save_path"
    	else
            save_path=$(save_file "$TMP_MP4_FILE" ".mp4" "video/mp4") || return 1
    		notify "Stopped Recording" "Video saved to $save_path"
    	fi

    	# Clean up temporary files after saving
        rm -f "$TMP_PID_FILE" "$TMP_GIF_FLAG" "$TMP_MP4_FILE" "$TMP_GIF_RESULT" "$TMP_FILE_UNOPTIMIZED" "$TMP_PALETTE_FILE"
        return 0
    }

    main() {
        local action="''${1:-}" audio=Silent inline=false recorder_pid
        case "$action" in
            status) recording_status; return ;;
            inline)
                inline=true
                action="''${2:-}"
                if [[ $action == stop ]]; then
                    [[ $# == 2 ]] || return 1
                else
                    [[ $# == 3 && ( $action == screen || $action == area ) ]] || return 1
                    case "$3" in
                        desktop) audio="Desktop audio" ;;
                        microphone) audio=Microphone ;;
                        silent) audio=Silent ;;
                        *) return 1 ;;
                    esac
                fi
                set --
                ;;
            options)
                local selection
                selection=$(zenity --forms --title="Recording options" --ok-label="Record" \
                    --text="Choose what to record" --width=360 \
                    --add-combo="Capture" --combo-values="Screen|Area" \
                    --add-combo="Audio" --combo-values="Desktop audio|Microphone|Silent") || {
                    [[ $? == 1 ]] && return 0
                    return 1
                }
                IFS='|' read -r action audio <<<"$selection"
                [[ $action == Screen || $action == Area ]] || return 1
                action="''${action,,}"
                ;;
            screen) audio="Desktop audio" ;;
            area|gif|stop) ;;
            *)
                echo "Usage: $0 {screen [output width height]|area|gif|options|status|stop}" >&2
                echo "       $0 inline {screen|area} {desktop|microphone|silent} | $0 inline stop" >&2
                return 1
                ;;
        esac

        local -a recorder_args=(--low-power=off --codec=avc -f "$TMP_MP4_FILE")
        case "$audio" in
            "Desktop audio") recorder_args+=(--audio --audio-device "''${RECORD_SCREEN_AUDIO_DEVICE:-@DEFAULT_MONITOR@}") ;;
            Microphone) recorder_args+=(--audio --audio-device @DEFAULT_SOURCE@) ;;
            Silent) ;;
            *) return 1 ;;
        esac

        # Finish selection before interrupting an existing recording.
        case "$action" in
            screen) select_screen "''${2:-}" "''${3:-}" "''${4:-}" ;;
            area|gif)
                local geometry
                if ! geometry=$(slurp) || [[ -z $geometry ]]; then
                    notify "Cancelled" "Area selection cancelled"
                    return 1
                fi
                recorder_args+=(-g "$geometry")
                ;;
        esac

        install -d -m 700 "$state_dir"
        readonly OUT_DIR="$HOME/Videos/Recordings"
        mkdir -p "$OUT_DIR"

        # Serialize start, stop and save, but not the recording itself.
        exec 9>"$state_dir/lock"
        flock 9
        if [[ $action == stop ]]; then
            stop
            return
        fi
        if [[ -s $TMP_MP4_FILE ]] || current_recording; then
            stop || return 1
        fi
        rm -f "$TMP_PID_FILE" "$TMP_GIF_FLAG"
        notify "Starting Recording" "Your screen is being recorded"
        wl-screenrec "''${recorder_args[@]}" 9>&- &
        recorder_pid=$!
        if [[ $action == gif ]]; then touch "$TMP_GIF_FLAG"; fi
        echo "$recorder_pid" > "$TMP_PID_FILE"
        trap 'kill -INT "$recorder_pid" 2>/dev/null || true' INT
        flock -u 9
        local status=0
        wait "$recorder_pid" || status=$?
        flock 9
        if [[ -f $TMP_PID_FILE && $(<"$TMP_PID_FILE") == "$recorder_pid" ]]; then
            stop
        fi
        [[ $status == 0 || $status == 130 ]]
    }

    # Run main with the provided arguments
    main "$@"
  '';
}
