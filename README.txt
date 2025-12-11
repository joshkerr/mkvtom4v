PROJECT: MKV to M4V Converter
Author: Joshua Kerr
License: BSD
WEB: http://www.github.com/joshkerr/mkvtom4v
CONTACT: joshkerr@gmail.com

A bash script to batch convert MKV (Matroska) video files to M4V (MPEG-4) format,
optimized for iTunes and iOS devices. Assumes H.264 video with AC3, DTS, or AAC audio.

REQUIREMENTS
------------
- mkvtoolnix (provides mkvinfo, mkvextract)
- gpac (provides MP4Box)
- ffmpeg
- mp4tags (optional, for HD tagging)

INSTALLATION
------------
On macOS with Homebrew:
    brew install mkvtoolnix gpac ffmpeg mp4v2

On Ubuntu/Debian:
    sudo apt install mkvtoolnix gpac ffmpeg

USAGE
-----
    mkvtom4v.sh [options] [input_directory]

OPTIONS
-------
    -i, --input DIR      Input directory (default: current directory)
    -o, --output DIR     Output directory (default: same as input)
    -b, --bitrate RATE   Audio bitrate (default: 576k)
    -k, --keep           Keep original MKV files after conversion
    --iflicks            Open converted files in iFlicks (macOS only)
    --growl              Send Growl notifications (macOS only)
    -h, --help           Show help message
    -v, --version        Show version information

EXAMPLES
--------
    mkvtom4v.sh                         # Convert all MKVs in current directory
    mkvtom4v.sh /path/to/videos         # Convert all MKVs in specified directory
    mkvtom4v.sh -o /output -k           # Output to different dir, keep originals
    mkvtom4v.sh -b 256k                 # Use lower audio bitrate
    mkvtom4v.sh -i ~/Movies -o ~/Converted --keep

FEATURES
--------
- Batch processing of all MKV files in a directory
- Automatic detection of video and audio tracks (handles any track order)
- Support for AC3, DTS, and AAC audio codecs
- Audio transcoding to AAC using FFmpeg's native encoder
- Configurable audio bitrate
- HD tagging for iTunes compatibility
- Detailed logging (logs are preserved for troubleshooting)
- Progress indication showing current file and total count
- Continues processing on failures, reports summary at end
- Color-coded output for success/warning/error messages
- Cross-platform compatible (macOS features are optional)

CHANGELOG
---------
[v2.0]
- Added command-line argument support (-i, -o, -b, -k, --help, etc.)
- Replaced deprecated libfaac with FFmpeg's native AAC encoder
- Improved track detection to handle files with multiple tracks
- Better error handling - continues on failures, shows summary
- Log files are now preserved for troubleshooting
- Added progress indication (file X of Y)
- macOS features (Growl, iFlicks) are now optional flags
- Removed unused dependencies (mplayer, mencoder)
- Fixed variable quoting for filenames with spaces
- Refactored into modular functions
- Added color-coded output

[v1.1 - 2010-12-06]
- Now scans a given folder for all MKVs
- Fixed AC3 conversion errors
- Fixed progress function bug
