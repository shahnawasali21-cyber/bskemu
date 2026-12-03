          cat > scripts/install-bluesky.sh <<'SCRIPT'
          #!/usr/bin/env bash
          set -uo pipefail
          OUT="screenshots"
          mkdir -p "$OUT"

          FIRST="$(find apk/bluesky -type f -name '*.apk' | head -n1)"
          if [ -z "$FIRST" ]; then echo "no apk found"; find apk; exit 1; fi
          APKDIR="$(dirname "$FIRST")"
          mapfile -t APKS < <(ls "$APKDIR"/*.apk)
          echo "APK files to install:"; printf '  %s\n' "${APKS[@]}"
          echo "Device ABI list: $(adb shell getprop ro.product.cpu.abilist | tr -d '\r')"

          if [ "${#APKS[@]}" -eq 1 ]; then
            adb install -r -d "${APKS[0]}" || { echo "INSTALL FAILED"; exit 1; }
          else
            adb install-multiple -r -d "${APKS[@]}" || { echo "INSTALL FAILED"; exit 1; }
          fi

          echo "== Installed Bluesky packages =="
          adb shell pm list packages | tr -d '\r' | grep -i -E 'bluesky|bsky' | tee "$OUT/bluesky_package.txt"

          adb shell input keyevent KEYCODE_HOME
          sleep 3
          adb shell input swipe "$SWIPE_X" "$SWIPE_Y1" "$SWIPE_X" "$SWIPE_Y2" 300
          sleep 4
          adb exec-out screencap -p > "$OUT/bluesky_installed_icon.png"
          SCRIPT
