from flask import Flask, jsonify
import os
import socket
import datetime

app = Flask(__name__)

APP_VERSION = os.getenv("APP_VERSION", "1.0.0")
ENVIRONMENT = os.getenv("ENVIRONMENT", "development")
APP_COLOR = os.getenv("APP_COLOR", "blue")

@app.route("/")
def home():
    return jsonify({
        "message": "GitOps Demo App - Powered by ArgoCD",
        "version": APP_VERSION,
        "environment": ENVIRONMENT,
        "color": APP_COLOR,
        "hostname": socket.gethostname(),
        "timestamp": datetime.datetime.utcnow().isoformat()
    })

@app.route("/health")
def health():
    return jsonify({"status": "healthy", "version": APP_VERSION}), 200

@app.route("/ready")
def ready():
    return jsonify({"status": "ready"}), 200

@app.route("/info")
def info():
    return jsonify({
        "app": "gitops-demo",
        "version": APP_VERSION,
        "environment": ENVIRONMENT,
        "color": APP_COLOR,
        "pod": socket.gethostname(),
        "gitops": "ArgoCD",
        "kubernetes": "K3s"
    })

if __name__ == "__main__":
    port = int(os.getenv("PORT", 5000))
    app.run(host="0.0.0.0", port=port)
