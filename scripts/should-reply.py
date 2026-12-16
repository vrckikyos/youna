"""방송이 끝났고 오늘 아직 답글을 달지 않았으면 0, 아니면 1 을 돌려줍니다 (update-live.yml 에서 사용)."""
import datetime
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KST = datetime.timezone(datetime.timedelta(hours=9))
now = datetime.datetime.now(KST)
today = now.strftime("%Y-%m-%d")


def load(name):
    try:
        with open(os.path.join(ROOT, name), encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


state = load("reply-state.json")
if state.get("lastRun") == today:
    sys.exit(1)
if (load("live.json").get("creators", {}).get("유나") or {}).get("live"):
    sys.exit(1)  # 아직 방송 중
ends = [s.get("end", "") for s in load("live-history.json").get("sessions", []) if s.get("name") == "유나"]
if not ends:
    sys.exit(1)
try:
    last_end = datetime.datetime.strptime(max(ends), "%Y-%m-%d %H:%M:%S").replace(tzinfo=KST)
except ValueError:
    sys.exit(1)
# 지난번 답글 이후에 새로 끝난 방송이 있고, 끝난 지 12시간이 안 됐으면 답글 달기
if max(ends) <= state.get("lastEnd", ""):
    sys.exit(1)
sys.exit(0 if now - last_end < datetime.timedelta(hours=12) else 1)
