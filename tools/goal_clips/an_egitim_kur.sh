#!/bin/bash
# Önemli an modeli haftalık otomatik eğitimi (onemli_anlar_bul_model/an_egitim.py) için launchd işi:
# her Pazartesi 05:00, ~/ligmasasi-uretim/guncel'den. Kaldırmak: launchctl unload <plist> && rm <plist>
set -euo pipefail
PLIST="$HOME/Library/LaunchAgents/com.ligmasasi.an-egitim.plist"
PY="$HOME/Library/Application Support/LigMasasi/goal-clips-venv/bin/python"
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>com.ligmasasi.an-egitim</string>
  <key>EnvironmentVariables</key><dict>
    <key>PATH</key><string>/opt/homebrew/bin:/usr/bin:/bin</string>
    <key>PYTHONWARNINGS</key><string>ignore</string>
  </dict>
  <key>ProgramArguments</key><array>
    <string>$PY</string><string>-m</string><string>onemli_anlar_bul_model.an_egitim</string>
  </array>
  <key>WorkingDirectory</key><string>$HOME/ligmasasi-uretim/guncel/tools/goal_clips</string>
  <key>StartCalendarInterval</key><dict><key>Weekday</key><integer>1</integer><key>Hour</key><integer>5</integer><key>Minute</key><integer>0</integer></dict>
  <key>Nice</key><integer>10</integer>
  <key>LowPriorityIO</key><true/>
  <key>StandardOutPath</key><string>$HOME/Library/Logs/ligmasasi-an-egitim.log</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/ligmasasi-an-egitim.log</string>
</dict></plist>
PL
launchctl unload "$PLIST" 2>/dev/null || true
launchctl load "$PLIST"
echo "kuruldu: $PLIST (Pazartesi 05:00)"
