#!/bin/bash
#
#
# SCRIPT: mkv to m4v
# AUTHOR: Joshua Kerr
# LICENSE: BSD
# WEB: http://www.github.com/joshkerr/mkvtom4v
# CONTACT: joshkerr@gmail.com
#
#
# This script will convert MKV files to M4V files. It assumes that you have
# H.264 encoded video and either AC3, DTS, or AAC audio.
#
# Usage: mkvtom4v.sh [options] [input_directory]
#

VERSION="2.0"

# Default settings
INPUT_DIR="$PWD"
OUTPUT_DIR=""
AUDIO_BITRATE="576k"
KEEP_ORIGINAL=false
OPEN_IFLICKS=false
USE_GROWL=false

# Track errors for summary
declare -a FAILED_FILES
declare -a SUCCESS_FILES

# Colors for output (disabled if not a terminal)
if [[ -t 1 ]]; then
    RED='\033[0;31m'
    GREEN='\033[0;32m'
    YELLOW='\033[0;33m'
    NC='\033[0m' # No Color
else
    RED=''
    GREEN=''
    YELLOW=''
    NC=''
fi

#
# Functions
#

usage() {
    cat << EOF
mkvtom4v v${VERSION} - Convert MKV files to M4V format

Usage: $(basename "$0") [options] [input_directory]

Options:
    -i, --input DIR      Input directory (default: current directory)
    -o, --output DIR     Output directory (default: same as input)
    -b, --bitrate RATE   Audio bitrate (default: 576k)
    -k, --keep           Keep original MKV files after conversion
    --iflicks            Open converted files in iFlicks (macOS only)
    --growl              Send Growl notifications (macOS only)
    -h, --help           Show this help message
    -v, --version        Show version information

Examples:
    $(basename "$0")                     # Convert all MKVs in current directory
    $(basename "$0") /path/to/videos     # Convert all MKVs in specified directory
    $(basename "$0") -o /output -k       # Output to different dir, keep originals
    $(basename "$0") -b 256k             # Use lower audio bitrate

EOF
    exit 0
}

show_version() {
    echo "mkvtom4v version ${VERSION}"
    echo "Written by Joshua Kerr"
    exit 0
}

log_file=""

init_log() {
    local log_dir="${OUTPUT_DIR:-$INPUT_DIR}"
    log_file="${log_dir}/mkvtom4v.$(date +%Y%m%d-%H%M%S).log"
    touch "$log_file" 2>/dev/null || {
        log_file="/tmp/mkvtom4v.$(date +%Y%m%d-%H%M%S).log"
    }
    echo "mkvtom4v v${VERSION} - Log started at $(date)" > "$log_file"
    echo "Input directory: $INPUT_DIR" >> "$log_file"
    echo "Output directory: ${OUTPUT_DIR:-$INPUT_DIR}" >> "$log_file"
    echo "Audio bitrate: $AUDIO_BITRATE" >> "$log_file"
    echo "----------------------------------------" >> "$log_file"
}

cecho() {
    local message="$1"
    echo -e "$message"
    [[ -n "$log_file" ]] && echo -e "$message" >> "$log_file"
}

cecho_error() {
    local message="$1"
    echo -e "${RED}$message${NC}" >&2
    [[ -n "$log_file" ]] && echo -e "[ERROR] $message" >> "$log_file"
}

cecho_success() {
    local message="$1"
    echo -e "${GREEN}$message${NC}"
    [[ -n "$log_file" ]] && echo -e "[SUCCESS] $message" >> "$log_file"
}

cecho_warn() {
    local message="$1"
    echo -e "${YELLOW}$message${NC}"
    [[ -n "$log_file" ]] && echo -e "[WARNING] $message" >> "$log_file"
}

