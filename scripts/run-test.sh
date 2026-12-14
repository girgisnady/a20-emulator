#!/usr/bin/env bash
# محاكي أندرويد 9 بمقاس جالكسي A20 (720x1560 / 268dpi)
# يثبّت APK، يفتحه، ويصوّر: screenshot + فيديو + logcat.
set -uo pipefail

OUT="${OUT_DIR:-out}"
mkdir -p "$OUT"
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/usr/local/lib/android/sdk}}"
IMAGE="system-images;android-28;google_apis;x86_64"
AVD="a20"
W=720
H=1560
DPI=268

log() { echo "[$(date +%H:%M:%S)] $*"; }

SDKMANAGER="$SDK/cmdline-tools/latest/bin/sdkmanager"
AVDMANAGER="$SDK/cmdline-tools/latest/bin/avdmanager"
[ -x "$SDKMANAGER" ] || SDKMANAGER="$(command -v sdkmanager || true)"
[ -x "$AVDMANAGER" ] || AVDMANAGER="$(command -v avdmanager || true)"
EMULATOR="$SDK/emulator/emulator"
[ -x "$EMULATOR" ] || EMULATOR="$(command -v emulator || true)"
ADB="$SDK/platform-tools/adb"
[ -x "$ADB" ] || ADB="$(command -v adb || true)"
if [ -z "$ADB" ] || [ ! -x "$ADB" ]; then
  echo "مفيش adb في الـSDK ولا في PATH"
  ls -l "$SDK" || true
  exit 1
fi
adb() { "$ADB" "$@"; }
log "adb=$ADB"

log "SDK=$SDK"
log "sdkmanager=$SDKMANAGER"
log "avdmanager=$AVDMANAGER"
log "emulator=$EMULATOR"

log "1/6 تنزيل مكونات SDK"
(yes 2>/dev/null || true) | "$SDKMANAGER" --licenses > "$OUT/sdk-licenses.log" 2>&1 || true
"$SDKMANAGER" --install "platform-tools" "emulator" "platforms;android-28" "$IMAGE" > "$OUT/sdk-install.log" 2>&1
if [ $? -ne 0 ]; then
  log "فشل تنزيل مكونات SDK"
  tail -30 "$OUT/sdk-install.log"
  exit 1
fi

EMULATOR="$SDK/emulator/emulator"
[ -x "$EMULATOR" ] || EMULATOR="$(command -v emulator || true)"
log "emulator=$EMULATOR"
if [ -z "$EMULATOR" ] || [ ! -x "$EMULATOR" ]; then
  log "مفيش emulator في الـSDK"
  ls -l "$SDK" || true
  exit 1
fi
ls -l "$SDK/system-images/android-28/google_apis/x86_64/" 2>&1 | head -5 || true

log "2/6 إنشاء الجهاز الوهمي"
AVDDIR="$HOME/.android/avd"
mkdir -p "$AVDDIR"
echo "no" | "$AVDMANAGER" create avd -n "$AVD" -k "$IMAGE" --force --device "Nexus 5" > "$OUT/avd.log" 2>&1
CFG="$AVDDIR/$AVD.avd/config.ini"
if [ ! -f "$CFG" ]; then
  log "avdmanager ما عملش الجهاز — هنعمله بإيدينا"
  cat "$OUT/avd.log"
  rm -rf "$AVDDIR/$AVD.avd"
  mkdir -p "$AVDDIR/$AVD.avd"
  printf 'avd.ini.encoding=UTF-8\npath=%s\npath.rel=avd/%s.avd\ntarget=android-28\n' "$AVDDIR/$AVD.avd" "$AVD" > "$AVDDIR/$AVD.ini"
  cat > "$CFG" <<CFGEOF
AvdId=$AVD
avd.ini.displayname=A20 API28
abi.type=x86_64
hw.cpu.arch=x86_64
hw.cpu.ncore=4
image.sysdir.1=system-images/android-28/google_apis/x86_64/
tag.id=google_apis
tag.display=Google APIs
hw.ramSize=3072
vm.heapSize=512
disk.dataPartition.size=4G
hw.lcd.width=$W
hw.lcd.height=$H
hw.lcd.density=$DPI
hw.lcd.backlight=yes
skin.dynamic=yes
skin.name=${W}x${H}
skin.path=_no_skin
hw.gpu.enabled=yes
hw.gpu.mode=swiftshader_indirect
hw.keyboard=yes
hw.mainKeys=no
hw.sdCard=no
hw.audioInput=no
hw.audioOutput=no
hw.camera.back=emulated
hw.camera.front=emulated
fastboot.forceColdBoot=yes
showDeviceFrame=no
PlayStore.enabled=false
CFGEOF
else
  sed -i -E '/^(hw\.lcd\.(width|height|density)|skin\.|hw\.ramSize|disk\.dataPartition\.size|hw\.gpu\.)/d' "$CFG" || true
  cat >> "$CFG" <<CFGEOF
