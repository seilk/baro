# Baro

Type Korean in any app. The English a native speaker would have written appears under the words, and Return puts it in their place. Highlight a sentence anywhere, and Baro shows it in natural Korean.

![Typing Korean, seeing English, pressing Return](docs/demo.gif)

바로 means "right away". Baro is a keyboard for macOS (an input method), so it works in chat, mail, browser, editor and terminal without a plug-in for any of them. [The launch film](docs/baro.mp4) shows it in 29 seconds.

## What it does

**While you type.** Write Korean, with English words, formulas or code in it, without switching keyboards. When you pause, the English is there. Return inserts it, a second Return sends it. If the app takes the cursor away for a moment, or a window comes and goes, the translation stays.

**When you read.** Highlight a sentence in a PDF, a web page or a message, with the mouse or with the keyboard (⌘A, or Shift and the arrow keys). English becomes Korean the way a colleague would put it, with a line on each hard term. Formulas and Markdown stay as they are. Japanese, Chinese and other languages become Korean or English, as you choose. In a text field, Return replaces the original.

![A sentence of a paper, and what it means in Korean](docs/reading.png)

**In the window.** Drag over words to copy them, double click a word, triple click a sentence. Dragging anywhere else moves the window. Long translations scroll, and the window stays while the page behind it scrolls. Move the mouse over it, and a button to close it appears on its corner. Clicking the green key does the same as Return.

| Key | What it does |
|---|---|
| Return or Tab | Inserts the translation. |
| Esc | Keeps the original, and closes the window. |
| ↑ or ↓ | Switches the last word between Korean and English letters: 해 ↔ go. Only when pressed alone. |
| ←, →, delete | Edit the Korean. With Option by word, with Command to the end of the line, and with Shift they select, as in any other text. |
| ⌘C, ⌘X, ⌘V, ⌘A | Work as usual. What you paste becomes part of the sentence and of its translation. |

Everything can be switched on and off in Baro's input menu, at the right of the menu bar. macOS only shows Baro's part of it while the cursor is in a text field, so a right click on Baro's window opens the same options.

**Not now?** The same options snooze Baro for 30 minutes, for an hour or until tomorrow, or turn it off. Then it is gone from the input menu and from the switcher, translates nothing, and gives its memory back. All that is left is a grey icon in the menu bar, and the menu there turns Baro on again.

## Who translates