check_dependencies() {
    local missing=()
    # Only check for tools that are actually used
    for cmd in mkvinfo mkvextract MP4Box ffmpeg; do
        if ! command -v "$cmd" &>/dev/null; then
            missing+=("$cmd")
        fi
    done

    # mp4tags is optional
    if ! command -v mp4tags &>/dev/null; then
        cecho_warn " [!] mp4tags not found - HD tagging will be skipped"
    fi

    if [[ ${#missing[@]} -gt 0 ]]; then
        cecho_error " [!] Missing required dependencies: ${missing[*]}"
        cecho_error " [!] Please install the required packages:"
        cecho_error "     - mkvtoolnix (provides mkvinfo, mkvextract)"
        cecho_error "     - gpac (provides MP4Box)"
        cecho_error "     - ffmpeg"
        return 1
    fi
    return 0
}

get_track_info() {
    local file="$1"
    local mkv_info
    mkv_info=$(mkvinfo "$file" 2>/dev/null)

    # Find video track number
    VIDEO_TRACK=""
    AUDIO_TRACK=""
    AUDIO_CODEC=""
    VIDEO_FPS=""

    local current_track=""
    local current_type=""
    local in_track=false

    while IFS= read -r line; do
        # Detect track number
        if [[ "$line" =~ "Track number:" ]]; then
            current_track=$(echo "$line" | grep -oE '[0-9]+' | tail -1)
            in_track=true
        fi

        # Detect track type
        if [[ "$line" =~ "Track type:" ]] && [[ $in_track == true ]]; then
            current_type=$(echo "$line" | sed 's/.*: //' | tr -d ' ')
            if [[ "$current_type" == "video" ]] && [[ -z "$VIDEO_TRACK" ]]; then
                VIDEO_TRACK="$current_track"
            elif [[ "$current_type" == "audio" ]] && [[ -z "$AUDIO_TRACK" ]]; then
                AUDIO_TRACK="$current_track"
            fi
        fi

        # Detect audio codec
        if [[ "$line" =~ "Codec ID:" ]] && [[ "$current_type" == "audio" ]] && [[ -z "$AUDIO_CODEC" ]]; then
            if [[ "$line" =~ "AC3" ]] || [[ "$line" =~ "A_AC3" ]]; then
                AUDIO_CODEC="ac3"
            elif [[ "$line" =~ "DTS" ]] || [[ "$line" =~ "A_DTS" ]]; then
                AUDIO_CODEC="dts"
            elif [[ "$line" =~ "AAC" ]] || [[ "$line" =~ "A_AAC" ]]; then
                AUDIO_CODEC="aac"
            fi
        fi

        # Get FPS from duration line
        if [[ "$line" =~ "Default duration:" ]] && [[ "$current_type" == "video" ]] && [[ -z "$VIDEO_FPS" ]]; then
            VIDEO_FPS=$(echo "$line" | sed 's/.*(//' | sed 's/ *f.*//')
        fi
    done <<< "$mkv_info"

    # Fallback FPS detection
    if [[ -z "$VIDEO_FPS" ]]; then
        VIDEO_FPS=$(echo "$mkv_info" | grep -i "duration" | sed 's/.*(//' | sed 's/f.*//' | head -n 1)
    fi

    # Default FPS if still not found
    if [[ -z "$VIDEO_FPS" ]] || ! [[ "$VIDEO_FPS" =~ ^[0-9.]+$ ]]; then
        VIDEO_FPS="23.976"
        cecho_warn "     Could not detect FPS, using default: $VIDEO_FPS"
    fi

    # Validate we found tracks
    if [[ -z "$VIDEO_TRACK" ]]; then
        cecho_error "     Could not find video track"
        return 1
    fi
    if [[ -z "$AUDIO_TRACK" ]]; then
        cecho_error "     Could not find audio track"
        return 1
    fi
    if [[ -z "$AUDIO_CODEC" ]]; then
        cecho_warn "     Could not detect audio codec, assuming AC3"
        AUDIO_CODEC="ac3"
    fi

    cecho "     Video track: $VIDEO_TRACK, Audio track: $AUDIO_TRACK ($AUDIO_CODEC), FPS: $VIDEO_FPS"
    return 0
}

extract_and_transcode_audio() {
    local file="$1"
    local title="$2"
    local audio_track="$3"
    local audio_codec="$4"
    local work_dir="$5"

    local aac_file="${work_dir}/${title}.aac"

    # If already AAC, extract directly to .aac file
    if [[ "$audio_codec" == "aac" ]]; then
        cecho "     Extracting audio track (AAC passthrough)..."
        if ! mkvextract tracks "$file" "${audio_track}:${aac_file}" &>> "$log_file"; then
            cecho_error "     Failed to extract audio track"
            return 1
        fi
    else
        # Extract to original format, then transcode
        local audio_file="${work_dir}/${title}.${audio_codec}"
        cecho "     Extracting audio track..."
        if ! mkvextract tracks "$file" "${audio_track}:${audio_file}" &>> "$log_file"; then
            cecho_error "     Failed to extract audio track"
            return 1
        fi

        cecho "     Transcoding ${audio_codec^^} to AAC at ${AUDIO_BITRATE}..."
        if ! ffmpeg -y -i "$audio_file" -c:a aac -b:a "$AUDIO_BITRATE" "$aac_file" &>> "$log_file"; then
            cecho_error "     Failed to transcode audio"
            rm -f "$audio_file"
            return 1
        fi
        rm -f "$audio_file"
    fi

    return 0
}

extract_video() {
    local file="$1"
    local title="$2"
    local video_track="$3"
    local work_dir="$4"

    local video_file="${work_dir}/${title}.264"

    cecho "     Extracting video track..."
    if ! mkvextract tracks "$file" "${video_track}:${video_file}" &>> "$log_file"; then
        cecho_error "     Failed to extract video track"
        return 1
    fi

    return 0
}

build_container() {
    local title="$1"
    local output_dir="$2"
    local work_dir="$3"
    local fps="$4"

    local video_file="${work_dir}/${title}.264"
    local aac_file="${work_dir}/${title}.aac"
    local output_file="${output_dir}/${title}.m4v"

    cecho "     Building M4V container..."
    if ! MP4Box -new "$output_file" -add "$video_file" -add "$aac_file" -fps "$fps" &>> "$log_file"; then
        cecho_error "     Failed to create M4V container"
        return 1
    fi

    # Set HD tag if mp4tags is available
    if command -v mp4tags &>/dev/null; then
        mp4tags -H 1 "$output_file" &>> "$log_file"
    fi

    return 0
}

cleanup_temp_files() {
    local title="$1"
    local work_dir="$2"

    rm -f "${work_dir}/${title}.264" \
          "${work_dir}/${title}.aac" \
          "${work_dir}/${title}.ac3" \
          "${work_dir}/${title}.dts" \
          "${work_dir}/${title}.wav" 2>/dev/null
}

convert_file() {
    local file="$1"
    local output_dir="$2"

    local directory
    directory=$(dirname "$file")
    local title
    title=$(basename "$file" .mkv)
    local dest="${output_dir}/${title}.m4v"

    # Use output directory for temp files, or input directory
    local work_dir="${output_dir}"

    cecho "\n [>] Processing: $(basename "$file")"
    cecho "     Output: $dest"

    # Check if destination already exists
    if [[ -f "$dest" ]]; then
        cecho_warn "     Destination file already exists, skipping"
        return 2  # Skip, not failure
    fi

    # Get track information
    if ! get_track_info "$file"; then
        cecho_error "     Failed to analyze file"
        return 1
    fi

    # Extract video
    if ! extract_video "$file" "$title" "$VIDEO_TRACK" "$work_dir"; then
        cleanup_temp_files "$title" "$work_dir"
        return 1
    fi

    # Extract and transcode audio
    if ! extract_and_transcode_audio "$file" "$title" "$AUDIO_TRACK" "$AUDIO_CODEC" "$work_dir"; then
        cleanup_temp_files "$title" "$work_dir"
        return 1
    fi

    # Build container
    if ! build_container "$title" "$output_dir" "$work_dir" "$VIDEO_FPS"; then
        cleanup_temp_files "$title" "$work_dir"
        return 1
    fi

    # Cleanup temp files
    cleanup_temp_files "$title" "$work_dir"

    # Verify output was created
    if [[ ! -f "$dest" ]]; then
        cecho_error "     Output file was not created"
        return 1
    fi

    # Remove original if requested
    if [[ "$KEEP_ORIGINAL" == false ]]; then
        rm -f "$file"
        cecho "     Removed original file"
    fi

    cecho_success "     Conversion complete!"
    return 0
}

send_notifications() {
    local title="$1"
    local output_file="$2"

    # Growl notification (macOS)
    if [[ "$USE_GROWL" == true ]] && command -v growlnotify &>/dev/null; then
        growlnotify -m "Converted: ${title}.m4v" "mkvtom4v" 2>/dev/null
    fi

    # Open in iFlicks (macOS)
    if [[ "$OPEN_IFLICKS" == true ]] && [[ -d "/Applications/iFlicks.app" ]]; then
        open -a /Applications/iFlicks.app "$output_file" 2>/dev/null
    fi
}

print_summary() {
    local total=$1
    local success=${#SUCCESS_FILES[@]}
    local failed=${#FAILED_FILES[@]}
    local skipped=$((total - success - failed))

    cecho "\n =========================================="
    cecho " Summary"
    cecho " =========================================="
    cecho " Total files:    $total"
    cecho_success " Successful:     $success"
    if [[ $skipped -gt 0 ]]; then
        cecho_warn " Skipped:        $skipped"
    fi
    if [[ $failed -gt 0 ]]; then
        cecho_error " Failed:         $failed"
        cecho_error " Failed files:"
        for f in "${FAILED_FILES[@]}"; do
            cecho_error "   - $f"
        done
    fi
    cecho " Log file:       $log_file"
    cecho " ==========================================\n"
}

#
# Parse command-line arguments
#

while [[ $# -gt 0 ]]; do
    case "$1" in
        -i|--input)
            INPUT_DIR="$2"
            shift 2
            ;;
        -o|--output)
            OUTPUT_DIR="$2"
            shift 2
            ;;
        -b|--bitrate)
            AUDIO_BITRATE="$2"
            shift 2
            ;;
        -k|--keep)
            KEEP_ORIGINAL=true
            shift
            ;;
        --iflicks)
            OPEN_IFLICKS=true
            shift
            ;;
        --growl)
            USE_GROWL=true
            shift
            ;;
        -h|--help)
            usage
            ;;
        -v|--version)
            show_version
            ;;
        -*)
            cecho_error "Unknown option: $1"
            echo "Use -h for help"
            exit 1
            ;;
        *)
            # Positional argument - treat as input directory
            INPUT_DIR="$1"
            shift
            ;;
    esac
