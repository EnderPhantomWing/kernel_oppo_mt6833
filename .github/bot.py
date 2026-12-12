import asyncio
import os
import random
import re
import sys
import json
from pathlib import Path

from telebot import asyncio_helper
from telebot.asyncio_helper import ApiTelegramException
from telebot.async_telebot import AsyncTeleBot
from telebot.types import (
    InputMediaDocument,
    InputRichBlockDocument,
    InputRichBlockParagraph,
    InputRichBlockPreformatted,
    InputRichBlockSectionHeading,
    InputRichMessage,
    RichBlockCaption,
    RichTextBold,
    RichTextUrl,
)

BOT_TOKEN = os.environ.get("BOT_TOKEN")
CHAT_ID_RAW = os.environ.get("CHAT_ID", "").strip()
MESSAGE_THREAD_ID = os.environ.get("MESSAGE_THREAD_ID")
RUN_URL = os.environ.get("RUN_URL")
TITLE = os.environ.get("TITLE", "Kernel")
VERSION = os.environ.get("VERSION")
BRANCH = os.environ.get("BRANCH")

API_ID = int(os.environ.get("TG_API_ID", "21724"))
API_HASH = os.environ.get("TG_API_HASH", "3e0cb5efcd52300aec5994fdfc5bdc16")

BOT_API_BINARY = os.environ.get("BOT_API_BINARY", "./telegram-bot-api-binary")
BOT_API_PORT = int(os.environ.get("BOT_API_PORT", "8081"))
BOT_API_BASE_URL = f"http://127.0.0.1:{BOT_API_PORT}"

NIGHTLY_LINK = "https://nightly.link/Baka-SU/BakaSU/workflows/build-manager/main/Manager-debug.zip"

asyncio_helper.API_URL = f"{BOT_API_BASE_URL}/bot{{0}}/{{1}}"
asyncio_helper.FILE_URL = f"{BOT_API_BASE_URL}/file/bot{{0}}/{{1}}"
asyncio_helper.REQUEST_TIMEOUT = 600

GITHUB_EVENT_PATH = os.environ.get("GITHUB_EVENT_PATH")
if GITHUB_EVENT_PATH and os.path.isfile(GITHUB_EVENT_PATH):
    with open(GITHUB_EVENT_PATH, "r") as _f:
        GITHUB_EVENT = json.load(_f)
else:
    GITHUB_EVENT = {}
GITHUB_REF_TYPE = os.environ.get("GITHUB_REF_TYPE", "")

process = None

commit_message = ""
commit_url = ""
commit_label = ""


# ============================================================
# commit 消息解析
# ============================================================
def format_commit_messages(commits, max_length=600):
    formatted_commits = []
    commits_to_show = commits[::-1]

    for index, commit in enumerate(commits_to_show):
        message = commit["message"].strip()
        if len(message) > 200:
            message = message[:197] + "..."

        author = commit.get("author") or {}
        username = author.get("username") or author.get("name") or "unknown"
        message += f" by {username}"

        remaining = len(commits_to_show) - index - 1
        candidate_commits = formatted_commits + [message]
        candidate_message = "\n------\n".join(candidate_commits)
        if remaining:
            candidate_message += f"\n(other {remaining} commits)"

        if len(candidate_message) > max_length:
            omitted_count = len(commits_to_show) - index
            omitted_message = f"(other {omitted_count} commits)"
            truncated = "\n------\n".join(formatted_commits)
            if truncated:
                truncated += "\n"
            return truncated + omitted_message

        formatted_commits.append(message)

    return "\n------\n".join(formatted_commits)


try:
    if "commits" in GITHUB_EVENT:
        commit_message = format_commit_messages(GITHUB_EVENT["commits"])
    elif "head_commit" in GITHUB_EVENT:
        msg = GITHUB_EVENT["head_commit"]["message"]
        if len(msg) > 200:
            msg = msg[:197] + "..."
        commit_message = msg.strip()
    else:
        commit_message = "(no commit message)"
