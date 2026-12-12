#!/usr/bin/env python3
"""
Script gửi thông báo Telegram cho dự án Mi Router AX3000.
Tương thích chéo nền tảng (Windows/Linux/macOS), đọc cấu hình từ docs/.telegram.
"""

import argparse
import json
import os
import subprocess
import sys
import urllib.request
from datetime import datetime
from pathlib import Path


def escape_html(text: str) -> str:
    if not text:
        return ""
    return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def load_telegram_config():
    bot_token = os.environ.get("TELEGRAM_BOT_TOKEN")
    channel_id = os.environ.get("TELEGRAM_CHANNEL_ID")

    script_dir = Path(__file__).resolve().parent
    potential_paths = [
        script_dir.parent.parent / ".inv",
        Path.cwd() / ".inv",
        script_dir.parent.parent / "docs" / ".telegram",
        Path.cwd() / "docs" / ".telegram",
        Path.cwd() / ".telegram",
    ]

    for config_path in potential_paths:
        if config_path.exists():
            with open(config_path, "r", encoding="utf-8") as f:
                for line in f:
                    line = line.strip()
                    if line and not line.startswith("#") and "=" in line:
                        k, v = line.split("=", 1)
                        k, v = k.strip(), v.strip()
                        if k == "TELEGRAM_BOT_TOKEN" and not bot_token:
                            bot_token = v
                        elif k == "TELEGRAM_CHANNEL_ID" and not channel_id:
                            channel_id = v
            break

    return bot_token, channel_id


def current_branch() -> str:
    try:
        out = subprocess.check_output(["git", "branch", "--show-current"], stderr=subprocess.DEVNULL, text=True).strip()
        return out or "main"
    except Exception:
        return "main"


