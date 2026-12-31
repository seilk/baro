# Design

**Product.** A keyboard that says it in English, and a window that says it in Korean.
**Character.** Quiet and quick. It belongs to macOS and never asks for attention.
**World.** One piece of glass, lying on whatever app is below it.
**Moments.** The words turn from grey to black, and the Return key turns green. After Return, the glass settles on the text and melts away.
**Signature.** The green key. It is the only coloured thing, and it means "now".

## Rules

**Colour.** The glass is neutral and takes a hint of the page below it, as the popovers of macOS do. Text uses the text colours of the system. Green (`#2F8F66`, in the dark `#3A9D73`) is only where it tells something: Return works now, something was copied, more text is coming, these words are selected. No other colour, and no logo in the window.

**Glass.** Apple's own (`NSGlassEffectView`) on macOS 26, and frosted glass before that. A veil of grey between the glass and the text keeps the page from disturbing the reading, whatever is on it. A hairline and a soft shadow set it off from white paper. Corners are 13 points, and those of the keys inside follow them.

**Type.** The system font, 14 points, with 20 points per line while typing and 23 for reading. Terms and notes are smaller and grey. Korean and English letters sit at the same height.

**Symbols.** The line symbols of macOS, one weight, no emoji: return, copy, close, no cloud, scissors. A symbol says what a button does or what a note is about.

**What is shown when.** The window opens at the size that the translation will probably need, and nothing moves while the words come in. The copy button appears once there is something to copy. The close button comes only when the mouse is over the window, sits on its corner, and does the same as Esc. While Baro is off, its icon is in the menu bar, in the grey that macOS has for things that are off. At any other time there is none.

**Mouse.** Words can be selected and buttons pressed. Everything else is there to move the window, also while more text comes in.

**Motion.** Everything moves for a reason and ends within a quarter of a second: the glass grows out of the corner next to the text, resizes together with its words, sinks back, or lands on the text. Buttons give way under the finger. New motion takes over where the old one was. With Reduce Motion, nothing moves.

**Cost.** Looks may not cost speed. One key takes about half a millisecond until the window is drawn, and an open window takes no processor time. `make bench` measures it.

## How it got here

Several designs were drawn, and a panel of AI reviewers with different tastes argued about them. They chose the boldest one: flat pink blocks, with Korean syllables as buttons. It was too loud for something that is read a hundred times a day. So the pink, the syllables and every coloured background went, and what was left is this.

The form of the first paragraph (product, character, world, moments, signature) and the habit of deciding on a direction before drawing come from [unslop](https://github.com/heydamir/unslop) by Damir Sokolovsky ([@heydamir](https://x.com/heydamir)), CC BY 4.0.
