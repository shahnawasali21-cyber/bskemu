          cat > scripts/install-bluesky.sh <<'SCRIPT'
          #!/usr/bin/env bash
          set -uo pipefail
          OUT="screenshots"
          mkdir -p "$OUT"

          BASE="$(find apk -type f -name base.apk | head -n1)"
          if [ -z "$BASE" ]; then echo "base.apk not found"; find apk; exit 1; fi
          APKDIR="$(dirname "$BASE")"
          mapfile -t APKS < <(ls "$APKDIR"/*.apk)
          echo "APK files to install:"; printf '  %s\n' "${APKS[@]}"

          ABIS="$(adb shell getprop ro.product.cpu.abilist | tr -d '\r')"
          echo "Device ABI list: $ABIS"
          if ! echo "$ABIS" | grep -q 'armeabi-v7a\|arm64-v8a'; then
            echo "WARNING: this image has no ARM translation; the armeabi_v7a split will not install."
          fi

          adb install-multiple -r -d "${APKS[@]}" || { echo "INSTALL FAILED"; exit 1; }

          echo "== Installed Bluesky packages =="
          adb shell pm list packages | tr -d '\r' | grep -i -E 'bluesky|bsky' | tee "$OUT/bluesky_package.txt"

          adb shell input keyevent KEYCODE_HOME
          sleep 3
          adb shell input swipe "$SWIPE_X" "$SWIPE_Y1" "$SWIPE_X" "$SWIPE_Y2" 300
          sleep 4
          adb exec-out screencap -p > "$OUT/bluesky_installed_icon.png"
          SCRIPT