def send_message(
    action: str,
    task_name: str = "Chung",
    title: str = "",
    description: str = "",
    branch: str = "",
    status: str = "",
    details: list | None = None,
    impacted_files: list | None = None,
    extra_note: str = "",
):
    bot_token, channel_id = load_telegram_config()
    if not bot_token or not channel_id:
        print("[Telegram] Chưa cấu hình TELEGRAM_BOT_TOKEN hoặc TELEGRAM_CHANNEL_ID (xem docs/.telegram.example).", file=sys.stderr)
        return False

    action_map = {
        "TASK_START": ("🚀", "BẮT ĐẦU TASK MỚI", "🟢 Đang thực hiện"),
        "TASK_FINISH": ("✅", "HOÀN THÀNH TASK", "🔵 Hoàn tất thành công"),
        "PLAN_START": ("📋", "BẮT ĐẦU LẬP KẾ HOẠCH (PLAN)", "🟡 Đang phân tích & thiết kế"),
        "PLAN_FINISH": ("📑", "HOÀN TẤT KẾ HOẠCH (PLAN)", "🟠 Chờ người dùng phê duyệt"),
        "PROCESS_START": ("⚙️", "BẮT ĐẦU THỰC THI (PROCESS)", "🟢 Đang chỉnh sửa mã nguồn"),
        "PROCESS_FINISH": ("📦", "HOÀN TẤT THỰC THI (PROCESS)", "🔵 Đã cập nhật code & ghi log"),
        "FIX_START": ("🔍", "BẮT ĐẦU VÁ LỖI (BUG FIX)", "🔴 Đang điều tra nguyên nhân"),
        "FIX_FINISH": ("🩹", "HOÀN TẤT VÁ LỖI (BUG FIX)", "🔵 Đã khắc phục & ghi log fix"),
        "GIT_SYNC": ("🌿", "ĐỒNG BỘ MÃ NGUỒN (GIT SYNC)", "🔵 Đã commit & push"),
        "BUILD_START": ("🔨", "BẮT ĐẦU BIÊN DỊCH (BUILD/TEST)", "🟡 Đang kiểm tra Web & Flutter"),
        "BUILD_FINISH": ("🎯", "HOÀN TẤT BIÊN DỊCH (BUILD/TEST)", "🔵 Biên dịch thành công"),
        "CUSTOM": ("📢", "THÔNG BÁO HOẠT ĐỘNG", "ℹ️ Thông tin"),
    }

    icon, default_title, default_status = action_map.get(action, ("🔔", "THÔNG BÁO HOẠT ĐỘNG", "ℹ️ Thông tin"))
    display_title = title or default_title
    display_status = status or default_status
    branch_name = branch or current_branch()
    timestamp = datetime.now().strftime("%H:%M:%S %d/%m/%Y")

    lines = [
        f"{icon} <b>[MI ROUTER AX3000] - {escape_html(display_title)}</b>",
        "━━━━━━━━━━━━━━━━━━━━━━━━━━━━",
        f"🏷 <b>Công việc:</b> <code>{escape_html(task_name)}</code>",
        f"🌿 <b>Nhánh Git:</b> <code>{escape_html(branch_name)}</code>",
        f"⏰ <b>Thời gian:</b> <code>{timestamp}</code>",
        f"📊 <b>Trạng thái:</b> <b>{escape_html(display_status)}</b>",
    ]

    if description:
        lines += ["━━━━━━━━━━━━━━━━━━━━━━━━━━━━", "📝 <b>Mô tả nội dung:</b>", escape_html(description)]
    if details:
        lines += ["━━━━━━━━━━━━━━━━━━━━━━━━━━━━", "📌 <b>Chi tiết thực hiện:</b>"]
        lines += [f"• {escape_html(item.strip())}" for item in details if item.strip()]
    if impacted_files:
        lines += ["━━━━━━━━━━━━━━━━━━━━━━━━━━━━", "📁 <b>Tệp tin liên quan / tạo mới:</b>"]
        lines += [f"• <code>{escape_html(f.strip())}</code>" for f in impacted_files if f.strip()]
    if extra_note:
        lines += ["━━━━━━━━━━━━━━━━━━━━━━━━━━━━", "💡 <b>Ghi chú / Bước tiếp theo:</b>", f"<i>{escape_html(extra_note)}</i>"]

    lines += ["━━━━━━━━━━━━━━━━━━━━━━━━━━━━", "🤖 <i>Thông báo tự động từ Antigravity AI Agent</i>"]

    url = f"https://api.telegram.org/bot{bot_token}/sendMessage"
    payload = json.dumps({
        "chat_id": channel_id,
        "text": "\n".join(lines),
        "parse_mode": "HTML",
        "disable_web_page_preview": True,
    }).encode("utf-8")

    req = urllib.request.Request(url, data=payload, headers={"Content-Type": "application/json; charset=utf-8"})
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            data = json.loads(resp.read().decode("utf-8"))
            if data.get("ok"):
                print(f"✅ [Telegram] Đã gửi thông báo thành công (Message ID: {data['result']['message_id']})")
                return True
            print(f"⚠️ [Telegram] Gửi không thành công: {data}", file=sys.stderr)
            return False
    except Exception as e:
        print(f"⚠️ [Telegram] Lỗi khi gửi: {e}", file=sys.stderr)
        return False


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Gửi thông báo Telegram cho Mi Router AX3000")
    parser.add_argument("--action", required=True)
    parser.add_argument("--task-name", default="Chung")
    parser.add_argument("--title", default="")
    parser.add_argument("--description", default="")
    parser.add_argument("--branch", default="")
    parser.add_argument("--status", default="")
    parser.add_argument("--details", nargs="*", default=[])
    parser.add_argument("--files", nargs="*", default=[])
    parser.add_argument("--extra-note", default="")
    args = parser.parse_args()
    send_message(
        action=args.action,
        task_name=args.task_name,
        title=args.title,
        description=args.description,
        branch=args.branch,
        status=args.status,
        details=args.details,
        impacted_files=args.files,
        extra_note=args.extra_note,
    )
