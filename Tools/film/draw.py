#!/usr/bin/env python3
"""Draws Baro's launch film:  python3 Tools/film/draw.py docs/baro.mp4

film.html shows the film at any moment, with real keystrokes and real translations of Baro.
This asks Chrome for one picture per frame, or for many where things move fast (motion blur),
and adds the sound that music.py makes. With a list of times instead of a file name ending in
.mp4, it only draws those moments:  python3 Tools/film/draw.py stills/ 3.8 13.6 17.9

Needs ffmpeg, Chrome for Playwright (npx playwright install chromium-headless-shell),
and the Python packages numpy, pillow and websockets.
"""
import asyncio, base64, glob, io, json, multiprocessing, os, subprocess, sys, tempfile, urllib.request

import numpy as np
import websockets
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
FPS = 60
SHUTTER = .6  # of the time between two frames
WORKERS = 6
CHROME = "~/Library/Caches/ms-playwright/chromium_headless_shell-*/*/chrome-headless-shell"
# Pictures are added up as light, not as the numbers that stand for it
LIGHT = (np.linspace(0, 1, 256) ** 2.2 * 65535).round().astype(np.uint32)
NUMBER = ((np.arange(65536) / 65535) ** (1 / 2.2) * 255).round().astype(np.uint8)


class Page:
    """film.html in a Chrome of its own."""

    def __init__(self, port, profile):
        self.port, self.calls = port, 0
        self.chrome = subprocess.Popen(
            [sorted(glob.glob(os.path.expanduser(CHROME)))[-1], f"--remote-debugging-port={port}", f"--user-data-dir={profile}",
             "--hide-scrollbars", "--force-color-profile=srgb", "--allow-file-access-from-files", "--font-render-hinting=none",
             "--disable-lcd-text", "about:blank"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    async def open(self):
        for _ in range(100):
            try:
                tabs = json.load(urllib.request.urlopen(f"http://127.0.0.1:{self.port}/json"))
                break
            except OSError:
                await asyncio.sleep(.1)
        self.socket = await websockets.connect(next(t for t in tabs if t["type"] == "page")["webSocketDebuggerUrl"], max_size=None)
        await self.call("Emulation.setDeviceMetricsOverride", width=1920, height=1080, deviceScaleFactor=1, mobile=False)
        await self.call("Page.navigate", url=f"file://{HERE}/film.html")
        while not await self.js("document.readyState == 'complete' && typeof seek == 'function'"):
            await asyncio.sleep(.05)

    async def call(self, method, **params):
        self.calls += 1
        await self.socket.send(json.dumps({"id": self.calls, "method": method, "params": params}))
        while (answer := json.loads(await self.socket.recv())).get("id") != self.calls:
            pass
        return answer["result"]

    async def js(self, code):
        answer = await self.call("Runtime.evaluate", expression=code, returnByValue=True)
        if "exceptionDetails" in answer:
            raise RuntimeError(answer["exceptionDetails"])
        return answer["result"].get("value")

    async def picture(self, t):
        await self.js(f"seek({t})")
        shot = await self.call("Page.captureScreenshot", format="png", optimizeForSpeed=True)
        return np.asarray(Image.open(io.BytesIO(base64.b64decode(shot["data"]))).convert("RGB"))

    async def frame(self, t):
        n = int(await self.js(f"blur({t}, {t + SHUTTER / FPS})"))
        if n == 1:
            return await self.picture(t)
        light = np.zeros((1080, 1920, 3), np.uint32)
        for i in range(n):
            light += LIGHT[await self.picture(t + i / n * SHUTTER / FPS)]
        return NUMBER[light // n]


def encoder(path):
    return subprocess.Popen(
        ["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "1920x1080", "-r", str(FPS), "-i", "-",
         "-vf", "scale=out_color_matrix=bt709:out_range=tv:flags=accurate_rnd+full_chroma_int,format=yuv420p",
         "-c:v", "libx264", "-preset", "slow", "-crf", "17", "-g", str(FPS), "-colorspace", "bt709", "-color_primaries", "bt709",
         "-color_trc", "bt709", "-video_track_timescale", "15360", path], stdin=subprocess.PIPE)


def work(number, folder, jobs, done):
    """Draws one second of the film after another, until there is none left."""
    async def main():
        page = Page(9420 + number, f"{folder}/chrome-{number}")
        try:
            await page.open()
            while (job := jobs.get()) is not None:
                first, last, path = job
                video = encoder(path)
                for n in range(first, last):
                    video.stdin.write((await page.frame(n / FPS)).tobytes())
                video.stdin.close()
                done.put(video.wait())
        finally:
            page.chrome.terminate()
            page.chrome.wait()
    asyncio.run(main())


async def look(folder, target=None, times=()):
    """Single moments as pictures, and the list of sounds."""
    page = Page(9419, f"{folder}/chrome")
    try:
        await page.open()
        for t in times:
            Image.fromarray(await page.frame(t)).save(f"{target}/{t:05.2f}.png")
        return await page.js("sounds()")
    finally:
        page.chrome.terminate()
        page.chrome.wait()


def film(target, folder):
    sounds = asyncio.run(look(folder))
    with open(f"{folder}/sounds.json", "w") as file:
        file.write(sounds)
    frames = round(json.loads(sounds)["end"] * FPS)
    parts = [(n, min(n + FPS, frames), f"{folder}/{n:05d}.mp4") for n in range(0, frames, FPS)]
    jobs, done = multiprocessing.Queue(), multiprocessing.Queue()
    for job in parts + [None] * WORKERS:
        jobs.put(job)
    workers = [multiprocessing.Process(target=work, args=(i, folder, jobs, done), daemon=True) for i in range(WORKERS)]
    for w in workers:
        w.start()
    for _ in parts:
        while done.empty() and any(w.is_alive() for w in workers):
            workers[0].join(.1)
        if done.get(timeout=5) != 0:
            sys.exit("ffmpeg failed")
    with open(f"{folder}/parts.txt", "w") as file:
        file.writelines(f"file '{path}'\n" for _, _, path in parts)
    subprocess.run([sys.executable, f"{HERE}/music.py", f"{folder}/sounds.json", f"{folder}/sound.wav"], check=True)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", f"{folder}/parts.txt", "-i", f"{folder}/sound.wav",
                    "-c:v", "copy", "-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart", "-metadata", "title=Baro", target], check=True)
    print(f"{target}: {frames / FPS:.1f} s, {os.path.getsize(target) / 1e6:.1f} MB")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    with tempfile.TemporaryDirectory() as folder:
        if sys.argv[1].endswith(".mp4"):
            film(sys.argv[1], folder)
        else:
            os.makedirs(sys.argv[1], exist_ok=True)
            asyncio.run(look(folder, sys.argv[1], [float(t) for t in sys.argv[2:]]))
