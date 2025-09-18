from flask import Flask, request, jsonify
from flask_cors import CORS
import subprocess
import os

app = Flask(__name__)
CORS(app)  # enable cross-origin requests (useful for a browser-based UI)

# === CONFIG ===
TERRAFORM_DIR = "/home/SandhataVf/terraform/aks_acr"  # <<-- update to your TF code directory
TF_BIN = "/usr/bin/terraform"
SUBPROCESS_TIMEOUT = int(os.environ.get("TF_TIMEOUT", 3600))  # seconds

# helper to run terraform commands
def run_terraform_cmd(args):
    try:
        proc = subprocess.run(
            [TF_BIN] + args,
            cwd=TERRAFORM_DIR,
            capture_output=True,
            text=True,
            timeout=SUBPROCESS_TIMEOUT
        )
        return proc.returncode, proc.stdout, proc.stderr
    except subprocess.TimeoutExpired as te:
        return 124, "", f"Timeout after {SUBPROCESS_TIMEOUT}s: {str(te)}"
    except Exception as e:
        return 1, "", str(e)

@app.route('/')
def home():
    return "Flask API is running. Use POST /deploy."

@app.route('/deploy', methods=['POST'])
def deploy():
    data = request.get_json(silent=True) or {}
    action = data.get("action", "apply")
    if action not in ("apply", "destroy"):
        return jsonify({"status": "failed", "error": "Invalid action. Use 'apply' or 'destroy'."}), 400

    # Run terraform init first (non-interactive)
    rc_init, out_init, err_init = run_terraform_cmd(["init", "-input=false", "-no-color"])
    if rc_init != 0:
        return jsonify({
            "status": "failed",
            "stage": "init",
            "returncode": rc_init,
            "stdout": out_init,
            "stderr": err_init
        }), 500

    # Run apply/destroy
    rc, out, err = run_terraform_cmd([action, "-auto-approve", "-no-color"])
    if rc == 0:
        return jsonify({
            "status": "success",
            "action": action,
            "stdout": out,
            "stderr": err
        })
    else:
        return jsonify({
            "status": "failed",
            "action": action,
            "returncode": rc,
            "stdout": out,
            "stderr": err
        }), 500

if __name__ == "__main__":
    # dev server — ok for POC only
    app.run(host="0.0.0.0", port=5000)

