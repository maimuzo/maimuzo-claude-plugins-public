"""Generate one episode's dialogue from its storyboard voice plan."""
import json
import math
from pathlib import Path
import sys
from urllib.parse import urlencode
from urllib.request import Request, build_opener, ProxyHandler
import wave

ENGINE = "http://127.0.0.1:50021"
opener = build_opener(ProxyHandler({}))


def request(path, params=None, payload=None):
    url = ENGINE + path
    if params is not None:
        url += "?" + urlencode(params)
    body = json.dumps(payload).encode("utf-8") if payload is not None else None
    query = Request(url, data=body, method="POST" if params is not None else "GET",
                    headers={"Content-Type": "application/json"})
    with opener.open(query, timeout=120) as response:
        return response.read()


def synthesize(plan, workspace):
    if not plan.exists():
        return []
    lines = json.loads(plan.read_text(encoding="utf-8"))
    if not isinstance(lines, list):
        raise ValueError("音声台本は JSON 配列にしてください")
    if not lines:
        return []
    speakers = json.loads(request("/speakers"))
    styles = {
        (speaker["name"], style["name"]): style["id"]
        for speaker in speakers for style in speaker["styles"]
        if style.get("type", "talk") in ("talk", "streaming_talk")
    }
    destination = workspace / "public" / "voice"
    destination.mkdir(parents=True, exist_ok=True)
    cues = []
    previous_end = 0
    for index, line in enumerate(lines, 1):
        try:
            name, style, text = (line[key] for key in ("speaker", "style", "text"))
            if not all(isinstance(value, str) and value.strip() for value in (name, style, text)):
                raise ValueError("話者・スタイル・セリフを文字列で指定してください")
            start = line["at"]
            if (type(start) not in (int, float) or not math.isfinite(start)
                    or start < 0):
                raise ValueError("開始秒は 0 以上の数値にしてください")
            frame = math.floor(start * 30 + 0.5)
            if frame < previous_end:
                raise ValueError("前のセリフと重なっています")
            speaker = styles.get((name, style))
            if speaker is None:
                raise ValueError(f"話者またはスタイルがありません: {name}（{style}）")
            query = json.loads(request("/audio_query", {"text": text, "speaker": speaker}))
            audio = request("/synthesis", {"speaker": speaker}, query)
            filename = f"{index:03d}.wav"
            target = destination / filename
            target.write_bytes(audio)
            with wave.open(str(target), "rb") as clip:
                duration = math.ceil(30 * clip.getnframes() / clip.getframerate())
                if duration == 0:
                    raise ValueError("音声が空です")
            previous_end = frame + duration
            cues.append({"file": f"voice/{filename}", "from": frame, "end": previous_end,
                         "speaker": name})
        except (KeyError, TypeError, ValueError, OSError, wave.Error, EOFError) as error:
            raise ValueError(f"セリフ {index}: {error}") from error
    return cues


if __name__ == "__main__":
    plan, workspace = map(Path, sys.argv[1:])
    try:
        cues = synthesize(plan, workspace)
        (workspace / "src" / "voice.json").write_text(
            json.dumps(cues, ensure_ascii=False), encoding="utf-8"
        )
    except (OSError, ValueError) as error:
        sys.exit(f"VOICEVOX: {error}。VOICEVOX を起動し、必要に応じて音声台本を直してください。")
