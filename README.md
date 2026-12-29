# Baro

Type Korean in any app. Natural English appears under the cursor while you type, and Return puts it in the text field.

![Typing Korean, seeing English, pressing Return](docs/demo.gif)

Baro is a keyboard for macOS (an input method), so every app can use it: chat, mail, browser, editor, terminal. Everything runs on your Mac. The app has no network permission, so macOS itself keeps it from sending what you type anywhere.

## Install

You need a Mac with Apple silicon, macOS 14 or later, and Apple's Command Line Tools (`xcode-select --install`).

```bash
make install
```

This downloads the translation model (5.1 GB), builds the app, copies it to `~/Library/Input Methods` and adds it to your input menu. macOS asks whether to allow it. Then choose Baro in the input menu, at the right of the menu bar.

For a Mac with less memory there is a light version. It is faster, but its English is clearly less natural:

```bash
make install MODEL=1.8B
```

To remove Baro, run `make uninstall`.

## Use

| Key | What it does |
|---|---|
| Return or Tab | Inserts the English. Press Return again to send. |
| Esc | Keeps the Korean. |
| ↑ or ↓ | Switches the last word between Korean and English letters: 해 ↔ go. |
| ←, →, delete | Edit the Korean. Option and Command move by word and by line, as usual. |

- **No keyboard switching.** Type "이 PR 머지하기 전에 CI 한번 돌려주세요" in one go. Baro sees which words are English.
- **Return never sends Korean by accident.** If the English is not ready yet, Baro waits for it. You can go on typing the next sentence.
- **The English follows your tone.** Polite Korean gives polite English, ㅋㅋ gives lol, and without a full stop you get none.

## How good is it?

![Share of messages that are ready to send](docs/quality.png)

The test set has 63 messages: chat, mail, work talk and requests to an AI assistant. None of them was used to choose the model or the prompt. Claude scored all translations without knowing where they came from. TranslateGemma 4B gets as many messages ready to send, but it gets 11% wrong, so Baro uses the larger model.

| | Default, 7B | Light, 1.8B |
|---|---|---|
| Ready to send | 81% | 59% |
| Awkward | 17% | 33% |
| Wrong | 2% | 8% |
| Last key to finished English, median | 0.48 s | 0.17 s |
| 95% are done within | 0.85 s | 0.24 s |
| Memory in use | 5.3 GB | 1.6 GB |

The times are for 20 sentences, 27 characters long on average, typed at normal speed on an M4. Ten minutes after the last key, Baro gives the memory back.

## How it works

**Which language is this word?** The keys `gksrmf` are 한글, the keys `merge` are merge. A table of 27 × 27 weights scores each pair of neighbouring keys. It is 729 characters of source code, weights included, in the spirit of [the smallest hot dog classifier](https://x.com/divamgupta/status/2137780964273316250). A list of 775 English words and a few rules handle the hard cases, such as PR을 or n개. On text it had never seen, it read 99.25% of 535,957 words correctly.

**What does it mean in English?** [Hy-MT3](https://huggingface.co/tencent/Hy-MT3-7B-GGUF), a translation model by Tencent, runs on the GPU through [llama.cpp](https://github.com/ggml-org/llama.cpp). Baro helps it to sound natural:

- It first sees 29 example translations in the tone that people use at work and in chats. They are in [Prompt.swift](Sources/Prompt.swift). To teach it your own style, add some there and run `make install` again.
- It sees the two sentences before, so that pronouns and tone can carry over.
- Chat shorthand is spelled out before the model reads it: ㅇㅋ becomes 오케이.

With the light model, this raises the share of messages that are ready to send from 48% to 59%.

**Why is it fast enough to follow your typing?** The model keeps the examples in memory and reads only what changed. The previous translation serves as a first guess for the next one, and the model checks eight tokens of it at a time. The output is the same as without the guess, in about half the time. A translation that has started is finished and shown, even if you have typed on, so there is always recent English to look at. Return only ever inserts the English for the whole text.

## Limits

- Korean to English only, with the standard 2-set (두벌식) layout.
- macOS turns off input methods in password fields. There you get the plain keyboard.
- After a restart, the first translation can take around ten seconds while the model is read from disk.

## Development

```bash
make test
```

`make` only builds the app. You can try it without installing it:

```bash
build/7B/Baro.app/Contents/MacOS/Baro translate "내일 봬요!"
```

## Sources and licences

- Hy-MT3 by Tencent: Apache 2.0
- llama.cpp: MIT
- The weights were trained on [FrequencyWords](https://github.com/hermitdave/FrequencyWords) by Hermit Dave (CC BY-SA 4.0) and on Stack Overflow tag names (CC BY-SA 4.0)
