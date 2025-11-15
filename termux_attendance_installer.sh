#!/usr/bin/env bash
# Termux Attendance Monitoring installer & menu
# Saves: app.py, templates/index.html, styles.css and this menu script
# Usage: chmod +x termux_attendance_installer.sh && ./termux_attendance_installer.sh

set -e
WORKDIR="$PWD/attendance_monitor"
mkdir -p "$WORKDIR"
cd "$WORKDIR"

echo "Creating files in: $WORKDIR"

# Create register and database files
cat > register.csv <<'CSV'
#id,name
CSV

for f in thanksgiving.txt worship.txt prayer_meeting.txt; do
  touch "$f"
done

# Flask app
cat > app.py <<'PY'
from flask import Flask, render_template, request, jsonify
import csv, time, os
from datetime import datetime

EVENT = os.environ.get('ATT_EVENT', 'thanksgiving')
REGISTER_FILE = 'register.csv'
EVENT_FILES = {
    '1': 'thanksgiving.txt',
    '2': 'worship.txt',
    '3': 'prayer_meeting.txt'
}

app = Flask(__name__)

def load_register():
    data = {}
    if not os.path.exists(REGISTER_FILE):
        return data
    with open(REGISTER_FILE, newline='') as f:
        reader = csv.DictReader([l for l in f if not l.startswith('#')])
        for r in reader:
            rid = r.get('id')
            name = r.get('name')
            if rid:
                data[rid.strip()] = name.strip()
    return data

@app.route('/')
def index():
    ev = request.args.get('ev', EVENT)
    return render_template('index.html', event=ev)

@app.route('/scan', methods=['POST'])
def scan():
    data = request.get_json(force=True)
    uid = data.get('id')
    ev = data.get('event', EVENT)
    if not uid:
        return jsonify({'ok': False, 'error': 'no id'}), 400
    reg = load_register()
    name = reg.get(uid, 'UNKNOWN')
    ts = datetime.now().strftime('%Y-%m-%d %H:%M:%S')
    fn = EVENT_FILES.get(ev, 'thanksgiving.txt')
    line = f"{ts},{uid},{name}\n"
    with open(fn, 'a') as f:
        f.write(line)
    return jsonify({'ok': True, 'saved': line})

if __name__ == '__main__':
    # host 0.0.0.0 so other devices on LAN can connect
    app.run(host='0.0.0.0', port=5000)
PY

