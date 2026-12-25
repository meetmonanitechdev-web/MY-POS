"""Meta WhatsApp Cloud API PDF document sender matching pos-api metaWhatsAppService.js."""

from __future__ import annotations

import json
import os
import urllib.error
import urllib.request
import uuid


def _normalize_phone(phone: str) -> str:
    digits = "".join(ch for ch in str(phone or "") if ch.isdigit())
    if len(digits) == 10:
        return f"91{digits}"
    return digits


def is_whatsapp_configured() -> bool:
    return bool(
        os.environ.get("WHATSAPP_TOKEN", "").strip()
        and os.environ.get("WHATSAPP_PHONE_NUMBER_ID", "").strip()
    )


def send_pdf_via_whatsapp_cloud_api(
    *,
    phone: str,
    pdf_bytes: bytes,
    filename: str,
    caption: str,
) -> dict:
    """Uploads PDF to Meta WhatsApp Cloud API /media and sends it as a document message."""
    token = os.environ.get("WHATSAPP_TOKEN", "").strip()
    phone_id = os.environ.get("WHATSAPP_PHONE_NUMBER_ID", "").strip()
    version = os.environ.get("WHATSAPP_API_VERSION", "v21.0").strip() or "v21.0"
    to_number = _normalize_phone(phone)

    if not token or not phone_id:
        return {
            "sent_via_api": False,
            "whatsapp_configured": False,
            "error": (
                "WhatsApp Cloud API credentials are not configured on the server "
                "(set WHATSAPP_TOKEN and WHATSAPP_PHONE_NUMBER_ID)."
            ),
        }

    # 1. Upload PDF via multipart/form-data to /{version}/{phone_id}/media
    boundary = f"----LiveRestroBoundary{uuid.uuid4().hex}"
    parts = [
        f"--{boundary}\r\n".encode("utf-8"),
        b'Content-Disposition: form-data; name="messaging_product"\r\n\r\nwhatsapp\r\n',
        f"--{boundary}\r\n".encode("utf-8"),
        f'Content-Disposition: form-data; name="file"; filename="{filename}"\r\n'.encode("utf-8"),
        b"Content-Type: application/pdf\r\n\r\n",
        pdf_bytes,
        b"\r\n",
        f"--{boundary}--\r\n".encode("utf-8"),
    ]
    multipart_body = b"".join(parts)
    media_url = f"https://graph.facebook.com/{version}/{phone_id}/media"
    media_req = urllib.request.Request(
        media_url,
        data=multipart_body,
        headers={
            "Authorization": f"Bearer {token}",
            "Content-Type": f"multipart/form-data; boundary={boundary}",
        },
        method="POST",
    )
    try:
        with urllib.request.urlopen(media_req, timeout=20) as resp:
            media_data = json.loads(resp.read().decode("utf-8", "replace"))
        media_id = media_data.get("id")
        if not media_id:
            return {
                "sent_via_api": False,
                "whatsapp_configured": True,
                "error": f"WhatsApp media upload failed: {media_data}",
            }
    except urllib.error.HTTPError as e:
        return {
            "sent_via_api": False,
            "whatsapp_configured": True,
            "error": f"WhatsApp media upload HTTP {e.code}: {e.read().decode('utf-8', 'replace')[:240]}",
        }
    except Exception as e:
        return {
            "sent_via_api": False,
            "whatsapp_configured": True,
            "error": f"WhatsApp media upload error: {e}",
        }

    # 2. Send document message using uploaded media_id
    msg_url = f"https://graph.facebook.com/{version}/{phone_id}/messages"
    payload = {
        "messaging_product": "whatsapp",
        "to": to_number,
        "type": "document",
        "document": {
            "id": media_id,
            "filename": filename,
            "caption": caption[:1024],
        },
    }
    msg_req = urllib.request.Request(
        msg_url,
        data=json.dumps(payload).encode("utf-8"),
        headers={
            "Authorization": f"Bearer {token}",
            "Content-Type": "application/json",
        },
        method="POST",
    )
    try:
        with urllib.request.urlopen(msg_req, timeout=20) as resp:
            msg_data = json.loads(resp.read().decode("utf-8", "replace"))
        return {
            "sent_via_api": True,
            "whatsapp_configured": True,
            "media_id": media_id,
            "response": msg_data,
        }
    except urllib.error.HTTPError as e:
        return {
            "sent_via_api": False,
            "whatsapp_configured": True,
            "error": f"WhatsApp send HTTP {e.code}: {e.read().decode('utf-8', 'replace')[:240]}",
        }
    except Exception as e:
        return {
            "sent_via_api": False,
            "whatsapp_configured": True,
            "error": f"WhatsApp send error: {e}",
        }
