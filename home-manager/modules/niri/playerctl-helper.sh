#!/usr/bin/env sh

state_file="${XDG_CACHE_HOME:-$HOME/.cache}/playerctl-helper"

pause() {
    playerctl -l | while read -r ply; do
        if playerctl -p "$ply" status | grep -q "Playing"; then
            printf "%s\n" "$ply" > "$state_file"
            playerctl -p "$ply" pause
        fi
    done
}

play() {
    old_player=""
    if [ -s "$state_file" ]; then
        read -r old_player < "$state_file"
    fi
    if [ -z "$old_player" ] || ! playerctl -p "$old_player" play >/dev/null 2>&1; then
        playerctl play
    fi
}

next() {
    playerctl -l | while read -r ply; do
        playerctl -p "$ply" status | grep -q 'Playing' && playerctl -p "$ply" next
    done
}

previous() {
    playerctl -l | while read -r ply; do
        playerctl -p "$ply" status | grep -q 'Playing' && playerctl -p "$ply" previous
    done
}

case "$1" in
    stop)
        playerctl -a stop
        rm -f "$state_file"
        ;;
    pause) pause ;;
    play) play ;;
    play-pause)
        if playerctl -a status | grep -q 'Playing'; then
            pause
        else
            play
        fi
        ;;
    next) next ;;
    previous) previous ;;
    *)
        echo "Unknown command"
        exit 1
esac
