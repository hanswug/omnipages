<p align="center">
  <img src="assets/readme/hero.png" alt="A row of indigo panels in pairs, the pair in the middle lit" width="100%">
</p>

<h1 align="center">OmniPages</h1>

<p align="center">Lines up the windows on your Mac side by side, so you don't have to drag and resize them.<br>
When the screen is full, the next window goes on the next page.</p>

<p align="center">
  <img src="assets/readme/before-after.svg" alt="Before: five windows on top of each other. With OmniPages: two windows side by side, the others one page further." width="100%">
</p>

## Pages

Your windows stand in columns, and a page shows as many as you like, from 1 to 5. A window is on the page or it isn't, it never hangs half off the screen.

<p align="center">
  <img src="assets/readme/pages.svg" alt="Pages of two columns slide past, each one stops whole on the screen" width="760">
</p>

You turn pages with the keyboard, by swiping on the trackpad, or with a click in the bar. A column can also hold several windows, stacked or as tabs.

## A huge monitor

**Padding presets** make a big screen act like a smaller one. Your windows use the part you choose, the rest shows your desktop, and one key takes you to the next preset.

<p align="center">
  <img src="assets/readme/one-screen.svg" alt="The same monitor three times: used whole, like a normal monitor, and like an ultrawide" width="100%">
</p>

New floating windows, like dialogs, can open in the center of that part instead of somewhere up in the empty space.

A floating window is in the wrong place? One key brings it into view: to the center, to the bottom, or to the center in a size you set once.

<p align="center">
  <img src="assets/readme/floats.svg" alt="A floating window jumps from the empty corner of a big monitor to the center of the columns, then to the bottom, then to the center in a bigger size" width="760">
</p>

You choose these three keys yourself. <kbd>Hyper</kbd> with <kbd>C</kbd>, <kbd>D</kbd> and <kbd>R</kbd> works well. (Hyper is Control, Option, Shift and Command together.)

## A laptop that gets docked

Every workspace remembers its padding and its number of columns **for each monitor**. One column on the laptop, three on the big screen, and nothing to set up again when you plug it in.

<p align="center">
  <img src="assets/readme/dock.svg" alt="The same workspace on a laptop with one column, and on a big monitor with three" width="760">
</p>

A workspace can also belong to one monitor. Unplug it, and its workspaces wait for you on the laptop. Plug it in again, and they go back, with your windows where they were.

## New windows

You decide **where** a new window goes (first, last, left, right, or on the focused column) and **how** (its own column, a tab, or stacked).

Turn on **Join When VC Full** to work on a single page. (VC, *Visible Containers*, is the number of columns on it.) New windows get their own column until the page is full, then they join one.

<p align="center">
  <img src="assets/readme/join.svg" alt="Columns fill the page one by one; when it is full, the next window joins a column as a tab" width="760">
</p>

## A window you need for a moment

**Scratchpads** are workspaces for floating windows. One key shows them over your work, the same key hides them again.

<p align="center">
  <img src="assets/readme/scratchpad.svg" alt="A floating window appears over two columns and goes away again" width="760">
</p>

With **Auto Move Scratchpads** on, they open in the middle of where you're working, on any monitor. They keep the size you gave them, and get smaller only where that doesn't fit.

They aren't made to stay always on top. For that, see the [companion apps](#companion-apps).

**App Rules** are for single apps: tile or float, and which workspace or scratchpad they go to.

## Where am I?

**Focus feedback** shows the window you're in: with a border, by dimming the others, or not at all. One key goes from one to the next, and you choose how dark the dimming gets.

<p align="center">
  <img src="assets/readme/focus.svg" alt="Two columns: first with a border around one, then with the other one dimmed, then without either" width="760">
</p>

The **Workspace Bar** shows your workspaces and the windows in them. Click an icon to go there, or drag it to another workspace.

<p align="center">
  <img src="assets/readme/bar.svg" alt="The bar with workspaces, a scratchpad, the padding preset, and where the next window opens" width="100%">
</p>

A thin line between the icons is where a new page begins. **VC2** is how many columns fit on a page.

The sign next to it shows where the next window opens. White is what is already there, blue is the new window. When it joins another column, you are the slim bar next to it. Your column turns orange when new windows open **On Focused**. Click the sign to change any of that.

| | First | Left | Right | Last | On Focused |
|---|:---:|:---:|:---:|:---:|:---:|
| **New column** | <img src="assets/readme/signs/new-first.svg" alt="Blue far left of white" width="66"> | <img src="assets/readme/signs/new-left.svg" alt="Blue left of white" width="66"> | <img src="assets/readme/signs/new-right.svg" alt="White, blue to its right" width="66"> | <img src="assets/readme/signs/new-last.svg" alt="White, blue far to its right" width="66"> | <img src="assets/readme/signs/new-focused.svg" alt="Your column in orange, blue to its right" width="66"> |
| **Tab** | <img src="assets/readme/signs/tab-left.svg" alt="Another column on the left gets a blue tab" width="66"> | <img src="assets/readme/signs/tab-left.svg" alt="Another column on the left gets a blue tab" width="66"> | <img src="assets/readme/signs/tab-right.svg" alt="Another column on the right gets a blue tab" width="66"> | <img src="assets/readme/signs/tab-right.svg" alt="Another column on the right gets a blue tab" width="66"> | <img src="assets/readme/signs/tab-focused.svg" alt="Your column in orange gets a blue tab" width="66"> |
| **Stacked** | <img src="assets/readme/signs/stack-left.svg" alt="Another column on the left gets a blue lower half" width="66"> | <img src="assets/readme/signs/stack-left.svg" alt="Another column on the left gets a blue lower half" width="66"> | <img src="assets/readme/signs/stack-right.svg" alt="Another column on the right gets a blue lower half" width="66"> | <img src="assets/readme/signs/stack-right.svg" alt="Another column on the right gets a blue lower half" width="66"> | <img src="assets/readme/signs/stack-focused.svg" alt="Your column in orange gets a blue lower half" width="66"> |