| | Quality | Needs |
|---|---|---|
| Claude Opus 5.6 | the most natural | a [Letsur](https://platform.letsur.ai) key |
| Gemini Helium | a little quicker | a Letsur key |
| Hy-MT3 7B on this Mac | less natural, private | 5 GB of memory while it works |

If Letsur cannot be reached, refuses the key or has no credit left, the model on the Mac takes over at once, and the window says so. As soon as Letsur is back, Baro uses it again. If Claude takes longer than three seconds, Gemini is asked as well, and the first answer wins.

## How good is it?

![How often two judges gave full marks](docs/quality.png)

50 messages and 36 passages of papers that were never used to tune Baro. Two models from different companies judged them without knowing who had translated what: does it read as if a native speaker had written it, and does it say exactly the same? The figure counts the translations that got full marks for both.

## Install

You need a Mac with Apple silicon, macOS 14 or later, and Apple's Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/seilk/baro.git
cd baro
make install
```

This downloads the model for this Mac (5.1 GB), builds the app and adds it to your input menu. Then choose Baro there. For the cloud models, give Baro your Letsur key. It is typed in without being shown, and only your account can read the file it is kept in:

```bash
make key
```

To translate text outside of text fields, such as PDFs, macOS has to allow Baro under System Settings > Privacy & Security > Accessibility. Baro asks for it once. It stays allowed after updates, because `make install` signs every build with the same certificate, which it creates on your Mac.

Baro starts when you log in, so that it also translates before you have clicked into a text field, and so that its icon is there while it is off. macOS tells you once that it has added a login item. If you switch that off, Baro still works, but after a login its icon only comes back when you open `~/Library/Application Support/Baro/Baro.app`.

`make uninstall` removes Baro.

## What leaves your Mac

With Claude or Gemini, the Korean you type and the text you highlight go to Letsur. With the model on this Mac, nothing does. In password fields and password managers, and while a terminal asks for a password, Baro translates nothing. It keeps no history.

macOS lets Baro see the keys you press in other apps. It only looks for the ones that select, copy or close something, and it remembers none of them.

## How fast is it?

| From asking to the finished sentence | Median | 90% within |
|---|---|---|
| Gemini Helium | 1.74 s | 2.19 s |
| Claude Opus 5.6 | 2.49 s | 2.96 s |

Baro asks 0.35 s after your last key, or at once after a full stop. Almost all of the rest is the model and the network. Baro's own share is about half a millisecond per key (`make bench`). It is written in Swift, and the model on this Mac runs in C++ on the GPU ([llama.cpp](https://github.com/ggml-org/llama.cpp)). The same Hangul code in C would save 0.003 ms per key. Without the local model, Baro takes 15 MB of memory; a bare keyboard app with one window, written in Objective-C++, takes 11 MB.

A thousand typed sentences used about 1 unit of Letsur credit with Claude and 2 with Gemini.

## How it works

**Which language is this word?** The keys `gksrmf` are 한글, the keys `merge` are merge. A table of 27 × 27 weights scores each pair of neighbouring keys. It is 729 characters of source code, weights included, in the spirit of [the smallest hot dog classifier](https://x.com/divamgupta/status/2137780964273316250). A list of 786 English words and a few rules handle the hard cases, such as PR을, n개 or ㄱ?. On text it had never seen, it read 99.25% of 535,957 words correctly.

**How does it sound native?** The instructions in [Voice.swift](Sources/Voice.swift) ask for what a native speaker would type in the same spot, and show it with examples. The model on this Mac learns from 29 examples in [Prompt.swift](Sources/Prompt.swift).

**Where is the text?** In a text field the app tells. Everywhere else Baro reads the highlight through the accessibility interface of macOS, or copies it and puts your clipboard back.

**What about shortcuts?** Those that move, select and delete work inside the underlined Korean, and any other goes to the app after the Korean. The terminal [Ghostty](https://ghostty.org) runs its own shortcuts before a keyboard hears of them, and shows no caret in underlined text. So Baro takes the shortcuts first there, and draws a thin bar where the caret is.

## Development

```bash
make test    # about 3,800 checks, also with Letsur cut off
make bench   # how long Baro itself takes
build/Baro.app/Contents/MacOS/Baro translate "내일 봬요!"
```

`make` only builds the app. The look is described in [DESIGN.md](docs/DESIGN.md). [Tools/film](Tools/film/draw.py) draws the launch film, frame by frame, from Baro's own keystrokes and translations, and makes its sound.

## Limits

- The standard 2-set (두벌식) layout only.
- Of a very long text, only the first 5,000 characters are translated. The window says so.
- Baro leaves program code alone, and what is selected in Google Sheets, Figma and similar drawing apps.
- After a restart, the first translation by the model on this Mac can take around ten seconds.

## Sources and licences

Baro is open source under the [MIT License](LICENSE). What comes from others keeps its own terms:

- [Hy-MT3](https://huggingface.co/tencent/Hy-MT3-7B-GGUF) by Tencent: Apache 2.0
- [llama.cpp](https://github.com/ggml-org/llama.cpp): MIT
- The weights and the English word list in [Reader.swift](Sources/Reader.swift) were made from [FrequencyWords](https://github.com/hermitdave/FrequencyWords) by Hermit Dave and from the tag names of Stack Overflow. Both are under CC BY-SA 4.0, and so are the weights and the list.
- The symbols and mouse pointers in the launch film belong to Apple.