hw.lcd.width=$W
hw.lcd.height=$H
hw.lcd.density=$DPI
hw.ramSize=3072
disk.dataPartition.size=4096M
hw.gpu.enabled=yes
hw.gpu.mode=swiftshader_indirect
skin.dynamic=yes
skin.name=${W}x${H}
skin.path=_no_skin
CFGEOF
fi
if [ ! -f "$CFG" ]; then
  log "لسه مفيش config.ini — وقفنا"
  exit 1
fi
log "config.ini جاهز"
ls -l "$AVDDIR" || true
cp "$CFG" "$OUT/avd-config.ini"
"$AVDMANAGER" list avd > "$OUT/avd-list.txt" 2>&1 || true
cat "$OUT/avd-list.txt"

log "3/6 تشغيل المحاكي"
adb start-server > /dev/null 2>&1 || true
"$EMULATOR" -avd "$AVD" -no-window -no-audio -no-boot-anim -no-snapshot \
  -gpu swiftshader_indirect -accel on -camera-back emulated -camera-front emulated \
  -netdelay none -netspeed full > "$OUT/emulator.log" 2>&1 &
EMU_PID=$!
adb start-server > /dev/null 2>&1
BOOTED=0
for i in $(seq 1 120); do
  ONLINE="$(adb devices 2>/dev/null | awk '$2=="device"{print $1}' | head -1)"
  if [ -n "$ONLINE" ]; then
    if [ "$(adb -s "$ONLINE" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; then
      BOOTED=1
      break
    fi
  else
    if adb devices 2>/dev/null | grep -q offline; then
      adb reconnect offline > /dev/null 2>&1 || true
    fi
    if [ $((i % 10)) -eq 0 ]; then
      adb kill-server > /dev/null 2>&1 || true
      adb start-server > /dev/null 2>&1 || true
    fi
  fi
  if ! kill -0 "$EMU_PID" 2>/dev/null; then
    log "المحاكي قفل قبل ما يخلص الإقلاع"
    break
  fi
  if [ $((i % 6)) -eq 0 ]; then
    log "لسه بيقلع (محاولة $i) — adb: $(adb devices 2>/dev/null | tail -n +2 | tr '\n' ' ')"
  fi
  sleep 5
done
if [ "$BOOTED" != "1" ]; then
  log "المحاكي ماكملش الإقلاع"
  adb devices -l || true
  tail -120 "$OUT/emulator.log"
  exit 1
fi
log "المحاكي جاهز"

adb shell "wm size ${W}x${H}" > /dev/null 2>&1 || true
adb shell "wm density $DPI" > /dev/null 2>&1 || true
for s in window_animation_scale transition_animation_scale animator_duration_scale; do
  adb shell settings put global "$s" 0 > /dev/null 2>&1 || true
done
adb shell wm dismiss-keyguard > /dev/null 2>&1 || true
adb shell input keyevent 82 > /dev/null 2>&1 || true
sleep 3
{
  echo "android_release=$(adb shell getprop ro.build.version.release | tr -d '\r')"
  echo "sdk=$(adb shell getprop ro.build.version.sdk | tr -d '\r')"
  echo "abi=$(adb shell getprop ro.product.cpu.abi | tr -d '\r')"
  adb shell wm size | tr -d '\r'
  adb shell wm density | tr -d '\r'
} > "$OUT/device.txt" 2>/dev/null || true
adb exec-out screencap -p > "$OUT/00-home.png" 2>/dev/null || true

APK=""
PKG="${PACKAGE:-}"
if [ -n "${APK_URL:-}" ]; then
  log "تنزيل APK من الرابط"
  curl -fsSL --retry 3 --retry-delay 2 -o "$OUT/app.apk" "$APK_URL" || { log "فشل تنزيل الـAPK"; exit 1; }
  APK="$OUT/app.apk"
else
  APK="$(find apk -maxdepth 1 -iname '*.apk' 2>/dev/null | head -1)"
fi

if [ -z "$APK" ]; then
  log "مفيش APK — اتصرّفنا الشاشة الرئيسية بس"
  echo "none" > "$OUT/package.txt"
else
  log "4/6 تثبيت $APK"
  AAPT="$(ls -d "$SDK"/build-tools/*/aapt2 2>/dev/null | tail -1)"
  if [ -z "$PKG" ] && [ -n "$AAPT" ]; then
    PKG="$("$AAPT" dump badging "$APK" 2>/dev/null | sed -n "s/^package: name='\([^']*\)'.*/\1/p" | head -1)"
  fi
  log "الحزمة: ${PKG:-مش معروفة}"
  echo "${PKG:-unknown}" > "$OUT/package.txt"
  adb install -r -g "$APK" > "$OUT/install.log" 2>&1 || { log "التثبيت فشل"; tail -20 "$OUT/install.log"; }

  # ---------- تفعيل الصلاحيات تلقائي ----------
  PERMS="$OUT/permissions.txt"
  : > "$PERMS"
  if [ -n "$PKG" ]; then
    MAN="$OUT/manifest.xml"
    APKAN="$SDK/cmdline-tools/latest/bin/apkanalyzer"
    if [ -x "$APKAN" ]; then
      "$APKAN" manifest print "$APK" > "$MAN" 2> "$OUT/manifest.err" || true
    fi
    PLIST="$OUT/perm-list.txt"
    : > "$PLIST"
    if [ -s "$MAN" ] && [ -f scripts/parse-manifest.py ]; then
      python3 scripts/parse-manifest.py "$MAN" "$PKG" > "$PLIST" 2> "$OUT/perm-parse.err" || true
    else
      echo "لا يوجد مانيفست مقروء — تخطينا تفعيل الصلاحيات" >> "$PERMS"
    fi

    LISTENERS="$(grep '^LISTENER=' "$PLIST" 2>/dev/null | cut -d= -f2- | tr '\n' ' ')"
    ACCESS="$(grep '^ACCESSIBILITY=' "$PLIST" 2>/dev/null | cut -d= -f2- | tr '\n' ' ')"

    if [ -z "$LISTENERS" ]; then
      echo "صلاحية قراءة الإشعارات: مش موجودة في التطبيق" >> "$PERMS"
    fi
    for c in $LISTENERS; do
      if adb shell cmd notification allow_listener "$c" > /dev/null 2>&1; then
        echo "OK listener $c" >> "$PERMS"
      else
        echo "FAIL listener $c" >> "$PERMS"
      fi
    done

    if [ -z "$ACCESS" ]; then
      echo "خدمة إمكانية الوصول (قراية الشاشة): مش موجودة في التطبيق" >> "$PERMS"
    fi
    for c in $ACCESS; do
      CUR="$(adb shell settings get secure enabled_accessibility_services 2>/dev/null | tr -d '\r')"
      if [ "$CUR" = "null" ] || [ -z "$CUR" ]; then
        NEW="$c"
      else
        case ":$CUR:" in
          *":$c:"*) NEW="$CUR" ;;
          *) NEW="$CUR:$c" ;;
        esac
      fi
      if adb shell settings put secure enabled_accessibility_services "$NEW" > /dev/null 2>&1 \
         && adb shell settings put secure accessibility_enabled 1 > /dev/null 2>&1; then
        echo "OK accessibility $c" >> "$PERMS"
      else
        echo "FAIL accessibility $c" >> "$PERMS"
      fi
    done

    DECLARED="$(grep '^PERM=' "$PLIST" 2>/dev/null | cut -d= -f2-)"
    for p in \
      android.permission.CAMERA android.permission.RECORD_AUDIO \
      android.permission.READ_EXTERNAL_STORAGE android.permission.WRITE_EXTERNAL_STORAGE \
      android.permission.READ_CONTACTS android.permission.WRITE_CONTACTS \
      android.permission.READ_SMS android.permission.SEND_SMS \
      android.permission.READ_PHONE_STATE android.permission.CALL_PHONE \
      android.permission.READ_CALL_LOG \
      android.permission.ACCESS_FINE_LOCATION android.permission.ACCESS_COARSE_LOCATION \
      android.permission.POST_NOTIFICATIONS \
      android.permission.READ_MEDIA_IMAGES android.permission.READ_MEDIA_VIDEO android.permission.READ_MEDIA_AUDIO \
      android.permission.READ_CALENDAR android.permission.WRITE_CALENDAR \
      android.permission.BODY_SENSORS ; do
      if printf '%s\n' "$DECLARED" | grep -qx "$p"; then
        if adb shell pm grant "$PKG" "$p" > /dev/null 2>&1; then
          echo "OK perm $p" >> "$PERMS"
        else
          echo "FAIL perm $p" >> "$PERMS"
        fi
      fi
    done
    log "الصلاحيات:"
    cat "$PERMS"
  fi

  log "5/6 فتح التطبيق"
  if [ -n "$PKG" ]; then
    adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 > "$OUT/launch.log" 2>&1 || true
    sleep 2
    ACT="$(adb shell cmd package resolve-activity --brief "$PKG" 2>/dev/null | tail -1 | tr -d '\r')"
    case "$ACT" in
      */*) adb shell am start -n "$ACT" >> "$OUT/launch.log" 2>&1 || true ;;
    esac
  fi
  sleep "${WAIT_SECONDS:-15}"
  adb exec-out screencap -p > "$OUT/10-app.png" 2>/dev/null || true
  adb shell dumpsys window 2>/dev/null | grep -E 'mCurrentFocus|mFocusedApp' > "$OUT/focus.txt" || true
  cat "$OUT/focus.txt" 2>/dev/null || true

  if [ -n "${KEYS_SCRIPT:-}" ]; then
    log "تنفيذ أوامر على الجهاز: $KEYS_SCRIPT"
    adb shell "$KEYS_SCRIPT" > "$OUT/keys.log" 2>&1 || true
    sleep "${KEYS_WAIT:-3}"
    adb exec-out screencap -p > "$OUT/30-after-keys.png" 2>/dev/null || true
    for f in $(adb shell "ls /sdcard/step*.png 2>/dev/null" | tr -d '\r'); do
      adb pull "$f" "$OUT/$(basename "$f")" > /dev/null 2>&1 || true
    done
    adb shell dumpsys window 2>/dev/null | grep -E 'mCurrentFocus|mFocusedApp' >> "$OUT/keys.log" || true
    adb shell dumpsys activity activities 2>/dev/null | grep -E 'ResumedActivity' | head -5 >> "$OUT/keys.log" || true
    cat "$OUT/keys.log"
  fi

  V="${VIDEO_SECONDS:-0}"
  if [ "$V" -gt 0 ] 2>/dev/null; then
    log "تسجيل فيديو $V ثانية"
    adb shell screenrecord --bit-rate 4000000 --time-limit "$V" /sdcard/demo.mp4 > /dev/null 2>&1 &
    SR=$!
    sleep $((V + 5))
    wait $SR 2>/dev/null || true
    adb pull /sdcard/demo.mp4 "$OUT/demo.mp4" > /dev/null 2>&1 || true
    adb exec-out screencap -p > "$OUT/20-after-video.png" 2>/dev/null || true
  fi
fi

# ---------- تشخيص: بيانات التطبيق (لو الصورة بتسمح بـadb root) ----------
if [ -n "$PKG" ]; then
  adb root > "$OUT/root.log" 2>&1 || true
  sleep 2
  adb wait-for-device > /dev/null 2>&1 || true
  adb shell "id" >> "$OUT/root.log" 2>&1 || true
  adb shell "ls -la /data/data/$PKG/shared_prefs /data/data/$PKG/files 2>&1" > "$OUT/prefs-list.txt" 2>&1 || true
  adb shell "cat /data/data/$PKG/shared_prefs/*.xml 2>&1" > "$OUT/prefs.xml" 2>&1 || true
  cat "$OUT/root.log"
  cat "$OUT/prefs-list.txt"
fi

log "6/6 اللوج"
adb logcat -d > "$OUT/logcat.txt" 2>/dev/null || true
if grep -q "FATAL EXCEPTION" "$OUT/logcat.txt" 2>/dev/null; then
  awk '/FATAL EXCEPTION/{f=1} f' "$OUT/logcat.txt" | head -100 > "$OUT/crash.txt"
  log "فيه كراش — شوف crash.txt"
else
  log "مفيش كراش في اللوج"
fi
adb emu kill > /dev/null 2>&1 || true

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    echo "## نتيجة تجربة المحاكي"
    echo ""
    echo '```'
    cat "$OUT/device.txt" 2>/dev/null || true
    echo "package: ${PKG:-none}"
    cat "$OUT/focus.txt" 2>/dev/null || true
    echo "--- permissions ---"
    cat "$OUT/permissions.txt" 2>/dev/null || true
    echo '```'
    if [ -f "$OUT/crash.txt" ]; then
      echo ""
      echo "**فيه كراش** — التفاصيل في crash.txt"
    else
      echo ""
      echo "مفيش كراش في اللوج"
    fi
  } >> "$GITHUB_STEP_SUMMARY"
fi

ls -la "$OUT"