except Exception:
    from traceback import print_exc

    print_exc()
    commit_message = "(Unexpected Error! So no commit message)"

if "compare" in GITHUB_EVENT:
    commit_url = GITHUB_EVENT["compare"]
    commit_label = "Compare"
elif "head_commit" in GITHUB_EVENT:
    head = GITHUB_EVENT["head_commit"]
    commit_url = head.get("html_url") or head.get("url")
    commit_label = "Commit"


# ============================================================
# CHAT_ID 多目标解析
# ============================================================
def _normalize_chat_id(cid):
    cid = str(cid).strip()
    if cid.lstrip("-").isdigit():
        return int(cid)
    return cid


def _parse_thread_id(tid, default=None):
    if tid is None:
        return default
    tid = str(tid).strip()
    if tid == "":
        return default
    if not tid.lstrip("-").isdigit():
        raise SystemExit(f"[-] Invalid thread id: {tid!r}")
    return int(tid)


def parse_targets(raw, default_thread_id=None):
    if not raw:
        raise SystemExit("[-] CHAT_ID is empty or not set.")

    normalized = raw.replace(";", ",").replace("\r", ",").replace("\n", ",")
    chunks = [p.strip() for p in normalized.split(",") if p.strip()]

    result, seen = [], set()
    for p in chunks:
        if ":" in p:
            cid_part, tid_part = p.split(":", 1)
            cid = _normalize_chat_id(cid_part)
            tid = _parse_thread_id(tid_part, default=None)
        else:
            cid = _normalize_chat_id(p)
            tid = default_thread_id

        if cid is None or cid == "":
            continue

        key = (str(cid), tid)
        if key in seen:
            continue
        seen.add(key)
        result.append({"chat_id": cid, "thread_id": tid})

    if not result:
        raise SystemExit("[-] No valid CHAT_ID found.")
    return result


def target_label(target):
    if target.get("thread_id") is not None:
        return f"{target['chat_id']}:{target['thread_id']}"
    return str(target["chat_id"])