<img src="assets/readme/signs/tab-only.svg" alt="Your column in violet gets a blue tab" width="66"> <img src="assets/readme/signs/stack-only.svg" alt="Your column in violet gets a blue lower half" width="66">

With a lone window, **Tab** and **Stacked** don't open a new column: the next window joins yours, and your column turns **violet**. The same goes for the outermost column, when there is nothing on that side. Only a stacked window that doesn't fit gets its own column.

<img src="assets/readme/signs/joins-when-full.svg" alt="VC2 in bold blue next to the sign" width="114">

When the VC is **blue**, Join When VC Full is on: new windows get their own column until the page is full, then they join one, as a tab or stacked.

## When you forget a key

**The command palette** finds every command, and looks a bit like Spotlight. <kbd>Control</kbd> <kbd>Option</kbd> <kbd>Space</kbd> opens it. Type part of a name, words in any order, typos forgiven, and press Return.

<p align="center">
  <img src="assets/readme/palette.svg" alt="The palette over two columns: favorites on top with their keys, then a mistyped search that still finds Toggle Overview" width="760">
</p>

Every command shows the keys you gave it, so you pick them up along the way. Pin your favorites with <kbd>⌘</kbd> <kbd>D</kbd>, and they come first.

## If you know Niri or BSP

- **Niri** is one endless strip that you scroll. OmniPages cuts the strip into pages: make one column wider, and the others on that page get narrower. Moving around never resizes anything.
- **BSP** is here too. Give a workspace the Dwindle layout, and everything shares one screen as a tree.
- **Join When VC Full** is the middle way: one page, like BSP, but in columns.

## Companion apps

Three small apps for what should appear over your work and go away again. One key each.

<p align="center">
  <img src="assets/readme/companions.svg" alt="Over two columns, a terminal appears, then a web page, then a note is written; below, the icons of OmniPages, Quick Term, Looker and Noot" width="760">
</p>

- [**Quick Term**](https://github.com/hanswug/quick-term), <kbd>Hyper</kbd> <kbd>G</kbd>: a terminal over your work, and your shell keeps running while it's hidden.
- [**Looker**](https://github.com/hanswug/looker), <kbd>Hyper</kbd> <kbd>L</kbd>: a small pane to look something up, on the web, in a PDF or in a book.
- [**Noot for Obsidian**](https://github.com/hanswug/noot), <kbd>⌘</kbd> <kbd>⌘</kbd>, or <kbd>Hyper</kbd> <kbd>N</kbd> if you set it in its menu: write a note, and it's in your Obsidian vault. A fork of [Noot](https://github.com/connect-kai/noot) by kai.

Hyper is Control, Option, Shift and Command together. You can change every key.

They're separate because OmniPages should only arrange windows, and its scratchpads can't stay on top. Ghostty has a drop-down terminal too, but it only works while Ghostty is open.

## Install

You need a Mac with Apple silicon and macOS 27.3.

1. Download OmniPages from [Releases](https://github.com/hanswug/omnipages/releases), unzip it, and move it to Applications.
2. The app isn't registered with Apple, so macOS blocks it at first. If you're fine with that, run this once in Terminal:
   ```sh
   xattr -dr com.apple.quarantine /Applications/OmniPages.app
   ```
3. Open it and allow Accessibility, which it needs to move windows. Screen Recording is optional, for the pictures in Overview.

**About macOS Spaces:** *Displays have separate Spaces* has to be on, as it is on a new Mac. You find it in System Settings, Desktop & Dock, under Mission Control. If you turn it on, log out and back in once. You can use more than one Space, but the two don't really get along: OmniPages leaves the windows on a Space alone until you go there. One Space per display and OmniPages' workspaces work best.

If you quit OmniPages, all your windows stay on your screen.

## First keys

| | |
|---|---|
| <kbd>⌥</kbd> <kbd>←</kbd> <kbd>→</kbd> | Go to the next window, and on to the next page |
| <kbd>⌥</kbd> <kbd>⇧</kbd> <kbd>←</kbd> <kbd>→</kbd> | Take the window along |
| <kbd>⌥</kbd> <kbd>1</kbd> … <kbd>9</kbd> | Go to a workspace |
| <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>Space</kbd> | Find any command by typing |

You can change every key in Settings, or in `~/.config/omnipages/settings.luau`.

## Thanks and license

OmniPages is a fork of [OmniWM](https://github.com/OmniNull/OmniWM) by OmniNull and its contributors, and runs on its engine. OmniWM has much more: widgets, themes, scripting. The idea of columns comes from [Niri](https://github.com/YaLTeR/niri).

GPL-2.0, see [LICENSE](LICENSE). I make this for my own Macs. Issues are welcome, but I don't take pull requests.