# HTML template with html5-qrcode scanner (CDN)
mkdir -p templates static
cat > templates/index.html <<'HTML'
<!doctype html>
<html>
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>Attendance Scanner - {{ event }}</title>
  <style>
    /* Minimal futuristic modern styling */
    body{font-family:Inter,system-ui,Segoe UI,Roboto,Arial;margin:0;background:linear-gradient(135deg,#0f172a,#00101a);color:#e6f7ff;display:flex;flex-direction:column;min-height:100vh}
    header{padding:16px;text-align:center}
    h1{margin:0;font-size:20px;letter-spacing:1px}
    main{flex:1;display:flex;gap:20px;align-items:center;justify-content:center;padding:16px}
    .panel{background:rgba(255,255,255,0.03);padding:18px;border-radius:12px;box-shadow:0 8px 30px rgba(2,6,23,0.6);width:100%;max-width:900px}
    #reader{width:100%;max-width:540px;margin:auto}
    .info{margin-top:12px;font-size:14px;opacity:0.9}
    footer{padding:12px;text-align:center;font-size:12px;opacity:0.7}
    button{background:#06b6d4;border:none;padding:10px 14px;border-radius:8px;color:#022;cursor:pointer;font-weight:600}
  </style>
  <script src="https://unpkg.com/html5-qrcode@2.3.8/minified/html5-qrcode.min.js"></script>
</head>
<body>
  <header>
    <h1>Attendance — {{ event | capitalize }}</h1>
  </header>
  <main>
    <div class="panel">
      <div id="reader"></div>
      <div class="info">Point the camera to a QR code containing the user ID only (plain text).<br/>Scanned ID will be saved to the server for the <strong>{{ event }}</strong> event.</div>
      <div style="text-align:center;margin-top:12px">
        <button id="stopBtn">Stop Scanner</button>
      </div>
      <div id="result" style="margin-top:12px;font-family:monospace"></div>
    </div>
  </main>
  <footer>Designed for Termux • Local & optional public URL</footer>

<script>
const event = new URLSearchParams(location.search).get('ev') || '{{ event }}';
const resultEl = document.getElementById('result');
const html5QrCode = new Html5Qrcode("reader");

function onScanSuccess(decodedText, decodedResult) {
  // decodedText is the ID
  resultEl.textContent = `Scanned: ${decodedText} — sending...`;
  fetch('/scan', {
    method: 'POST',
    headers: {'Content-Type':'application/json'},
    body: JSON.stringify({id: decodedText.trim(), event: event})
  }).then(r=>r.json()).then(j=>{
    if(j.ok) resultEl.textContent = `Saved: ${j.saved}`;
    else resultEl.textContent = `Server error`;
  }).catch(e=>resultEl.textContent = 'Network error: '+e);
}

function onScanFailure(error) {
  // ignore frequent failures
}

Html5Qrcode.getCameras().then(cameras => {
  if (cameras && cameras.length) {
    const camId = cameras[0].id;
    html5QrCode.start(camId, {fps:10, qrbox:250}, onScanSuccess, onScanFailure).catch(err=>{
      resultEl.textContent = 'Camera start error: '+err;
    });
  } else {
    resultEl.textContent = 'No camera found';
  }
}).catch(err=> resultEl.textContent='Camera permission error: '+err);

document.getElementById('stopBtn').addEventListener('click', ()=>{
  html5QrCode.stop().then(()=>resultEl.textContent='Scanner stopped').catch(e=>console.error(e));
});
</script>
</body>
</html>
HTML

# Menu script (this file)
cat > menu.sh <<'MENU'
#!/usr/bin/env bash
# Simple menu to register users and start the web QR scanner for events
BASE="$PWD"
REGISTER="$BASE/register.csv"

function show_list(){
  echo "\nRegistered users (id,name):"
  if [ ! -s "$REGISTER" ]; then
    echo "  (no registered users yet)"
    return
  fi
  awk -F, '!/^#/ && NF>=2{print "  " $1 "," $2}' "$REGISTER"
}

function add_user(){
  read -p "Enter user ID (no spaces): " uid
  read -p "Enter full name: " name
  if [ -z "$uid" ] || [ -z "$name" ]; then
    echo "ID and name required"
    return
  fi
  # append to CSV
  if grep -q "^$uid," "$REGISTER" 2>/dev/null; then
    echo "ID already registered. Overwrite? (y/N)"
    read a
    if [[ "$a" =~ ^[Yy]$ ]]; then
      # remove old
      grep -v "^$uid," "$REGISTER" > "$REGISTER.tmp" && mv "$REGISTER.tmp" "$REGISTER"
    else
      return
    fi
  fi
  echo "$uid,$name" >> "$REGISTER"
  echo "Saved: $uid,$name"
}

function start_server_for_event(){
  ev=$1
  case $ev in
    2) EKEY=1; ENAME=thanksgiving;;
    3) EKEY=2; ENAME=worship;;
    4) EKEY=3; ENAME=prayer_meeting;;
    *) echo "bad"; return;;
  esac

  echo "Starting Flask server for: $ENAME"
  # run in background
  export ATT_EVENT=$ENAME
  nohup python3 "$BASE/app.py" > flask.log 2>&1 &
  FLASK_PID=$!
  sleep 1
  echo "Flask PID: $FLASK_PID"

  # show LAN IP
  IP=$(ip -o -4 addr show wlan0 2>/dev/null | awk '{print $4}' | cut -d/ -f1 || true)
  if [ -z "$IP" ]; then
    # fallback to any interface
    IP=$(hostname -I 2>/dev/null | awk '{print $1}' || echo '127.0.0.1')
  fi
  echo "Local URL: http://$IP:5000/?ev=$EKEY"

  # Attempt to start ngrok if available
  if command -v ngrok >/dev/null 2>&1; then
    echo "ngrok found — starting public tunnel..."
    ngrok http 5000 > ngrok.log 2>&1 &
    sleep 2
    # try to extract public URL from ngrok API
    if command -v curl >/dev/null 2>&1; then
      NG_URL=$(curl --silent http://127.0.0.1:4040/api/tunnels 2>/dev/null | sed -n "s/.*\"public_url\":\"\([^\"]*\)\".*/\1/p" | head -n1)
      if [ -n "$NG_URL" ]; then
        echo "Public URL: $NG_URL/?ev=$EKEY"
      else
        echo "ngrok started but public URL not available. See ngrok.log"
      fi
    else
      echo "Started ngrok — but 'curl' is missing to fetch the public URL. Install curl or check ngrok dashboard."
    fi
  else
    echo "ngrok not found. Install ngrok to get a public URL (https://ngrok.com)."
  fi

  echo "Server running — press ENTER to stop"
  read -r
  echo "Stopping server..."
  kill $FLASK_PID 2>/dev/null || true
  pkill -f ngrok 2>/dev/null || true
}

# Main loop
while true; do
  cat <<EOF

Attendance Menu
1. List
2. Thanksgiving
3. Worship
4. Prayer Meeting
5. Exit

EOF
  read -p "Choose option: " opt
  case $opt in
    1) show_list ;;
    2|3|4) start_server_for_event $opt ;;
    5) echo "Goodbye"; exit 0 ;;
    *) echo "Invalid" ;;
  esac
done
MENU

# Make menu executable
chmod +x menu.sh

cat > README.txt <<'MD'
Termux Attendance Monitor

Files created in this folder:
 - menu.sh         # run this in termux to manage users & start servers
 - app.py          # flask web server
 - templates/index.html  # QR scanner web page
 - register.csv    # user id,name CSV (header starts with '#')
 - thanksgiving.txt, worship.txt, prayer_meeting.txt  # attendance logs

Requirements (install in Termux):
 pkg update && pkg install python git curl -y
 pip install flask

Optional: ngrok (for public URL)
 - download ngrok and put it in PATH, or install pyngrok

How to use:
 1) Run: ./menu.sh
 2) Choose 1 to list users or add users (option inside menu)
 3) Choose option 2/3/4 to start the scanner for that event. The script will start the flask server and show a local URL (and ngrok public URL if available).
 4) Open the shown URL from another device or the phone browser (http://<your_ip>:5000/?ev=1)
 5) Scan a QR code that contains only the user's ID (plain text). The server will append "timestamp,id,name" into the event's txt file.

Design notes: modern/futuristic look on the web page, minimal footprint, all attendance stored as text files for easy access on your phone.

MD

echo "Installation complete. Run: cd $WORKDIR && ./menu.sh"
