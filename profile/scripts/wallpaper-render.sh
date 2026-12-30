#!/usr/bin/env bash
# apply streams a full PNG. preview and detail return a data URL for QML.
set -euo pipefail
kind=$1 image=$2 effect=$3 strength=$4 mode=${5:-plain}
[[ $strength =~ ^([0-9]|[1-9][0-9]|100)$ ]] || exit 2
args=('-[0]' -auto-orient)
case $kind in
    preview) if [[ $mode != ascii ]]; then args+=(-thumbnail '480x240>'); fi ;;
    detail) [[ $mode == ascii ]] || exit 2 ;;
    apply) ;;
    *) exit 2 ;;
esac
case $effect in
    none) ;;
    dim) args+=(-fill black -colorize "$strength%") ;;
    mono) args+=(-modulate "100,$((100 - strength)),100") ;;
    negative|sepia)
        if [[ $effect == negative ]]; then transform=(-channel RGB -negate +channel)
        else transform=(-sepia-tone 80%); fi
        if (( strength == 100 )); then
            args+=("${transform[@]}")
        elif (( strength > 0 )); then
            args+=('(' +clone "${transform[@]}" ')' -define "compose:args=$strength"
                   -compose Blend -composite)
        fi ;;
    blur)
        if (( strength > 0 )); then
            args+=(-blur "0x%[fx:max(w,h)*$strength/8000]")
        fi ;;
    cyan|amber|violet)
        case $effect in
            cyan) tint='#31caca' ;;
            amber) tint='#f2ad53' ;;
            violet) tint='#a576e3' ;;
        esac
        args+=(-fill "$tint" -colorize "$((strength * 3 / 4))%") ;;
    *) exit 2 ;;
esac
if [[ $mode == ascii ]]; then
    renderer="$(dirname "$0")/wallpaper-ascii.py"
    # The installer puts both scripts together. Also support running from checkout.
    if [[ ! -f $renderer ]]; then renderer="$(dirname "$0")/../base/scripts/wallpaper-ascii.py"; fi
    options=(--output "$kind" --style "${6:-classic}" --size "${7:-normal}")
    if (( $# > 7 )); then
        [[ $kind == detail && $# == 9 ]] || exit 2
        options+=(--focus "$8" "$9")
    fi
    render_ascii() {
        if [[ $effect == none || $strength == 0 ]]; then
            python3 "$renderer" "${options[@]}" -- "$image"
        else
            # One decode and no intermediate compressed PNG. Only read frame zero.
            magick "${args[@]}" -background black -alpha remove -alpha off -depth 8 ppm:- < "$image" |
                python3 "$renderer" "${options[@]}" /dev/stdin
        fi
    }
    if [[ $kind == apply ]]; then
        render_ascii
    else
        printf 'data:image/png;base64,'
        render_ascii | base64 -w0
    fi
elif [[ $kind == preview ]]; then
    printf 'data:image/jpeg;base64,'
    magick "${args[@]}" -quality 82 jpeg:- < "$image" | base64 -w0
else
    magick "${args[@]}" png:- < "$image"
fi