# ============================================================
# 本地 Bot API
# ============================================================
async def start_bot_api():
    global process
    print("[+] Starting Telegram Bot API")
    import subprocess

    process = subprocess.Popen(
        [
            BOT_API_BINARY,
            f"--api-id={API_ID}",
            f"--api-hash={API_HASH}",
            "--local",
            f"--http-port={BOT_API_PORT}",
        ],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


async def wait_for_bot_api():
    import aiohttp

    await start_bot_api()
    print("[+] Waiting for Telegram Bot API to start...")
    async with aiohttp.ClientSession() as session:
        for count in range(60):
            try:
                async with session.get(
                    f"{BOT_API_BASE_URL}/bot{BOT_TOKEN}/getMe", timeout=2
                ) as response:
                    if response.status == 200:
                        print(f"[+] Telegram Bot API started ({count + 1}s)")
                        return
            except Exception:
                pass
            await asyncio.sleep(1)
        if process:
            process.kill()
        print("[-] Failed to start Telegram Bot API")
        sys.exit(1)


# ============================================================
# 富消息构造
# ============================================================
def get_rich_message(extra_caption=None):
    blocks = [
        InputRichBlockSectionHeading(text=RichTextBold(TITLE), size=1),
        InputRichBlockParagraph(text=f"Branch: {BRANCH} · #ci_{VERSION}"),
        InputRichBlockPreformatted(text=commit_message),
    ]
    links = []
    if commit_url:
        links += [RichTextUrl(commit_label, commit_url), "   ·   "]
    links += [
        RichTextUrl("Workflow run", RUN_URL),
        "   ·   ",
        RichTextUrl("Latest Debug build", NIGHTLY_LINK),
    ]
    blocks.append(InputRichBlockParagraph(text=links))
    blocks.append(
        InputRichBlockParagraph(
            text=RichTextBold("⚠️⚠️ PLEASE BACKUP BEFORE INSTALLATION ⚠️⚠️")
        )
    )
    blocks.append(
        InputRichBlockParagraph(
            text=RichTextBold("⚠️ WARNING:")
        )
    )
    blocks.append(
        InputRichBlockParagraph(
            text=RichTextBold("SUSFS only applies to the BakaSU branch; RKSU/KernelSU-Next will automatically ignore this item.")
        )
    )
    blocks.append(
        InputRichBlockParagraph(
            text=RichTextBold("LXC/Docker & KVM have been marked as Deprecated. Please build them yourself if needed.")
        )
    )
    return InputRichMessage(blocks=blocks, skip_entity_detection=True)


# ============================================================
# 架构 / 文件类型识别
# ============================================================
ARCH_PATTERNS = {
    r"arm64|aarch64": "arm64-v8a",
    r"armv7|armeabi": "armeabi-v7a",
    r"x86_64|amd64": "x86_64",
    r"x86|i686": "x86",
    r"riscv64": "riscv64",
}


def detect_arch_from_filename(apk_path):
    name = os.path.splitext(os.path.basename(apk_path))[0].lower()
    for pattern, arch in ARCH_PATTERNS.items():
        if re.search(pattern, name):
            return arch
    return None


def get_document_caption(file_path):
    name = os.path.basename(file_path).lower()

    if name.startswith("boot-") or name.endswith(".img"):
        return RichBlockCaption(
            text=[
                RichTextBold("boot.img"),
                " (Kernel Boot Image / 内核启动镜像)",
            ]
        )

    if name.endswith(".zip") and name.startswith("ak3-"):
        return RichBlockCaption(
            text=[
                RichTextBold("AnyKernel3"),
                " (Flashable ZIP / 可刷写卡刷包)",
            ]
        )

    if name.endswith(".gz") and name.startswith("image-"):
        return RichBlockCaption(
            text=[
                RichTextBold("Image.gz"),
                " (Raw Kernel Image / 原始内核镜像)",
            ]
        )

    arch = detect_arch_from_filename(file_path)
    if arch is None:
        return RichBlockCaption(
            text=[RichTextBold("universal"), " (通用包/Universal Package)"]
        )
    if arch == "arm64-v8a":
        return RichBlockCaption(
            text=[
                RichTextBold(arch),
                " (推荐大多数设备安装)\n(Recommended for most of devices)",
            ]
        )
    return RichBlockCaption(text=RichTextBold(arch))


# ============================================================
# 环境校验 / 文件校验
# ============================================================
def check_environ():
    global MESSAGE_THREAD_ID

    if not BOT_TOKEN:
        print("[-] Invalid BOT_TOKEN")
        sys.exit(1)

    if not CHAT_ID_RAW:
        print("[-] Invalid CHAT_ID (empty)")
        sys.exit(1)

    for name, value in (
        ("RUN_URL", RUN_URL),
        ("TITLE", TITLE),
        ("VERSION", VERSION),
        ("BRANCH", BRANCH),
    ):
        if not value:
            print(f"[-] Invalid {name}")
            sys.exit(1)

    MESSAGE_THREAD_ID = _parse_thread_id(MESSAGE_THREAD_ID, default=None)


def check_files(files):
    if not files:
        print("[-] No files to upload")
        sys.exit(1)
    for f in files:
        if not os.path.isfile(f):
            print(f"[-] File not found: {f}")
            sys.exit(1)
        size = os.path.getsize(f)
        print(f"[=] File: {f} ({size / 1024**2:.1f} MB)")


# ============================================================
# 发送
# ============================================================
class SkipTarget(Exception):
    """目标不可用（话题关闭/不存在/无权限），应跳过而非失败"""


async def send_rich_message(
    bot: AsyncTeleBot,
    chat_id,
    rich_message: InputRichMessage,
    message_thread_id=None,
    label=None,
):
    label = label or str(chat_id)
    try:
        await asyncio.sleep(random.uniform(0.3, 0.8))
        return await bot.send_rich_message(
            chat_id=chat_id,
            rich_message=rich_message,
            message_thread_id=message_thread_id,
        )
    except ApiTelegramException as e:
        desc = str(e)

        if "TOPIC_CLOSED" in desc:
            raise SkipTarget(f"topic closed: {desc}")
        if "not a member" in desc or "chat not found" in desc:
            raise SkipTarget(f"bot can't access chat: {desc}")
        if "message thread not found" in desc:
            raise SkipTarget(f"topic not found: {desc}")

        if e.error_code == 429:
            params = getattr(e, "result_json", {}) or {}
            retry_after = (params.get("parameters") or {}).get("retry_after", 5)
            print(f"[-] [{label}] flood limit, retrying after {retry_after}s...")
            await asyncio.sleep(retry_after)
            return await send_rich_message(
                bot, chat_id, rich_message, message_thread_id, label
            )

        raise


# ============================================================
# main
# ============================================================
async def main():
    print("[+] Uploading to telegram")
    check_environ()

    args = sys.argv[1:]

    caption = None
    if "--caption" in args:
        i = args.index("--caption")
        if i + 1 >= len(args):
            raise SystemExit("[-] --caption requires a value")
        caption = args[i + 1]
        args = args[:i] + args[i + 2:]

    files = args
    check_files(files)

    targets = parse_targets(CHAT_ID_RAW, default_thread_id=MESSAGE_THREAD_ID)
    print(f"[=] Target chats ({len(targets)}):")
    for t in targets:
        print(f"    - {target_label(t)}")

    await wait_for_bot_api()

    print("[+] Logging in Telegram with bot")
    bot = AsyncTeleBot(BOT_TOKEN)

    rich_message = get_rich_message(extra_caption=caption)

    docs = []
    for file in files:
        if "debug" in os.path.basename(file).lower():
            print(f"[!] Skipping debug file: {file}")
            continue
        docs.append(
            InputRichBlockDocument(
                document=InputMediaDocument(media=Path(file).resolve().as_uri()),
                caption=get_document_caption(file),
            )
        )

    if not docs:
        print("[-] No uploadable files after filtering")
        sys.exit(1)

    rich_message.blocks = docs + rich_message.blocks

    print("[+] Rich message JSON:")
    print("---")
    print(rich_message.to_json())
    print("---")

    ok, skipped, failed = [], [], []
    for t in targets:
        label = target_label(t)
        print(f"[+] Sending to {label}")
        try:
            await send_rich_message(
                bot=bot,
                chat_id=t["chat_id"],
                rich_message=rich_message,
                message_thread_id=t["thread_id"],
                label=label,
            )
            print(f"[+] Sent -> {label}")
            ok.append(t)
        except SkipTarget as e:
            print(f"[!] Skipped -> {label}: {e}")
            skipped.append(t)
        except Exception as e:
            print(f"[-] Failed  -> {label}: {e!r}")
            failed.append(t)

    total = len(targets)
    print(
        f"[=] Summary: success={len(ok)}/{total} "
        f"skipped={len(skipped)} failed={len(failed)}"
    )
    if skipped:
        print(f"[!] Skipped targets: {[target_label(t) for t in skipped]}")
    if failed:
        print(f"[!] Failed targets: {[target_label(t) for t in failed]}")
        if not ok:
            sys.exit("[-] All targets failed.")
        sys.exit(f"[-] Partial failure: {[target_label(t) for t in failed]}")

    print("[+] Done!")


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except SystemExit:
        raise
    except Exception as e:
        print(f"[-] An error occurred: {e!r}")
        raise
    finally:
        if process is not None:
            try:
                process.kill()
                process.wait(timeout=5)
            except Exception:
                pass
