"""Minimal web app for the Azure DevSecOps lab.

It proves that the app can read a Key Vault secret with its managed identity,
without any password in the code or in the configuration.
The secret value is never returned or logged.
"""

import os

from azure.identity import ManagedIdentityCredential
from azure.keyvault.secrets import SecretClient
from flask import Flask, jsonify

app = Flask(__name__)

VAULT_URL = os.environ.get("KEY_VAULT_URL", "")
SECRET_NAME = os.environ.get("SECRET_NAME", "demo-api-key")
CLIENT_ID = os.environ.get("AZURE_CLIENT_ID")  # client ID of the user-assigned identity
VERSION = os.environ.get("APP_VERSION", "dev")


@app.get("/")
def index():
    return jsonify(app="azure-devsecops-lab", version=VERSION, status="ok")


@app.get("/health")
def health():
    return jsonify(status="healthy")


@app.get("/secret-check")
def secret_check():
    try:
        credential = ManagedIdentityCredential(client_id=CLIENT_ID)
        client = SecretClient(vault_url=VAULT_URL, credential=credential)
        secret = client.get_secret(SECRET_NAME)
        # Only prove the secret was read: never expose its value.
        return jsonify(secret=SECRET_NAME, read=True, length=len(secret.value or ""))
    except Exception as exc:  # report the error type only, no internal details
        return jsonify(secret=SECRET_NAME, read=False, error=type(exc).__name__), 500