done

#
# Main script
#

cecho "\n [*] mkvtom4v v${VERSION} - MKV to M4V Converter"
cecho " [*] Written by Joshua Kerr - http://www.joshkerr.com\n"

# Validate input directory
if [[ ! -d "$INPUT_DIR" ]]; then
    cecho_error " [!] Input directory does not exist: $INPUT_DIR"
    exit 1
fi

# Set output directory to input if not specified
if [[ -z "$OUTPUT_DIR" ]]; then
    OUTPUT_DIR="$INPUT_DIR"
fi

# Create output directory if needed
if [[ ! -d "$OUTPUT_DIR" ]]; then
    mkdir -p "$OUTPUT_DIR" || {
        cecho_error " [!] Failed to create output directory: $OUTPUT_DIR"
        exit 1
    }
fi

# Initialize log file
init_log

# Check dependencies
if ! check_dependencies; then
    exit 1
fi

# Find MKV files
shopt -s nullglob
MKV_FILES=("$INPUT_DIR"/*.mkv)
shopt -u nullglob

TOTAL_FILES=${#MKV_FILES[@]}

if [[ $TOTAL_FILES -eq 0 ]]; then
    cecho_warn " [!] No MKV files found in: $INPUT_DIR"
    exit 0
fi

cecho " [*] Found $TOTAL_FILES MKV file(s) to process"
cecho " [*] Output directory: $OUTPUT_DIR"
cecho " [*] Audio bitrate: $AUDIO_BITRATE"
[[ "$KEEP_ORIGINAL" == true ]] && cecho " [*] Keeping original files"

# Process each file
CURRENT=0
for mkv_file in "${MKV_FILES[@]}"; do
    ((CURRENT++))
    cecho "\n ----------------------------------------"
    cecho " [${CURRENT}/${TOTAL_FILES}] Processing file ${CURRENT} of ${TOTAL_FILES}"

    result=0
    convert_file "$mkv_file" "$OUTPUT_DIR" || result=$?

    case $result in
        0)
            SUCCESS_FILES+=("$(basename "$mkv_file")")
            title=$(basename "$mkv_file" .mkv)
            send_notifications "$title" "${OUTPUT_DIR}/${title}.m4v"
            ;;
        2)
            # Skipped - already exists
            ;;
        *)
            FAILED_FILES+=("$(basename "$mkv_file")")
            cecho_error " [!] Failed to convert: $(basename "$mkv_file")"
            ;;
    esac
done

# Print summary
print_summary "$TOTAL_FILES"

# Exit with error if any files failed
if [[ ${#FAILED_FILES[@]} -gt 0 ]]; then
    exit 1
fi

exit 0
