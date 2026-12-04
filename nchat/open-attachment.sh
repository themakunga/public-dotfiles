#!/bin/sh

attachment=$1
mime=$(file -b --mime-type -- "$attachment") || exit 1

case "$mime" in
  audio/*|video/*|application/ogg)
    video=$(ffprobe -v error -select_streams v -show_entries stream=codec_type \
      -of csv=p=0 "$attachment") || exit 1
    if ! command -v mpv >/dev/null; then
      if [ -n "$video" ]; then
        exec ffplay -loglevel error -autoexit -i "$attachment"
      fi
      exec ffplay -loglevel error -autoexit -nodisp -i "$attachment"
    fi
    if [ -n "$video" ]; then
      exec mpv -- "$attachment"
    fi
    if [ -n "${TMUX:-}" ] && command -v tmux >/dev/null; then
      exec tmux display-popup -E -w 80% -h 30% -T "nchat audio" \
        mpv --no-video -- "$attachment"
    fi
    exec mpv --no-video -- "$attachment"
    ;;
  *)
    if [ "$(uname -s)" = Darwin ]; then
      open "$attachment"
    else
      xdg-open "$attachment"
    fi
    ;;
esac
