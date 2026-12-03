name: Emulator - Spoof Device + Install Bluesky

on:
  push:
    branches: [ main ]
  workflow_dispatch:
    inputs:
      device:
        description: "Device to spoof"
        type: choice
        default: "Infinix Smart 8 Plus"
        options:
          - "Infinix Smart 8 Plus"
          - "Infinix Hot 40 Pro"
          - "Infinix Note 30"
          - "Samsung Galaxy S24 Ultra"
          - "Samsung Galaxy S23"
          - "Samsung Galaxy A54 5G"
          - "Samsung Galaxy A15"
          - "Samsung Galaxy M34 5G"
          - "vivo V29"
          - "vivo V27"
          - "vivo Y36"
          - "vivo Y27"
          - "vivo X90 Pro"
      build_number:
        description: "Optional: override Build number (leave empty to use the preset; avoid | and &)"
        required: false
        default: ""

jobs:
  install-bluesky:
    runs-on: ubuntu-latest
    timeout-minutes: 30
    env:
      CHOICE: ${{ github.event.inputs.device || 'Infinix Smart 8 Plus' }}
      BUILD_OVERRIDE: ${{ github.event.inputs.build_number }}
      RCLONE_REMOTE: mega
      MEGA_FOLDER: blueskyapk
      MEGA_FILE: bluesky-backup.zip

    steps:
      - name: Checkout
        uses: actions/checkout@v4

      - name: Resolve device profile
        run: |
          case "$CHOICE" in
            "Infinix Smart 8 Plus")     P="Infinix Smart 8 Plus|Infinix Smart 8 Plus|Infinix|INFINIX|X6526-H894A-U-GL-240115V1|X6526-GL|Infinix-X6526|720|1612|270" ;;
            "Infinix Hot 40 Pro")       P="Infinix Hot 40 Pro|Infinix Hot 40 Pro|Infinix|INFINIX|X6837-H8917ABCD-U-GL-240102V1|X6837-GL|Infinix-X6837|1080|2460|400" ;;
            "Infinix Note 30")          P="Infinix Note 30|Infinix Note 30|Infinix|INFINIX|X6833B-H8915-U-GL-231010V1|X6833B-GL|Infinix-X6833B|1080|2460|400" ;;
            "Samsung Galaxy S24 Ultra") P="Galaxy S24 Ultra|SM-S928B|samsung|samsung|UP1A.231005.007.S928BXXU1AXBA|e3qxxx|e3q|1080|2340|420" ;;
            "Samsung Galaxy S23")       P="Galaxy S23|SM-S911B|samsung|samsung|TP1A.220624.014.S911BXXU2BWLA|dm1qxxx|dm1q|1080|2340|420" ;;
            "Samsung Galaxy A54 5G")    P="Galaxy A54 5G|SM-A546E|samsung|samsung|TP1A.220624.014.A546EXXU5CXA1|a54xnsxx|a54x|1080|2340|400" ;;
            "Samsung Galaxy A15")       P="Galaxy A15|SM-A155F|samsung|samsung|UP1A.231005.007.A155FXXU2AXB1|a15xx|a15|1080|2340|400" ;;
            "Samsung Galaxy M34 5G")    P="Galaxy M34 5G|SM-M346B|samsung|samsung|TP1A.220624.014.M346BXXU3AWK1|m34xnsxx|m34x|1080|2340|400" ;;
            "vivo V29")                 P="vivo V29|V2250|vivo|vivo|V2250_A_1.9.12.1|V2250|V2250|1080|2400|400" ;;
            "vivo V27")                 P="vivo V27|V2231|vivo|vivo|V2231_A_1.8.6.3|V2231|V2231|1080|2400|400" ;;
            "vivo Y36")                 P="vivo Y36|V2247|vivo|vivo|V2247_A_1.5.10.2|V2247|V2247|1080|2408|400" ;;
            "vivo Y27")                 P="vivo Y27|V2249|vivo|vivo|V2249_A_1.4.8.1|V2249|V2249|1080|2388|400" ;;
            "vivo X90 Pro")             P="vivo X90 Pro|V2242|vivo|vivo|V2242_A_1.9.7.4|V2242|V2242|1080|2400|420" ;;
            *) echo "Unknown device: $CHOICE"; exit 1 ;;
          esac
          IFS='|' read -r MARKET MODEL BRAND MANUF BUILD PNAME CODE W H D <<< "$P"
          if [ -n "${BUILD_OVERRIDE:-}" ]; then BUILD="$BUILD_OVERRIDE"; fi
          {
            echo "DEVICE_MARKET=$MARKET"
            echo "DEVICE_MODEL=$MODEL"
            echo "DEVICE_BRAND=$BRAND"
            echo "DEVICE_MANUF=$MANUF"
            echo "DEVICE_BUILD=$BUILD"
            echo "DEVICE_PNAME=$PNAME"
            echo "DEVICE_CODE=$CODE"
            echo "SCREEN_W=$W"
            echo "SCREEN_H=$H"
            echo "SCREEN_DPI=$D"
            echo "SWIPE_X=$((W/2))"
            echo "SWIPE_Y1=$((H*92/100))"
            echo "SWIPE_Y2=$((H*25/100))"
          } >> "$GITHUB_ENV"
          echo "Selected: $CHOICE -> $P (build: $BUILD)"

      - name: Enable KVM
        run: |
          echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' | sudo tee /etc/udev/rules.d/99-kvm4all.rules
          sudo udevadm control --reload-rules
          sudo udevadm trigger --name-match=kvm

      - name: Install rclone
        run: |
          curl -fsSL https://rclone.org/install.sh | sudo bash
          rclone version

      - name: Download Bluesky APK from Mega (rclone)
        env:
          RCLONE_CONF: ${{ secrets.RCLONE_CONF }}
        run: |
          mkdir -p ~/.config/rclone apk
          printf '%s' "$RCLONE_CONF" > ~/.config/rclone/rclone.conf
          rclone copy "${RCLONE_REMOTE}:${MEGA_FOLDER}/${MEGA_FILE}" apk/ -v
          ls -l apk
          unzip -o "apk/${MEGA_FILE}" -d apk/bluesky
          echo "== Extracted files =="
          find apk/bluesky -type f \( -name '*.apk' -o -name 'version.txt' \)
          cat "$(find apk/bluesky -name version.txt | head -n1)" 2>/dev/null || true

      - name: Create helper scripts
        run: |
          mkdir -p scripts

          # ---------- AVD hardware identity ----------
          cat > scripts/patch-avd.sh <<'SCRIPT'
          #!/usr/bin/env bash
          set -uo pipefail
          CFG="$HOME/.android/avd/test.avd/config.ini"
          [ -f "$CFG" ] || { echo "AVD config not found: $CFG"; exit 0; }
          setkey() {
            if grep -q "^$1=" "$CFG"; then sed -i "s|^$1=.*|$1=$2|" "$CFG"; else echo "$1=$2" >> "$CFG"; fi
          }
          setkey hw.device.manufacturer "$DEVICE_MANUF"
          setkey hw.device.name "$DEVICE_MARKET"
          setkey hw.lcd.width "$SCREEN_W"
          setkey hw.lcd.height "$SCREEN_H"
          setkey hw.lcd.density "$SCREEN_DPI"
          echo "== Patched AVD config =="
          grep -E '^(hw.device|hw.lcd)' "$CFG"
          SCRIPT

          # ---------- build.prop spoof ----------
          cat > scripts/set-model.sh <<'SCRIPT'
          #!/usr/bin/env bash
          set -uo pipefail

          MODEL="${1:-Infinix Smart 8 Plus}"
          BRAND="${2:-Infinix}"
          MANUF="${3:-INFINIX}"
          BUILD="${4:-X6526-H894A-U-GL-240115V1}"
          PNAME="${5:-X6526-GL}"
          CODE="${6:-Infinix-X6526}"
          MARKET="${7:-$MODEL}"
          FP="${BRAND}/${PNAME}/${CODE}:13/TP1A.220624.014/${BUILD}:user/release-keys"

          wait_boot() {
            sleep 10
            local n=0
            until [ "$(timeout 10 adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; do
              adb reconnect offline >/dev/null 2>&1 || true
              sleep 5; n=$((n+1))
              if [ "$n" -gt 60 ]; then echo "boot timeout"; adb devices; return 1; fi
            done
            sleep 5
          }

          echo "== Patching: $MARKET / $MODEL / $BRAND / $MANUF / build $BUILD / $PNAME / $CODE =="

          cat > /tmp/patch.sh <<EOF
          for f in \$(find /system /system_ext /product /vendor /odm -maxdepth 3 -type f -name build.prop 2>/dev/null); do
            sed -i -E \\
              -e 's|^(ro\.product\.([a-z_]+\.)?model)=.*|\1=${MODEL}|' \\
              -e 's|^(ro\.product\.([a-z_]+\.)?brand)=.*|\1=${BRAND}|' \\
              -e 's|^(ro\.product\.([a-z_]+\.)?manufacturer)=.*|\1=${MANUF}|' \\
              -e 's|^(ro\.product\.([a-z_]+\.)?name)=.*|\1=${PNAME}|' \\
              -e 's|^(ro\.product\.([a-z_]+\.)?device)=.*|\1=${CODE}|' \\
              -e 's|^(ro\.product\.([a-z_]+\.)?marketname)=.*|\1=${MARKET}|' \\
              -e 's|^(ro\.build\.display\.id)=.*|\1=${BUILD}|' \\
              -e 's|^(ro\.build\.fingerprint)=.*|\1=${FP}|' \\
              -e 's|^(ro\.build\.description)=.*|\1=${PNAME}-user 13 TP1A.220624.014 ${BUILD} release-keys|' \\
              "\$f"
            grep -H -E '^ro\.product\.([a-z_]+\.)?(model|brand|manufacturer|name|device|marketname)=|^ro\.build\.(display\.id|fingerprint)=' "\$f"
          done
          grep -q '^ro\.product\.marketname=' /system/build.prop || echo "ro.product.marketname=${MARKET}" >> /system/build.prop
          echo "source_order: \$(getprop ro.product.property_source_order)"
          EOF

          adb root; sleep 3
          adb disable-verity
          adb reboot; wait_boot || exit 1
          adb root; sleep 3
          adb remount || { echo "remount failed"; exit 1; }

          adb push /tmp/patch.sh /data/local/tmp/patch.sh
          echo "== Files patched =="
          adb shell sh /data/local/tmp/patch.sh

          adb reboot; wait_boot || exit 1

          echo "== Result =="
          adb shell getprop ro.product.model
          adb shell getprop ro.product.brand
          adb shell getprop ro.product.manufacturer
          adb shell getprop ro.product.name
          adb shell getprop ro.product.device
          adb shell getprop ro.build.display.id
          adb shell getprop ro.build.fingerprint
          SCRIPT

          # ---------- Install Bluesky split APKs + icon screenshot ----------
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

          if ! adb install-multiple -r -d "${APKS[@]}"; then
            echo "Full install failed (no ARM support on this image). Retrying without the ARM split."
            mapfile -t APKS2 < <(ls "$APKDIR"/*.apk | grep -v -E 'armeabi|arm64')
            adb install-multiple -r -d "${APKS2[@]}" || { echo "INSTALL FAILED"; exit 1; }
          fi

          echo "== Installed Bluesky packages =="
          adb shell pm list packages | tr -d '\r' | grep -i -E 'bluesky|bsky' | tee "$OUT/bluesky_package.txt"

          adb shell input keyevent KEYCODE_HOME
          sleep 3
          adb shell input swipe "$SWIPE_X" "$SWIPE_Y1" "$SWIPE_X" "$SWIPE_Y2" 300
          sleep 4
          adb exec-out screencap -p > "$OUT/bluesky_installed_icon.png"
          SCRIPT

          chmod +x scripts/*.sh

      - name: Start Emulator, Spoof, Install Bluesky
        uses: reactivecircus/android-emulator-runner@v2
        with:
          api-level: 33
          target: google_apis
          arch: x86_64
          profile: pixel_6
          ram-size: 4096M
          disk-size: 8G
          cores: 2
          pre-emulator-launch-script: |
            bash scripts/patch-avd.sh
          emulator-options: -no-window -gpu swiftshader_indirect -noaudio -no-boot-anim -no-snapshot -no-metrics -writable-system
          disable-animations: true
          script: |
            mkdir -p screenshots

            timeout 900 bash scripts/set-model.sh "$DEVICE_MODEL" "$DEVICE_BRAND" "$DEVICE_MANUF" "$DEVICE_BUILD" "$DEVICE_PNAME" "$DEVICE_CODE" "$DEVICE_MARKET" 2>&1 | tee screenshots/set_model_log.txt || echo "Model patch failed, continuing"
            adb shell "settings put global device_name '$DEVICE_MARKET'" || true

            adb shell wm size ${SCREEN_W}x${SCREEN_H}
            adb shell wm density ${SCREEN_DPI}
            adb shell settings put global stay_on_while_plugged_in 7
            adb shell settings put global hide_error_dialogs 1
            adb shell input keyevent KEYCODE_WAKEUP
            adb shell input keyevent 82
            adb shell input keyevent KEYCODE_HOME
            sleep 10

            bash scripts/install-bluesky.sh 2>&1 | tee screenshots/install_log.txt

            adb shell getprop ro.product.model > screenshots/model.txt
            adb shell getprop ro.product.brand >> screenshots/model.txt
            ls -l screenshots

      - name: Upload Screenshots
        if: always()
        uses: actions/upload-artifact@v4
        with:
          name: bluesky-install
          path: screenshots/
          if-no-files-found: warn
          retention-days: 7
